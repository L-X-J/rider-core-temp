#ifndef RIDER_POWER_KEY_H
#define RIDER_POWER_KEY_H

#include <stdint.h>

typedef void (*rider_power_key_action_t)(void);

/* Five-second event latch and independent short-release counter for BLE. */
uint8_t rider_power_key_take_press(void);
uint32_t rider_power_key_short_count(void);

/** 开机确认前复位手势，注册应用清理及 USB 下载请求。 */
void rider_power_key_init(rider_power_key_action_t prepare_poweroff,
                          rider_power_key_action_t request_usb_download);

#if defined(TCFG_CHARGE_ENABLE) && TCFG_CHARGE_ENABLE
/** 在板级驱动处理充电事件后更新本次插线的手势窗口。 */
void rider_power_key_charge_changed(void);
#endif

/** 确认 KEY1(PA1) 唤醒或接受非按键上电；拒绝时返回 0。 */
uint8_t rider_power_key_startup_check(void);

/** 启动 5 ms 运行态按键扫描与开机提示定时器。 */
void rider_power_key_start(void);

/** 停止运行态扫描，关机准备期间强制关闭电源/红灯。 */
void rider_power_key_stop(void);

#endif
