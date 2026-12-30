/* A deterministic GPIO script exercises the production bit reader, retry,
 * and timer paths. It does not measure real slot lengths or BLE latency. */
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include "rider_core_temp.h"

typedef uint8_t u8;
typedef uint16_t u16;
typedef uint32_t u32;
#define CONFIG_APP_RIDER_CORE_TEMP 1
#define IO_PORTB_07 7
#define BIT(n) (1u << (n))
#define log_info(...) do { if (0) printf(__VA_ARGS__); } while (0)
#define put_buf(p, n) ((void)0)
#define clk_get(name) 1000000u
const int set_to_close_timer0_delay = 0;
static struct { unsigned MCPWM_CON0, TMR3_CNT, TMR3_PR, TMR3_CON; } pwm;
static struct { unsigned CON, CNT, PRD; } timer;
#define JL_MCPWM (&pwm)
#define JL_TIMER0 (timer.CON |= BIT(15), &timer)
static int locked, fail_timer;
static u32 now;
static u8 levels[180];
static unsigned pos, used;
static void (*complete)(void *);
static rider_temperature_sample_t last;
static void local_irq_disable(void) { assert(!locked); locked = 1; }
static void local_irq_enable(void) { assert(locked); locked = 0; }
void clr_wdt(void) { assert(!locked); }
static u32 sys_timer_get_ms(void) { return now; }
static u16 sys_timeout_add(void *arg, void (*fn)(void *), u32 ms)
{
    assert(!arg && !complete && !locked && ms == 15);
    if (fail_timer) return 0;
    complete = fn;
    return 1;
}
static void sys_timeout_del(u16 id) { assert(id == 1); complete = NULL; }
static u8 gpio_read(int pin)
{
    assert(pin == 7 && pos < used);
    return levels[pos++];
}
#define gpio_set_die(pin, val) ((void)0)
#define gpio_set_pull_down(pin, val) ((void)0)
#define gpio_set_pull_up(pin, val) ((void)0)
#define gpio_direction_input(pin) ((void)0)
#define gpio_direction_output(pin, val) ((void)0)

#include "../apps/rider_core_temp/modules/temp/m601_1wire.c"

static void observe(const rider_temperature_sample_t *s)
{
    assert(!locked && s->sequence == last.sequence + 1);
    assert(s->valid == (s->status == RIDER_TEMP_STATUS_OK));
    assert(s->valid || s->temperature_centi == 0x7fff);
    last = *s;
}

static void presence(int present)
{
    levels[used++] = 1;
    levels[used++] = !present;
    if (present) levels[used++] = 1;
}

static void scratch(int bad)
{
    u8 bytes[] = {0xc0, 0xf9, 0, 0, 0, 0, 0, 0, 0};
    presence(1);
    bytes[8] = rider_m601_crc8(bytes, 8) ^ bad;
    for (unsigned i = 0; i < sizeof(bytes); ++i) {
        for (int j = 0; j < 8; ++j) levels[used++] = (bytes[i] >> j) & 1;
    }
}

static void start(void)
{
    assert(pos == used);
    used = pos = 0;
    presence(1);
    rider_temp_start_conversion();
}

static void finish(void)
{
    void (*fn)(void *) = complete;
    complete = NULL;
    assert(fn);
    now += 15;
    fn(NULL);
    assert(pos == used);
}

int main(void)
{
    rider_temp_init(observe);
    assert(rider_m601_crc8((const u8 *)"123456789", 9) == 0xa1);
    int16_t temp = 0x7fff;
    assert(rider_m601_decode((u8[9]){0}, &temp) == RIDER_TEMP_STATUS_NO_DEVICE);
    assert(temp == 0x7fff);
    start();
    scratch(1);
    scratch(0);
    finish();
    assert(last.valid && last.temperature_centi == 3375 && last.sequence == 1);
    start();
    scratch(1);
    scratch(1);
    finish();
    assert(last.status == RIDER_TEMP_STATUS_CRC_ERROR && last.sequence == 2);
    start();
    scratch(1);
    presence(0);
    finish();
    assert(last.status == RIDER_TEMP_STATUS_NO_DEVICE);
    presence(0);
    rider_temp_start_conversion();
    assert(last.status == RIDER_TEMP_STATUS_NO_DEVICE && last.sequence == 4);
    fail_timer = 1;
    start();
    assert(last.status == RIDER_TEMP_STATUS_TIMER && !complete);
    fail_timer = 0;
    start();
    now += 3000;
    rider_temp_start_conversion();
    assert(!complete && last.status == RIDER_TEMP_STATUS_TIMER);
    start();
    now += 3000;
    finish();
    assert(last.status == RIDER_TEMP_STATUS_TIMER);
    start();
    scratch(0);
    finish();
    rider_m601_diag_t d;
    rider_temp_copy_m601_diag(&d);
    assert(last.valid && last.sequence == 8 && rider_temp_sequence() == 8);
    assert(d.failures == 6 && d.crc_retries == 3 && !d.fail_streak);
    assert(!d.fail_phase && d.last_error_phase == RIDER_M601_PHASE_TIMER);
    /* DQ low at idle or still low after reset is not a presence pulse. */
    levels[used++] = 0;
    levels[used++] = 0;
    rider_temp_start_conversion();
    assert(!last.valid && !complete && pos == used);
    rider_temp_copy_m601_diag(&d);
    assert(d.fail_phase == RIDER_M601_PHASE_BUS_LOW);
    start();
    presence(1);
    levels[used - 1] = 0;
    finish();
    rider_temp_copy_m601_diag(&d);
    assert(!last.valid && d.fail_phase == RIDER_M601_PHASE_BUS_LOW);
    start();
    scratch(0);
    finish();
    assert(last.valid && last.sequence == 11);
    puts("rider_m601 host tests: OK");
    return 0;
}
