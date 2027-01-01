#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#include "rider_core_temp.h"
#include "rider_heart_rate.h"
#include "rider_temp_codec.h"

static uint32_t now_ms, sequence;

uint32_t sys_timer_get_ms(void)
{
    return now_ms;
}

static void feed(int16_t centi, uint8_t bpm, uint32_t advance_ms)
{
    rider_temperature_sample_t sample = { ++sequence, centi, 1, RIDER_TEMP_STATUS_OK };

    now_ms += advance_ms;
    if (bpm) {
        assert(rider_heart_rate_update(1, bpm));
    }
    rider_estimator_consume(&sample);
}

static rider_temperature_snapshot_t read_snapshot(void)
{
    rider_temperature_snapshot_t snapshot;
    rider_estimator_copy_snapshot(&snapshot);
    return snapshot;
}

static void run(uint32_t seconds, uint8_t bpm)
{
    while (seconds--) {
        feed(3600, bpm, 1000);
    }
}

static void assert_no_core(rider_temperature_snapshot_t snapshot)
{
    assert(!snapshot.core_estimate_valid && !snapshot.valid && !snapshot.heart_rate_used);
    assert(snapshot.core_temperature_centi == 0x7fff);
    assert(snapshot.core_source_sequence == 0);
}

/* Exercise the same publication gate as LOG2 and the 2101 read/notify paths. */
static void assert_core_bytes(const rider_temperature_snapshot_t *snapshot,
                              const uint8_t *expected, unsigned size)
{
    uint8_t frame[RIDER_TEMP_CODEC_CORE_FRAME_MAX];
    unsigned n = rider_encode_core_temperature_frame(
        frame, sizeof(frame), rider_core_frame_value(snapshot), snapshot);
#if RIDER_DURA_EXPERIMENT
    unsigned at = (expected[0] & 1) ? 5 : 3;
    assert(n == size + 2 && frame[0] == (expected[0] | 2));
    assert(!memcmp(frame + 1, expected + 1, at - 1));
    assert(!frame[at] && !frame[at + 1]);
    assert(!memcmp(frame + at + 2, expected + at, size - at));
#else
    assert(n == size && !memcmp(frame, expected, n));
#endif
}

static void dump_frame(const char *label, const char *uuid, const uint8_t *p, unsigned n)
{
    printf("%s %s", label, uuid);
    while (n--) printf(" %02X", *p++);
    putchar('\n');
}

/* Golden vectors are from the real estimator and codecs, not a BLE capture. */
static void check_frames(const char *label, unsigned valid_skin, unsigned valid_core)
{
    rider_temperature_snapshot_t s = read_snapshot();
    uint8_t data[41];
    int16_t core = rider_core_frame_value(&s);
    assert(rider_skin_available(&s) == valid_skin);
    assert(rider_core_frame_value_available(&s) == valid_core);
    unsigned n = rider_encode_core_temperature_frame(data, sizeof(data), core, &s);
#if RIDER_DURA_EXPERIMENT
    assert(n == (valid_skin ? 9 : 7) && data[0] == (valid_skin ? 0x17 : 0x16));
    assert(!data[n - 4] && !data[n - 3]);
#else
    assert(n == (valid_skin ? 7 : 5) && data[0] == (valid_skin ? 0x15 : 0x14));
#endif
    assert(data[1] == (uint8_t)core && data[2] == (uint8_t)(core >> 8));
    /* This ride uses constant HR for >15 s, lowering Good to Fair. */
    assert(data[n - 2] == (valid_skin ? 0x22 : 0x20) && data[n - 1] == 140);
    if (valid_skin) {
        assert((data[3] | (data[4] << 8)) == s.skin_temperature_centi);
    } else {
        assert(core == 0x7fff);
    }
    dump_frame(label, "2101", data, n);
    n = rider_encode_standard_temperature_frame(data, sizeof(data), valid_core, core);
    assert(n == 5 && !data[0]);
    if (valid_core) {
        assert((data[1] | (data[2] << 8)) == core && !data[3] && data[4] == 0xfe);
    } else {
        assert(!memcmp(data, (uint8_t[]){0, 0xff, 0xff, 0x7f, 0}, n));
    }
    dump_frame(label, "2A1C", data, n);
    n = rider_encode_debug_snapshot_frame(data, sizeof(data), &s, core, NULL);
    assert(n == 41 && data[33] == s.driver_status && data[35] == s.core_state);
    assert(!!(data[1] & 4) == valid_skin && !!(data[1] & 16) == valid_core);
    assert((data[14] | (data[15] << 8)) == core);
    if (!valid_skin) assert(data[10] == 0xff && data[11] == 0x7f);
    if (!s.sensor_valid) assert(data[6] == 0xff && data[7] == 0x7f);
    dump_frame(label, "2111", data, n);
}

static void test_ride_recovery(void)
{
    rider_estimator_init();
    rider_heart_rate_release(1);
    sequence = now_ms = 0;
    for (int i = 0; i < 630; ++i) feed(3370, 140, 1000);
    check_frames("ready", 1, 1);
    for (int i = 0; i < 3; ++i) feed(3355, 140, 1000);
    check_frames("suspect", 0, 0);
    rider_temperature_snapshot_t s = read_snapshot();
    assert(s.sensor_valid && s.contact_valid && s.reset_reason == RIDER_RESET_SUSPECT);
    assert(!s.core_history_seconds && s.core_state == RIDER_CORE_STATE_HOLD);
    for (int i = 0; i < 60 && !read_snapshot().skin_valid; ++i) feed(3355, 140, 1000);
    check_frames("skin-back", 1, 0);
    for (int i = 0; i < 599; ++i) feed(3355, 140, 1000);
    assert_no_core(read_snapshot());
    feed(3355, 140, 1000);
    check_frames("core-back", 1, 1);
    now_ms += 3000;
    check_frames("stale", 0, 0);
    assert(read_snapshot().driver_status == RIDER_TEMP_STATUS_STALE);
    feed(3355, 140, 1000);
    assert(!read_snapshot().skin_valid);
    assert(read_snapshot().reset_reason == RIDER_RESET_STALE);
    const uint8_t faults[] = {RIDER_TEMP_STATUS_CRC_ERROR, RIDER_TEMP_STATUS_NO_DEVICE};
    for (unsigned i = 0; i < sizeof(faults); ++i) {
        rider_temperature_sample_t bad = {++sequence, 3355, 0, faults[i]};
        rider_estimator_consume(&bad);
        check_frames(i ? "absent" : "crc", 0, 0);
        assert(!read_snapshot().sensor_valid && read_snapshot().driver_status == faults[i]);
        for (unsigned j = 0; j < 29; ++j) feed(3355, 140, 1000);
        assert(!read_snapshot().skin_valid);
        feed(3355, 140, 1000);
        assert(read_snapshot().skin_valid);
        assert_no_core(read_snapshot());
    }
    rider_temperature_sample_t duplicate = {sequence, 3399, 1, RIDER_TEMP_STATUS_OK};
    rider_estimator_consume(&duplicate);
    assert(!read_snapshot().sensor_valid && !read_snapshot().skin_valid);
    feed(2300, 140, 1000);
    s = read_snapshot();
    assert(s.sensor_valid && s.sensor_temperature_centi == 2300);
    assert(s.driver_status == RIDER_TEMP_STATUS_OK && s.sensor_status == RIDER_TEMP_STATUS_NOT_WORN);
    assert(!s.skin_valid && !s.contact_valid);
    rider_heart_rate_release(1);
    s = read_snapshot();
    assert_core_bytes(&s, (uint8_t[]){0x04, 0xff, 0x7f, 0x10}, 4);
}

int main(void)
{
    uint8_t frame[RIDER_TEMP_CODEC_DEBUG_FRAME_SIZE];
    rider_temperature_snapshot_t s;
    uint32_t source;
    unsigned i;

    now_ms = UINT32_MAX - 360000u; /* The cold-start period crosses clock wrap. */
    rider_estimator_init();
    run(120, 0);
    s = read_snapshot();
    assert(s.skin_valid && s.skin_temperature_centi == 3600);
    assert_no_core(s);
    const uint8_t skin_only[] = {0x05, 0xff, 0x7f, 0x10, 0x0e, 0x13};
    assert_core_bytes(&s, skin_only, sizeof(skin_only));

    feed(3600, 140, 0);
    /* More sample callbacks cannot replace one real minute of observations. */
    for (i = 0; i < 600; ++i) {
        feed(3600, 140, 0);
    }
    s = read_snapshot();
    assert(s.core_state == RIDER_CORE_STATE_WARMUP && s.core_history_seconds == 0);
    assert_no_core(s);
    run(599, 140);
    s = read_snapshot();
    assert_no_core(s);
    assert(s.heart_rate_valid && s.core_history_seconds == 599);
    assert_core_bytes(&s, (uint8_t[]){0x15, 0xff, 0x7f, 0x10, 0x0e, 0x22, 140}, 7);
    /* Sustained 140 BPM, T0=37.1/P0=.01 -> 37.631384°C at minute ten. */
    feed(3600, 180, 1000);
    s = read_snapshot();
    assert(s.core_state == RIDER_CORE_STATE_READY && s.core_estimate_valid && s.valid);
    assert(s.heart_rate_used && !s.core_estimate_verified);
    assert(s.model_version == 2 && s.model_mode == RIDER_CORE_MODEL_SKIN_AND_HR);
    assert(s.core_temperature_centi == 3763 && s.core_history_seconds == 600);
    assert_core_bytes(&s, (uint8_t[]){0x15, 0xb3, 0x0e, 0x10, 0x0e, 0x23, 180}, 7);
    assert(s.core_source_sequence == sequence);
    assert(rider_encode_debug_snapshot_frame(frame, sizeof(frame), &s,
                                             s.core_temperature_centi, NULL) == 41);
    for (i = 18; i < 26; i += 2) {
        assert(frame[i] == 0xff && frame[i + 1] == 0x7f);
    }

    source = sequence;
    run(59, 180);
    s = read_snapshot();
    assert(s.core_temperature_centi == 3763 && s.core_source_sequence == source);
    feed(3600, 100, 1000);
    assert(read_snapshot().core_temperature_centi == 3771); /* 37.713263 @180 */
    run(60, 100);
    assert(read_snapshot().core_temperature_centi == 3770); /* 37.703361 @100 */

    /* An uninvolved central cannot stop the active writer. A genuine stop
     * followed by a write invalidates the old candidate even between ticks. */
    assert(!rider_heart_rate_update(2, 160));
    rider_heart_rate_release(2);
    assert(read_snapshot().heart_rate_used);
    rider_heart_rate_release(1);
    s = read_snapshot();
    assert_no_core(s);
    assert(s.skin_valid && s.heart_rate_state == RIDER_HR_UNAVAILABLE);
    assert_core_bytes(&s, skin_only, sizeof(skin_only));
    assert(rider_heart_rate_update(1, 140));
    s = read_snapshot();
    assert_no_core(s);
    assert(s.heart_rate_valid);
    assert_core_bytes(&s, (uint8_t[]){0x15, 0xff, 0x7f, 0x10, 0x0e, 0x23, 140}, 7);
    feed(3600, 140, 0);
    run(59, 140);
    assert(read_snapshot().resume_warmup && read_snapshot().core_history_seconds == 59);
    assert_no_core(read_snapshot());
    run(1, 140);
    s = read_snapshot();
    assert(s.core_temperature_centi == 3774); /* posterior kept, new observation */
    assert_core_bytes(&s, (uint8_t[]){0x15, 0xbe, 0x0e, 0x10, 0x0e, 0x22, 140}, 7);

    /* At exactly 10 seconds the signal is fresh. One ms later even a GATT
     * read ahead of the sensor task must hide the core and preserve skin. */
    run(10, 0);
    assert(read_snapshot().core_estimate_valid);
    ++now_ms;
    s = read_snapshot();
    assert_no_core(s);
    assert(s.skin_valid && s.heart_rate_state == RIDER_HR_STALE);
    assert_core_bytes(&s, skin_only, sizeof(skin_only));
    assert(rider_heart_rate_update(1, 140));
    assert_no_core(read_snapshot());
    feed(3600, 140, 0);
    run(60, 140);
    assert(read_snapshot().core_temperature_centi == 3777);

    /* Longer loss of HR with continuous trusted skin requires a cold start. */
    run(75, 0);
    feed(3600, 140, 0);
    run(60, 140);
    s = read_snapshot();
    assert_no_core(s);
    assert(s.skin_valid && s.core_history_seconds == 60);
    run(540, 140);
    assert(read_snapshot().core_temperature_centi == 3763);

    feed(2200, 140, 1000);
    s = read_snapshot();
    assert_no_core(s);
    assert(!s.skin_valid && s.heart_rate_valid);
    assert_core_bytes(&s, (uint8_t[]){0x14, 0xff, 0x7f, 0x20, 140}, 5);
    run(90, 140);
    assert_no_core(read_snapshot());
    rider_estimator_tick(sequence);
    for (i = 0; i < RIDER_TEMP_STALE_AFTER_TICKS; ++i) {
        rider_estimator_tick(sequence);
    }
    s = read_snapshot();
    assert(s.temperature_state == RIDER_TEMP_STATE_STALE && !s.skin_valid);
    assert_no_core(s);

    test_ride_recovery();
    puts("rider_core_estimator host tests: OK");
    return 0;
}
