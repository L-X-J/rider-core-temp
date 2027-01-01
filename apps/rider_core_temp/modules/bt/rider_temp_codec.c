#include "rider_temp_codec.h"

uint8_t rider_decode_core_control_point(const uint8_t *value, uint16_t length,
                                        uint8_t *bpm)
{
    if (!value || !length || !bpm) {
        return RIDER_CORE_CP_INVALID_PARAMETER;
    }
    if (value[0] != 0x13) {
        return RIDER_CORE_CP_NOT_SUPPORTED;
    }
    if (length == 1) {
        *bpm = 0; /* Table 15: absent parameter disables external input. */
    } else if (length == 2 && value[1] != 0) {
        *bpm = value[1];
    } else {
        /* Zero is not a live BPM. Never turn a malformed write into a stop. */
        return RIDER_CORE_CP_INVALID_PARAMETER;
    }
    return RIDER_CORE_CP_SUCCESS;
}

void rider_encode_core_control_response(uint8_t response[3],
                                        uint8_t request_opcode, uint8_t result)
{
    response[0] = 0x80;
    response[1] = request_opcode;
    response[2] = result;
}

static uint8_t rider_core_measurement_quality(
    const rider_temperature_snapshot_t *snapshot)
{
    uint8_t quality = snapshot ? snapshot->quality : RIDER_TEMP_QUALITY_NA;

    if (!rider_skin_available(snapshot)) {
        return RIDER_TEMP_QUALITY_INVALID;
    }
    if (quality > RIDER_TEMP_QUALITY_EXCELLENT) {
        return RIDER_TEMP_QUALITY_NA; /* Includes reserved values. */
    }
    /* Table 15 calls for lower quality after >15s at one BPM. Rider
     * reduces it by one grade while fresh updates continue to arrive. */
    if (quality && snapshot->heart_rate_valid && snapshot->heart_rate_constant) {
        --quality;
    }
    return quality;
}

uint8_t rider_core_data_quality_for_recording(
    const rider_temperature_snapshot_t *snapshot)
{
    return rider_core_measurement_quality(snapshot) +
           (snapshot && snapshot->heart_rate_used ? 16 : 0);
}

uint16_t rider_encode_core_temperature_frame(
    uint8_t *frame, uint16_t frame_size, int16_t core_centi,
    const rider_temperature_snapshot_t *snapshot)
{
    uint8_t flags = 0x04; /* Quality & State is present; core is mandatory. */
    uint8_t quality_state = rider_core_measurement_quality(snapshot);
    uint16_t required = 4;
    uint16_t length = 0;

    if (rider_skin_available(snapshot)) {
        flags |= 0x01;
        required += 2;
    } else {
        core_centi = 0x7fff;
    }
#if RIDER_DURA_EXPERIMENT
    flags |= 0x02;
    required += 2;
#endif
    /* Table 4 encodes reception independently of model use. */
    if (snapshot && snapshot->heart_rate_valid && snapshot->heart_rate) {
        flags |= 0x10;
        quality_state |= 0x20;
        ++required;
    } else {
        quality_state |= 0x10;
    }
    if (!frame || frame_size < required) {
        return 0;
    }

    frame[length++] = flags;
    frame[length++] = (uint8_t)core_centi;
    frame[length++] = (uint8_t)((uint16_t)core_centi >> 8);
    if (flags & 0x01) {
        int16_t skin = snapshot->skin_temperature_centi;
        frame[length++] = (uint8_t)skin;
        frame[length++] = (uint8_t)((uint16_t)skin >> 8);
    }
#if RIDER_DURA_EXPERIMENT
    /* Local test pattern, not a defined unknown value or an HSI reading.
     * Keep b1 independent of Skin and HR withdrawal on both Read and Notify. */
    frame[length++] = 0;
    frame[length++] = 0;
#endif
    frame[length++] = quality_state;
    if (flags & 0x10) {
        frame[length++] = snapshot->heart_rate;
    }
    return length;
}

/** Encode the standard HTS IEEE-11073 FLOAT measurement. */
uint16_t rider_encode_standard_temperature_frame(
    uint8_t *value, uint16_t value_size, uint8_t core_valid,
    int16_t core_centi)
{
    int32_t mantissa;

    if (!value || value_size < RIDER_TEMP_CODEC_STANDARD_FRAME_SIZE) {
        return 0;
    }

    value[0] = 0; /* HTS 3.1.1.4: static type in 2A1D, no inline type. */
    if (!core_valid || core_centi == 0x7fff) {
        mantissa = 0x007fffff; /* IEEE-11073 FLOAT NaN mantissa. */
        value[1] = (uint8_t)mantissa;
        value[2] = (uint8_t)(mantissa >> 8);
        value[3] = (uint8_t)(mantissa >> 16);
        value[4] = 0;
    } else {
        mantissa = core_centi;
        value[1] = (uint8_t)mantissa;
        value[2] = (uint8_t)(mantissa >> 8);
        value[3] = (uint8_t)(mantissa >> 16);
        value[4] = 0xfe; /* 10^-2 Celsius. */
    }
    return RIDER_TEMP_CODEC_STANDARD_FRAME_SIZE;
}

/** Write an unsigned little-endian 16-bit field without relying on SDK macros. */
static void rider_debug_put_u16(uint8_t *dst, uint16_t value)
{
    dst[0] = (uint8_t)value;
    dst[1] = (uint8_t)(value >> 8);
}

/** Write an unsigned little-endian 32-bit field without alignment assumptions. */
static void rider_debug_put_u32(uint8_t *dst, uint32_t value)
{
    dst[0] = (uint8_t)value;
    dst[1] = (uint8_t)(value >> 8);
    dst[2] = (uint8_t)(value >> 16);
    dst[3] = (uint8_t)(value >> 24);
}

/** Return a temperature value or the protocol's explicit unavailable sentinel. */
static int16_t rider_debug_temperature(uint8_t valid, int16_t value)
{
    return valid ? value : (int16_t)0x7fff;
}

/** Encode one complete, versioned diagnostic snapshot for host-side logging. */
uint16_t rider_encode_debug_snapshot_frame(
    uint8_t *frame, uint16_t frame_size,
    const rider_temperature_snapshot_t *snapshot,
    int16_t published_core_centi, const rider_debug_diagnostics_t *diag)
{
    uint8_t flags = 0;
    int16_t sensor_centi;
    int16_t contact_centi;
    int16_t skin_centi;
    int16_t core_centi;
    int16_t baseline_centi;
    int16_t delta_1m_centi;
    int16_t delta_5m_centi;
    int16_t slope_centi_per_min;
    int16_t hr_delta_1m;
    uint8_t quality = RIDER_TEMP_QUALITY_NA;
    uint8_t sensor_status = RIDER_TEMP_STATUS_NO_DEVICE;
    uint8_t temperature_state = RIDER_TEMP_STATE_NO_DEVICE;
    uint8_t core_state = RIDER_CORE_STATE_EMPTY;
    uint8_t model_version = RIDER_CORE_TEMP_MODEL_VERSION;
    uint8_t heart_rate = 0;
    uint8_t heart_rate_used = 0;
    uint32_t sequence = 0;
    uint16_t core_history_seconds = 0;
    uint16_t contact_samples = 0;
    uint8_t typical_samples = 0;

    if (!frame || frame_size < RIDER_TEMP_CODEC_DEBUG_FRAME_SIZE) {
        return 0;
    }

    if (!rider_skin_available(snapshot)) {
        published_core_centi = 0x7fff;
    }
    sensor_centi = rider_debug_temperature(snapshot && snapshot->sensor_valid,
                                           snapshot ? snapshot->sensor_temperature_centi : 0);
    contact_centi = rider_debug_temperature(snapshot && snapshot->contact_valid,
                                            snapshot ? snapshot->contact_temperature_centi : 0);
    skin_centi = rider_debug_temperature(rider_skin_available(snapshot),
                                         snapshot ? snapshot->skin_temperature_centi : 0);
    core_centi = rider_debug_temperature(rider_skin_available(snapshot) && snapshot->core_estimate_valid,
                                         snapshot ? snapshot->core_temperature_centi : 0);
    baseline_centi = snapshot ? snapshot->skin_baseline_centi : (int16_t)0x7fff;
    delta_1m_centi = snapshot ? snapshot->skin_delta_1m_centi : (int16_t)0x7fff;
    delta_5m_centi = snapshot ? snapshot->skin_delta_5m_centi : (int16_t)0x7fff;
    slope_centi_per_min = snapshot ? snapshot->slope_centi_per_min : (int16_t)0x7fff;
    hr_delta_1m = snapshot ? snapshot->heart_rate_delta_1m : 0;

    if (snapshot) {
        sequence = snapshot->sequence;
        quality = snapshot->quality;
        sensor_status = snapshot->driver_status;
        temperature_state = snapshot->temperature_state;
        core_state = snapshot->core_state;
        model_version = snapshot->model_version;
        heart_rate = snapshot->heart_rate_valid ? snapshot->heart_rate : 0;
        heart_rate_used = snapshot->heart_rate_used ? 1 : 0;
        core_history_seconds = snapshot->core_history_seconds;
        contact_samples = snapshot->contact_samples;
        typical_samples = snapshot->typical_samples;
    }

    if (snapshot && snapshot->sensor_valid) {
        flags |= RIDER_TEMP_DEBUG_FLAG_SENSOR_VALID;
    }
    if (snapshot && snapshot->contact_valid) {
        flags |= RIDER_TEMP_DEBUG_FLAG_CONTACT_VALID;
    }
    if (rider_skin_available(snapshot)) {
        flags |= RIDER_TEMP_DEBUG_FLAG_SKIN_VALID;
    }
    if (rider_skin_available(snapshot) && snapshot->core_estimate_valid) {
        flags |= RIDER_TEMP_DEBUG_FLAG_CORE_ESTIMATE;
    }
    if (published_core_centi != (int16_t)0x7fff) {
        flags |= RIDER_TEMP_DEBUG_FLAG_PUBLISHED_CORE;
    }
    if (snapshot && snapshot->heart_rate_valid) {
        flags |= RIDER_TEMP_DEBUG_FLAG_HEART_RATE_VALID;
    }
    if (snapshot && snapshot->core_estimate_verified) {
        flags |= RIDER_TEMP_DEBUG_FLAG_CORE_VERIFIED;
    }
    if (snapshot && snapshot->data_freshness == RIDER_TEMP_FRESHNESS_STALE) {
        flags |= RIDER_TEMP_DEBUG_FLAG_DATA_STALE;
    }

    frame[0] = RIDER_TEMP_CODEC_DEBUG_PROTOCOL_VERSION;
    frame[1] = flags;
    rider_debug_put_u32(&frame[2], sequence);
    rider_debug_put_u16(&frame[6], (uint16_t)sensor_centi);
    rider_debug_put_u16(&frame[8], (uint16_t)contact_centi);
    rider_debug_put_u16(&frame[10], (uint16_t)skin_centi);
    rider_debug_put_u16(&frame[12], (uint16_t)core_centi);
    rider_debug_put_u16(&frame[14], (uint16_t)published_core_centi);
    rider_debug_put_u16(&frame[16], (uint16_t)slope_centi_per_min);
    rider_debug_put_u16(&frame[18], (uint16_t)baseline_centi);
    rider_debug_put_u16(&frame[20], (uint16_t)delta_1m_centi);
    rider_debug_put_u16(&frame[22], (uint16_t)delta_5m_centi);
    rider_debug_put_u16(&frame[24], (uint16_t)hr_delta_1m);
    rider_debug_put_u16(&frame[26], core_history_seconds);
    rider_debug_put_u16(&frame[28], contact_samples);
    frame[30] = typical_samples;
    frame[31] = heart_rate;
    frame[32] = quality;
    frame[33] = sensor_status;
    frame[34] = temperature_state;
    frame[35] = core_state;
    /* Keep the v2 M601 bits independent of the optional charge report. */
    frame[36] = diag ? (diag->m601.bus_flags & (RIDER_M601_BUS_FLAG_PRESENCE |
                                                RIDER_M601_BUS_FLAG_DQ_IDLE_HI)) |
                       (diag->charge << 4) : 0;
    frame[37] = diag ? diag->m601.fail_phase : 0;
    frame[38] = diag ? diag->m601.fail_streak : 0;
    frame[39] = model_version;
    frame[40] = heart_rate_used;
    return RIDER_TEMP_CODEC_DEBUG_FRAME_SIZE;
}
