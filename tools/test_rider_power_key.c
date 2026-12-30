/* Run the real debounce and power state machine on a 5 ms synthetic clock. */
#include <assert.h>
#include <stddef.h>
#include <stdint.h>
#include "rider_board_power.h"

typedef uint8_t u8;
typedef uint16_t u16;
typedef uint32_t u32;
#define CONFIG_APP_RIDER_CORE_TEMP 1
#define log_info(...)
#define wdt_clear() ((void)0)
#define os_time_dly(t) (now += (t) * 10)

static u32 now;
static u8 pressed, wakeup, valid;
static unsigned requests, stops, poweroffs;
static enum rider_charge_state charge;
static void (*scan)(void *);

u8 rider_board_power_key_pressed(void) { return pressed; }
u8 rider_board_power_key_wakeup(void) { return wakeup; }
u8 rider_board_usb_power_valid(void) { return valid; }
enum rider_charge_state rider_board_charge_state(void) { return charge; }
void rider_board_diag_power_led_claim(u8 on) { (void)on; }
void rider_board_diag_power_led_release(void) {}
void rider_board_diag_stop(void) {}
static u32 sys_timer_get_ms(void) { return now; }
static u16 sys_timer_add(void *arg, void (*fn)(void *), u32 ms)
{
    assert(!arg && !scan && ms == 5);
    scan = fn;
    return 1;
}
static void sys_timer_del(u16 timer) { assert(timer == 1); scan = NULL; }
static void power_set_soft_poweroff(void) { ++poweroffs; }
static void prepare_stop(void) { ++stops; }
static void request_usb(void) { ++requests; }

#include "../apps/rider_core_temp/modules/power/rider_power_key.c"

static void run_key(u8 down, unsigned ms)
{
    pressed = down;
    for (; ms && scan; ms -= 5) {
        now += 5;
        scan(NULL);
    }
}

static void clicks(unsigned n)
{
    for (unsigned i = 0; i < n; i++) {
        run_key(1, 80);
        run_key(0, 80);
    }
}

static void input(enum rider_charge_state state)
{
    charge = state;
    valid = state != RIDER_CHARGE_UNPLUGGED && state != RIDER_CHARGE_INPUT_FAULT;
#if TCFG_CHARGE_ENABLE
    rider_power_key_charge_changed();
#endif
}

static void boot(u8 key_wakeup)
{
    requests = stops = poweroffs = 0;
    pressed = wakeup = key_wakeup;
    rider_power_key_init(prepare_stop, request_usb);
    assert(rider_power_key_startup_check());
    rider_power_key_start();
}

int main(void)
{
    boot(0);
    input(RIDER_CHARGE_ACTIVE);
    clicks(4);                         /* Within the two-second startup LED. */
    run_key(1, 10); run_key(0, 50);    /* Contact bounce. */
    run_key(1, 120);
    assert(!requests);
    run_key(0, 50);
    clicks(5);
    assert(requests == TCFG_CHARGE_ENABLE); /* A rejected request cannot repeat. */

    boot(0);
    run_key(0, 2050);
    u32 before = rider_power_key_short_count();
    clicks(5);
    assert(!requests && rider_power_key_short_count() == before + 5);
    input(RIDER_CHARGE_ACTIVE);
    clicks(4);
    run_key(1, 2700);
    assert(!requests && stops == 1 && poweroffs == 1);

#if TCFG_CHARGE_ENABLE
    boot(1);
    input(RIDER_CHARGE_ACTIVE);
    run_key(0, 100);                  /* Release the wakeup hold. */
    clicks(4);
    assert(!requests);
    input(RIDER_CHARGE_FULL);
    clicks(1);
    assert(requests == 1);

    boot(0);
    input(RIDER_CHARGE_ACTIVE);
    clicks(4);
    input(RIDER_CHARGE_UNPLUGGED);
    input(RIDER_CHARGE_ACTIVE);
    clicks(1);
    assert(!requests);
    clicks(3);
    valid = 0;                        /* Removal before the SDK's OFF event. */
    clicks(1);
    input(RIDER_CHARGE_INPUT_FAULT);
    input(RIDER_CHARGE_ACTIVE);
    clicks(5);
    assert(!requests);

    input(RIDER_CHARGE_UNPLUGGED);
    input(RIDER_CHARGE_ACTIVE);
    clicks(4);
    run_key(0, 9000);
    input(RIDER_CHARGE_FULL);         /* Must not extend the original window. */
    input(RIDER_CHARGE_ACTIVE);
    run_key(1, 345);
    run_key(0, 20);                   /* Debounced fifth release at 10005 ms. */
    clicks(5);
    assert(!requests);

    input(RIDER_CHARGE_UNPLUGGED);
    now = UINT32_MAX - 5000;
    input(RIDER_CHARGE_BLOCKED);      /* Valid input even with charging disabled. */
    clicks(4);
    run_key(0, 9250);
    run_key(1, 90);
    run_key(0, 20);                   /* Exactly 10000 ms, across uptime wrap. */
    assert(requests == 1);
#endif
    return 0;
}
