#include <string.h>
#include "rider_history.h"
#include "rider_log.h"

enum {
    HISTORY_OPEN = 1, HISTORY_PAGE = 2, HISTORY_CLOSE = 3,
    HISTORY_READY = 0, HISTORY_WAIT_KEY = 1, HISTORY_UNAVAILABLE = 2,
    HISTORY_BUSY = 3, HISTORY_EXPIRED = 4, HISTORY_OVERWRITTEN = 5,
    HISTORY_FIRST_HALF = 4, HISTORY_SECOND_HALF = 5,
    HISTORY_PROTOCOL = 2, MAX_PAYLOAD = 235,
    HEADER_LEN = 8, CRC_LEN = 2,
};

/* Exactly one physical confirmation grants one peer a bounded snapshot.
 * Data is cached per request so Read Blob never resamples a moving ring. */
static struct {
    uint16_t owner;
    uint16_t count;
    uint16_t legacy;
    uint8_t budget;
    uint32_t first;
    uint32_t key_at_open;
    uint32_t opened;
    uint32_t last_page;
    uint8_t status;
    uint8_t len;
    uint8_t value[HEADER_LEN + MAX_PAYLOAD + CRC_LEN];
} transfer;

/* Leave one spare byte below ATT Read Response's MTU-1 so the client
 * never has to issue a Read Blob. At MTU 23, two 10-byte halves fit. */
static uint8_t payload_budget(uint16_t mtu)
{
    unsigned n = (mtu < 23 ? 23 : mtu) - 2 - HEADER_LEN - CRC_LEN;
    return n > MAX_PAYLOAD ? MAX_PAYLOAD : (uint8_t)n;
}

static uint8_t frame(uint8_t *p, uint8_t status, uint32_t first, uint16_t count,
                     unsigned data_len)
{
    p[0] = HISTORY_PROTOCOL;
    p[1] = status;
    p[2] = first;
    p[3] = first >> 8;
    p[4] = first >> 16;
    p[5] = first >> 24;
    p[6] = count;
    p[7] = count >> 8;
    unsigned n = HEADER_LEN + data_len;
    uint16_t crc = rider_log_crc16(p, n);
    p[n] = crc;
    p[n + 1] = crc >> 8;
    return n + CRC_LEN;
}

static void status_frame(uint8_t status)
{
    transfer.status = status;
    transfer.len = frame(transfer.value, status, 0, 0, 0);
}

void rider_history_close(uint16_t peer)
{
    if (transfer.owner == peer) {
        memset(&transfer, 0, sizeof(transfer));
    }
}

static void expire(uint32_t now)
{
    if (transfer.owner &&
        (now - transfer.opened >= 600000u ||
         now - transfer.last_page >= (transfer.status == HISTORY_WAIT_KEY ? 30000u : 15000u))) {
        rider_history_close(transfer.owner);
    }
}

/* A physical press must never grant both an export and a link trace. */
int rider_history_active(uint32_t now)
{
    expire(now);
    return transfer.owner != 0;
}

int rider_history_write(uint16_t peer, const uint8_t *cmd, uint16_t len,
                        uint32_t now, uint32_t keys, uint16_t mtu)
{
    if (!peer || !cmd || !len) {
        return 0x0d; /* Invalid Attribute Value Length */
    }
    expire(now);
    if (cmd[0] == HISTORY_CLOSE && len == 1) {
        rider_history_close(peer);
        return 0;
    }
    if (cmd[0] == HISTORY_OPEN && len == 1) {
        if (transfer.owner && transfer.owner != peer) {
            return 0; /* Non-owner reads only HISTORY_BUSY. */
        }
        transfer.owner = peer;
        transfer.budget = payload_budget(mtu);
        transfer.key_at_open = keys;
        transfer.opened = transfer.last_page = now;
        status_frame(HISTORY_WAIT_KEY);
        return 0;
    }
    int split = cmd[0] == HISTORY_FIRST_HALF || cmd[0] == HISTORY_SECOND_HALF;
    if ((!split && cmd[0] != HISTORY_PAGE) || len != 6 || !cmd[5]) {
        return 0x13; /* Value Not Allowed */
    }
    if (peer != transfer.owner || transfer.status != HISTORY_READY) {
        return 0x03; /* Write Not Permitted */
    }
    uint32_t first = cmd[1] | ((uint32_t)cmd[2] << 8) | ((uint32_t)cmd[3] << 16) |
                     ((uint32_t)cmd[4] << 24);
    uint32_t offset = first - transfer.first;
    if (offset >= transfer.count || cmd[5] > transfer.count - offset) {
        return 0x13;
    }
    unsigned width = offset < transfer.legacy ? RIDER_LOG_LEGACY_SIZE : RIDER_LOG_RECORD_SIZE;
    uint16_t count = cmd[5];
    unsigned n = width * count;
    if (offset < transfer.legacy && offset + count > transfer.legacy) {
        return 0x13;
    }
    if (split) {
        if (width != RIDER_LOG_RECORD_SIZE || count != 1) {
            return 0x13;
        }
        n = width / 2;
    }
    if (n > transfer.budget || n > payload_budget(mtu)) {
        return 0x13;
    }
    uint8_t *data = transfer.value + HEADER_LEN;
    if (!rider_log_read(first, count, width, data)) {
        status_frame(HISTORY_OVERWRITTEN);
        return 0;
    }
    if (split) {
        /* Bind position and half to the CRC. Re-reading an overwritten
         * second half fails the absolute slot check in the store. */
        if (cmd[0] == HISTORY_SECOND_HALF) {
            memcpy(data, data + n, n);
        }
        count |= (cmd[0] == HISTORY_FIRST_HALF ? 0x0100 : 0x0200);
    }
    transfer.last_page = now;
    transfer.len = frame(transfer.value, HISTORY_READY, first, count, n);
    return 0;
}

uint16_t rider_history_read(uint16_t peer, uint16_t offset, uint8_t *out,
                            uint16_t size, uint32_t now, uint32_t keys)
{
    uint8_t denied[HEADER_LEN + CRC_LEN];
    const uint8_t *value = transfer.value;
    unsigned n;
    expire(now);
    if (!peer || transfer.owner != peer) {
        value = denied;
        n = frame(denied, transfer.owner ? HISTORY_BUSY : HISTORY_EXPIRED, 0, 0, 0);
    } else {
        if (!offset && transfer.status == HISTORY_WAIT_KEY && keys != transfer.key_at_open) {
            transfer.last_page = now;
            if (!rider_log_snapshot(&transfer.first, &transfer.count, &transfer.legacy)) {
                status_frame(HISTORY_UNAVAILABLE);
            } else {
                transfer.status = HISTORY_READY;
                transfer.value[8] = transfer.legacy;
                transfer.value[9] = transfer.legacy >> 8;
                transfer.value[10] = transfer.budget;
                transfer.len = frame(transfer.value, HISTORY_READY, transfer.first,
                                     transfer.count, 3);
            }
        }
        n = transfer.len;
    }
    if (!out) {
        return n;
    }
    if (offset >= n) {
        return 0;
    }
    if (size > n - offset) {
        size = n - offset;
    }
    memcpy(out, value + offset, size);
    return size;
}
