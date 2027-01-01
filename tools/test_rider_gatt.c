#include "rider_core_temp.h"
#include "rider_heart_rate.h"
#include "rider_history.h"

/* Include the production callback implementation so the private BT task entry
 * points can be driven without adding test hooks to firmware. */
#include "core_temp_gatt.c"

enum { HOST_PEERS = 3, HOST_HANDLES = 80 };
struct host_packet {
    unsigned attempts, count;
    u16 len;
    u8 value[247];
};
static struct host_packet host_tx[HOST_PEERS][HOST_HANDLES];
static u16 host_ccc[HOST_PEERS][HOST_HANDLES];
static u32 host_space[HOST_PEERS];
static int host_return[HOST_PEERS][HOST_HANDLES];
static u8 host_active[HOST_PEERS];
static unsigned host_disconnects[HOST_PEERS], host_timers;
static u32 host_now, host_keys;
static rider_temperature_snapshot_t host_snapshot;

u32 sys_timer_get_ms(void) { return host_now; }
u16 sys_timer_add(void *priv, void (*callback)(void *), u32 period)
{
    assert(!priv && callback && period == 200);
    ++host_timers;
    return 1;
}
void sys_timer_del(u16 timer) { assert(timer == 1 && host_timers); --host_timers; }
u16 ble_gatt_server_characteristic_ccc_get(u16 peer, u16 att)
{
    assert(peer && peer < HOST_PEERS && att < HOST_HANDLES);
    return host_ccc[peer][att];
}
int ble_gatt_server_characteristic_ccc_set(u16 peer, u16 att, u16 value)
{
    assert(peer && peer < HOST_PEERS && att < HOST_HANDLES);
    host_ccc[peer][att] = value;
    return 0;
}
u32 ble_comm_cbuffer_vaild_len(u16 peer) { return host_space[peer]; }
int ble_comm_att_send_data(u16 peer, u16 att, u8 *value, u16 len, int op)
{
    assert(peer && peer < HOST_PEERS && host_active[peer]);
    assert(att < HOST_HANDLES && value && len <= 247 && op == ATT_OP_AUTO_READ_CCC);
    assert(host_ccc[peer][att + 1] ==
           (att == RIDER_ATT_CORE_CONTROL_POINT_VALUE_HANDLE ||
            att == RIDER_ATT_STANDARD_TEMPERATURE_VALUE_HANDLE ? 2 : 1));
    struct host_packet *packet = &host_tx[peer][att];
    ++packet->attempts;
    int result = host_return[peer][att];
    host_return[peer][att] = 0;
    if (!result) {
        ++packet->count;
        packet->len = len;
        memcpy(packet->value, value, len);
    }
    return result;
}
u8 ble_comm_dev_get_connected_nums(u8 role)
{
    assert(role == GATT_ROLE_SERVER);
    return host_active[1] + host_active[2];
}
u8 ble_comm_dev_get_idle_index(u8 role)
{
    return ble_comm_dev_get_connected_nums(role) < 2 ? 0 : INVAIL_INDEX;
}
void ble_comm_disconnect(u16 peer) { ++host_disconnects[peer]; }
u8 rider_get_battery_level(void) { return 85; }
u32 rider_power_key_short_count(void) { return host_keys; }
void rider_temp_copy_m601_diag(rider_m601_diag_t *diag) { memset(diag, 0, sizeof(*diag)); }
void rider_estimator_copy_snapshot(rider_temperature_snapshot_t *snapshot) { *snapshot = host_snapshot; }
/* The real 2121 session participates in key arbitration. Never touch flash. */
static enum rider_charge_state charge = RIDER_CHARGE_UNPLUGGED;
enum rider_charge_state rider_board_charge_state(void) { return charge; }
u8 get_ota_status(void) { return 0; }
u8 rider_v004_registered(void) { return 0; }
int rider_log_snapshot(u32 *first, u16 *count, u16 *legacy)
{
    (void)first; (void)count; (void)legacy; assert(0); return 0;
}
int rider_log_read(u32 first, u16 count, unsigned width, u8 *out)
{
    (void)first; (void)count; (void)width; (void)out; assert(0); return 0;
}
u16 rider_log_crc16(const u8 *data, unsigned len) { (void)data; (void)len; return 0; }

static void event(int type, u16 peer, u16 value, u8 *extra)
{
    u8 packet[] = {(u8)peer, (u8)(peer >> 8), (u8)value, (u8)(value >> 8)};
    assert(!rider_event_packet_handler(type, packet, sizeof(packet), extra));
}
static void connect_peer(u16 peer)
{
    host_active[peer] = 1;
    event(GATT_COMM_EVENT_CONNECTION_COMPLETE, peer, 0, NULL);
}
static void disconnect_peer(u16 peer)
{
    host_active[peer] = 0;
    /* The real SDK clears the disconnected bearer's CCCD before its callback. */
    memset(host_ccc[peer], 0, sizeof(host_ccc[peer]));
    event(GATT_COMM_EVENT_DISCONNECT_COMPLETE, peer, 0, NULL);
}
static int write_value(u16 peer, u16 att, u8 *value, u16 length)
{
    return rider_att_write_callback(peer, att, ATT_TRANSACTION_MODE_NONE, 0, value, length);
}
static int subscribe(u16 peer, u16 ccc, u8 mode)
{
    u8 value[] = {mode, 0};
    return write_value(peer, ccc, value, sizeof(value));
}
static void confirm(u16 peer, u16 att)
{
    u8 extra[] = {0, 0, 0};
    event(GATT_COMM_EVENT_SERVER_INDICATION_COMPLETE, peer, att, extra);
}
static void snapshot(int core, int skin, u8 bpm, u8 ready)
{
    ++host_now;
    ++host_snapshot.sequence;
    host_snapshot.sample_ms = host_now;
    host_snapshot.core_temperature_centi = core;
    host_snapshot.core_estimate_valid = ready;
    host_snapshot.core_state = ready ? RIDER_CORE_STATE_READY : RIDER_CORE_STATE_WARMUP;
    host_snapshot.skin_temperature_centi = skin;
    host_snapshot.skin_valid = skin != 0x7fff;
    host_snapshot.data_freshness = skin != 0x7fff ? RIDER_TEMP_FRESHNESS_FRESH : RIDER_TEMP_FRESHNESS_STALE;
    host_snapshot.quality = RIDER_TEMP_QUALITY_GOOD;
    host_snapshot.heart_rate = bpm;
    host_snapshot.heart_rate_valid = !!bpm;
    host_snapshot.heart_rate_used = !!bpm && ready;
}
static void setup(void)
{
    host_space[1] = host_space[2] = 512;
    snapshot(0x7fff, 3392, 95, 0);
    rider_core_temp_gatt_before_init();
    rider_core_temp_gatt_init();
    connect_peer(1);
    connect_peer(2);
    assert(host_timers == 1);
}
static void bytes(u16 peer, u16 att, const u8 *expected, unsigned len)
{
    struct host_packet *packet = &host_tx[peer][att];
    assert(packet->count && packet->len == len && !memcmp(packet->value, expected, len));
}

/* Wire expectations are independent of the production encoder and its limits. */
#if RIDER_DURA_EXPERIMENT
static const u8 warming[] = {0x17,0xff,0x7f,0x40,0x0d,0,0,0x23,0x5f};
static const u8 ready[] = {0x17,0x90,0x0e,0x40,0x0d,0,0,0x23,0x5f};
static const u8 missing[] = {0x16,0xff,0x7f,0,0,0x20,0x5e};
static const u8 rewear[] = {0x17,0x87,0x0e,0x5a,0x0d,0,0,0x23,0x54};
static const u8 no_hr[] = {0x07,0xff,0x7f,0x5a,0x0d,0,0,0x13};
static const u8 neither[] = {0x06,0xff,0x7f,0,0,0x10};
#else
static const u8 warming[] = {0x15,0xff,0x7f,0x40,0x0d,0x23,0x5f};
static const u8 ready[] = {0x15,0x90,0x0e,0x40,0x0d,0x23,0x5f};
static const u8 missing[] = {0x14,0xff,0x7f,0x20,0x5e};
static const u8 rewear[] = {0x15,0x87,0x0e,0x5a,0x0d,0x23,0x54};
static const u8 no_hr[] = {0x05,0xff,0x7f,0x5a,0x0d,0x13};
static const u8 neither[] = {0x04,0xff,0x7f,0x10};
#endif

static void read_core(u16 peer, const u8 *expected, unsigned len)
{
    u8 value[41];
    assert(rider_att_read_callback(peer, 0x000e, 0, NULL, 0) == len);
    assert(rider_att_read_callback(peer, 0x000e, 0, value, sizeof(value)) == len);
    assert(!memcmp(value, expected, len));
    assert(!(value[0] & 0x20)); /* No HSI in either firmware. */
    assert(rider_att_read_callback(peer, 0x000e, 2, value, 2) == 2);
    assert(!memcmp(value, expected + 2, 2));
    value[1] = 0xaa;
    assert(rider_att_read_callback(peer, 0x000e, len - 1, value, 2) == 1);
    assert(value[0] == expected[len - 1] && value[1] == 0xaa);
    assert(!rider_att_read_callback(peer, 0x000e, len, value, sizeof(value)));
    assert(!rider_att_read_callback(peer, 0x000e, len + 1, value, sizeof(value)));
}
static void wire(void)
{
    setup();
    assert(!subscribe(1, 0x000f, 1) && !subscribe(2, 0x0016, 2));
    rider_serve_peers(0);
    bytes(1, 0x000e, warming, sizeof(warming));
    read_core(1, warming, sizeof(warming));
    assert(!host_tx[2][0x0015].count);
    snapshot(3728, 3392, 95, 1);
    rider_serve_peers(0);
    bytes(1, 0x000e, ready, sizeof(ready));
    read_core(1, ready, sizeof(ready));
    bytes(2, 0x0015, (u8[]){0,0x90,0x0e,0,0xfe}, 5);
    confirm(2, 0x0015);
    snapshot(3728, 0x7fff, 94, 1);
    rider_serve_peers(0);
    bytes(1, 0x000e, missing, sizeof(missing));
    read_core(2, missing, sizeof(missing));
    bytes(2, 0x0015, (u8[]){0,0xff,0xff,0x7f,0}, 5);
    confirm(2, 0x0015);
    unsigned count = host_tx[2][0x0015].count;
    for (unsigned i = 0; i < 100; ++i) rider_serve_peers(1);
    assert(host_tx[2][0x0015].count == count);
    snapshot(3719, 3418, 84, 1);
    rider_serve_peers(0);
    bytes(1, 0x000e, rewear, sizeof(rewear));
    read_core(2, rewear, sizeof(rewear));
    bytes(2, 0x0015, (u8[]){0,0x87,0x0e,0,0xfe}, 5);
    assert(!host_tx[1][0x0015].count && !host_tx[2][0x000e].count);
    /* A stale READY candidate may never survive loss of HR or trusted skin. */
    snapshot(3719, 3418, 0, 1);
    rider_serve_peers(0);
    bytes(1, 0x000e, no_hr, sizeof(no_hr));
    read_core(1, no_hr, sizeof(no_hr));
    snapshot(3719, 0x7fff, 0, 1);
    rider_serve_peers(0);
    bytes(1, 0x000e, neither, sizeof(neither));
    read_core(1, neither, sizeof(neither));
}
static void retry(void)
{
    setup();
    snapshot(3728, 3392, 95, 1);
    assert(!subscribe(1, 0x000f, 1) && !subscribe(2, 0x000f, 1));
    host_space[1] = 0;
    rider_serve_peers(0);
    assert(!host_tx[1][0x000e].attempts && host_tx[2][0x000e].count == 1);
    snapshot(3728, 0x7fff, 94, 1);
    host_space[1] = 512;
    host_return[1][0x000e] = GATT_CMD_RET_BUSY;
    rider_serve_peers(0);
    assert(host_tx[1][0x000e].attempts == 1 && !host_tx[1][0x000e].count);
    host_return[1][0x000e] = GATT_CMD_OPT_FAIL;
    rider_serve_peers(0);
    assert(host_tx[1][0x000e].attempts == 2 && !host_tx[1][0x000e].count);
    event(GATT_COMM_EVENT_CAN_SEND_NOW, 0, 0, NULL);
    bytes(1, 0x000e, missing, sizeof(missing));
    /* A timer also retries if the SDK suppresses CAN_SEND_NOW. */
    assert(!subscribe(1, 0x000f, 1));
    host_return[1][0x000e] = GATT_CMD_RET_BUSY;
    rider_serve_peers(0);
    snapshot(3719, 3418, 84, 1);
    rider_serve_peers(1);
    bytes(1, 0x000e, rewear, sizeof(rewear));
    /* Indication waiting for its own peer's confirmation must not block CORE. */
    assert(!subscribe(1, 0x0016, 2));
    rider_serve_peers(0);
    unsigned count = host_tx[1][0x0015].count;
    snapshot(3719, 0x7fff, 94, 1);
    rider_serve_peers(0);
    bytes(1, 0x000e, missing, sizeof(missing));
    assert(host_tx[1][0x0015].count == count);
    confirm(2, 0x0015);
    rider_serve_peers(0);
    assert(host_tx[1][0x0015].count == count);
    confirm(1, 0x0015);
    rider_serve_peers(0);
    bytes(1, 0x0015, (u8[]){0,0xff,0xff,0x7f,0}, 5);
    assert(host_tx[1][0x0015].count == count + 1);
}
static void control(void)
{
    setup();
    u8 first[] = {0x13, 95}, second[] = {0x13, 84};
    assert(write_value(1, 0x0011, first, 2) == 0xfd);
    assert(!subscribe(1, 0x0012, 2) && !subscribe(2, 0x0012, 2));
    assert(!write_value(1, 0x0011, first, 2));
    assert(!host_tx[1][0x0011].count); /* ATT response precedes indication. */
    assert(write_value(1, 0x0011, second, 2) == 0xfe);
    host_return[1][0x0011] = GATT_CMD_RET_BUSY;
    rider_serve_peers(0);
    assert(!host_tx[1][0x0011].count);
    rider_serve_peers(0);
    bytes(1, 0x0011, (u8[]){0x80,0x13,1}, 3);
    assert(write_value(1, 0x0011, second, 2) == 0xfe);
    confirm(2, 0x0011);
    assert(write_value(1, 0x0011, second, 2) == 0xfe);
    confirm(1, 0x0015);
    assert(write_value(1, 0x0011, second, 2) == 0xfe);
    confirm(1, 0x0011);
    assert(!write_value(2, 0x0011, second, 2));
    rider_serve_peers(0);
    bytes(2, 0x0011, (u8[]){0x80,0x13,4}, 3);
    confirm(2, 0x0011);
    rider_heart_rate_t hr;
    rider_heart_rate_get(&hr);
    assert(hr.bpm == 95 && hr.state == RIDER_HR_FRESH);
    u8 invalid[] = {0x13, 0};
    assert(!write_value(1, 0x0011, invalid, 2));
    rider_serve_peers(0);
    bytes(1, 0x0011, (u8[]){0x80,0x13,3}, 3);
    confirm(1, 0x0011);
    disconnect_peer(2);
    rider_heart_rate_get(&hr);
    assert(hr.bpm == 95 && hr.state == RIDER_HR_FRESH);
    host_now += 10000;
    rider_heart_rate_get(&hr);
    assert(hr.state == RIDER_HR_FRESH);
    ++host_now;
    rider_heart_rate_get(&hr);
    assert(hr.state == RIDER_HR_STALE && hr.timeout_count == 1);
    rider_heart_rate_get(&hr);
    assert(hr.timeout_count == 1);
    connect_peer(2);
    assert(!subscribe(2, 0x0012, 2));
    assert(!write_value(2, 0x0011, second, 2));
    rider_serve_peers(0);
    bytes(2, 0x0011, (u8[]){0x80,0x13,1}, 3);
    u8 timeout[] = {0, 0, 1};
    event(GATT_COMM_EVENT_SERVER_INDICATION_COMPLETE, 2, 0x0011, timeout);
    assert(host_disconnects[2] == 1 && !host_disconnects[1]);
    disconnect_peer(2);
    rider_heart_rate_get(&hr);
    assert(hr.state == RIDER_HR_UNAVAILABLE);
}
static void reconnect(void)
{
    setup();
    u8 value[] = {1,0};
    assert(subscribe(1, 0x000f, 2) == 0x13);
    assert(subscribe(1, 0x0012, 1) == 0x13);
    assert(subscribe(1, 0x0016, 1) == 0x13);
    assert(write_value(1, 0x000f, value, 1) == 0x0d);
    assert(rider_att_write_callback(1, 0x000f, 0, 1, value, 2) == 7);
    assert(rider_att_write_callback(1, 0x000f, 1, 0, value, 2) == 6);
    assert(write_value(1, 0x000e, value, 2) == 3);
    assert(write_value(0, 0x000f, value, 2) == 0x0e);
    assert(!subscribe(1, 0x000f, 1) && !subscribe(2, 0x0016, 2));
    snapshot(3728, 3392, 95, 1);
    rider_serve_peers(0);
    assert(host_tx[1][0x000e].count == 1 && host_tx[2][0x0015].count == 1);
    u8 read[2];
    assert(rider_att_read_callback(1, 0x000f, 0, read, 2) == 2 && read[0] == 1);
    assert(rider_att_read_callback(2, 0x000f, 0, read, 2) == 2 && read[0] == 0);
    assert(!subscribe(1, 0x000f, 0));
    for (unsigned i = 0; i < 10; ++i) rider_serve_peers(1);
    assert(host_tx[1][0x000e].count == 1);
    disconnect_peer(1);
    connect_peer(1);
    for (unsigned i = 0; i < 10; ++i) rider_serve_peers(1);
    assert(host_tx[1][0x000e].count == 1);
    assert(!subscribe(1, 0x000f, 1));
    rider_serve_peers(0);
    assert(host_tx[1][0x000e].count == 2);
    disconnect_peer(2); /* Outstanding old indication cannot survive reuse. */
    connect_peer(2);
    assert(!subscribe(2, 0x0016, 2));
    rider_serve_peers(0);
    assert(host_tx[2][0x0015].count == 2);
    disconnect_peer(1);
    disconnect_peer(2);
    assert(!host_timers);
    rider_core_temp_gatt_exit();
}

static void control_busy(void)
{
    setup();
    snapshot(3728, 3392, 95, 1);
    assert(!subscribe(1, 0x000f, 1) && !subscribe(2, 0x000f, 1));
    assert(!subscribe(1, 0x0012, 2) && !subscribe(1, 0x0016, 2));
    rider_serve_peers(0);
    assert(host_tx[1][0x0015].count == 1);
    confirm(1, 0x0015);
    u8 hr[] = {0x13, 95};
    assert(!write_value(1, 0x0011, hr, 2));
    host_return[1][0x0011] = GATT_CMD_RET_BUSY;
    snapshot(3728, 0x7fff, 94, 1);
    rider_serve_peers(0);
    /* A CP-specific stack failure cannot defer CORE withdrawal. The pending
     * CP response still has priority over starting a new HTS indication. */
    bytes(1, 0x000e, missing, sizeof(missing));
    bytes(2, 0x000e, missing, sizeof(missing));
    assert(host_tx[1][0x000e].count == 2 && !host_tx[1][0x0011].count);
    assert(host_tx[2][0x000e].count == 2 && host_tx[1][0x0015].count == 1);
    rider_serve_peers(0);
    bytes(1, 0x0011, (u8[]){0x80,0x13,1}, 3);
    assert(host_tx[1][0x0015].count == 1);
    confirm(1, 0x0011);
    rider_serve_peers(0);
    bytes(1, 0x0015, (u8[]){0,0xff,0xff,0x7f,0}, 5);
    assert(host_tx[1][0x0015].count == 2);
}

#if RIDER_LINK_TRACE_ENABLE
static u8 record[35]; /* 2141 v2 */
static int trace_command(u16 peer, u8 cmd)
{
    return write_value(peer, 0x0036, &cmd, 1);
}
static void poll_trace(u16 peer, u8 kind)
{
    assert(rider_att_read_callback(peer, 0x0036, 0, NULL, 0) == sizeof(record));
    assert(rider_att_read_callback(peer, 0x0036, 0, record, sizeof(record)) == sizeof(record));
    assert(record[0] == (0x20 | kind));
    if (!kind) assert(!memcmp(record + 1, (u8[34]){0}, 34));
}
static void privacy(void)
{
    setup();
    assert(trace_command(2, 1) == 3); /* Default MTU cannot read an atomic record. */
    event(GATT_COMM_EVENT_MTU_EXCHANGE_COMPLETE, 2, 36, NULL);
    assert(trace_command(2, 1) == 3);
    event(GATT_COMM_EVENT_MTU_EXCHANGE_COMPLETE, 2, 37, NULL);
    charge = RIDER_CHARGE_ACTIVE;
    assert(trace_command(2, 1) == 3);
    charge = RIDER_CHARGE_UNPLUGGED;
    assert(trace_command(2, 7) == 0x13);
    host_now = UINT32_MAX - 500;
    host_keys = UINT32_MAX;
    assert(!trace_command(2, 1));
    assert(trace_command(1, 0) == 3 && trace_command(2, 1) == 3);
    ++host_keys;
    poll_trace(2, 1);
    host_now += 30000;
    ++host_keys;
    poll_trace(2, 0);
    assert(!trace_command(2, 1));
    host_keys += 2;
    poll_trace(2, 3);
    assert(!subscribe(1, 0x000f, 1));
    poll_trace(1, 0);
    host_now += 5000;
    poll_trace(2, 0);
    assert(!trace_command(2, 1));
    host_keys += 2;
    poll_trace(2, 3);
    for (int i = 1; i < 300; ++i) {
        host_now += 4000;
        poll_trace(2, 2);
    }
    host_now += 4000;
    poll_trace(2, 0); /* Polling cannot extend the absolute lifetime. */
    assert(!trace_command(2, 1));
    assert(!write_value(1, 0x0030, (u8[]){1}, 1));
    host_keys += 2;
    poll_trace(2, 0);
    assert(trace_command(2, 1) == 3);
    assert(!write_value(1, 0x0030, (u8[]){3}, 1));
    assert(!trace_command(2, 1));
    host_keys += 2;
    poll_trace(2, 3);
    charge = RIDER_CHARGE_FULL;
    rider_serve_peers(1);
    charge = RIDER_CHARGE_UNPLUGGED;
    poll_trace(2, 0);
    assert(!trace_command(2, 1));
    host_keys += 2;
    poll_trace(2, 3);
    disconnect_peer(2);
    connect_peer(2);
    poll_trace(2, 0);
}

static void trace_events(void)
{
    setup();
    assert(!subscribe(1, 0x000f, 1));
    event(GATT_COMM_EVENT_MTU_EXCHANGE_COMPLETE, 2, 185, NULL);
    assert(!trace_command(2, 1));
    host_keys += 2;
    poll_trace(2, 3);
    assert(record[1] == 1 && record[3] == 1 && little_endian_read_16(record, 4) == 1);
    assert(subscribe(1, 0x0016, 1) == 0x13);
    poll_trace(2, 5);
    assert(record[1] == 1 && record[2] == 0x16 && record[16] == 0x13);
    assert(!subscribe(1, 0x0012, 2));
    poll_trace(2, 5);
    assert(record[1] == 3 && record[2] == 0x12 && record[18] == 2 && record[19] == 2);
    assert(!write_value(1, 0x0011, (u8[]){0x13, 95}, 2));
    poll_trace(2, 10);
    assert(record[2] == 0x11 && record[19] == 0x13 && record[20] == 95);
    rider_serve_peers(0);
    poll_trace(2, 7);
    assert(record[2] == 0x11 && !memcmp(record + 19, (u8[]){0x80,0x13,1}, 3));
    poll_trace(2, 7);
    assert(record[2] == 0x0e && record[18] == sizeof(warming));
    bytes(1, 14, record + 19, record[18]);
    confirm(1, 0x11);
    poll_trace(2, 9);
    assert(record[2] == 0x11 && !record[16]);
    host_snapshot.sequence = 6151;
    host_now = 0x12345677;
    snapshot(3728, 3392, 95, 1);
    /* Restart after the clock jump. Probes, short reads and the observer's
     * own 2101 traffic must never create or consume a trace event. */
    poll_trace(2, 0);
    assert(!trace_command(2, 1));
    host_keys += 2;
    poll_trace(2, 3);
    read_core(2, ready, sizeof(ready));
    read_core(1, ready, sizeof(ready));
    assert(!rider_att_read_callback(2, 0x36, 1, record, sizeof(record)));
    assert(!rider_att_read_callback(2, 0x36, 0, record, sizeof(record) - 1));
    poll_trace(2, 6);
    u8 expected[35] = {0x26,3,14,1,1,0,2,0,0x78,0x56,0x34,0x12,
                       0x08,0x18,0,0,0,0,sizeof(ready)};
    memcpy(expected + 19, ready, sizeof(ready));
    assert(!memcmp(record, expected, sizeof(expected)));
    poll_trace(2, 6);
    assert(record[18] == 0x22 && !memcmp(record + 19, ready + 2, 2));
    poll_trace(2, 6);
    assert((record[18] >> 4) == sizeof(ready) - 1 && (record[18] & 15) == 1);
    assert(record[19] == ready[sizeof(ready) - 1]);
    poll_trace(2, 2);
    host_space[1] = sizeof(ready) - 1;
    rider_serve_peers(0);
    poll_trace(2, 8);
    assert(record[29] == 1 && !record[31] && record[18] == sizeof(ready));
    assert(!memcmp(record + 19, ready, sizeof(ready)));
    host_space[1] = sizeof(ready);
    host_return[1][14] = GATT_CMD_RET_BUSY;
    rider_serve_peers(0);
    poll_trace(2, 7);
    assert((int16_t)little_endian_read_16(record, 16) == -100 && record[31] == 1);
    assert(record[18] == sizeof(ready) && !memcmp(record + 19, ready, sizeof(ready)));
    snapshot(3728, 0x7fff, 94, 1);
    rider_serve_peers(0);
    poll_trace(2, 7);
    assert(!record[16] && record[18] == sizeof(missing) && record[29] == 1 && record[31] == 1);
    assert(!memcmp(record + 19, missing, sizeof(missing)));
    assert(!memcmp(record + 19 + sizeof(missing), (u8[10]){0}, 10 - sizeof(missing)));
    disconnect_peer(1);
    connect_peer(1);
    poll_trace(2, 4);
    poll_trace(2, 3);
    assert(!record[1] && record[3] == 2 && !record[29] && !record[31]);
    assert(!subscribe(1, 0x0016, 2));
    poll_trace(2, 5);
    assert(record[1] == 4);
    snapshot(3719, 3418, 84, 1);
    rider_serve_peers(0);
    poll_trace(2, 7);
    assert(record[2] == 0x15 && !memcmp(record + 19, (u8[]){0,0x87,14,0,0xfe}, 5));
    confirm(1, 0x15);
    poll_trace(2, 9);
    assert(record[2] == 0x15);
    u16 number = little_endian_read_16(record, 6);
    for (int i = 0; i < 15; ++i) assert(!subscribe(1, 0x000f, i & 1));
    poll_trace(2, 5);
    assert(little_endian_read_16(record, 6) == number + 4);
    for (int i = 0; i < 11; ++i) poll_trace(2, 5);
    assert(little_endian_read_16(record, 33) == 3);
    /* Unrepresentable events leave visible gaps, never a shortened payload. */
    number = little_endian_read_16(record, 6);
    rider_trace_event(1, TRACE_READ, 14, 0, 0, 0, (u8[11]){0}, 11);
    rider_trace_event(1, TRACE_READ, 14, 0, 0, 0, NULL, 1);
    rider_trace_event(1, TRACE_READ, 14, 0, 0, 16, ready, 1);
    poll_trace(2, 2);
    assert(little_endian_read_16(record, 6) == number + 3);
    assert(little_endian_read_16(record, 33) == 6);
    assert(!trace_command(2, 0));
    poll_trace(2, 0);
}

/* Offline v2 decoder fixture only. The simulated 10-byte packet never enters
 * the temperature encoder or a radio. Exercise both bytes of every counter. */
static void trace10(void)
{
    const u8 packet[] = {0x37,0x7b,0x0e,0xb2,0x0d,0,0,0x23,0x51,0xff};
    setup();
    assert(!subscribe(1, 0x000f, 1));
    event(GATT_COMM_EVENT_MTU_EXCHANGE_COMPLETE, 2, 37, NULL);
    assert(!trace_command(2, 1));
    host_keys += 2;
    poll_trace(2, 3);
    for (unsigned i = 0; i < 257; ++i) {
        rider_trace_event(1, TRACE_BLOCKED, 14, GATT_CMD_RET_BUSY, 0, 0, packet, sizeof(packet));
    }
    for (unsigned i = 0; i < 258; ++i) {
        rider_trace_event(1, TRACE_TX, 14, GATT_CMD_OPT_FAIL, 0x12345678, 0, packet, sizeof(packet));
    }
    for (unsigned i = 0; i < 12; ++i) {
        poll_trace(2, 7);
        assert(record[18] == 10 && !memcmp(record + 19, packet, 10));
    }
    assert((int16_t)little_endian_read_16(record, 16) == -98);
    assert(little_endian_read_16(record, 6) == 516);
    assert(little_endian_read_16(record, 29) == 257);
    assert(little_endian_read_16(record, 31) == 258);
    assert(little_endian_read_16(record, 33) == 503);
    for (unsigned i = 0; i < sizeof(record); ++i) printf("%02X", record[i]);
    puts("");
}
#endif

int main(int argc, char **argv)
{
    assert(argc == 2);
    if (!strcmp(argv[1], "profile")) {
        fwrite(rider_core_temp_profile_data, 1, sizeof(rider_core_temp_profile_data), stdout);
        return 0;
    }
#if RIDER_LINK_TRACE_ENABLE
    if (!strcmp(argv[1], "trace10")) {
        trace10();
        return 0;
    }
    if (!strcmp(argv[1], "privacy")) privacy();
    else if (!strcmp(argv[1], "trace")) trace_events();
    else
#endif
    if (!strcmp(argv[1], "wire")) wire();
    else if (!strcmp(argv[1], "retry")) retry();
    else if (!strcmp(argv[1], "control")) control();
    else if (!strcmp(argv[1], "reconnect")) reconnect();
    else if (!strcmp(argv[1], "control_busy")) control_busy();
    else assert(0);
    printf("rider_gatt %s: OK\n", argv[1]);
    return 0;
}
