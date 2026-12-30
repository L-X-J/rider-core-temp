#ifndef RIDER_LOG_H
#define RIDER_LOG_H

#include <stdint.h>

#define RIDER_LOG_RECORD_SIZE 5u
#define RIDER_LOG_INTERVAL_S 5u
#define RIDER_LOG_SECTOR_SIZE 4096u
#define RIDER_LOG_SECTORS 16u
#define RIDER_LOG_BYTES (RIDER_LOG_SECTORS * RIDER_LOG_SECTOR_SIZE)
#define RIDER_LOG_ANCHOR 0x7fu

void rider_log_start(void);
void rider_log_tick(void);
void rider_log_stop(void);

/* Absolute slot numbers include time anchors. Readers must abandon a snapshot
 * if a sector that they have not fetched yet has been recycled. */
int rider_log_snapshot(uint32_t *first, uint16_t *count);
int rider_log_read(uint32_t first, uint16_t count, uint8_t *out);

#endif
