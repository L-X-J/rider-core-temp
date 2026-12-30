#include <string.h>
#include "rider_log_store.h"
#include "rider_log_flash.h"

/* Little-endian header and one commit bit per slot. LOG1 is never appended
 * to, even if the last sector has free space. LOG2 stores a CRC per slot. */
#define LOG1_MAGIC 0x31474f4cu
#define LOG2_MAGIC 0x32474f4cu
#define LEGACY_OFFSET (16u + (RIDER_LOG_LEGACY_SLOTS + 7) / 8)
#define DATA_OFFSET (16u + (RIDER_LOG_SLOTS + 7) / 8)
#define FLASH_STRIDE (RIDER_LOG_RECORD_SIZE + 2u)
#if LEGACY_OFFSET + RIDER_LOG_LEGACY_SLOTS * RIDER_LOG_LEGACY_SIZE != RIDER_LOG_SECTOR_SIZE || \
    DATA_OFFSET + RIDER_LOG_SLOTS * FLASH_STRIDE > RIDER_LOG_SECTOR_SIZE
#error "Invalid RLOG sector layout"
#endif

uint16_t rider_log_crc16(const uint8_t *p, unsigned n)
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

void rider_log_pack(uint8_t out[5], int16_t skin, int16_t core, uint8_t bpm,
                    uint8_t battery, uint8_t charge, uint8_t key)
{
    /* All-ones temperature codes mean unavailable. Never clamp invalid data
     * into the valid range. A sample cannot have the anchor's high nibble. */
    uint32_t s = skin >= 2500 && skin <= 4546 ? skin - 2500 : 2047;
    uint32_t c = core >= 3200 && core <= 4222 ? core - 3200 : 1023;
    uint32_t low = s | (c << 11) | ((uint32_t)bpm << 21) | ((uint32_t)battery << 29);

    out[0] = (uint8_t)low;
    out[1] = (uint8_t)(low >> 8);
    out[2] = (uint8_t)(low >> 16);
    out[3] = (uint8_t)(low >> 24);
    out[4] = (battery >> 3) | (charge << 4) | (!!key << 7);
}

static int blank(const uint8_t *p, unsigned n)
{
    while (n--) {
        if (*p++ != 0xff) {
            return 0;
        }
    }
    return 1;
}

static int verified_write(uint32_t offset, const void *src, unsigned n)
{
    uint8_t check[FLASH_STRIDE];
    return n <= sizeof(check) && rider_log_flash_write(offset, src, n) &&
           rider_log_flash_read(offset, check, n) && !memcmp(check, src, n);
}

static unsigned previous(unsigned sector)
{
    return (sector + RIDER_LOG_SECTORS - 1) % RIDER_LOG_SECTORS;
}

/* Keep the scan scratch space out of the Bluetooth startup event frame. */
__attribute__((noinline)) int rider_store_mount(rider_log_store_t *store)
{
    uint32_t first[RIDER_LOG_SECTORS];
    uint8_t map[16];
    uint32_t header[4];
    unsigned i, j, current;
    int found = 0;

    memset(store, 0, sizeof(*store));
    store->head = RIDER_LOG_SECTORS - 1;
    store->rotate = 1;
    for (i = 0; i < RIDER_LOG_SECTORS; ++i) {
        uint32_t base = i * RIDER_LOG_SECTOR_SIZE;
        if (!rider_log_flash_read(base, header, sizeof(header))) {
            return 0;
        }
        if (blank((const uint8_t *)header, sizeof(header))) {
            continue;
        }
        if ((header[0] != LOG1_MAGIC && header[0] != LOG2_MAGIC) ||
            header[0] != ~header[1] || header[2] != ~header[3]) {
            /* Only an interrupted LOG2 header program on an untouched map
             * can be ignored. Never initialize an unknown log version. */
            if ((header[0] == UINT32_MAX ||
                 ((header[0] & LOG2_MAGIC) == LOG2_MAGIC && header[1] == ~LOG2_MAGIC)) &&
                (header[1] & ~LOG2_MAGIC) == ~LOG2_MAGIC &&
                (header[2] | header[3]) == UINT32_MAX &&
                rider_log_flash_read(base + sizeof(header), map, 1) && map[0] == 0xff) {
                continue;
            }
            return 0;
        }
        store->is_legacy[i] = header[0] == LOG1_MAGIC;
        unsigned slots = store->is_legacy[i] ? RIDER_LOG_LEGACY_SLOTS : RIDER_LOG_SLOTS;
        /* Only a consecutive committed prefix can be exposed. A torn erase
         * must not resurrect any slots after the first uncommitted one. */
        for (j = 0; j < slots; ++j) {
            unsigned byte = j / 8;
            if (!(j % (8 * sizeof(map))) &&
                !rider_log_flash_read(base + sizeof(header) + byte, map, sizeof(map))) {
                return 0;
            }
            if (map[byte % sizeof(map)] & (1u << (j % 8))) {
                break;
            }
        }
        if (!j) {
            continue;
        }
        first[i] = header[2];
        store->used[i] = j;
        if (!found || (int32_t)(first[i] - first[store->head]) > 0) {
            store->head = i;
            found = 1;
        }
    }
    if (!found) {
        return 1;
    }
    current = store->head;
    store->next = first[current] + store->used[current];
    for (i = 0; i < RIDER_LOG_SECTORS; ++i) {
        if (!store->used[current] ||
            first[current] + store->used[current] != store->next - store->count) {
            break;
        }
        if (store->is_legacy[current]) {
            store->legacy += store->used[current];
        } else if (store->legacy) {
            return 0; /* Unsupported order after a downgrade. */
        }
        store->count += store->used[current];
        current = previous(current);
    }
    /* Discard stale sectors outside the chain before accounting for wrap. */
    for (; i < RIDER_LOG_SECTORS; ++i) {
        store->used[current] = 0;
        current = previous(current);
    }
    if (!store->is_legacy[store->head] && store->used[store->head] < RIDER_LOG_SLOTS) {
        uint8_t tail[FLASH_STRIDE];
        uint32_t addr = store->head * RIDER_LOG_SECTOR_SIZE + DATA_OFFSET +
                        store->used[store->head] * FLASH_STRIDE;
        if (!rider_log_flash_read(addr, tail, sizeof(tail))) {
            return 0;
        }
        /* A reset between data and commit leaves an unrewritable slot. */
        store->rotate = !blank(tail, sizeof(tail));
    }
    return 1;
}

static int advance_sector(rider_log_store_t *store)
{
    unsigned i = (store->head + 1) % RIDER_LOG_SECTORS;
    uint32_t base = i * RIDER_LOG_SECTOR_SIZE;
    uint32_t header[4] = {LOG2_MAGIC, ~LOG2_MAGIC, store->next, ~store->next};
    uint8_t check[64];

    if (!rider_log_flash_erase(base)) {
        return 0;
    }
    /* SDK SFC reports the requested length even on some device errors. */
    for (unsigned pos = 0; pos < RIDER_LOG_SECTOR_SIZE; pos += sizeof(check)) {
        if (!rider_log_flash_read(base + pos, check, sizeof(check)) ||
            !blank(check, sizeof(check))) {
            return 0;
        }
    }
    /* Program magic last. A reset during the header leaves either no magic
     * or a partial magic paired with a verified LOG2 complement. */
    if (!verified_write(base + 4, header + 1, sizeof(header) - 4) ||
        !verified_write(base, header, 4)) {
        return 0;
    }
    if (store->is_legacy[i]) {
        store->legacy -= store->used[i];
        store->is_legacy[i] = 0;
    }
    store->count -= store->used[i];
    store->used[i] = 0;
    store->head = i;
    store->rotate = 0;
    return 1;
}

/* A failed program invalidates the RAM cursor. Remount before any further IO. */
int rider_store_append(rider_log_store_t *store, const uint8_t record[RIDER_LOG_RECORD_SIZE])
{
    if (store->rotate && !advance_sector(store)) {
        return 0;
    }
    unsigned slot = store->used[store->head];
    uint32_t base = store->head * RIDER_LOG_SECTOR_SIZE;
    uint8_t commit = (uint8_t)(0xffu << ((slot % 8) + 1));
    uint8_t row[FLASH_STRIDE];
    uint16_t crc = rider_log_crc16(record, RIDER_LOG_RECORD_SIZE);
    memcpy(row, record, RIDER_LOG_RECORD_SIZE);
    row[RIDER_LOG_RECORD_SIZE] = crc;
    row[RIDER_LOG_RECORD_SIZE + 1] = crc >> 8;
    if (!verified_write(base + DATA_OFFSET + slot * FLASH_STRIDE, row, sizeof(row)) ||
        !verified_write(base + 16 + slot / 8, &commit, 1)) {
        return 0;
    }
    ++store->next;
    ++store->count;
    store->rotate = ++store->used[store->head] == RIDER_LOG_SLOTS;
    return 1;
}

int rider_store_read(const rider_log_store_t *store, uint32_t first,
                     uint16_t count, unsigned width, uint8_t *out)
{
    uint32_t behind = store->next - first;
    unsigned sector = store->head;
    if (!count || behind > store->count || count > behind) {
        return 0;
    }
    while (behind > store->used[sector]) {
        behind -= store->used[sector];
        sector = previous(sector);
    }
    while (count) {
        unsigned n = count < behind ? count : behind;
        unsigned slot = store->used[sector] - behind;
        uint32_t base = sector * RIDER_LOG_SECTOR_SIZE;
        if (!n || width != (store->is_legacy[sector] ? RIDER_LOG_LEGACY_SIZE :
                                                       RIDER_LOG_RECORD_SIZE)) {
            return 0;
        }
        if (store->is_legacy[sector]) {
            if (!rider_log_flash_read(base + LEGACY_OFFSET + slot * width, out, n * width)) {
                return 0;
            }
        } else {
            for (unsigned i = 0; i < n; ++i) {
                uint8_t row[FLASH_STRIDE];
                if (!rider_log_flash_read(base + DATA_OFFSET + (slot + i) * FLASH_STRIDE,
                                          row, sizeof(row)) ||
                    rider_log_crc16(row, width) !=
                        (uint16_t)(row[width] | ((uint16_t)row[width + 1] << 8))) {
                    return 0;
                }
                memcpy(out + i * width, row, width);
            }
        }
        count -= n;
        out += n * width;
        sector = (sector + 1) % RIDER_LOG_SECTORS;
        behind = store->used[sector];
    }
    return 1;
}
