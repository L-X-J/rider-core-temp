#ifndef RIDER_LOG_FLASH_H
#define RIDER_LOG_FLASH_H

#include <stdint.h>

/* Offsets are relative to the SDK-resolved RLOG partition. */
int rider_log_flash_open(void);
int rider_log_flash_read(uint32_t offset, void *dst, uint32_t len);
int rider_log_flash_write(uint32_t offset, const void *src, uint32_t len);
int rider_log_flash_erase(uint32_t offset);

#endif
