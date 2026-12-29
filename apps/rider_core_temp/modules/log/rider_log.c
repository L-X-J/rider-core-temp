#include "system/includes.h"
#include "app_config.h"
#include "rider_board_power.h"
#include "rider_core_temp.h"
#include "rider_power_key.h"
#include "rider_log_store.h"
#include "rider_log_flash.h"

extern u8 get_ota_status(void);

static rider_log_store_t ring;
static OS_MUTEX log_mutex;
static uint8_t lock_ready;
static uint8_t mounted;
static uint8_t ticks;
static uint8_t need_anchor;
static uint8_t key_pending;
static uint32_t last_ms;

void rider_log_start(void)
{
    if (!lock_ready) {
        if (os_mutex_create(&log_mutex) != 0) {
            return;
        }
        lock_ready = 1;
    }
    os_mutex_pend(&log_mutex, 0);
    mounted = rider_log_flash_open() && rider_store_mount(&ring);
    os_mutex_post(&log_mutex);
    ticks = 0;
    need_anchor = 1;
    if (!mounted) {
        puts("[RIDER_LOG] RLOG unavailable\r\n");
    }
}

static void append_sample(void)
{
    rider_temperature_snapshot_t snapshot;
    uint8_t sample[5];
    uint8_t charge = RIDER_CHARGE_UNAVAILABLE;
    uint32_t now = sys_timer_get_ms();
    uint32_t sec = now / 1000;
    uint8_t anchor[5] = {sec, sec >> 8, sec >> 16, sec >> 24, RIDER_LOG_ANCHOR};

    if (!mounted || get_ota_status()) {
        need_anchor = 1;
        return;
    }
    rider_estimator_copy_snapshot(&snapshot);
#if TCFG_CHARGE_ENABLE
    charge = rider_board_charge_state();
#endif
    rider_log_pack(sample, snapshot.skin_valid &&
                   snapshot.data_freshness == RIDER_TEMP_FRESHNESS_FRESH ?
                   snapshot.skin_temperature_centi : 0x7fff,
                   rider_core_frame_value(&snapshot),
                   snapshot.heart_rate_valid ? snapshot.heart_rate : 0,
                   rider_get_battery_level(), charge, key_pending);

    /* Only task callbacks use the store. Never disable interrupts around SFC.
     * A time anchor separates boots, skipped periods and a final key event. */
    os_mutex_pend(&log_mutex, 0);
    if (need_anchor || now - last_ms > 6000 || now < last_ms) {
        mounted = rider_store_append(&ring, anchor);
    }
    if (mounted) {
        mounted = rider_store_append(&ring, sample);
    }
    os_mutex_post(&log_mutex);
    if (!mounted) {
        puts("[RIDER_LOG] flash verify failed, log disabled\r\n");
        return;
    }
    last_ms = now;
    need_anchor = key_pending = 0;
}

void rider_log_tick(void)
{
    key_pending |= rider_power_key_take_press();
    if (++ticks == RIDER_LOG_INTERVAL_S) {
        ticks = 0;
        append_sample();
    }
}

void rider_log_stop(void)
{
    key_pending |= rider_power_key_take_press();
    if (key_pending) {
        /* Do not lose the power-off gesture between regular samples. */
        need_anchor = 1;
        append_sample();
    }
}

int rider_log_snapshot(uint32_t *first, uint16_t *count)
{
    if (!lock_ready || get_ota_status()) {
        return 0;
    }
    os_mutex_pend(&log_mutex, 0);
    *first = ring.next - ring.count;
    *count = ring.count;
    int ok = mounted;
    os_mutex_post(&log_mutex);
    return ok;
}

int rider_log_read(uint32_t first, uint16_t count, uint8_t *out)
{
    if (!lock_ready || get_ota_status()) {
        return 0;
    }
    os_mutex_pend(&log_mutex, 0);
    int ok = mounted && rider_store_read(&ring, first, count, out);
    os_mutex_post(&log_mutex);
    return ok;
}
