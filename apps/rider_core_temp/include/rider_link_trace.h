#ifndef RIDER_LINK_TRACE_H
#define RIDER_LINK_TRACE_H

#include <stdint.h>

/* All calls run on the GATT task. Only the other peripheral link is observed. */
enum rider_trace_kind {
    TRACE_LOCKED, TRACE_WAIT, TRACE_IDLE, TRACE_LINK, TRACE_DOWN, TRACE_CCC,
    TRACE_READ, TRACE_TX, TRACE_BLOCKED, TRACE_CONFIRM, TRACE_CP_WRITE
};

#if RIDER_LINK_TRACE_ENABLE
#define RIDER_TRACE_PAYLOAD_MAX 10
void rider_trace_reset(void);
void rider_trace_expire(void);
int rider_trace_write(uint16_t peer, uint16_t mtu, const uint8_t *cmd, uint16_t len);
uint16_t rider_trace_read(uint16_t peer, uint16_t other, uint8_t ccc,
                          uint16_t offset, uint8_t *out, uint16_t size);
void rider_trace_link(uint16_t peer, uint8_t ccc);
void rider_trace_down(uint16_t peer, uint8_t reason);
void rider_trace_ccc(uint16_t peer, uint8_t ccc, uint8_t attr, int result, const uint8_t *value);
void rider_trace_event(uint16_t peer, enum rider_trace_kind kind, uint8_t attr,
                       int result, uint32_t sequence, uint8_t offset,
                       const uint8_t *value, uint16_t len);
#else
#define rider_trace_reset() ((void)0)
#define rider_trace_expire() ((void)0)
#define rider_trace_link(...) ((void)0)
#define rider_trace_down(...) ((void)0)
#define rider_trace_ccc(...) ((void)0)
#define rider_trace_event(...) ((void)0)
#endif

#endif
