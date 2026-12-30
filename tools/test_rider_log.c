#include <assert.h>
#include <string.h>
#include <stdio.h>
#include "rider_heart_rate.h"
#include "app_config.h"
#include "rider_core_temp.h"
#include "rider_board_power.h"
#include "rider_history.h"
#include "rider_log_flash.h"
#include "rider_log_store.h"
#include "rider_power_key.h"

static uint8_t flash[RIDER_LOG_BYTES];
static int fail_commit, online = 1;
static uint8_t pressed, ota;
static uint32_t now;
static rider_temperature_snapshot_t sample;
static rider_m601_diag_t diag;
void rider_temp_copy_m601_diag(rider_m601_diag_t *out) { *out = diag; }
static const uint8_t good[5] = {0x4c, 0x04, 0xd0, 0xd6, 0xa8};

int rider_log_flash_open(void) { return online; }
uint8_t get_ota_status(void) { return ota; }
uint32_t sys_timer_get_ms(void) { return now; }
void rider_estimator_copy_snapshot(rider_temperature_snapshot_t *out) { *out = sample; }
uint8_t rider_get_battery_level(void) { return sample.skin_valid ? 70 : 100; }
enum rider_charge_state rider_board_charge_state(void)
{
    return sample.skin_valid ? RIDER_CHARGE_ACTIVE : RIDER_CHARGE_UNPLUGGED;
}
uint8_t rider_power_key_take_press(void)
{
    uint8_t value = pressed;
    pressed = 0;
    return value;
}

int rider_log_flash_read(uint32_t offset, void *dest, uint32_t len)
{
    assert(online && offset + len <= sizeof(flash));
    memcpy(dest, flash + offset, len);
    return 1;
}

int rider_log_flash_write(uint32_t offset, const void *src, uint32_t len)
{
    const uint8_t *p = src;
    assert(online && offset + len <= sizeof(flash));
    if (fail_commit && len == 1) {
        return 1; /* Simulate a dropped bitmap program despite a successful return. */
    }
    for (unsigned i = 0; i < len; ++i) {
        assert((flash[offset + i] & p[i]) == p[i]);
        flash[offset + i] &= p[i];
    }
    return 1;
}

int rider_log_flash_erase(uint32_t offset)
{
    assert(online && !(offset % 4096) && offset + 4096 <= sizeof(flash));
    memset(flash + offset, 0xff, 4096);
    return 1;
}

static void test_ring(void)
{
    rider_log_store_t store;
    uint8_t buf[2 * RIDER_LOG_RECORD_SIZE], row[RIDER_LOG_RECORD_SIZE] = {0};
    assert(rider_log_crc16((const uint8_t *)"123456789", 9) == 0x29b1);
    memset(flash, 0xff, sizeof(flash));
    assert(rider_store_mount(&store) && !store.count);
    rider_log_pack(buf, 3600, 3712, 182, 70, 2, 1);
    assert(!memcmp(buf, good, 5));
    rider_log_pack(buf, 4546, 4222, 255, 100, 5, 1);
    assert(!memcmp(buf, (uint8_t[]){0xfe, 0xf7, 0xff, 0x9f, 0xdc}, 5));
    rider_log_pack(buf, 2500, 3200, 0, 0, 0, 0);
    assert(!memcmp(buf, row, 5));
    const unsigned capacity = RIDER_LOG_SLOTS * RIDER_LOG_SECTORS;
    for (unsigned i = 0; i < capacity + 1; ++i) {
        memcpy(row, &i, 4);
        assert(rider_store_append(&store, row));
        if (i % RIDER_LOG_SLOTS == 0) {
            assert(rider_store_mount(&store) && store.next == i + 1);
        }
    }
    assert(store.count == capacity - RIDER_LOG_SLOTS + 1);
    assert(!rider_store_read(&store, 0, 1, RIDER_LOG_RECORD_SIZE, buf));
    assert(rider_store_read(&store, capacity - 1, 2, RIDER_LOG_RECORD_SIZE, buf));
    assert(!memcmp(buf + RIDER_LOG_RECORD_SIZE, row, sizeof(row)));
    memcpy(row, good, 5);
    fail_commit = 1;
    assert(!rider_store_append(&store, row));
    fail_commit = 0;
    assert(rider_store_mount(&store) && store.next == capacity + 1);
    assert(rider_store_append(&store, row));
    assert(rider_store_mount(&store) && store.next == capacity + 2);
    assert(rider_store_read(&store, capacity, 2, RIDER_LOG_RECORD_SIZE, buf));
    assert(!memcmp(buf, &capacity, 4) && !memcmp(buf + RIDER_LOG_RECORD_SIZE, good, 5));
    flash[39] ^= 1;
    assert(!rider_store_read(&store, capacity, 1, RIDER_LOG_RECORD_SIZE, buf));
    assert(!rider_store_read(&store, capacity + 1, 2, RIDER_LOG_RECORD_SIZE, buf));
}

static void tick(unsigned seconds)
{
    while (seconds--) {
        now += 1000;
        rider_log_tick();
    }
}

static void legacy_sector(void)
{
    const uint32_t h[] = {0x31474f4cu, ~0x31474f4cu, 0, UINT32_MAX};
    memset(flash, 0xff, sizeof(flash));
    memcpy(flash, h, sizeof(h));
    flash[16] = 0xfc;
    memcpy(flash + 116, (uint8_t[]){5, 0, 0, 0, 0x7f}, 5);
    memcpy(flash + 121, good, 5);
}

static uint16_t reply(uint8_t *buf, unsigned mtu, unsigned keys, unsigned status)
{
    unsigned len = rider_history_read(7, 0, NULL, 0, now, keys);
    assert(len >= 10 && len <= mtu - 2);
    assert(rider_history_read(7, 0, buf, mtu - 1, now, keys) == len);
    assert(buf[0] == 2 && buf[1] == status);
    assert(rider_log_crc16(buf, len - 2) == (buf[len - 2] | (buf[len - 1] << 8)));
    return len;
}

/* Flutter replays these production C responses, including the split pages. */
static void fixture(uint8_t *buf, unsigned n)
{
    printf("MTU ");
    for (unsigned i = 0; i < n; ++i) {
        printf("%02x%c", buf[i], i + 1 == n ? '\n' : ' ');
    }
}

static void export_mixed(unsigned mtu)
{
    uint8_t buf[260], page[] = {2, 0, 0, 0, 0, 2};
    assert(!rider_history_write(7, (uint8_t[]){1}, 1, now, 2, mtu));
    assert(rider_history_write(7, page, 6, now, 2, mtu) != 0);
    assert(reply(buf, mtu, 2, 1) == 10);
    assert(rider_history_read(8, 0, buf, sizeof(buf), now, 3) == 10 && buf[1] == 3);
    unsigned n = reply(buf, mtu, 3, 0);
    assert(n == 13 && buf[6] == 6 && buf[8] == 2 && buf[10] == mtu - 12);
    fixture(buf, n);
    assert(rider_history_write(8, page, 6, now, 3, mtu) != 0);
    assert(!rider_history_write(7, page, 6, now, 3, mtu));
    n = reply(buf, mtu, 3, 0);
    assert(n == 20 && !memcmp(buf + 13, good, 5));
    fixture(buf, n);
    page[1] = 1; /* no cross-format pages */
    assert(rider_history_write(7, page, 6, now, 3, mtu) == 0x13);
    page[1] = 2;
    page[5] = 4;
    if (mtu == 23) {
        page[5] = 1;
        assert(rider_history_write(7, page, 6, now, 3, mtu) == 0x13);
        for (; page[1] < 6; ++page[1]) {
            for (page[0] = 4; page[0] <= 5; ++page[0]) {
                assert(!rider_history_write(7, page, 6, now, 3, mtu));
                n = reply(buf, mtu, 3, 0);
                assert(n == 20 && buf[7] == page[0] - 3);
                fixture(buf, n);
            }
        }
    } else {
        assert(!rider_history_write(7, page, 6, now, 3, mtu));
        n = reply(buf, mtu, 3, 0);
        assert(n == 90 && buf[12] == 0x7f);
        assert(!memcmp(buf + 28, good, 5));
        fixture(buf, n);
    }
    assert(rider_history_read(7, 0, buf, 50, now + 15000, 3) == 10 && buf[1] == 4);
}

static void test_export(void)
{
    uint32_t first;
    uint16_t count, legacy;
    uint8_t buf[260], old[4096];
    legacy_sector();
    memcpy(old, flash, sizeof(old));
    online = 0;
    rider_log_start();
    assert(!rider_log_snapshot(&first, &count, &legacy));
    online = 1;
    rider_log_start();
    assert(rider_log_snapshot(&first, &count, &legacy) && legacy == 2 && count == 2);
    sample = (rider_temperature_snapshot_t){
        .sequence = 101, .sensor_valid = 1, .sensor_temperature_centi = 3601,
        .contact_valid = 1, .contact_temperature_centi = 3600,
        .skin_valid = 1, .skin_temperature_centi = 3600, .core_input_valid = 1,
        .temperature_state = RIDER_TEMP_STATE_SKIN_TRUSTED,
        .data_freshness = RIDER_TEMP_FRESHNESS_FRESH, .core_state = RIDER_CORE_STATE_READY,
        .core_temperature_centi = 3712, .core_estimate_valid = 1, .core_history_seconds = 602,
        .heart_rate = 182, .heart_rate_state = RIDER_HR_FRESH, .heart_rate_valid = 1,
        .heart_rate_used = 1,
    };
    pressed = 1;
    tick(4);
    assert(rider_log_snapshot(&first, &count, &legacy) && count == 2);
    tick(1);
    sample = (rider_temperature_snapshot_t){
        .sequence = 106, .sensor_valid = 1, .sensor_temperature_centi = 3355,
        .contact_valid = 1, .contact_temperature_centi = 3361,
        .temperature_state = RIDER_TEMP_STATE_DETACH_SUSPECTED,
        .data_freshness = RIDER_TEMP_FRESHNESS_FRESH, .core_state = RIDER_CORE_STATE_HOLD,
        .heart_rate = 81, .heart_rate_state = RIDER_HR_FRESH, .heart_rate_valid = 1,
        .reset_reason = RIDER_RESET_SUSPECT,
    };
    diag.crc_retries = 1;
    diag.last_error_phase = RIDER_M601_PHASE_CRC;
    tick(5);
    sample = (rider_temperature_snapshot_t){
        .sequence = 111, .driver_status = RIDER_TEMP_STATUS_CRC_ERROR,
        .sensor_status = RIDER_TEMP_STATUS_CRC_ERROR, .sensor_temperature_centi = 3355,
        .temperature_state = RIDER_TEMP_STATE_STALE, .data_freshness = RIDER_TEMP_FRESHNESS_STALE,
        .core_state = RIDER_CORE_STATE_INVALID, .reset_reason = RIDER_RESET_SENSOR,
    };
    ++diag.crc_retries;
    ++diag.failures;
    tick(5);
    assert(!memcmp(old, flash, sizeof(old)));
    rider_log_start();
    assert(rider_log_snapshot(&first, &count, &legacy) && !first && legacy == 2 && count == 6);
    export_mixed(247);
    export_mixed(23);

    ota = 1;
    tick(5);
    ota = 0;
    tick(5);
    assert(rider_log_snapshot(&first, &count, &legacy) && count == 8);
    assert(rider_log_read(6, 1, 20, buf) && buf[4] == RIDER_LOG_ANCHOR && buf[0] == 25);
    pressed = 1;
    rider_log_stop();
    rider_log_start();
    assert(rider_log_snapshot(&first, &count, &legacy) && count == 10);
    assert(rider_log_read(9, 1, 20, buf) && (buf[4] & 0x80) && !buf[14]);
    tick(75);
    const unsigned mtus[] = {23, 31, 32, 44, 64, 185, 247, 517};
    for (unsigned i = 0; i < sizeof(mtus) / sizeof(*mtus); ++i) {
        unsigned mtu = mtus[i];
        unsigned limit = ((mtu > 247 ? 247 : mtu) - 12) / 20;
        uint8_t page[] = {2, 2, 0, 0, 0, limit + 1};
        assert(!rider_history_write(7, (uint8_t[]){1}, 1, now, 0, mtu));
        assert(reply(buf, mtu, 1, 0) == 13);
        assert(rider_history_write(7, page, 6, now, 1, mtu) == 0x13);
        if (limit) {
            page[5] = limit;
            assert(!rider_history_write(7, page, 6, now, 1, mtu));
            assert(reply(buf, mtu, 1, 0) == 10 + limit * 20);
        }
        rider_history_close(7);
        assert(reply(buf, mtu, 1, 4) == 10);
    }

    /* While the snapshot is open, recycle the old prefix. */
    assert(!rider_history_write(7, (uint8_t[]){1}, 1, now, 0, 247));
    assert(reply(buf, 247, 1, 0) == 13);
    unsigned before = now;
    tick(5 * 16 * 183);
    now = before + 100;
    assert(!rider_history_write(7, (uint8_t[]){2, 0, 0, 0, 0, 1}, 6, now, 1, 247));
    assert(reply(buf, 247, 1, 5) == 10);
    rider_history_close(7);
    rider_log_start();
    assert(rider_log_snapshot(&first, &count, &legacy) && !legacy);
    assert(rider_log_read(first, 1, 20, buf) && buf[4] == 0x7f && buf[5] == 1);
}

static void test_mount_guards(void)
{
    rider_log_store_t store;
    uint8_t row[20] = {0};
    memset(flash, 0xff, sizeof(flash));
    memcpy(flash, "LOG3", 4);
    assert(!rider_store_mount(&store));
    assert(!memcmp(flash, "LOG3", 4));
    memset(flash, 0xff, sizeof(flash));
    assert(rider_store_mount(&store));
    store.next = UINT32_MAX;
    assert(rider_store_append(&store, row));
    assert(rider_store_append(&store, row));
    assert(rider_store_mount(&store) && store.next == 1 && store.count == 2);
    flash[8] ^= 1;
    assert(!rider_store_mount(&store));
}

int main(void)
{
    test_ring();
    test_export();
    test_mount_guards();
    return 0;
}
