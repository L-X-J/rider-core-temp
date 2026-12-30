#ifndef RIDER_LOG_H
#define RIDER_LOG_H

#include <stdint.h>

#define RIDER_LOG_LEGACY_SIZE 5u
#define RIDER_LOG_RECORD_SIZE 20u /* Wire payload. LOG2 adds a flash CRC. */
#define RIDER_LOG_INTERVAL_S 5u
#define RIDER_LOG_SECTOR_SIZE 4096u
#define RIDER_LOG_SECTORS 16u
#define RIDER_LOG_BYTES (RIDER_LOG_SECTORS * RIDER_LOG_SECTOR_SIZE)
#define RIDER_LOG_ANCHOR 0x7fu

void rider_log_start(void);
void rider_log_tick(void);
void rider_log_stop(void);

/* Absolute slot numbers include time anchors. LOG1 is a read-only prefix,
 * followed by LOG2. No page (or application-level fragment) crosses formats. */
int rider_log_snapshot(uint32_t *first, uint16_t *count, uint16_t *legacy);
int rider_log_read(uint32_t first, uint16_t count, unsigned width, uint8_t *out);
uint16_t rider_log_crc16(const uint8_t *data, unsigned len);

#endif
