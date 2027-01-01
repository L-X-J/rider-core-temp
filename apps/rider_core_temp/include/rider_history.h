#ifndef RIDER_HISTORY_H
#define RIDER_HISTORY_H

#include <stdint.h>

/* ATT callbacks and disconnects serialize on the BT task. */
int rider_history_write(uint16_t peer, const uint8_t *command, uint16_t len,
                        uint32_t now_ms, uint32_t short_count, uint16_t mtu);
uint16_t rider_history_read(uint16_t peer, uint16_t offset, uint8_t *out,
                            uint16_t size, uint32_t now_ms, uint32_t short_count);
void rider_history_close(uint16_t peer);
int rider_history_active(uint32_t now_ms);

#endif
