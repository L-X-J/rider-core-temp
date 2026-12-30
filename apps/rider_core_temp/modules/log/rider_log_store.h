#ifndef RIDER_LOG_STORE_H
#define RIDER_LOG_STORE_H

#include "rider_log.h"

#define RIDER_LOG_LEGACY_SLOTS 796u
#define RIDER_LOG_SLOTS 184u

typedef struct {
    uint32_t next;
    uint16_t count;
    uint16_t legacy;
    uint16_t used[RIDER_LOG_SECTORS];
    uint8_t is_legacy[RIDER_LOG_SECTORS];
    uint8_t head;
    uint8_t rotate;
} rider_log_store_t;

void rider_log_pack(uint8_t out[5], int16_t skin, int16_t core, uint8_t bpm,
                    uint8_t battery, uint8_t charge, uint8_t key);
int rider_store_mount(rider_log_store_t *store);
int rider_store_append(rider_log_store_t *store, const uint8_t record[RIDER_LOG_RECORD_SIZE]);
int rider_store_read(const rider_log_store_t *store, uint32_t first,
                     uint16_t count, unsigned width, uint8_t *out);

#endif
