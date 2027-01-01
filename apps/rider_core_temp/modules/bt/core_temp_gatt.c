#include "system/includes.h"
#include "app_config.h"
#include "rider_core_temp.h"
#include "rider_temp_codec.h"
#include "rider_heart_rate.h"
#include "core_temp_profile.h"
#include "gatt_common/le_gatt_common.h"
#include "le_common.h"
#include "btstack/le/att.h"
#include "rider_history.h"
#include "rider_link_trace.h"
#include "rider_log.h"
#include "rider_power_key.h"
#if RCSP_BTMATE_EN
#include "rcsp_bluetooth.h"
#include "rcsp_user_update.h"
#include "JL_rcsp_api.h"
#include "btstack/le/le_user.h"
#endif

#define LOG_TAG_CONST       RIDER_GATT
#define LOG_TAG             "[RIDER_GATT]"
#define LOG_INFO_ENABLE
#define LOG_ERROR_ENABLE
#include "debug.h"

#if CONFIG_APP_RIDER_CORE_TEMP

#define RIDER_ADV_INTERVAL              (160 * 5)
#define RIDER_ADV_PACKET_MAX            31
#define RIDER_ATT_MTU_SIZE              247
#define RIDER_ATT_CBUFFER_SIZE          512
#define RIDER_STANDARD_PERIOD_SECONDS   10
#define RIDER_TX_TICK_MS                200
#define RIDER_CORE_FRAME_MAX            RIDER_TEMP_CODEC_CORE_FRAME_MAX
#define RIDER_STANDARD_TEMPERATURE_FRAME_SIZE RIDER_TEMP_CODEC_STANDARD_FRAME_SIZE
#define RIDER_DEBUG_FRAME_MAX           RIDER_TEMP_CODEC_DEBUG_FRAME_SIZE

#if RIDER_LINK_TRACE_ENABLE && RIDER_CORE_FRAME_MAX > RIDER_TRACE_PAYLOAD_MAX
#error "2141 must carry every 2101 read and notification in full"
#endif

static u8 rider_adv_data[RIDER_ADV_PACKET_MAX];
static u8 rider_scan_rsp_data[RIDER_ADV_PACKET_MAX];
static adv_cfg_t rider_adv_config;
/* These slots are owned by the BT callbacks. The TX timer is created by the
 * connection callback so its callbacks run on the same SDK task as ATT. */
typedef struct {
    u16 handle;
    u16 mtu;
    u8 cp_response[3];
    u8 cp_pending;
    u16 indication_handle; /* One outstanding indication per ATT bearer. */
    u8 last_validity;
    u8 debug_seen;
    u8 debug_flags;
    u32 debug_sequence;
    u8 core_pending;
    u8 standard_pending;
    u8 standard_was_valid;
    u8 battery_pending;
    u8 battery_level; /* 0xff forces a first delivery after subscription. */
} rider_peer_t;

static rider_peer_t rider_peers[CONFIG_BT_GATT_SERVER_NUM];
static u16 rider_tx_timer;
static u8 rider_tx_tick;
static u8 rider_gatt_ready;
static int16_t rider_last_adv_core_centi;
#if RCSP_BTMATE_EN
static volatile u16 rider_rcsp_owner;
#endif

#if TCFG_CHARGE_ENABLE
extern u8 get_ota_status(void);

uint8_t rider_core_temp_claim_usb_download(void)
{
#if RCSP_BTMATE_EN
    /* The loader can be waiting for the BLE disconnect before rebooting. */
    if (get_jl_update_flag()) {
        return 0;
    }
#endif
    local_irq_disable();
    u8 available = !get_ota_status();
#if RCSP_BTMATE_EN
    /* Reserve the same slot as AE02, so no new peer can start an update
     * between the key gesture on app_core and BLE teardown. */
    available = available && !rider_rcsp_owner;
    if (available) {
        rider_rcsp_owner = HCI_CON_HANDLE_INVALID;
    }
#endif
    local_irq_enable();
    return available;
}
#endif

/* Jieli registers an ATT write callback returning positive, on-wire ATT error
 * codes (att.h); its negative GATT_CMD_* transport statuses are not ATT errors. */
enum {
    RIDER_ATT_WRITE_NOT_PERMITTED = 0x03,
    RIDER_ATT_REQUEST_NOT_SUPPORTED = 0x06,
    RIDER_ATT_INVALID_OFFSET = 0x07,
    RIDER_ATT_INVALID_VALUE_LENGTH = 0x0d,
    RIDER_ATT_UNLIKELY_ERROR = 0x0e,
    RIDER_ATT_VALUE_NOT_ALLOWED = 0x13,
    RIDER_ATT_CCCD_IMPROPERLY_CONFIGURED = 0xfd,
    RIDER_ATT_PROCEDURE_IN_PROGRESS = 0xfe,
};

static rider_peer_t *rider_find_peer(u16 handle)
{
    for (unsigned i = 0; i < ARRAY_SIZE(rider_peers); ++i) {
        if (rider_peers[i].handle == handle) {
            return &rider_peers[i];
        }
    }
    return NULL;
}

/** Return whether the standard HTS characteristic can publish core data. */
static u8 rider_standard_temperature_allowed(
    const rider_temperature_snapshot_t *snapshot)
{
    return snapshot && rider_core_frame_value_available(snapshot);
}

static uint16_t rider_att_read_callback(hci_con_handle_t connection_handle,
                                        uint16_t att_handle,
                                        uint16_t offset,
                                        uint8_t *buffer,
                                        uint16_t buffer_size);
static int rider_att_write_callback(hci_con_handle_t connection_handle,
                                    uint16_t att_handle,
                                    uint16_t transaction_mode,
                                    uint16_t offset,
                                    uint8_t *buffer,
                                    uint16_t buffer_size);
static int rider_event_packet_handler(int event, u8 *packet, u16 size, u8 *ext_param);

/** Print protocol-facing state, including the configured published projection. */
static void rider_log_temperature_snapshot(const char *stage,
                                           const rider_temperature_snapshot_t *snapshot)
{
    log_info("Rider temperature %s: sensor_seq=%u skin_seq=%u core_seq=%u "
             "valid=%u status=%u skin_state=%u core_state=%u freshness=%u "
             "sensor_centi=%d skin_centi=%d core_est_centi=%d "
             "publish_mode=%u publish_core_centi=%d skin_valid=%u "
             "core_input=%u core_valid=%u core_verified=%u quality=%u "
             "confidence=%u model=v%u/%u hr=%u hr_valid=%u hr_used=%u core_data_quality=%u\n",
             stage ? stage : "unknown",
             snapshot ? (unsigned)snapshot->sequence : 0,
             snapshot ? (unsigned)snapshot->skin_source_sequence : 0,
             snapshot ? (unsigned)snapshot->core_source_sequence : 0,
             snapshot ? (unsigned)snapshot->valid : 0,
             snapshot ? (unsigned)snapshot->sensor_status : 0,
             snapshot ? (unsigned)snapshot->temperature_state : 0,
             snapshot ? (unsigned)snapshot->core_state : 0,
             snapshot ? (unsigned)snapshot->data_freshness : 0,
             snapshot && snapshot->sensor_valid
                 ? (int)snapshot->sensor_temperature_centi : 32767,
             snapshot && snapshot->skin_valid
                 ? (int)snapshot->skin_temperature_centi : 32767,
             snapshot && snapshot->core_estimate_valid
                 ? (int)snapshot->core_temperature_centi : 32767,
             (unsigned)RIDER_CORE_TEMP_PUBLISH_MODE,
             (int)rider_core_frame_value(snapshot),
             snapshot ? (unsigned)snapshot->skin_valid : 0,
             snapshot ? (unsigned)snapshot->core_input_valid : 0,
             snapshot ? (unsigned)snapshot->core_estimate_valid : 0,
             snapshot ? (unsigned)snapshot->core_estimate_verified : 0,
             snapshot ? (unsigned)snapshot->quality : RIDER_TEMP_QUALITY_NA,
             snapshot ? (unsigned)snapshot->confidence : 0,
             snapshot ? (unsigned)snapshot->model_version : 0,
             snapshot ? (unsigned)snapshot->model_mode : 0,
             snapshot ? (unsigned)snapshot->heart_rate : 0,
             snapshot ? (unsigned)snapshot->heart_rate_valid : 0,
             snapshot ? (unsigned)snapshot->heart_rate_used : 0,
             (unsigned)rider_core_data_quality_for_recording(snapshot));
}

/** Log the ATT operation shape and a bounded payload prefix for hardware tests. */
static void rider_log_att_payload(const char *operation, u16 connection_handle,
                                  u16 att_handle, u16 transaction_mode,
                                  u16 offset, const u8 *buffer, u16 buffer_size)
{
    u16 dump_size = buffer_size > 8 ? 8 : buffer_size;

    log_info("Rider ATT %s: conn=%04x handle=%04x mode=%d off=%d len=%d\n",
             operation, connection_handle, att_handle, transaction_mode,
             offset, buffer_size);
    if (buffer && dump_size) {
        put_buf((void *)buffer, dump_size);
    }
}

static gatt_server_cfg_t rider_server_config = {
    .att_read_cb = rider_att_read_callback,
    .att_write_cb = rider_att_write_callback,
    .event_packet_handler = rider_event_packet_handler,
};

#if CONFIG_BT_SM_SUPPORT_ENABLE
/*
 * Dura may request an encrypted/bonded link after the LE connection.  Rider
 * has no display or input path, so Just Works is the only unattended method;
 * it provides encryption/bonding but cannot provide MITM authentication.
 */
static sm_cfg_t rider_sm_config = {
    /* DURA/CORE uses application-level accessory pairing.  Only respond if
     * the collector explicitly requests link security. */
    .slave_security_auto_req = 0,
    .slave_set_wait_security = 0,
    .io_capabilities = IO_CAPABILITY_NO_INPUT_NO_OUTPUT,
    .authentication_req_flags = SM_AUTHREQ_BONDING,
    .min_key_size = 7,
    .max_key_size = 16,
    .sm_cb_packet_handler = NULL,
};
#endif

static gatt_ctrl_t rider_gatt_control_block = {
    .mtu_size = RIDER_ATT_MTU_SIZE,
    .cbuffer_size = RIDER_ATT_CBUFFER_SIZE,
    .multi_dev_flag = 1,
    .server_config = &rider_server_config,
    .client_config = NULL,
#if CONFIG_BT_SM_SUPPORT_ENABLE
    .sm_config = &rider_sm_config,
#else
    .sm_config = NULL,
#endif
    .hci_cb_packet_handler = NULL,
};

/** Copy an ATT value while preserving the callback's long-read contract. */
static u16 rider_copy_value(const u8 *value, u16 value_len, u16 offset,
                            u8 *buffer, u16 buffer_size)
{
    u16 copy_len;

    if (offset > value_len) {
        return 0;
    }
    if (!buffer) {
        return value_len;
    }

    copy_len = value_len - offset;
    if (copy_len > buffer_size) {
        copy_len = buffer_size;
    }
    if (copy_len) {
        memcpy(buffer, value + offset, copy_len);
    }
    return copy_len;
}

/** Read a little-endian CCCD value through the common GATT state store. */
static u16 rider_copy_ccc(u16 connection_handle, u16 ccc_handle, u16 offset,
                          u8 *buffer, u16 buffer_size)
{
    u16 ccc = ble_gatt_server_characteristic_ccc_get(connection_handle, ccc_handle);
    u8 value[2] = {(u8)ccc, (u8)(ccc >> 8)};

    return rider_copy_value(value, sizeof(value), offset, buffer, buffer_size);
}

/** Send only after the matching CCCD mode and ATT queue are available. */
static int rider_send_subscribed_value(u16 connection_handle, u16 value_handle,
                                       u16 ccc_handle, u16 required_ccc,
                                       u8 *value, u16 value_len, u32 sequence)
{
    u16 ccc;
    u32 available_len;
    int result;

    if (!connection_handle || !value || !value_len) {
        return GATT_CMD_PARAM_ERROR;
    }
    ccc = ble_gatt_server_characteristic_ccc_get(connection_handle, ccc_handle);
    if (!(ccc & required_ccc)) {
        return GATT_CMD_USE_CCC_FAIL;
    }
#if RIDER_LINK_TRACE_ENABLE
    /* Never mirror debug, history, battery or OTA traffic. */
    u8 traceable = value_handle == RIDER_ATT_CORE_TEMPERATURE_VALUE_HANDLE ||
                   value_handle == RIDER_ATT_CORE_CONTROL_POINT_VALUE_HANDLE ||
                   value_handle == RIDER_ATT_STANDARD_TEMPERATURE_VALUE_HANDLE;
#else
    (void)sequence;
#endif
    available_len = ble_comm_cbuffer_vaild_len(connection_handle);
    if (available_len < value_len) {
        log_info("Rider TX blocked: conn=%04x value=%04x ccc=%04x mode=%04x "
                 "need=%d available=%d\n",
                 connection_handle, value_handle, ccc_handle, ccc,
                 value_len, available_len);
#if RIDER_LINK_TRACE_ENABLE
        if (traceable) {
            rider_trace_event(connection_handle, TRACE_BLOCKED, value_handle,
                              GATT_CMD_RET_BUSY, sequence, 0, value, value_len);
        }
#endif
        return GATT_CMD_RET_BUSY;
    }
    result = ble_comm_att_send_data(connection_handle, value_handle, value, value_len,
                                    ATT_OP_AUTO_READ_CCC);
#if RIDER_LINK_TRACE_ENABLE
    if (traceable) {
        rider_trace_event(connection_handle, TRACE_TX, value_handle, result,
                          sequence, 0, value, value_len);
    }
#endif
    if (result != GATT_OP_RET_SUCESS) {
        log_info("Rider TX failed: conn=%04x value=%04x ccc=%04x mode=%04x "
                 "len=%d ret=%d\n",
                 connection_handle, value_handle, ccc_handle, ccc,
                 value_len, result);
    }
    return result;
}

/** Encode the variable-length CORE temperature notification frame. */
static u16 rider_make_core_frame(u8 *frame, u16 frame_size,
                                 const rider_temperature_snapshot_t *snapshot)
{
    return rider_encode_core_temperature_frame(
        frame, frame_size, rider_core_frame_value(snapshot), snapshot);
}

/** Encode the fixed-width collector snapshot with the active publication gate. */
static u16 rider_make_debug_frame(u8 *frame, u16 frame_size,
                                  const rider_temperature_snapshot_t *snapshot)
{
    rider_debug_diagnostics_t diag = {0};

    rider_temp_copy_m601_diag(&diag.m601);
#if TCFG_CHARGE_ENABLE
    /* Sample at TX/read time even when the temperature sequence is unchanged. */
    diag.charge = rider_board_charge_state();
#endif
    return rider_encode_debug_snapshot_frame(frame, frame_size, snapshot,
                                             rider_core_frame_value(snapshot), &diag);
}

/** Encode the SIG Health Thermometer IEEE-11073 FLOAT measurement. */
static u16 rider_make_standard_temperature(u8 *value, u16 value_size,
                                            const rider_temperature_snapshot_t *snapshot)
{
    return rider_encode_standard_temperature_frame(
        value, value_size,
        snapshot && rider_standard_temperature_allowed(snapshot),
        rider_core_frame_value(snapshot));
}

static u8 rider_subscribed(u16 handle, u16 ccc, u16 mode)
{
    return (ble_gatt_server_characteristic_ccc_get(handle, ccc) & mode) != 0;
}

#if RIDER_LINK_TRACE_ENABLE
static u8 rider_trace_subscriptions(u16 h)
{
    return rider_subscribed(h, RIDER_ATT_CORE_TEMPERATURE_CCC_HANDLE,
               GATT_CLIENT_CHARACTERISTICS_CONFIGURATION_NOTIFICATION) |
           (rider_subscribed(h, RIDER_ATT_CORE_CONTROL_POINT_CCC_HANDLE,
               GATT_CLIENT_CHARACTERISTICS_CONFIGURATION_INDICATION) << 1) |
           (rider_subscribed(h, RIDER_ATT_STANDARD_TEMPERATURE_CCC_HANDLE,
               GATT_CLIENT_CHARACTERISTICS_CONFIGURATION_INDICATION) << 2);
}
#endif

/* These are the exact bytes accepted by the local stack, not proof that
 * the remote client received or recorded them. Bound debug dumps to changes. */
static void rider_trace_tx(u16 handle, u16 uuid, u32 sequence, u8 *value, u16 length)
{
    log_info("TX accepted conn=%04x uuid=%04x seq=%u ms=%u len=%u\n",
             handle, uuid, (unsigned)sequence, (unsigned)sys_timer_get_ms(), length);
    put_buf(value, length);
}

/* Called only by the BT task, outside the ATT write transaction. Retry busy
 * TX on CAN_SEND_NOW or the 200 ms timer (some SDK builds suppress wakeups
 * after an unrelated RCSP disconnect). A successful indication remains busy
 * until this specific peer confirms it. */
static void rider_flush_peer(rider_peer_t *peer,
                             const rider_temperature_snapshot_t *snapshot)
{
    u8 value[RIDER_CORE_FRAME_MAX];
    u16 len;
    int result;
    u16 handle = peer->handle;
    u8 standard_valid = rider_standard_temperature_allowed(snapshot);

    if (peer->cp_pending && !peer->indication_handle) {
        result = rider_send_subscribed_value(handle,
                    RIDER_ATT_CORE_CONTROL_POINT_VALUE_HANDLE,
                    RIDER_ATT_CORE_CONTROL_POINT_CCC_HANDLE,
                    GATT_CLIENT_CHARACTERISTICS_CONFIGURATION_INDICATION,
                    peer->cp_response, sizeof(peer->cp_response), 0);
        /* An indication failure must not suppress an independent Notify
         * withdrawal. Keep CP priority over HTS until CP is submitted. */
        if (result == GATT_OP_RET_SUCESS) {
            peer->cp_pending = 0;
            peer->indication_handle = RIDER_ATT_CORE_CONTROL_POINT_VALUE_HANDLE;
        }
    }
    /* Retry from the current snapshot, never a queued copy of old skin. */
    u8 validity = rider_skin_available(snapshot) | (standard_valid << 1);
    if (peer->last_validity != validity) {
        peer->core_pending |= rider_subscribed(handle, RIDER_ATT_CORE_TEMPERATURE_CCC_HANDLE,
            GATT_CLIENT_CHARACTERISTICS_CONFIGURATION_NOTIFICATION);
    }
    if (peer->core_pending) {
        len = rider_make_core_frame(value, sizeof(value), snapshot);
        if (rider_send_subscribed_value(handle, RIDER_ATT_CORE_TEMPERATURE_VALUE_HANDLE,
                RIDER_ATT_CORE_TEMPERATURE_CCC_HANDLE,
                GATT_CLIENT_CHARACTERISTICS_CONFIGURATION_NOTIFICATION,
                value, len, snapshot->sequence) == GATT_OP_RET_SUCESS) {
            peer->core_pending = 0;
            peer->last_validity = validity;
            rider_trace_tx(handle, 0x2101, snapshot->sequence, value, len);
        }
    }
    /* Withdraw the last valid HTS value once for this subscriber, including
     * on loss of the HR owner while the phone remains connected. */
    if (peer->standard_was_valid != standard_valid) {
        peer->standard_pending |= rider_subscribed(handle,
            RIDER_ATT_STANDARD_TEMPERATURE_CCC_HANDLE,
            GATT_CLIENT_CHARACTERISTICS_CONFIGURATION_INDICATION);
    }
    if (peer->standard_pending && !peer->indication_handle && !peer->cp_pending) {
        if (!standard_valid && !peer->standard_was_valid) {
            peer->standard_pending = 0;
        } else {
            len = rider_make_standard_temperature(value, sizeof(value), snapshot);
            if (rider_send_subscribed_value(handle, RIDER_ATT_STANDARD_TEMPERATURE_VALUE_HANDLE,
                    RIDER_ATT_STANDARD_TEMPERATURE_CCC_HANDLE,
                    GATT_CLIENT_CHARACTERISTICS_CONFIGURATION_INDICATION,
                    value, len, snapshot->sequence) == GATT_OP_RET_SUCESS) {
                peer->standard_pending = 0;
                peer->standard_was_valid = standard_valid;
                peer->indication_handle = RIDER_ATT_STANDARD_TEMPERATURE_VALUE_HANDLE;
                rider_trace_tx(handle, 0x2a1c, snapshot->sequence, value, len);
            }
        }
    }
    if (peer->battery_pending) {
        value[0] = rider_get_battery_level();
        if (value[0] == peer->battery_level ||
            rider_send_subscribed_value(handle, RIDER_ATT_BATTERY_VALUE_HANDLE,
                RIDER_ATT_BATTERY_CCC_HANDLE, GATT_CLIENT_CHARACTERISTICS_CONFIGURATION_NOTIFICATION,
                value, 1, 0) == GATT_OP_RET_SUCESS) {
            peer->battery_level = value[0];
            peer->battery_pending = 0;
        }
    }
}

static void rider_serve_peers(u8 timer_tick)
{
    rider_temperature_snapshot_t snapshot;
    u8 debug_frame[RIDER_DEBUG_FRAME_MAX];
    u16 debug_len = 0;
    static u8 serving;

    if (!rider_gatt_ready || serving) {
        return;
    }
    serving = 1;
    rider_trace_expire();
    if (timer_tick && ++rider_tx_tick == RIDER_STANDARD_PERIOD_SECONDS *
            (1000 / RIDER_TX_TICK_MS)) {
        rider_tx_tick = 0;
    }
    rider_estimator_copy_snapshot(&snapshot);
    for (unsigned i = 0; i < ARRAY_SIZE(rider_peers); ++i) {
        rider_peer_t *peer = &rider_peers[i];
        u16 h = peer->handle;

        if (!h) {
            continue;
        }
        if (timer_tick && !(rider_tx_tick % (1000 / RIDER_TX_TICK_MS))) {
            peer->core_pending |= rider_subscribed(h, RIDER_ATT_CORE_TEMPERATURE_CCC_HANDLE,
                GATT_CLIENT_CHARACTERISTICS_CONFIGURATION_NOTIFICATION);
            peer->battery_pending |= rider_subscribed(h, RIDER_ATT_BATTERY_CCC_HANDLE,
                GATT_CLIENT_CHARACTERISTICS_CONFIGURATION_NOTIFICATION);
            if (!rider_tx_tick) {
                peer->standard_pending |= rider_subscribed(h, RIDER_ATT_STANDARD_TEMPERATURE_CCC_HANDLE,
                    GATT_CLIENT_CHARACTERISTICS_CONFIGURATION_INDICATION);
            }
        }
        rider_flush_peer(peer, &snapshot);
        if (timer_tick && peer->mtu >= RIDER_DEBUG_FRAME_MAX + 3 &&
            rider_subscribed(h, RIDER_ATT_DEBUG_DATA_CCC_HANDLE,
                                          GATT_CLIENT_CHARACTERISTICS_CONFIGURATION_NOTIFICATION)) {
            if (!debug_len) {
                debug_len = rider_make_debug_frame(debug_frame, sizeof(debug_frame), &snapshot);
            }
            if (rider_send_subscribed_value(h, RIDER_ATT_DEBUG_DATA_VALUE_HANDLE,
                    RIDER_ATT_DEBUG_DATA_CCC_HANDLE,
                    GATT_CLIENT_CHARACTERISTICS_CONFIGURATION_NOTIFICATION,
                    debug_frame, debug_len, 0) == GATT_OP_RET_SUCESS &&
                (!peer->debug_seen || peer->debug_flags != debug_frame[1] ||
                 peer->debug_sequence != snapshot.sequence)) {
                peer->debug_seen = 1;
                peer->debug_flags = debug_frame[1];
                peer->debug_sequence = snapshot.sequence;
                rider_trace_tx(h, 0x2111, snapshot.sequence, debug_frame, debug_len);
            }
        }
    }
    serving = 0;
}

static void rider_tx_timer_callback(void *priv)
{
    (void)priv;
    rider_serve_peers(1);
}

/** Rebuild advertising and scan-response payloads from the current snapshot. */
static void rider_make_advertisement(const rider_temperature_snapshot_t *snapshot)
{
    u16 offset = 0;
    u8 name_len = (u8)strlen(RIDER_CORE_TEMP_NAME);

    memset(rider_adv_data, 0, sizeof(rider_adv_data));
    memset(rider_scan_rsp_data, 0, sizeof(rider_scan_rsp_data));

    /* General discoverable, BR/EDR not supported. */
    rider_adv_data[offset++] = 2;
    rider_adv_data[offset++] = 0x01;
    rider_adv_data[offset++] = 0x06;

    /* Put both service identities in the primary packet. A standard-only
     * meter may filter advertisements without requesting a scan response,
     * while CORE-aware meters need the custom UUID to connect immediately. */
    rider_adv_data[offset++] = 17;
    rider_adv_data[offset++] = 0x07;
    memcpy(&rider_adv_data[offset], rider_core_service_uuid128,
           sizeof(rider_core_service_uuid128));
    offset += sizeof(rider_core_service_uuid128);

    /* Standard Health Thermometer UUID (0x1809), so a meter can identify the
     * device without depending on the active-scan response. */
    rider_adv_data[offset++] = 3;
    rider_adv_data[offset++] = 0x03;
    rider_adv_data[offset++] = 0x09;
    rider_adv_data[offset++] = 0x18;

    /* The response carries the name and the complete Core-compatible beacon.
     * Keeping the manufacturer payload here preserves its version/state bytes
     * without exceeding the 31-byte primary advertisement limit. */
    {
        u16 response_offset = 0;
        int32_t milli = (int32_t)rider_core_frame_value(snapshot) * 10;

        rider_scan_rsp_data[response_offset++] = 3;
        rider_scan_rsp_data[response_offset++] = 0x03;
        rider_scan_rsp_data[response_offset++] = 0x09;
        rider_scan_rsp_data[response_offset++] = 0x18;
        if (name_len > sizeof(rider_scan_rsp_data) - response_offset - 2) {
            name_len = sizeof(rider_scan_rsp_data) - response_offset - 2;
        }
        rider_scan_rsp_data[response_offset++] = name_len + 1;
        rider_scan_rsp_data[response_offset++] = 0x09;
        memcpy(&rider_scan_rsp_data[response_offset], RIDER_CORE_TEMP_NAME,
               name_len);
        response_offset += name_len;

        /* The documented beacon has no unavailable sentinel; omit it until
         * the Core candidate is valid. */
        if (snapshot && rider_core_frame_value_available(snapshot) &&
            milli >= 0 && milli <= 0xffff &&
            response_offset + 8 <= sizeof(rider_scan_rsp_data)) {
            u16 temperature_milli = (u16)milli;

            rider_scan_rsp_data[response_offset++] = 7;
            rider_scan_rsp_data[response_offset++] = 0xff;
            rider_scan_rsp_data[response_offset++] = 0x0b; /* 0xF60B LE. */
            rider_scan_rsp_data[response_offset++] = 0xf6;
            rider_scan_rsp_data[response_offset++] = 0x00; /* Beacon version. */
            rider_scan_rsp_data[response_offset++] = 0x04; /* Normal state. */
            rider_scan_rsp_data[response_offset++] = (u8)temperature_milli;
            rider_scan_rsp_data[response_offset++] = (u8)(temperature_milli >> 8);
        }
        rider_adv_config.rsp_data_len = response_offset;
    }

    rider_adv_config.adv_data = rider_adv_data;
    rider_adv_config.adv_data_len = offset;
    rider_adv_config.rsp_data = rider_scan_rsp_data;
    rider_adv_config.adv_interval = RIDER_ADV_INTERVAL;
    rider_adv_config.adv_auto_do = 1;
    rider_adv_config.adv_type = ADV_IND;
    rider_adv_config.adv_channel = ADV_CHANNEL_ALL;
    memset(rider_adv_config.direct_address_info, 0,
           sizeof(rider_adv_config.direct_address_info));
    rider_adv_config.set_local_addr_tag = 0;
    memset(rider_adv_config.local_address_info, 0,
           sizeof(rider_adv_config.local_address_info));
}

/* Legacy ADV_IND needs a restart to change its payload. V2 changes its
 * estimate only on a completed minute or loss of availability. Repeated
 * transport samples of the same estimate must not interrupt discovery. */
static void rider_refresh_advertisement(const rider_temperature_snapshot_t *snapshot)
{
    int16_t core = rider_core_frame_value(snapshot);

    if (core != rider_last_adv_core_centi && rider_gatt_ready &&
        ble_gatt_server_get_work_state() == BLE_ST_ADV) {
        if (ble_gatt_server_adv_enable(0) != GATT_OP_RET_SUCESS) {
            return;
        }
        rider_make_advertisement(snapshot);
        log_info("Rider advertisement refresh: core_centi=%d adv_len=%u rsp_len=%u\n",
                 (int)core, rider_adv_config.adv_data_len,
                 rider_adv_config.rsp_data_len);
        put_buf(rider_adv_config.adv_data, rider_adv_config.adv_data_len);
        put_buf(rider_adv_config.rsp_data, rider_adv_config.rsp_data_len);
        if (ble_gatt_server_adv_enable(1) == GATT_OP_RET_SUCESS) {
            rider_last_adv_core_centi = core;
        }
    }
}

static int rider_handle_control_point(rider_peer_t *peer, const u8 *buffer, u16 length)
{
    u8 bpm = 0;
    u8 result;

    if (!rider_subscribed(peer->handle, RIDER_ATT_CORE_CONTROL_POINT_CCC_HANDLE,
                          GATT_CLIENT_CHARACTERISTICS_CONFIGURATION_INDICATION)) {
        return RIDER_ATT_CCCD_IMPROPERLY_CONFIGURED;
    }
    if (peer->cp_pending ||
        peer->indication_handle == RIDER_ATT_CORE_CONTROL_POINT_VALUE_HANDLE) {
        return RIDER_ATT_PROCEDURE_IN_PROGRESS;
    }
    if (!buffer || !length) {
        return RIDER_ATT_INVALID_VALUE_LENGTH;
    }
    result = rider_decode_core_control_point(buffer, length, &bpm);
    if (result == RIDER_CORE_CP_SUCCESS) {
        if (!bpm) {
            rider_heart_rate_release(peer->handle);
        } else if (!rider_heart_rate_update(peer->handle, bpm)) {
            result = RIDER_CORE_CP_OPERATION_FAILED; /* Another source owns the current HR. */
        }
    }
    log_info("Rider CP: conn=%04x opcode=%02x result=%02x\n", peer->handle, buffer[0], result);
    rider_encode_core_control_response(peer->cp_response, buffer[0], result);
    peer->cp_pending = 1;
    /* Requesting CAN_SEND_NOW here can invoke the Jieli callback inline,
     * ahead of the ATT Write Response. The next TX timer or naturally
     * occurring send opportunity delivers the indication after return. */
    return 0;
}

/** Handle dynamic ATT reads for GAP, CORE, standard and device information data. */
static uint16_t rider_att_read_callback(hci_con_handle_t connection_handle,
                                        uint16_t att_handle,
                                        uint16_t offset,
                                        uint8_t *buffer,
                                        uint16_t buffer_size)
{
    u8 value[RIDER_DEBUG_FRAME_MAX];
    rider_temperature_snapshot_t snapshot;
    u16 value_len;

#if RIDER_LINK_TRACE_ENABLE
    if (att_handle == RIDER_ATT_LINK_TRACE_VALUE_HANDLE) {
        u16 other = 0;
        for (unsigned i = 0; i < ARRAY_SIZE(rider_peers); ++i) {
            if (rider_peers[i].handle && rider_peers[i].handle != connection_handle) {
                other = rider_peers[i].handle;
                break;
            }
        }
        return rider_trace_read(connection_handle, other,
                                other ? rider_trace_subscriptions(other) : 0,
                                offset, buffer, buffer_size);
    }
#endif
    if (att_handle == RIDER_ATT_HISTORY_VALUE_HANDLE) {
        return rider_history_read(connection_handle, offset, buffer, buffer_size,
                                  sys_timer_get_ms(), rider_power_key_short_count());
    }
    /* Read callbacks fill the caller's buffer; do not dump it before it is
     * populated, but keep the handle trace for connection diagnostics. */
    rider_log_att_payload("read", connection_handle, att_handle, 0, offset,
                          NULL, buffer_size);

    switch (att_handle) {
    case RIDER_ATT_GAP_NAME_VALUE_HANDLE:
        return rider_copy_value((const u8 *)RIDER_CORE_TEMP_NAME,
                                strlen(RIDER_CORE_TEMP_NAME), offset,
                                buffer, buffer_size);
    case RIDER_ATT_GAP_APPEARANCE_VALUE_HANDLE:
        value[0] = 0x00;
        value[1] = 0x03; /* Generic Thermometer appearance. */
        return rider_copy_value(value, 2, offset, buffer, buffer_size);
    case RIDER_ATT_GAP_CONN_PARAMS_VALUE_HANDLE:
        /* 20-40 ms interval, no latency, 6 s supervision timeout. */
        value[0] = 0x10;
        value[1] = 0x00;
        value[2] = 0x20;
        value[3] = 0x00;
        value[4] = 0x00;
        value[5] = 0x00;
        value[6] = 0x58;
        value[7] = 0x02;
        return rider_copy_value(value, 8, offset, buffer, buffer_size);
    case RIDER_ATT_CORE_TEMPERATURE_VALUE_HANDLE:
        rider_estimator_copy_snapshot(&snapshot);
        value_len = rider_make_core_frame(value, sizeof(value), &snapshot);
        value_len = rider_copy_value(value, value_len, offset, buffer, buffer_size);
        if (buffer && value_len) {
            rider_trace_event(connection_handle, TRACE_READ, att_handle, 0,
                              snapshot.sequence, offset, buffer, value_len);
            rider_log_temperature_snapshot("ATT CORE read", &snapshot);
            log_info("Rider ATT CORE read payload: len=%u\n", value_len);
            put_buf(buffer, value_len);
        }
        return value_len;
    case RIDER_ATT_DEBUG_DATA_VALUE_HANDLE:
        rider_estimator_copy_snapshot(&snapshot);
        value_len = rider_make_debug_frame(value, sizeof(value), &snapshot);
        log_info("Rider ATT DEBUG read payload: len=%u seq=%u\n", value_len,
                 (unsigned)snapshot.sequence);
        put_buf(value, value_len);
        return rider_copy_value(value, value_len, offset, buffer, buffer_size);
    case RIDER_ATT_TEMPERATURE_TYPE_VALUE_HANDLE:
        value[0] = 0x02;
        return rider_copy_value(value, 1, offset, buffer, buffer_size);
    case RIDER_ATT_BATTERY_VALUE_HANDLE:
        value[0] = rider_get_battery_level();
        return rider_copy_value(value, 1, offset, buffer, buffer_size);
    case RIDER_ATT_MANUFACTURER_VALUE_HANDLE:
        return rider_copy_value((const u8 *)RIDER_CORE_TEMP_MANUFACTURER,
                                strlen(RIDER_CORE_TEMP_MANUFACTURER), offset,
                                buffer, buffer_size);
    case RIDER_ATT_MODEL_VALUE_HANDLE:
        return rider_copy_value((const u8 *)RIDER_CORE_TEMP_MODEL,
                                strlen(RIDER_CORE_TEMP_MODEL), offset,
                                buffer, buffer_size);
    case RIDER_ATT_UPDATE_ID_VALUE_HANDLE: {
        const char *identity = "RCT1:legacy";
#if RIDER_BOARD_V004 && TCFG_CHARGE_ENABLE
#if defined(RIDER_FACTORY_V004) && RIDER_FACTORY_V004
        /* Commissioning is complete only after the normal image boots. */
        identity = rider_v004_registered() ? "RCT1:factory" : "RCT1:unverified";
#else
        uint32_t first;
        uint16_t count, legacy;
        /* Mount validates capacity, location and size. Never infer layout
         * from a version or the presence of the history characteristic. */
        identity = !rider_v004_registered() ? "RCT1:unverified" :
                   !rider_log_snapshot(&first, &count, &legacy) ? "RCT1:layout" :
                   "RCT1:v004:rlog64-v1";
#endif
#endif
        return rider_copy_value((const u8 *)identity, strlen(identity), offset,
                                buffer, buffer_size);
    }
    case RIDER_ATT_FIRMWARE_VALUE_HANDLE:
        return rider_copy_value((const u8 *)RIDER_CORE_TEMP_FIRMWARE_VERSION,
                                strlen(RIDER_CORE_TEMP_FIRMWARE_VERSION), offset,
                                buffer, buffer_size);
    case RIDER_ATT_SERVICE_CHANGED_CCC_HANDLE:
    case RIDER_ATT_CORE_TEMPERATURE_CCC_HANDLE:
    case RIDER_ATT_CORE_CONTROL_POINT_CCC_HANDLE:
    case RIDER_ATT_STANDARD_TEMPERATURE_CCC_HANDLE:
    case RIDER_ATT_BATTERY_CCC_HANDLE:
    case RIDER_ATT_DEBUG_DATA_CCC_HANDLE:
#if RCSP_BTMATE_EN
    case RIDER_ATT_RCSP_NOTIFY_CCC_HANDLE:
#endif
        return rider_copy_ccc(connection_handle, att_handle, offset, buffer, buffer_size);
    default:
        return 0;
    }
}

/** Handle CCCD writes and the CORE Control Point write operation. */
static int rider_att_write_callback(hci_con_handle_t connection_handle,
                                    uint16_t att_handle,
                                    uint16_t transaction_mode,
                                    uint16_t offset,
                                    uint8_t *buffer,
                                    uint16_t buffer_size)
{
    rider_peer_t *peer = rider_find_peer(connection_handle);
    u16 mode = GATT_CLIENT_CHARACTERISTICS_CONFIGURATION_NOTIFICATION;
    u16 ccc;

    if (att_handle != RIDER_ATT_HISTORY_VALUE_HANDLE) {
        rider_log_att_payload("write", connection_handle, att_handle,
                              transaction_mode, offset, buffer, buffer_size);
    }
    if (!connection_handle || !peer) {
        return RIDER_ATT_UNLIKELY_ERROR;
    }
    if (transaction_mode != ATT_TRANSACTION_MODE_NONE) {
        return RIDER_ATT_REQUEST_NOT_SUPPORTED;
    }
    if (offset) {
        return RIDER_ATT_INVALID_OFFSET;
    }
    switch (att_handle) {
#if RIDER_LINK_TRACE_ENABLE
    case RIDER_ATT_LINK_TRACE_VALUE_HANDLE:
#if RCSP_BTMATE_EN
        if (rider_rcsp_owner) {
            return RIDER_ATT_WRITE_NOT_PERMITTED;
        }
#endif
        return rider_trace_write(connection_handle, peer->mtu, buffer, buffer_size);
#endif
    case RIDER_ATT_HISTORY_VALUE_HANDLE:
        if (buffer && buffer_size == 1 && buffer[0] == 1) {
            rider_trace_reset(); /* History OPEN has exclusive use of the key. */
        }
        return rider_history_write(connection_handle, buffer, buffer_size,
                                   sys_timer_get_ms(), rider_power_key_short_count(), peer->mtu);
    case RIDER_ATT_CORE_CONTROL_POINT_VALUE_HANDLE: {
        int result = rider_handle_control_point(peer, buffer, buffer_size);
        if (buffer && (buffer_size == 1 || buffer_size == 2) && buffer[0] == 0x13) {
            rider_trace_event(connection_handle, TRACE_CP_WRITE, att_handle, result,
                              0, 0, buffer, buffer_size);
        }
        return result;
    }
#if RCSP_BTMATE_EN
    case RIDER_ATT_RCSP_WRITE_VALUE_HANDLE:
        if (rider_rcsp_owner != connection_handle ||
            !rider_subscribed(connection_handle, RIDER_ATT_RCSP_NOTIFY_CCC_HANDLE, mode)) {
            return RIDER_ATT_WRITE_NOT_PERMITTED;
        }
        if (!buffer || !buffer_size) {
            return RIDER_ATT_INVALID_VALUE_LENGTH;
        }
        ble_gatt_server_receive_update_data(NULL, buffer, buffer_size);
        return 0;
    case RIDER_ATT_RCSP_NOTIFY_CCC_HANDLE:
        if (rider_rcsp_owner && rider_rcsp_owner != connection_handle) {
            return RIDER_ATT_WRITE_NOT_PERMITTED;
        }
        break;
#endif
    case RIDER_ATT_CORE_CONTROL_POINT_CCC_HANDLE:
    case RIDER_ATT_SERVICE_CHANGED_CCC_HANDLE:
    case RIDER_ATT_STANDARD_TEMPERATURE_CCC_HANDLE:
        mode = GATT_CLIENT_CHARACTERISTICS_CONFIGURATION_INDICATION;
        break;
    case RIDER_ATT_CORE_TEMPERATURE_CCC_HANDLE:
    case RIDER_ATT_DEBUG_DATA_CCC_HANDLE:
    case RIDER_ATT_BATTERY_CCC_HANDLE:
        break;
    default:
        return RIDER_ATT_WRITE_NOT_PERMITTED;
    }
    if (!buffer || buffer_size != 2) {
        return RIDER_ATT_INVALID_VALUE_LENGTH;
    }
    ccc = little_endian_read_16(buffer, 0);
    int status = 0;
    if (ccc && ccc != mode) {
        status = RIDER_ATT_VALUE_NOT_ALLOWED;
    } else if (ble_gatt_server_characteristic_ccc_set(connection_handle, att_handle, ccc) !=
                   GATT_OP_RET_SUCESS ||
               ble_gatt_server_characteristic_ccc_get(connection_handle, att_handle) != ccc) {
        status = RIDER_ATT_UNLIKELY_ERROR;
    }
    if (att_handle == RIDER_ATT_CORE_CONTROL_POINT_CCC_HANDLE ||
        att_handle == RIDER_ATT_CORE_TEMPERATURE_CCC_HANDLE ||
        att_handle == RIDER_ATT_STANDARD_TEMPERATURE_CCC_HANDLE) {
        rider_trace_ccc(connection_handle, rider_trace_subscriptions(connection_handle),
                        att_handle, status, buffer);
    }
    if (status) {
        return status;
    }
#if RCSP_BTMATE_EN
    if (att_handle == RIDER_ATT_RCSP_NOTIFY_CCC_HANDLE && ccc &&
        !rider_rcsp_owner) {
        /* Only this peer may now submit writes to the SDK's one OTA session. */
        rider_trace_reset();
        rider_rcsp_owner = connection_handle;
        ble_gatt_server_set_update_send(connection_handle, RIDER_ATT_RCSP_NOTIFY_VALUE_HANDLE,
                                        ATT_OP_AUTO_READ_CCC);
        set_rcsp_conn_handle(connection_handle);
#if (defined(BT_CONNECTION_VERIFY) && (0 == BT_CONNECTION_VERIFY))
        JL_rcsp_auth_reset();
#endif
    }
#endif
    log_info("Rider CCCD: conn=%04x handle=%04x mode=%04x\n", connection_handle, att_handle, ccc);
    switch (att_handle) {
    case RIDER_ATT_CORE_CONTROL_POINT_CCC_HANDLE:
        if (!ccc) {
            peer->cp_pending = 0;
        }
        break;
    case RIDER_ATT_CORE_TEMPERATURE_CCC_HANDLE:
        peer->core_pending = !!ccc;
        break;
    case RIDER_ATT_STANDARD_TEMPERATURE_CCC_HANDLE:
        peer->standard_pending = !!ccc;
        if (!ccc) {
            peer->standard_was_valid = 0;
        }
        break;
    case RIDER_ATT_BATTERY_CCC_HANDLE:
        peer->battery_pending = !!ccc;
        peer->battery_level = 0xff;
        break;
    }
    return 0;
}

static void rider_close_peer(rider_peer_t *peer)
{
    if (peer && peer->handle) {
        rider_history_close(peer->handle);
        rider_heart_rate_release(peer->handle);
#if RCSP_BTMATE_EN
        if (rider_rcsp_owner == peer->handle) {
            rider_rcsp_owner = 0;
        }
#endif
        memset(peer, 0, sizeof(*peer));
    }
}

static void rider_stop_tx_timer(void)
{
    if (rider_tx_timer) {
        sys_timer_del(rider_tx_timer);
        rider_tx_timer = 0;
    }
}

/** The common layer passes no handle on CAN_SEND_NOW. Pending work and
 * confirmations remain associated with the original connection. */
static int rider_event_packet_handler(int event, u8 *packet, u16 size, u8 *ext_param)
{
    u16 h = packet && size >= 2 ? little_endian_read_16(packet, 0) : 0;
    rider_peer_t *peer;
    rider_temperature_snapshot_t snapshot;

    switch (event) {
    case GATT_COMM_EVENT_CONNECTION_COMPLETE:
        if (!h || rider_find_peer(h)) {
            break;
        }
        peer = rider_find_peer(0);
        if (!peer) {
            break;
        }
        peer->handle = h;
        peer->mtu = 23;
        peer->battery_level = 0xff;
        rider_trace_link(h, rider_trace_subscriptions(h));
        log_info("Rider connected: handle=%04x peers=%u\n", h,
                 ble_comm_dev_get_connected_nums(GATT_ROLE_SERVER));
        if (ext_param) {
            /* Legacy LE Connection Complete address type followed by 6 octets. */
            put_buf(&ext_param[7], 7);
        }
        if (!rider_tx_timer) {
            rider_tx_tick = 0;
            rider_tx_timer = sys_timer_add(NULL, rider_tx_timer_callback, RIDER_TX_TICK_MS);
            if (!rider_tx_timer) {
                log_error("Rider GATT TX timer unavailable\n");
            }
        }
        if (ble_comm_dev_get_idle_index(GATT_ROLE_SERVER) != INVAIL_INDEX) {
            int result = ble_gatt_server_adv_enable(1);
            log_info("Rider advertising for second central: ret=%d\n", result);
            (void)result;
        }
        break;
    case GATT_COMM_EVENT_CONNECTION_COMPLETE_FAIL:
        log_info("Rider connection failed: status=%02x\n", ext_param ? ext_param[3] : 0);
        break;
    case GATT_COMM_EVENT_ENCRYPTION_REQUEST:
        log_info("Rider security request: handle=%04x process=%d\n", h, ext_param ? ext_param[0] : 0);
        break;
    case GATT_COMM_EVENT_ENCRYPTION_CHANGE:
        if (size >= 4) {
            log_info("Rider security result: handle=%04x status=%d process=%d\n", h, packet[2], packet[3]);
        }
        break;
    case GATT_COMM_EVENT_DISCONNECT_COMPLETE:
        log_info("Rider disconnect: handle=%04x reason=%02x\n", h, size >= 3 ? packet[2] : 0);
        rider_trace_down(h, size >= 3 ? packet[2] : 0);
        rider_close_peer(rider_find_peer(h));
        if (!ble_comm_dev_get_connected_nums(GATT_ROLE_SERVER)) {
            rider_stop_tx_timer();
        }
        /* If already advertising for another central, keep that payload intact
         * until the normal refresh. Otherwise auto-ADV will use fresh data. */
        if (ble_gatt_server_get_work_state() != BLE_ST_ADV) {
            rider_estimator_copy_snapshot(&snapshot);
            rider_make_advertisement(&snapshot);
            rider_last_adv_core_centi = rider_core_frame_value(&snapshot);
        }
        break;
    case GATT_COMM_EVENT_SERVER_STATE:
        if (size >= 3) {
            log_info("Rider server state: state=%02x handle=%04x\n", packet[0], little_endian_read_16(packet, 1));
        }
        break;
    case GATT_COMM_EVENT_MTU_EXCHANGE_COMPLETE:
        if (size >= 4) {
            peer = rider_find_peer(h);
            if (peer && little_endian_read_16(packet, 2) >= 23) {
                peer->mtu = little_endian_read_16(packet, 2);
            }
            log_info("Rider MTU: handle=%04x mtu=%d\n", h, little_endian_read_16(packet, 2));
        }
        break;
    case GATT_COMM_EVENT_CAN_SEND_NOW:
        rider_serve_peers(0);
        break;
    case GATT_COMM_EVENT_SERVER_INDICATION_COMPLETE:
        peer = rider_find_peer(h);
        if (peer && peer->indication_handle && size >= 4 &&
            little_endian_read_16(packet, 2) == peer->indication_handle) {
            rider_trace_event(h, TRACE_CONFIRM, peer->indication_handle,
                              ext_param ? ext_param[2] : -1, 0, 0, NULL, 0);
            peer->indication_handle = 0;
            log_info("Rider indication complete: conn=%04x status=%02x\n",
                     h, ext_param ? ext_param[2] : 0);
            /* After an ATT transaction timeout the bearer cannot start new
             * requests. Let the collector reconnect with a fresh CCCD. */
            if (ext_param && ext_param[2]) {
                ble_comm_disconnect(h);
            }
        }
        break;
    }
    return GATT_OP_RET_SUCESS;
}

/** Register the static profile and advertising payload after stack init. */
void rider_core_temp_gatt_before_init(void)
{
    if (!rider_gatt_ready) {
        ble_comm_init(&rider_gatt_control_block);
        rider_gatt_ready = 1;
    }
}

/** Install the profile and configure CORE-compatible advertising. */
void rider_core_temp_gatt_init(void)
{
    rider_temperature_snapshot_t snapshot;

    memset(rider_peers, 0, sizeof(rider_peers));
    rider_estimator_copy_snapshot(&snapshot);
    ble_comm_set_config_name(RIDER_CORE_TEMP_NAME, 0);
    ble_gatt_server_set_profile(rider_core_temp_profile_data,
                                sizeof(rider_core_temp_profile_data));
    rider_make_advertisement(&snapshot);
    rider_last_adv_core_centi = rider_core_frame_value(&snapshot);
    ble_gatt_server_set_adv_config(&rider_adv_config);
}

/** Stop the GATT common module and release protocol state. */
void rider_core_temp_gatt_exit(void)
{
    rider_stop_tx_timer();
    rider_trace_reset();
    for (unsigned i = 0; i < ARRAY_SIZE(rider_peers); ++i) {
        rider_close_peer(&rider_peers[i]);
    }
    if (rider_gatt_ready) {
        ble_comm_exit();
        rider_gatt_ready = 0;
    }
}

/** Expose only the coarse BLE lifecycle needed by board diagnostics. */
enum rider_ble_state rider_core_temp_ble_state(void)
{
    if (!rider_gatt_ready) {
        return RIDER_BLE_STATE_OFF;
    }
    if (ble_comm_dev_get_connected_nums(GATT_ROLE_SERVER)) {
        return RIDER_BLE_STATE_CONNECTED;
    }
    if (ble_gatt_server_get_work_state() == BLE_ST_ADV) {
        return RIDER_BLE_STATE_ADVERTISING;
    }
    return RIDER_BLE_STATE_OFF;
}

/** Product-facing BLE module switch used by update/common hooks. */
void ble_module_enable(uint8_t enable)
{
    ble_comm_module_enable(enable);
}

/** Sampling runs independently of BLE and supplies the latest snapshot even
 * with both slots empty. Per-link transmissions run on the BT task. */
void rider_core_temp_ble_tick(void)
{
    rider_temperature_snapshot_t snapshot;

    rider_estimator_copy_snapshot(&snapshot);
    rider_log_temperature_snapshot("BLE tick", &snapshot);
    rider_refresh_advertisement(&snapshot);
}

#endif
