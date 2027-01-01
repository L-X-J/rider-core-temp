#include "system/includes.h"
#include "app_config.h"
#include "rider_link_trace.h"

#if RIDER_LINK_TRACE_ENABLE
#include "rider_board_power.h"
#include "rider_history.h"
#include "rider_power_key.h"

#if CONFIG_BT_GATT_SERVER_NUM != 2
#error "Link trace requires exactly one observer and one other link"
#endif

/* v2 keeps the 19-byte header, then the full payload and three LE counters. */
enum {
    PAYLOAD = 19, COUNTERS = PAYLOAD + RIDER_TRACE_PAYLOAD_MAX,
    FRAME = COUNTERS + 6, CAPACITY = 12, VERSION = 0x20
};

/* No flash, recorder timer or extra notifications. Keep only a short burst
 * between polls. Never collect anything before local confirmation. */
static struct {
    uint32_t opened, last_read, keys;
    uint16_t owner, other, number, blocked, failed, dropped;
    uint8_t active, generation, ccc, head, count;
    uint8_t queue[CAPACITY][FRAME];
} trace;

void rider_trace_reset(void)
{
    memset(&trace, 0, sizeof(trace));
}

void rider_trace_expire(void)
{
    if (trace.owner) {
        uint32_t now = sys_timer_get_ms();
        if (rider_board_charge_state() != RIDER_CHARGE_UNPLUGGED ||
            now - trace.opened >= (trace.active ? 1200000u : 30000u) ||
            (trace.active && now - trace.last_read >= 5000u)) {
            rider_trace_reset();
        }
    }
}

int rider_trace_write(uint16_t peer, uint16_t mtu, const uint8_t *cmd, uint16_t len)
{
    if (!cmd || len != 1) {
        return 0x0d;
    }
    rider_trace_expire();
    if (!peer || (trace.owner && peer != trace.owner)) {
        return 0x03;
    }
    if (*cmd == 0) {
        rider_trace_reset();
        return 0;
    }
    if (*cmd != 1) {
        return 0x13;
    }
    uint32_t now = sys_timer_get_ms();
    /* Single complete Read Response, leaving one byte below MTU-1. */
    if (mtu < FRAME + 2 || trace.owner || rider_history_active(now) ||
        rider_board_charge_state() != RIDER_CHARGE_UNPLUGGED) {
        return 0x03;
    }
    trace.owner = peer;
    trace.opened = now;
    trace.keys = rider_power_key_short_count();
    return 0;
}

static void put16(uint8_t *p, uint16_t value)
{
    p[0] = value;
    p[1] = value >> 8;
}

static void put32(uint8_t *p, uint32_t value)
{
    put16(p, value);
    put16(p + 2, value >> 16);
}

static void increment(uint16_t *counter)
{
    if (*counter != UINT16_MAX) {
        ++*counter;
    }
}

static void header(uint8_t *p, enum rider_trace_kind kind)
{
    memset(p, 0, FRAME);
    p[0] = VERSION | kind;
    p[1] = trace.ccc;
    p[3] = trace.generation;
    put16(p + 4, trace.other);
    put16(p + 6, trace.number);
    put32(p + 8, sys_timer_get_ms());
    put16(p + COUNTERS, trace.blocked);
    put16(p + COUNTERS + 2, trace.failed);
    put16(p + COUNTERS + 4, trace.dropped);
}

void rider_trace_event(uint16_t peer, enum rider_trace_kind kind, uint8_t attr,
                       int result, uint32_t sequence, uint8_t offset,
                       const uint8_t *value, uint16_t len)
{
    if (!peer || peer != trace.other) {
        return;
    }
    rider_trace_expire();
    if (!trace.active) {
        return;
    }
    if (kind == TRACE_BLOCKED) {
        increment(&trace.blocked);
    } else if (kind == TRACE_TX && result) {
        increment(&trace.failed);
    }
    ++trace.number;
    if (len > RIDER_TRACE_PAYLOAD_MAX || (len && !value) || offset > 15) {
        /* Leave an observable gap instead of reporting a truncated packet. */
        increment(&trace.dropped);
        return;
    }
    if (trace.count == CAPACITY) {
        trace.head = (trace.head + 1) % CAPACITY;
        --trace.count;
        increment(&trace.dropped);
    }
    uint8_t *p = trace.queue[(trace.head + trace.count) % CAPACITY];
    ++trace.count;
    header(p, kind);
    p[2] = attr;
    put32(p + 12, sequence);
    put16(p + 16, result);
    p[18] = (offset << 4) | len;
    if (len) {
        memcpy(p + PAYLOAD, value, len);
    }
}

void rider_trace_link(uint16_t peer, uint8_t ccc)
{
    if (trace.active && peer && peer != trace.owner) {
        trace.other = peer;
        ++trace.generation;
        trace.blocked = trace.failed = 0;
        trace.ccc = ccc;
        rider_trace_event(peer, TRACE_LINK, 0, 0, 0, 0, NULL, 0);
    }
}

void rider_trace_down(uint16_t peer, uint8_t reason)
{
    if (peer == trace.owner) {
        rider_trace_reset();
    } else if (peer == trace.other) {
        rider_trace_event(peer, TRACE_DOWN, 0, reason, 0, 0, NULL, 0);
        trace.other = 0;
        trace.ccc = 0;
    }
}

void rider_trace_ccc(uint16_t peer, uint8_t ccc, uint8_t attr, int result, const uint8_t *value)
{
    if (peer == trace.other) {
        trace.ccc = ccc;
        rider_trace_event(peer, TRACE_CCC, attr, result, 0, 0, value, 2);
    }
}

uint16_t rider_trace_read(uint16_t peer, uint16_t other, uint8_t ccc,
                          uint16_t offset, uint8_t *out, uint16_t size)
{
    if (offset) {
        return 0;
    }
    if (!out) {
        return FRAME; /* A length probe cannot confirm, renew or dequeue. */
    }
    if (size < FRAME) {
        return 0;
    }
    rider_trace_expire();
    if (!peer || peer != trace.owner) {
        memset(out, 0, FRAME);
        out[0] = VERSION | TRACE_LOCKED;
        return FRAME;
    }
    trace.last_read = sys_timer_get_ms();
    if (!trace.active) {
        if (rider_power_key_short_count() - trace.keys < 2u) {
            header(out, TRACE_WAIT);
            return FRAME;
        }
        trace.active = 1;
        trace.opened = trace.last_read;
        rider_trace_link(other, ccc);
    }
    if (!trace.count) {
        header(out, TRACE_IDLE);
    } else {
        memcpy(out, trace.queue[trace.head], FRAME);
        trace.head = (trace.head + 1) % CAPACITY;
        --trace.count;
    }
    return FRAME;
}
#endif
