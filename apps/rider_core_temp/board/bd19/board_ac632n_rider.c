#include "app_config.h"

#ifdef CONFIG_BOARD_AC632N_RIDER

#include "system/includes.h"
#include "asm/power/p33.h"
#include "asm/adc_api.h"
#if TCFG_CHARGE_ENABLE
#include "asm/charge.h"
#include "asm/efuse.h"
#endif
#include "norflash.h"
#include "user_cfg.h"
#include "usb/otg.h"
#include "rider_board_power.h"

void usb1_iomode(u32 enable);

#define LOG_TAG_CONST       BOARD
#define LOG_TAG             "[RIDER_BOARD]"
#define LOG_ERROR_ENABLE
#define LOG_INFO_ENABLE
#include "debug.h"

#if RIDER_BATTERY_FULL_MV <= RIDER_BATTERY_EMPTY_MV
#error "Rider battery full voltage must be above empty voltage"
#endif

/** 读 VBAT 毫伏：AC632N AD_CH_VBAT 为 1/4 分压。 */
static u32 rider_get_battery_mv(void)
{
    return adc_get_voltage(AD_CH_VBAT) * 4;
}

/** Estimate Battery Level (0x2A19) using board-specific voltage endpoints. */
static u8 rider_battery_percent_from_mv(u32 battery_mv)
{
    u32 span_mv = RIDER_BATTERY_FULL_MV - RIDER_BATTERY_EMPTY_MV;

#if RIDER_BOARD_V004
    if (battery_mv < RIDER_BATTERY_EMPTY_MV) {
        return 0;
    }
    if (battery_mv < RIDER_BATTERY_FULL_MV) {
        return 1 + (battery_mv - RIDER_BATTERY_EMPTY_MV) * 99 / span_mv;
    }
    return 100;
#else
    if (battery_mv <= RIDER_BATTERY_EMPTY_MV) {
        return 0;
    }
    if (battery_mv >= RIDER_BATTERY_FULL_MV) {
        return 100;
    }
    return (u8)(((battery_mv - RIDER_BATTERY_EMPTY_MV) * 100 + span_mv / 2) /
                span_mv);
#endif
}

uint8_t rider_get_battery_level(void)
{
    return rider_battery_percent_from_mv(rider_get_battery_mv());
}

/** Keep the board in the clock/power mode required by BLE and 1-Wire timing. */
const struct low_power_param power_param = {
    .config = TCFG_LOWPOWER_LOWPOWER_SEL,
    .btosc_hz = TCFG_CLOCK_OSC_HZ,
    .delay_us = TCFG_CLOCK_SYS_HZ / 1000000L,
    .btosc_disable = TCFG_LOWPOWER_BTOSC_DISABLE,
    .vddiom_lev = TCFG_LOWPOWER_VDDIOM_LEVEL,
    .vddiow_lev = TCFG_LOWPOWER_VDDIOW_LEVEL,
    .osc_type = TCFG_LOWPOWER_OSC_TYPE,
    .lpctmu_en = 0,
    .vd13_cap_en = TCFG_VD13_CAP_EN,
};

#if TCFG_UART0_ENABLE
UART0_PLATFORM_DATA_BEGIN(uart0_data)
    .tx_pin = TCFG_UART0_TX_PORT,
    .rx_pin = TCFG_UART0_RX_PORT,
    .baudrate = TCFG_UART0_BAUDRATE,
    .flags = UART_DEBUG,
UART0_PLATFORM_DATA_END()
#endif

#if TCFG_CHARGE_ENABLE
static const struct charge_platform_data rider_charge_data = {
    .charge_en = 1,
    .charge_poweron_en = TCFG_CHARGE_POWERON_ENABLE,
    .charge_full_V = TCFG_CHARGE_FULL_V,
    .charge_full_mA = TCFG_CHARGE_FULL_MA,
    .charge_mA = TCFG_CHARGE_MA,
    .ldo5v_on_filter = 50,
    .ldo5v_off_filter = 1,   /* nonzero also reports the invalid-input KEEP state */
    .ldo5v_keep_filter = 20,
    .ldo5v_pulldown_lvl = CHARGE_PULLDOWN_200K,
    .ldo5v_pulldown_en = 1,
    .ldo5v_pulldown_keep = 1,
};
static u8 rider_charge_listening;
static u8 rider_charge_full_latched;
/* The app owns transitions. BLE and the LEDs read the same byte without
 * accessing charger registers or interpreting USB presence as charging. */
static volatile u8 rider_charge_state = RIDER_CHARGE_UNPLUGGED;

enum rider_charge_state rider_board_charge_state(void)
{
    return rider_charge_state;
}

uint8_t rider_board_usb_power_valid(void)
{
    return get_lvcmp_det();
}

/* SDK RAM stub in apps/common/device/usb/device/msd_upgrade.c. */
extern void go_mask_usb_updata(void);

#define RIDER_USB_UNPLUG_RESET_SECONDS 2

void rider_board_enter_usb_download(void)
{
    /* ROM owns the CPU after handoff. Arm the independent P33 reset on
     * sustained LDOIN loss, with no time limit while USB remains powered. */
    gpio_longpress_pin1_reset_config(IO_LDOIN_DET, 0, RIDER_USB_UNPLUG_RESET_SECONDS);

    /* BD19 charge_check_and_set_pinr(): bit 0 enables PINR1, bits 3/2
     * select the input and polarity. Require LDOIN low and a live cable
     * so an unplug during shutdown cannot strand us in the downloader. */
    u8 pinr = P33_CON_GET(P3_PINR1_CON);
    if ((pinr & (BIT(3) | BIT(2) | BIT(0))) != BIT(0) ||
        !get_ldo5v_online_hw() || !rider_board_usb_power_valid()) {
        gpio_longpress_pin1_reset_config(IO_LDOIN_DET, 0, 0);
        cpu_reset();
        return;
    }
    go_mask_usb_updata();
}

/* BD19 charge_config() falls back on missing trim and clamps a negative
 * register selection to zero. Neither case realizes the calibrated offset. */
static u8 rider_charge_trim_allows_start(void)
{
    const u16 trim = get_vbat_trim();
    const u8 offset = CHARGE_FULL_V_4222 - TCFG_CHARGE_FULL_V;

    if (trim >= 0xf) {
        log_error("charger disabled: invalid VBAT trim 0x%x\n", (unsigned)trim);
        return 0;
    }
    if (trim < offset) {
        log_error("charger disabled: VBAT trim %u cannot drop %u steps\n",
                  (unsigned)trim, (unsigned)offset);
        return 0;
    }
    return 1;
}

/* BD19 charge_close() keeps CHARGE_EN set while a valid input is attached. */
static void rider_charge_stop(enum rider_charge_state state)
{
    CHARGE_EN(0);
    charge_close();
    rider_charge_state = state;
}

void rider_board_charge_events(u8 enable)
{
    rider_charge_listening = enable;
    set_charge_event_flag(enable);
    if (!enable) {
        rider_charge_stop(RIDER_CHARGE_UNPLUGGED);
    }
}

void rider_board_charge_event(u8 event)
{
    if (!rider_charge_listening) {
        return;
    }
    switch (event) {
    case CHARGE_EVENT_LDO5V_IN:
        if (!get_lvcmp_det()) {
            rider_charge_stop(RIDER_CHARGE_INPUT_FAULT);
        } else if (rider_charge_full_latched) {
            /* KEEP may have interrupted a full indication. Only OFF rearms. */
            rider_charge_state = RIDER_CHARGE_FULL;
        } else if (!rider_charge_trim_allows_start()) {
            rider_charge_stop(RIDER_CHARGE_BLOCKED);
        } else {
            charge_start();
            if (!IS_CHARGE_EN()) {
                rider_charge_stop(RIDER_CHARGE_BLOCKED);
                break;
            }
            rider_charge_state = RIDER_CHARGE_ACTIVE;
            /* Also check an already-full cell with no new comparator edge. */
            if (CHARGE_FULL_FLAG_GET()) {
                charge_wakeup_isr();
            }
        }
        break;
    case CHARGE_EVENT_CHARGE_FULL:
        if (rider_charge_state == RIDER_CHARGE_ACTIVE) {
            rider_charge_full_latched = 1;
            rider_charge_stop(RIDER_CHARGE_FULL);
        }
        break;
    case CHARGE_EVENT_LDO5V_OFF:
        rider_charge_full_latched = 0;
        rider_charge_stop(RIDER_CHARGE_UNPLUGGED);
        break;
    case CHARGE_EVENT_LDO5V_KEEP:
        rider_charge_stop(RIDER_CHARGE_INPUT_FAULT);
        break;
    case CHARGE_EVENT_CHARGE_CLOSE:
        /* The SDK queues CLOSE even for our own FULL/OFF/KEEP stops. A
         * delayed echo must not erase their cause or a subsequent start. */
        if (rider_charge_state == RIDER_CHARGE_ACTIVE && !IS_CHARGE_EN()) {
            rider_charge_state = RIDER_CHARGE_BLOCKED;
        }
        break;
    }
    log_info("charger event=%u state=%u\n", (unsigned)event, (unsigned)rider_charge_state);
}

static void rider_charge_wakeup(u8 index, u8 gpio, u8 edge)
{
    if (gpio == IO_CHGFL_DET) {
        charge_wakeup_isr();
    } else if (gpio == IO_LDOIN_DET || gpio == IO_VBTCH_DET) {
        ldoin_wakeup_isr();
    }
}
#endif

REGISTER_DEVICES(device_table) = {
#if TCFG_CHARGE_ENABLE
    {"charge", &charge_dev_ops, (void *)&rider_charge_data},
#endif
};

/** Initialise the optional debug UART without enabling any other peripheral. */
void debug_uart_init(const struct uart_platform_data *data)
{
#if TCFG_UART0_ENABLE
    uart_init(data ? data : &uart0_data);
#else
    (void)data;
#endif
}

/** 将 KEY1(PA1) 配置为低电平有效输入，供唤醒与运行态扫描共用。 */
static void rider_power_key_gpio_init(void)
{
    gpio_set_die(RIDER_BOARD_POWER_KEY_PORT, 1);
    gpio_set_pull_down(RIDER_BOARD_POWER_KEY_PORT, 0);
    gpio_set_pull_up(RIDER_BOARD_POWER_KEY_PORT, 1);
    gpio_set_direction(RIDER_BOARD_POWER_KEY_PORT, 1);
}

/** 通过板级适配边界返回 KEY1 当前物理电平是否按下。 */
uint8_t rider_board_power_key_pressed(void)
{
    return gpio_read(RIDER_BOARD_POWER_KEY_PORT) ==
           RIDER_BOARD_POWER_KEY_ACTIVE_LEVEL;
}

/** 判断 P33 唤醒源是否指向 wk_param.port[1]（KEY1=PA1）。 */
uint8_t rider_board_power_key_wakeup(void)
{
    return (get_wakeup_source() & TCFG_WAKEUP_PORT_POWER_SRC) != 0;
}

/** Compatibility hook used by the generic SDK power-on path. */
u8 get_power_on_status(void)
{
    return rider_board_power_key_pressed();
}

/** Mark a port as owned by an active peripheral before high-impedance cleanup. */
static void rider_protect_port(u16 *groups, u32 port)
{
    if (port == NO_CONFIG_PORT) {
        return;
    }
    groups[port / IO_GROUP_NUM] &= (u16)~BIT(port % IO_GROUP_NUM);
}

/** 将未用 GPIO 置安静态；保留 PB7 温感总线与产品 KEY/灯脚。 */
static void rider_close_gpio(void)
{
    u16 groups[3] = {0x1ff, 0x3ff, 0x3ff};

    rider_protect_port(groups, RIDER_BOARD_POWER_KEY_PORT);
    /* 红灯兼电源指示，勿被通用 GPIO 清理改写 */
    rider_protect_port(groups, RIDER_BOARD_POWER_LED_PORT);
    /* PB7 温感 1-Wire 独占，刻意排除在高阻清理之外 */
    rider_protect_port(groups, IO_PORTB_07);
#if RIDER_BOARD_DIAG_ENABLE
    rider_protect_port(groups, RIDER_BOARD_DIAG_LED1_PORT);
    rider_protect_port(groups, RIDER_BOARD_DIAG_LED2_PORT);
    rider_protect_port(groups, RIDER_BOARD_DIAG_LED3_PORT);
    rider_protect_port(groups, RIDER_BOARD_DIAG_IOKEY1_PORT);
#endif
#if TCFG_UART0_ENABLE
    rider_protect_port(groups, TCFG_UART0_TX_PORT);
    rider_protect_port(groups, TCFG_UART0_RX_PORT);
#endif

    gpio_dir(GPIOA, 0, 9, groups[0], GPIO_OR);
    gpio_set_pu(GPIOA, 0, 9, (u16)~groups[0], GPIO_AND);
    gpio_set_pd(GPIOA, 0, 9, (u16)~groups[0], GPIO_AND);
    gpio_die(GPIOA, 0, 9, (u16)~groups[0], GPIO_AND);
    gpio_dieh(GPIOA, 0, 9, (u16)~groups[0], GPIO_AND);

    gpio_dir(GPIOB, 0, 10, groups[1], GPIO_OR);
    gpio_set_pu(GPIOB, 0, 10, (u16)~groups[1], GPIO_AND);
    gpio_set_pd(GPIOB, 0, 10, (u16)~groups[1], GPIO_AND);
    gpio_die(GPIOB, 0, 10, (u16)~groups[1], GPIO_AND);
    gpio_dieh(GPIOB, 0, 10, (u16)~groups[1], GPIO_AND);

    /* USB is disabled by configuration; force both USB pairs high impedance. */
    usb_iomode(1);
    gpio_set_pull_up(IO_PORT_DP, 0);
    gpio_set_pull_down(IO_PORT_DP, 0);
    gpio_set_direction(IO_PORT_DP, 1);
    gpio_set_die(IO_PORT_DP, 0);
    gpio_set_dieh(IO_PORT_DP, 0);
    gpio_set_pull_up(IO_PORT_DM, 0);
    gpio_set_pull_down(IO_PORT_DM, 0);
    gpio_set_direction(IO_PORT_DM, 1);
    gpio_set_die(IO_PORT_DM, 0);
    gpio_set_dieh(IO_PORT_DM, 0);
    usb1_iomode(1);
    gpio_set_pull_up(IO_PORT_DP1, 0);
    gpio_set_pull_down(IO_PORT_DP1, 0);
    gpio_set_direction(IO_PORT_DP1, 1);
    gpio_set_die(IO_PORT_DP1, 0);
    gpio_set_dieh(IO_PORT_DP1, 0);
    gpio_set_pull_up(IO_PORT_DM1, 0);
    gpio_set_pull_down(IO_PORT_DM1, 0);
    gpio_set_direction(IO_PORT_DM1, 1);
    gpio_set_die(IO_PORT_DM1, 0);
    gpio_set_dieh(IO_PORT_DM1, 0);
}

/** KEY1(PA1) 为唯一数字唤醒源；其余产品脚位保持各自职责。 */
static const struct port_wakeup rider_power_key_wakeup = {
    .pullup_down_enable = ENABLE,
    .edge               = FALLING_EDGE,
    .both_edge          = 0,
    .filter             = PORT_FLT_2ms,
    .iomap              = RIDER_BOARD_POWER_KEY_PORT,
};

#if TCFG_CHARGE_ENABLE
static const struct port_wakeup rider_charge_full_wakeup = {
    .edge = RISING_EDGE, .filter = PORT_FLT_16ms, .iomap = IO_CHGFL_DET,
};
static const struct port_wakeup rider_vbat_wakeup = {
    .edge = BOTH_EDGE, .both_edge = 1, .filter = PORT_FLT_16ms, .iomap = IO_VBTCH_DET,
};
static const struct port_wakeup rider_ldoin_wakeup = {
    .edge = BOTH_EDGE, .both_edge = 1, .filter = PORT_FLT_16ms, .iomap = IO_LDOIN_DET,
};
#endif

const struct wakeup_param wk_param = {
#if TCFG_CHARGE_ENABLE
    .aport[0] = &rider_charge_full_wakeup,
    .aport[1] = &rider_vbat_wakeup,
    .aport[2] = &rider_ldoin_wakeup,
#endif
    .port[RIDER_BOARD_POWER_KEY_WAKEUP_INDEX] = &rider_power_key_wakeup,
};

/** 软关机前整理 GPIO，不触碰 PB7 温感所有权。 */
void board_set_soft_poweroff(void)
{
#if RIDER_BOARD_V004
    CHARGE_EN(0);
#endif
    rider_close_gpio();
}

/** Restore the debug pin after a low-power transition. */
void sleep_exit_callback(u32 usec)
{
    (void)usec;
}

/** Apply the board GPIO state requested by the power manager. */
void sleep_enter_callback(u8 step)
{
    if (step != 1) {
        rider_close_gpio();
    }
}

/** Initialise power callbacks and ADC services before the application starts. */
void board_power_init(void)
{
    power_init(&power_param);
    rider_power_key_gpio_init();
    gpio_longpress_pin0_reset_config(IO_PORTA_09, 0, 0);
    gpio_shortpress_reset_config(0);
    power_set_callback(TCFG_LOWPOWER_LOWPOWER_SEL,
                       sleep_enter_callback, sleep_exit_callback,
                       board_set_soft_poweroff);
    power_keep_dacvdd_en(0);
    power_wakeup_init(&wk_param);
#if TCFG_CHARGE_ENABLE
    aport_edge_wkup_set_callback(rider_charge_wakeup);
#endif
}

/** Run the minimum AC632N board bring-up sequence and load Rider identity. */
void board_init(void)
{
#if RIDER_BOARD_V004
    /* The unplug reset is only for ROM download, never battery operation. */
    gpio_longpress_pin1_reset_config(IO_LDOIN_DET, 0, 0);
    CHARGE_EN(0);
#endif
    board_power_init();
    adc_vbg_init();
    adc_init();
    cfg_file_parse(0);
    devices_init();
#if RIDER_BOARD_V004
    /* adc_init() arms BD19's low-VBAT override. Start on LDO while USB
     * detection settles or the cell is below the DCDC operating range. */
    power_set_mode(get_charge_online_flag() || adc_get_voltage(AD_CH_VBAT) * 4 <= 2400
                   ? PWR_LDO15 : TCFG_LOWPOWER_POWER_SEL);
#else
    power_set_mode(TCFG_LOWPOWER_POWER_SEL);
#endif
#if TCFG_UART0_ENABLE
    if (uart0_data.rx_pin < IO_MAX_NUM) {
        gpio_set_die(uart0_data.rx_pin, 1);
    }
#endif
}

#endif
