#include <string.h>
#include "rider_history.h"
#include "rider_log.h"

enum {
    HISTORY_OPEN = 1, HISTORY_PAGE = 2, HISTORY_CLOSE = 3,
    HISTORY_READY = 0, HISTORY_WAIT_KEY = 1, HISTORY_UNAVAILABLE = 2,
    HISTORY_BUSY = 3, HISTORY_EXPIRED = 4, HISTORY_OVERWRITTEN = 5,
    HISTORY_MAX_RECORDS = 40,
    HEADER_LEN = 8, CRC_LEN = 2,
};

/* Exactly one physical confirmation grants one peer a bounded snapshot.
 * Data is cached per request so Read Blob never resamples a moving ring. */
static struct {
    uint16_t owner;
    uint16_t count;
    uint32_t first;
    uint32_t key_at_open;
    uint32_t opened;
    uint32_t last_page;
    uint8_t status;
    uint8_t len;
    uint8_t value[HEADER_LEN + HISTORY_MAX_RECORDS * RIDER_LOG_RECORD_SIZE + CRC_LEN];
} transfer;

static uint16_t crc16(const uint8_t *p, unsigned n)
{
    uint16_t crc = 0xffff;
    while (n--) {
        crc ^= (uint16_t)*p++ << 8;
        for (unsigned bit = 0; bit < 8; ++bit) {
            crc = (crc << 1) ^ ((crc & 0x8000) ? 0x1021 : 0);
        }
    }
    return crc;
}

static uint8_t frame(uint8_t *p, uint8_t status, uint32_t first, uint16_t count,
                     unsigned data_len)
{
    p[0] = 1;
    p[1] = status;
    p[2] = first;
    p[3] = first >> 8;
    p[4] = first >> 16;
    p[5] = first >> 24;
    p[6] = count;
    p[7] = count >> 8;
    unsigned n = HEADER_LEN + data_len;
    uint16_t crc = crc16(p, n);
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

int rider_history_write(uint16_t peer, const uint8_t *cmd, uint16_t len,
                        uint32_t now, uint32_t keys)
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
        transfer.key_at_open = keys;
        transfer.opened = transfer.last_page = now;
        status_frame(HISTORY_WAIT_KEY);
        return 0;
    }
    if (cmd[0] != HISTORY_PAGE || len != 6 || !cmd[5] || cmd[5] > HISTORY_MAX_RECORDS) {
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
    if (!rider_log_read(first, cmd[5], transfer.value + HEADER_LEN)) {
        status_frame(HISTORY_OVERWRITTEN);
        return 0;
    }
    transfer.last_page = now;
    transfer.len = frame(transfer.value, HISTORY_READY, first, cmd[5],
                         cmd[5] * RIDER_LOG_RECORD_SIZE);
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
            if (!rider_log_snapshot(&transfer.first, &transfer.count)) {
                status_frame(HISTORY_UNAVAILABLE);
            } else {
                transfer.status = HISTORY_READY;
                transfer.len = frame(transfer.value, HISTORY_READY, transfer.first,
                                     transfer.count, 0);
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
