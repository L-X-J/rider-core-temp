/* Minimal SDK surface used by the product's boot-time configuration. */
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include "user_cfg_id.h"

typedef uint8_t u8;
typedef uint16_t u16;
typedef int STATUS;
typedef struct {
    char edr_name[64];
    u8 mac_addr[6], tws_local_addr[6];
    int rf_power, dac_analog_gain, mic_analog_gain, tws_device_indicate;
} BT_CONFIG;
struct btif_item { u16 id, len; };
struct lp_ws_t { int lrc_ws_inc, lrc_ws_init, bt_osc_ws_inc, bt_osc_ws_init, osc_change_mode; };
#define CONFIG_APP_RIDER_CORE_TEMP 1
#define VM_MAX_SIZE_CONFIG 100
#define CFG_BT_MAC_ADDR 102
#define CFG_BT_FRE_OFFSET 110
#define log_info(...)
#define bt_max_pwr_set(...)
#define get_random_number(buf, size) memset(buf, 0xaa, size)

static u8 addr[6] = {2, 3, 4, 5, 6, 7};
static u8 record[15];
static int length, writes, fail_write, btif;

static int syscfg_read(u16 id, void *buf, u16 size)
{
    if (id == CFG_BT_MAC_ADDR) {
        if (!btif) return -1;
        assert(size == sizeof(addr));
        memcpy(buf, addr, size);
        return size;
    }
    assert(id == 49 && size >= length);
    memcpy(buf, record, length);
    return length;
}

static int syscfg_write(u16 id, void *buf, u16 size)
{
    if (id == CFG_BT_MAC_ADDR) return -1;
    assert(id == 49 && size == 14);
    ++writes;
    if (fail_write) return -1;
    memcpy(record, buf, size);
    length = size;
    return size;
}

#include "rider_user_cfg.c"

void lp_winsize_init(struct lp_ws_t *lp) { (void)lp; }

static void boot(int registered, int expected_writes)
{
    writes = 0;
    cfg_file_parse(0);
    assert(rider_v004_registered() == registered && writes == expected_writes);
}

int main(void)
{
    const int eligible = RIDER_BOARD_V004 && TCFG_CHARGE_ENABLE;
    const int provision = eligible && RIDER_FACTORY_V004;
    const u8 valid[] = {'R', 'C', 'T', 1, 'v', '0', '0', '4', 2, 3, 4, 5, 6, 7};

    boot(0, 0); /* BTIF unavailable */
    btif = 1;
    fail_write = 1;
    boot(0, provision);
    fail_write = 0;
    boot(provision, provision);
    if (provision) assert(!memcmp(valid, record, sizeof(valid)));

    memcpy(record, valid, sizeof(valid));
    length = sizeof(valid);
    boot(eligible, 0);
    addr[1]++;
    bt_update_mac_addr(addr);
    assert(!rider_v004_registered());
    boot(0, 0);
    addr[1]--;
    boot(eligible, 0);
    record[4] = 'x';
    boot(0, 0);
    record[4] = 'v';
    length = 15;
    boot(0, 0);
    length = 6;
    boot(0, 0);
    length = 0;
    boot(provision, provision);
    return 0;
}
