#include <assert.h>
#include <string.h>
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
    uint8_t buf[10], row[5] = {0};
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
    assert(!rider_store_read(&store, 0, 1, buf));
    assert(rider_store_read(&store, capacity - 1, 2, buf));
    assert(!memcmp(buf + 5, row, 5));
    fail_commit = 1;
    assert(!rider_store_append(&store, good));
    fail_commit = 0;
    assert(rider_store_mount(&store) && store.next == capacity + 1);
    assert(rider_store_append(&store, good));
    assert(rider_store_mount(&store) && store.next == capacity + 2);
    assert(rider_store_read(&store, capacity, 2, buf));
    assert(!memcmp(buf, row, 5) && !memcmp(buf + 5, good, 5));
    assert(!rider_store_read(&store, capacity + 1, 2, buf));
}

static void tick(unsigned seconds)
{
    while (seconds--) {
        now += 1000;
        rider_log_tick();
    }
}

static void test_export(void)
{
    uint32_t first;
    uint16_t count;
    uint8_t buf[210];
    const uint8_t open[] = {1}, page[] = {2, 0, 0, 0, 0, 3};
    /* The app's CSV test consumes this same little-endian frame. */
    const uint8_t expected[] = {
        1, 0, 0, 0, 0, 0, 3, 0, 5, 0, 0, 0, 0x7f,
        0x4c, 0x04, 0xd0, 0xd6, 0xa8, 0xff, 0xff, 0x1f, 0x80, 0x1c, 0xa0, 0x12
    };

    memset(flash, 0xff, sizeof(flash));
    online = 0;
    rider_log_start();
    assert(!rider_log_snapshot(&first, &count));
    online = 1;
    rider_log_start();
    sample.skin_valid = sample.heart_rate_valid = sample.heart_rate_used = 1;
    sample.core_estimate_valid = 1;
    sample.data_freshness = RIDER_TEMP_FRESHNESS_FRESH;
    sample.core_state = RIDER_CORE_STATE_READY;
    sample.skin_temperature_centi = 3600;
    sample.core_temperature_centi = 3712;
    sample.heart_rate = 182;
    pressed = 1;
    tick(4);
    assert(rider_log_snapshot(&first, &count) && count == 0);
    tick(1);
    sample.skin_valid = sample.heart_rate_valid = 0;
    tick(5);
    assert(rider_log_snapshot(&first, &count) && !first && count == 3);

    assert(!rider_history_write(7, open, 1, now, 2));
    assert(rider_history_write(7, page, 6, now, 2) != 0);
    assert(rider_history_read(7, 0, buf, sizeof(buf), now, 2) == 10 && buf[1] == 1);
    assert(rider_history_read(8, 0, buf, sizeof(buf), now, 3) == 10 && buf[1] == 3);
    assert(rider_history_read(7, 0, buf, sizeof(buf), now, 3) == 10 && buf[1] == 0);
    tick(5);
    assert(rider_history_write(7, (uint8_t[]){2, 0, 0, 0, 0, 4}, 6, now, 3) != 0);
    assert(rider_history_write(8, page, 6, now, 3) != 0);
    assert(!rider_history_write(7, page, 6, now, 3));
    assert(rider_history_read(7, 0, NULL, 0, now, 3) == sizeof(expected));
    assert(rider_history_read(7, 0, buf, 15, now, 3) == 15);
    assert(rider_history_read(7, 15, buf + 15, 30, now, 3) == 10);
    assert(!memcmp(buf, expected, sizeof(expected)));
    assert(rider_history_read(7, 0, buf, 50, now + 15000, 3) == 10 && buf[1] == 4);
    assert(!rider_history_write(8, open, 1, now, 3));
    rider_history_close(8);
    assert(rider_history_read(8, 0, buf, 50, now, 4) == 10 && buf[1] == 4);
    ota = 1;
    tick(5);
    ota = 0;
    tick(5);
    assert(rider_log_snapshot(&first, &count) && count == 6);
    assert(rider_log_read(4, 1, buf) && buf[4] == RIDER_LOG_ANCHOR && buf[0] == 25);
    pressed = 1;
    rider_log_stop();
    rider_log_start();
    assert(rider_log_snapshot(&first, &count) && count == 8);
    assert(rider_log_read(7, 1, buf) && (buf[4] & 0x80));
}

int main(void)
{
    test_ring();
    test_export();
    return 0;
}
