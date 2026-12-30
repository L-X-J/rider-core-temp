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
static uint32_t last_failures, last_retries;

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
    rider_m601_diag_t diag;
    rider_temp_copy_m601_diag(&diag);
    last_failures = diag.failures;
    last_retries = diag.crc_retries;
    if (!mounted) {
        puts("[RIDER_LOG] RLOG unavailable\r\n");
    }
}

static void put16(uint8_t *p, uint16_t value)
{
    p[0] = value;
    p[1] = value >> 8;
}

static uint8_t saturated_count(uint32_t n)
{
    return n > 15 ? 15 : (uint8_t)n;
}

/* The compatible first five bytes are followed by independent acquisition,
 * contact and model evidence. Do not derive raw validity from wear status. */
static void encode_sample(uint8_t *p, const rider_temperature_snapshot_t *s,
                          const rider_m601_diag_t *diag, uint8_t charge)
{
    uint8_t failures = saturated_count(diag->failures - last_failures);
    uint8_t retries = saturated_count(diag->crc_retries - last_retries);
    uint8_t skin = rider_skin_available(s);
    uint8_t core = rider_core_frame_value_available(s);
    uint8_t raw = s->sensor_valid && s->driver_status == RIDER_TEMP_STATUS_OK;
    uint8_t contact = s->contact_valid && s->data_freshness == RIDER_TEMP_FRESHNESS_FRESH;

    rider_log_pack(p, skin ? s->skin_temperature_centi : 0x7fff,
                   rider_core_frame_value(s), s->heart_rate_valid ? s->heart_rate : 0,
                   rider_get_battery_level(), charge, key_pending);
    put16(p + 5, raw ? s->sensor_temperature_centi : 0x7fff);
    put16(p + 7, contact ? s->contact_temperature_centi : 0x7fff);
    p[9] = s->driver_status | (s->temperature_state << 3) | (s->data_freshness << 6);
    p[10] = raw | (contact << 1) | (skin << 2) | (core << 3) |
            (s->core_state << 4) | (s->heart_rate_used << 7);
    put16(p + 11, s->core_history_seconds);
    p[13] = s->reset_reason | ((failures || retries ? diag->last_error_phase : 0) << 4);
    p[14] = failures | (retries << 4);
    put16(p + 15, s->sequence);
    put16(p + 17, s->sequence >> 16);
    p[19] = s->sensor_status | (s->heart_rate_state << 3) | (s->resume_warmup << 5) |
            ((s->core_input_valid && s->core_history_seconds >= 60) << 6);
}

static void append_sample(void)
{
    rider_temperature_snapshot_t snapshot;
    rider_m601_diag_t diag;
    uint8_t sample[RIDER_LOG_RECORD_SIZE];
    uint8_t charge = RIDER_CHARGE_UNAVAILABLE;
    uint32_t now = sys_timer_get_ms();
    uint32_t sec = now / 1000;
    uint8_t anchor[RIDER_LOG_RECORD_SIZE] = {sec, sec >> 8, sec >> 16, sec >> 24, RIDER_LOG_ANCHOR};

    if (!mounted || get_ota_status()) {
        need_anchor = 1;
        return;
    }
    rider_estimator_copy_snapshot(&snapshot);
#if TCFG_CHARGE_ENABLE
    charge = rider_board_charge_state();
#endif
    rider_temp_copy_m601_diag(&diag);
    encode_sample(sample, &snapshot, &diag, charge);

    /* A continuation anchor keeps uptime reconstructible when the previous
     * sector is recycled. Never leave an anchor alone at the last slot. */
    os_mutex_pend(&log_mutex, 0);
    uint8_t discontinuity = need_anchor || now - last_ms > 6000 || now < last_ms;
    if (discontinuity || ring.rotate) {
        if (ring.used[ring.head] == RIDER_LOG_SLOTS - 1) {
            ring.rotate = 1;
        }
        anchor[5] = !discontinuity;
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
    last_failures = diag.failures;
    last_retries = diag.crc_retries;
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

int rider_log_snapshot(uint32_t *first, uint16_t *count, uint16_t *legacy)
{
    if (!lock_ready || get_ota_status()) {
        return 0;
    }
    os_mutex_pend(&log_mutex, 0);
    *first = ring.next - ring.count;
    *count = ring.count;
    *legacy = ring.legacy;
    int ok = mounted;
    os_mutex_post(&log_mutex);
    return ok;
}

int rider_log_read(uint32_t first, uint16_t count, unsigned width, uint8_t *out)
{
    if (!lock_ready || get_ota_status()) {
        return 0;
    }
    os_mutex_pend(&log_mutex, 0);
    int ok = mounted && rider_store_read(&ring, first, count, width, out);
    os_mutex_post(&log_mutex);
    return ok;
}
