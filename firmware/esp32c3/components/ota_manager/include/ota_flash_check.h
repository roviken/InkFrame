#ifndef INKFRAME_OTA_FLASH_CHECK_H
#define INKFRAME_OTA_FLASH_CHECK_H

#include <stdbool.h>
#include <stdint.h>

typedef struct {
    uint32_t physical_flash_bytes;
    uint32_t ota_0_size;
    uint32_t ota_1_size;
    uint32_t max_ota_slot_bytes;
    bool has_nvs;
    bool has_otadata;
    bool has_dual_ota;
    bool ota_ready;
} ota_flash_info_t;

/**
 * @brief Detect physical Flash size and verify dual-OTA partition readiness.
 *
 * @param out_info Optional pointer to receive detected Flash and partition info.
 * @return true if physical Flash >= 4MB and dual-OTA + NVS + otadata partitions are valid.
 */
bool ota_check_flash_and_partitions(ota_flash_info_t *out_info);

#endif
