#ifndef RIDER_GATT_HOST_SDK_H
#define RIDER_GATT_HOST_SDK_H

/* Host-only controller boundary. Values mirror le_gatt_common.h and att.h.
 * No radio, flash, UART, RTOS task or wall-clock timer is accessed. */
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

typedef uint8_t u8;
typedef uint16_t u16;
typedef uint32_t u32;
typedef u16 hci_con_handle_t;

#define CONFIG_APP_RIDER_CORE_TEMP 1
#define CONFIG_BT_GATT_SERVER_NUM 2
#define RIDER_CORE_TEMP_PUBLISH_MODE 3
#define ARRAY_SIZE(a) (sizeof(a) / sizeof((a)[0]))
#define local_irq_disable() ((void)0)
#define local_irq_enable() ((void)0)
#define put_buf(p, n) ((void)(p), (void)(n))
#define log_info(...) do { if (0) printf(__VA_ARGS__); } while (0)
#define log_error(...) log_info(__VA_ARGS__)

typedef struct {
    unsigned adv_interval, adv_auto_do, adv_type, adv_channel;
    unsigned adv_data_len, rsp_data_len, set_local_addr_tag;
    u8 *adv_data, *rsp_data, direct_address_info[7], local_address_info[7];
} adv_cfg_t;
typedef struct {
    u16 (*att_read_cb)(hci_con_handle_t, u16, u16, u8 *, u16);
    int (*att_write_cb)(hci_con_handle_t, u16, u16, u16, u8 *, u16);
    int (*event_packet_handler)(int, u8 *, u16, u8 *);
} gatt_server_cfg_t;
typedef struct {
    unsigned mtu_size, cbuffer_size, multi_dev_flag;
    gatt_server_cfg_t *server_config;
    void *client_config, *sm_config, *hci_cb_packet_handler;
} gatt_ctrl_t;
enum {
    GATT_COMM_EVENT_CONNECTION_COMPLETE = 1,
    GATT_COMM_EVENT_DISCONNECT_COMPLETE = 2,
    GATT_COMM_EVENT_CONNECTION_COMPLETE_FAIL = 3,
    GATT_COMM_EVENT_ENCRYPTION_REQUEST = 4,
    GATT_COMM_EVENT_ENCRYPTION_CHANGE = 5,
    GATT_COMM_EVENT_CAN_SEND_NOW = 6,
    GATT_COMM_EVENT_MTU_EXCHANGE_COMPLETE = 0x20,
    GATT_COMM_EVENT_SERVER_STATE = 0x40,
    GATT_COMM_EVENT_SERVER_INDICATION_COMPLETE = 0x41,
    GATT_OP_RET_SUCESS = 0, GATT_CMD_RET_BUSY = -100,
    GATT_CMD_OPT_FAIL = -98, GATT_CMD_PARAM_ERROR = -95,
    GATT_CMD_USE_CCC_FAIL = -93,
    GATT_CLIENT_CHARACTERISTICS_CONFIGURATION_NOTIFICATION = 1,
    GATT_CLIENT_CHARACTERISTICS_CONFIGURATION_INDICATION = 2,
    ATT_OP_AUTO_READ_CCC = 0, ATT_TRANSACTION_MODE_NONE = 0,
    ADV_IND = 0, ADV_CHANNEL_ALL = 7, BLE_ST_ADV = 2,
    GATT_ROLE_SERVER = 0, INVAIL_INDEX = 255,
};

u32 sys_timer_get_ms(void);
u16 sys_timer_add(void *, void (*)(void *), u32);
void sys_timer_del(u16);
u16 ble_gatt_server_characteristic_ccc_get(u16, u16);
int ble_gatt_server_characteristic_ccc_set(u16, u16, u16);
u32 ble_comm_cbuffer_vaild_len(u16);
int ble_comm_att_send_data(u16, u16, u8 *, u16, int);
u8 ble_comm_dev_get_connected_nums(u8);
u8 ble_comm_dev_get_idle_index(u8);
void ble_comm_disconnect(u16);

#define ble_comm_init(c) ((void)(c))
#define ble_comm_exit() ((void)0)
#define ble_comm_set_config_name(a, b) ((void)(a), (void)(b))
#define ble_comm_module_enable(a) ((void)(a))
#define ble_gatt_server_set_profile(p, n) ((void)(p), (void)(n))
#define ble_gatt_server_set_adv_config(p) ((void)(p))
#define ble_gatt_server_adv_enable(a) ((void)(a), 0)
#define ble_gatt_server_get_work_state() 1

static inline u16 little_endian_read_16(const u8 *p, unsigned offset)
{
    return p[offset] | (u16)p[offset + 1] << 8;
}

#endif
