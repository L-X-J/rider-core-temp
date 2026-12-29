#include "system/includes.h"
#include "app_config.h"
#include "fs/sdfile.h"
#include "rider_log.h"
#include "rider_log_flash.h"

/* Same SDK SFC interface as the AC63 single-bank EXIF handler. */
extern u32 sfc_read(u8 *buf, u32 addr, u32 len);
extern u32 sfc_write(const u8 *buf, u32 addr, u32 len);
extern bool sfc_erase(int cmd, u32 addr);
enum { RIDER_SFC_SECTOR_ERASE = 2 };
static u32 log_base;

int rider_log_flash_open(void)
{
    struct vfs_attr attr = {0};
    FILE *file;
    u32 base;

    log_base = 0;
    file = fopen(SDFILE_APP_ROOT_PATH "RLOG", "r");
    if (!file) {
        return 0;
    }
    fget_attrs(file, &attr);
    fclose(file);
    base = sdfile_cpu_addr2flash_addr(attr.sclust);
    /* Never fall back to a hard-coded address on old or mismatched images.
     * The last two sectors belong to BTIF and the burner, respectively. */
    if (attr.fsize != RIDER_LOG_BYTES || sdfile_get_disk_capacity() != CONFIG_FLASH_SIZE ||
        base != CONFIG_FLASH_SIZE - 2 * RIDER_LOG_SECTOR_SIZE - RIDER_LOG_BYTES) {
        return 0;
    }
    log_base = base;
    return 1;
}

static int in_partition(u32 offset, u32 len)
{
    return log_base && offset < RIDER_LOG_BYTES && len && len <= RIDER_LOG_BYTES - offset;
}

int rider_log_flash_read(uint32_t offset, void *dst, uint32_t len)
{
    return in_partition(offset, len) && sfc_read(dst, log_base + offset, len) == len;
}

int rider_log_flash_write(uint32_t offset, const void *src, uint32_t len)
{
    const u8 *p = src;
    if (!in_partition(offset, len)) {
        return 0;
    }
    while (len) {
        u32 chunk = 256 - (offset & 255);
        if (chunk > len) {
            chunk = len;
        }
        if (sfc_write(p, log_base + offset, chunk) != chunk) {
            return 0;
        }
        p += chunk;
        offset += chunk;
        len -= chunk;
    }
    return 1;
}

int rider_log_flash_erase(uint32_t offset)
{
    return in_partition(offset, RIDER_LOG_SECTOR_SIZE) &&
           !(offset % RIDER_LOG_SECTOR_SIZE) &&
           sfc_erase(RIDER_SFC_SECTOR_ERASE, log_base + offset);
}
