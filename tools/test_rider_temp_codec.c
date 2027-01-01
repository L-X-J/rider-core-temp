#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#include "rider_temp_codec.h"

enum { EXTRA = RIDER_DURA_EXPERIMENT ? 2 : 0 };

/* Independent golden bytes for the three simulated FIT plateaus. */
static void test_layout_vectors(void)
{
    static const struct {
        int16_t core, skin;
        uint8_t ordinary[7], experiment[9];
    } vectors[] = {
        {3707, 3506, {0x15,0x7b,0x0e,0xb2,0x0d,0x23,0x51},
                     {0x17,0x7b,0x0e,0xb2,0x0d,0,0,0x23,0x51}},
        {3752, 3446, {0x15,0xa8,0x0e,0x76,0x0d,0x23,0x51},
                     {0x17,0xa8,0x0e,0x76,0x0d,0,0,0x23,0x51}},
        {3684, 3483, {0x15,0x64,0x0e,0x9b,0x0d,0x23,0x51},
                     {0x17,0x64,0x0e,0x9b,0x0d,0,0,0x23,0x51}},
    };
    rider_temperature_snapshot_t s = {
        .skin_valid = 1, .data_freshness = RIDER_TEMP_FRESHNESS_FRESH,
        .quality = RIDER_TEMP_QUALITY_GOOD, .heart_rate_valid = 1, .heart_rate = 81,
    };
    uint8_t frame[10];
    assert(RIDER_TEMP_CODEC_CORE_FRAME_MAX == 7 + EXTRA);
    for (unsigned i = 0; i < sizeof(vectors) / sizeof(vectors[0]); ++i) {
        s.skin_temperature_centi = vectors[i].skin;
        unsigned n = rider_encode_core_temperature_frame(frame, sizeof(frame), vectors[i].core, &s);
        assert(n == 7 + EXTRA);
        assert(!memcmp(frame, EXTRA ? vectors[i].experiment : vectors[i].ordinary, n));
    }
    /* Every optional combination must reject short buffers without writing. */
    for (unsigned mask = 0; mask < 4; ++mask) {
        s.skin_valid = mask & 1;
        s.heart_rate_valid = mask >> 1;
        unsigned need = 4 + EXTRA + 2 * s.skin_valid + s.heart_rate_valid;
        memset(frame, 0xa5, sizeof(frame));
        assert(!rider_encode_core_temperature_frame(NULL, need, 0x7fff, &s));
        for (unsigned size = 0; size < need; ++size) {
            assert(!rider_encode_core_temperature_frame(frame, size, 0x7fff, &s));
            for (unsigned j = 0; j < sizeof(frame); ++j) assert(frame[j] == 0xa5);
        }
        assert(rider_encode_core_temperature_frame(frame, need, 0x7fff, &s) == need);
        assert(frame[need] == 0xa5 && !(frame[0] & 0x20));
    }
}

static void test_control_point_vectors(void)
{
    const uint8_t update[] = {0x13, 0xa8}, zero[] = {0x13, 0};
    const uint8_t extra[] = {0x13, 80, 0}, unsupported[] = {0x0d, 0xff};
    uint8_t bpm = 77;
    uint8_t response[3];

    uint8_t result = rider_decode_core_control_point(update, 2, &bpm);
    rider_encode_core_control_response(response, update[0], result);
    assert(bpm == 168 && response[0] == 0x80 && response[1] == 0x13 && response[2] == 1);
    assert(rider_decode_core_control_point(zero, 2, &bpm) == 3 && bpm == 168);
    assert(rider_decode_core_control_point(extra, 3, &bpm) == 3 && bpm == 168);
    assert(rider_decode_core_control_point(unsupported, 2, &bpm) == 2 && bpm == 168);
    assert(rider_decode_core_control_point(update, 1, &bpm) == 1 && bpm == 0);
}

/** Verify that custom CORE fields preserve hundredths of a degree. */
static void test_core_frame_keeps_centi_degree_precision(void)
{
    rider_temperature_snapshot_t snapshot = {0};
    uint8_t frame[RIDER_TEMP_CODEC_CORE_FRAME_MAX];
    uint16_t length;

    snapshot.skin_valid = 1;
    snapshot.data_freshness = RIDER_TEMP_FRESHNESS_FRESH;
    snapshot.skin_temperature_centi = 3650;
    snapshot.quality = RIDER_TEMP_QUALITY_GOOD;
    length = rider_encode_core_temperature_frame(frame, sizeof(frame),
                                                  3675, &snapshot);

    assert(length == 6 + EXTRA);
    assert(frame[0] == (EXTRA ? 0x07 : 0x05));
    assert(frame[1] == 0x5b && frame[2] == 0x0e); /* 36.75 C */
    assert(frame[3] == 0x42 && frame[4] == 0x0e); /* 36.50 C */
    assert(frame[5 + EXTRA] == 0x13); /* Good + HR supported, no HR signal. */
}

/** Verify official HR reception state and the optional HR payload byte. */
static void test_core_frame_reports_received_heart_rate(void)
{
    rider_temperature_snapshot_t snapshot = {0};
    uint8_t frame[RIDER_TEMP_CODEC_CORE_FRAME_MAX];
    uint16_t length;

    snapshot.skin_valid = 1;
    snapshot.data_freshness = RIDER_TEMP_FRESHNESS_FRESH;
    snapshot.skin_temperature_centi = 3500;
    snapshot.quality = RIDER_TEMP_QUALITY_GOOD;
    snapshot.heart_rate = 160;
    snapshot.heart_rate_valid = 1;
    snapshot.heart_rate_used = 0;
    length = rider_encode_core_temperature_frame(frame, sizeof(frame),
                                                  3750, &snapshot);

    assert(length == 7 + EXTRA);
    assert(frame[0] == (EXTRA ? 0x17 : 0x15));
    assert(frame[5 + EXTRA] == 0x23); /* Good + receiving HR signal. */
    assert(frame[6 + EXTRA] == 160);
    assert(rider_core_data_quality_for_recording(&snapshot) == 3);
    snapshot.heart_rate_used = 1;
    assert(rider_core_data_quality_for_recording(&snapshot) == 19);
    snapshot.heart_rate_constant = 1;
    assert(rider_core_data_quality_for_recording(&snapshot) == 18);
    assert(rider_encode_core_temperature_frame(frame, sizeof(frame), 3750, &snapshot) == 7 + EXTRA);
    assert(frame[5 + EXTRA] == 0x22);
}

/** Trusted skin remains exportable while Core is explicitly unavailable. */
static void test_core_frame_keeps_skin_during_core_warmup(void)
{
    rider_temperature_snapshot_t snapshot = {0};
    uint8_t frame[RIDER_TEMP_CODEC_CORE_FRAME_MAX];

    snapshot.skin_valid = 1;
    snapshot.data_freshness = RIDER_TEMP_FRESHNESS_FRESH;
    snapshot.skin_temperature_centi = 3450;
    snapshot.quality = RIDER_TEMP_QUALITY_GOOD;
    assert(rider_encode_core_temperature_frame(frame, sizeof(frame), 0x7fff,
                                               &snapshot) == 6 + EXTRA);
    assert(frame[1] == 0xff && frame[2] == 0x7f);
    assert(frame[3] == 0x7a && frame[4] == 0x0d);
}

/* LOG2 gives the three values, not the quality byte. Exercise both grades
 * explicitly. A shorter packet must not include stale skin or an HSI byte. */
static void test_core_ready_and_skin_withdrawal(void)
{
    rider_temperature_snapshot_t s = {
        .skin_valid = 1, .data_freshness = RIDER_TEMP_FRESHNESS_FRESH,
        .skin_temperature_centi = 3481, .quality = RIDER_TEMP_QUALITY_GOOD,
        .heart_rate_valid = 1, .heart_rate = 76, .heart_rate_used = 1,
    };
    uint8_t frame[RIDER_TEMP_CODEC_CORE_FRAME_MAX];
#if RIDER_DURA_EXPERIMENT
    uint8_t expected[] = {0x17, 0x7a, 0x0e, 0x99, 0x0d, 0, 0, 0x23, 0x4c};
    const uint8_t withdrawn[] = {0x16, 0xff, 0x7f, 0, 0, 0x20, 0x4c};
#else
    uint8_t expected[] = {0x15, 0x7a, 0x0e, 0x99, 0x0d, 0x23, 0x4c};
    const uint8_t withdrawn[] = {0x14, 0xff, 0x7f, 0x20, 0x4c};
#endif

    assert(!rider_encode_core_temperature_frame(frame, sizeof(expected) - 1, 3706, &s));
    assert(rider_encode_core_temperature_frame(frame, sizeof(frame), 3706, &s) == sizeof(expected));
    assert(!memcmp(frame, expected, sizeof(expected)));
    s.quality = RIDER_TEMP_QUALITY_FAIR;
    expected[5 + EXTRA] = 0x22;
    assert(rider_encode_core_temperature_frame(frame, sizeof(frame), 3706, &s) == sizeof(expected));
    assert(!memcmp(frame, expected, sizeof(expected)));

    s.data_freshness = RIDER_TEMP_FRESHNESS_STALE;
    assert(rider_encode_core_temperature_frame(frame, sizeof(frame), 3706, &s) == sizeof(withdrawn));
    assert(!memcmp(frame, withdrawn, sizeof(withdrawn)));
}

/** Verify HTS uses a centi-degree mantissa and -2 exponent. */
static void test_standard_frame_uses_exponent_minus_two(void)
{
    uint8_t value[RIDER_TEMP_CODEC_STANDARD_FRAME_SIZE];

    assert(rider_encode_standard_temperature_frame(value, sizeof(value), 1,
                                                   3675) == 5);
    assert(value[0] == 0);
    assert(value[1] == 0x5b && value[2] == 0x0e && value[3] == 0x00);
    assert(value[4] == 0xfe);

    rider_encode_standard_temperature_frame(value, sizeof(value), 0, 3675);
    assert(value[1] == 0xff && value[2] == 0xff && value[3] == 0x7f);
    assert(value[4] == 0x00);
}

/** Verify the fixed debug frame keeps all three temperature timelines aligned. */
static void test_debug_frame_has_stable_offsets(void)
{
    rider_temperature_snapshot_t snapshot = {0};
    rider_debug_diagnostics_t diag = {.m601 = {.bus_flags = 2, .fail_phase = 3, .fail_streak = 4}};
    uint8_t frame[RIDER_TEMP_CODEC_DEBUG_FRAME_SIZE];
    uint16_t length;

    snapshot.sequence = 0x78563412;
    snapshot.sensor_valid = 1;
    snapshot.sensor_temperature_centi = 2312;
    snapshot.contact_valid = 1;
    snapshot.contact_temperature_centi = 3412;
    snapshot.skin_valid = 1;
    snapshot.data_freshness = RIDER_TEMP_FRESHNESS_FRESH;
    snapshot.skin_temperature_centi = 3525;
    snapshot.core_estimate_valid = 1;
    snapshot.core_temperature_centi = 3675;
    snapshot.core_estimate_verified = 1;
    snapshot.quality = RIDER_TEMP_QUALITY_GOOD;
    snapshot.sensor_status = RIDER_TEMP_STATUS_OK;
    snapshot.temperature_state = RIDER_TEMP_STATE_SKIN_TRUSTED;
    snapshot.core_state = RIDER_CORE_STATE_READY;
    snapshot.data_freshness = RIDER_TEMP_FRESHNESS_FRESH;
    snapshot.confidence = 88;
    snapshot.model_mode = RIDER_CORE_MODEL_SKIN_AND_HR;
    snapshot.model_version = 1;
    snapshot.heart_rate = 144;
    snapshot.heart_rate_valid = 1;
    snapshot.heart_rate_used = 1;
    snapshot.core_history_seconds = 300;
    snapshot.contact_samples = 42;
    snapshot.typical_samples = 12;

    length = rider_encode_debug_snapshot_frame(frame, sizeof(frame), &snapshot,
                                                3660, &diag);
    assert(length == RIDER_TEMP_CODEC_DEBUG_FRAME_SIZE);
    assert(frame[0] == RIDER_TEMP_CODEC_DEBUG_PROTOCOL_VERSION);
    assert((frame[1] & (RIDER_TEMP_DEBUG_FLAG_SENSOR_VALID |
                        RIDER_TEMP_DEBUG_FLAG_SKIN_VALID |
                        RIDER_TEMP_DEBUG_FLAG_PUBLISHED_CORE)) ==
           (RIDER_TEMP_DEBUG_FLAG_SENSOR_VALID |
            RIDER_TEMP_DEBUG_FLAG_SKIN_VALID |
            RIDER_TEMP_DEBUG_FLAG_PUBLISHED_CORE));
    assert(frame[2] == 0x12 && frame[3] == 0x34 &&
           frame[4] == 0x56 && frame[5] == 0x78);
    assert(frame[6] == 0x08 && frame[7] == 0x09); /* Sensor 23.12 C. */
    assert(frame[10] == 0xc5 && frame[11] == 0x0d); /* Skin 35.25 C. */
    assert(frame[12] == 0x5b && frame[13] == 0x0e); /* Core 36.75 C. */
    assert(frame[14] == 0x4c && frame[15] == 0x0e); /* Published 36.60 C. */
    assert(frame[31] == 144 && frame[36] == 2 && frame[37] == 3 &&
           frame[38] == 4 && frame[40] == 1);

    /* Plug transitions can occur between samples, even during an M601 error. */
    const enum rider_charge_state states[] = {
        RIDER_CHARGE_UNPLUGGED, RIDER_CHARGE_ACTIVE, RIDER_CHARGE_FULL,
        RIDER_CHARGE_INPUT_FAULT, RIDER_CHARGE_BLOCKED, RIDER_CHARGE_UNAVAILABLE,
    };
    const uint8_t expected[] = {0x12, 0x22, 0x32, 0x42, 0x52, 0x02};
    for (unsigned i = 0; i < sizeof(expected); ++i) {
        diag.charge = states[i];
        assert(rider_encode_debug_snapshot_frame(frame, sizeof(frame), &snapshot,
                                                  3660, &diag) == 41);
        assert(frame[0] == 2 && frame[36] == expected[i]);
        assert(frame[37] == 3 && frame[38] == 4 && frame[40] == 1);
    }
}

/** Invalid fields must remain explicit and must not become a zero reading. */
static void test_debug_frame_uses_unavailable_sentinel(void)
{
    rider_temperature_snapshot_t snapshot = {0};
    uint8_t frame[RIDER_TEMP_CODEC_DEBUG_FRAME_SIZE];

    snapshot.quality = RIDER_TEMP_QUALITY_NA;
    assert(rider_encode_debug_snapshot_frame(frame, sizeof(frame), &snapshot,
                                             (int16_t)0x7fff, NULL) ==
           RIDER_TEMP_CODEC_DEBUG_FRAME_SIZE);
    assert(frame[6] == 0xff && frame[7] == 0x7f);
    assert(frame[10] == 0xff && frame[11] == 0x7f);
    assert(frame[12] == 0xff && frame[13] == 0x7f);
    assert(frame[14] == 0xff && frame[15] == 0x7f);
    assert((frame[1] & (RIDER_TEMP_DEBUG_FLAG_SENSOR_VALID |
                        RIDER_TEMP_DEBUG_FLAG_PUBLISHED_CORE)) == 0);
}

/** Run the protocol codec contract checks. */
int main(void)
{
    test_control_point_vectors();
    test_layout_vectors();
    test_core_frame_keeps_centi_degree_precision();
    test_core_frame_reports_received_heart_rate();
    test_core_frame_keeps_skin_during_core_warmup();
    test_core_ready_and_skin_withdrawal();
    test_standard_frame_uses_exponent_minus_two();
    test_debug_frame_has_stable_offsets();
    test_debug_frame_uses_unavailable_sentinel();
    puts("rider_temp_codec host tests: OK");
    return 0;
}
