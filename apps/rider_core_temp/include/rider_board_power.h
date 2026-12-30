#ifndef RIDER_BOARD_POWER_H
#define RIDER_BOARD_POWER_H

#include <stdint.h>

uint8_t rider_get_battery_level(void);

/** Return the current active-low Rider power-key state. */
uint8_t rider_board_power_key_pressed(void);

/** Return whether the most recent wakeup was caused by the Rider power key. */
uint8_t rider_board_power_key_wakeup(void);

/* Wire values in the upper nibble of 0x2111 byte 36. Zero preserves older
 * frames and boards that cannot observe their external charger. */
enum rider_charge_state {
    RIDER_CHARGE_UNAVAILABLE = 0,
    RIDER_CHARGE_UNPLUGGED = 1,
    RIDER_CHARGE_ACTIVE = 2,
    RIDER_CHARGE_FULL = 3,
    RIDER_CHARGE_INPUT_FAULT = 4,
    RIDER_CHARGE_BLOCKED = 5,
};

#if defined(TCFG_CHARGE_ENABLE) && TCFG_CHARGE_ENABLE
void rider_board_charge_events(uint8_t enable);
void rider_board_charge_event(uint8_t event);
enum rider_charge_state rider_board_charge_state(void);
/** Recheck LDOIN directly, including before the filtered unplug event arrives. */
uint8_t rider_board_usb_power_valid(void);
/** Arm the ROM unplug reset after shutdown. Reboot normally if handoff fails. */
void rider_board_enter_usb_download(void);
#endif

#endif
