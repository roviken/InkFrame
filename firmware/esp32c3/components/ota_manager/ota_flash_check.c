#include "ota_flash_check.h"

#include "esp_err.h"
#include "esp_flash.h"
#include "esp_log.h"
#include "esp_ota_ops.h"
#include "esp_partition.h"

static const char *TAG = "ota_flash";
static const uint32_t MIN_DUAL_OTA_FLASH_BYTES = 4U * 1024U * 1024U;

static bool partition_within_flash(const esp_partition_t *part, uint32_t flash_bytes) {
    if (!part) return false;
    return part->address <= flash_bytes && part->size <= (flash_bytes - part->address);
}

bool ota_check_flash_and_partitions(ota_flash_info_t *out_info) {
    ota_flash_info_t info = {0};
    uint32_t flash_bytes = 0;

    if (esp_flash_get_size(NULL, &flash_bytes) != ESP_OK) {
        ESP_LOGE(TAG, "Failed to read physical Flash size");
        if (out_info) *out_info = info;
        return false;
    }

    info.physical_flash_bytes = flash_bytes;

    const esp_partition_t *nvs = esp_partition_find_first(
        ESP_PARTITION_TYPE_DATA, ESP_PARTITION_SUBTYPE_DATA_NVS, NULL);
    const esp_partition_t *otadata = esp_partition_find_first(
        ESP_PARTITION_TYPE_DATA, ESP_PARTITION_SUBTYPE_DATA_OTA, NULL);
    const esp_partition_t *ota0 = esp_partition_find_first(
        ESP_PARTITION_TYPE_APP, ESP_PARTITION_SUBTYPE_APP_OTA_0, NULL);
    const esp_partition_t *ota1 = esp_partition_find_first(
        ESP_PARTITION_TYPE_APP, ESP_PARTITION_SUBTYPE_APP_OTA_1, NULL);

    info.has_nvs = partition_within_flash(nvs, flash_bytes);
    info.has_otadata = partition_within_flash(otadata, flash_bytes);

    bool ota0_ok = partition_within_flash(ota0, flash_bytes);
    bool ota1_ok = partition_within_flash(ota1, flash_bytes);
    info.ota_0_size = ota0 ? ota0->size : 0;
    info.ota_1_size = ota1 ? ota1->size : 0;
    info.has_dual_ota = ota0_ok && ota1_ok;

    if (info.has_dual_ota) {
        info.max_ota_slot_bytes =
            (info.ota_0_size < info.ota_1_size) ? info.ota_0_size : info.ota_1_size;
    }

    info.ota_ready = (flash_bytes >= MIN_DUAL_OTA_FLASH_BYTES) &&
                     info.has_nvs && info.has_otadata && info.has_dual_ota;

    ESP_LOGI(TAG,
             "Physical Flash: %u KB (%u MB), NVS=%d, OTAData=%d, OTA0=%u KB, OTA1=%u KB, OTA_Ready=%d",
             (unsigned)(flash_bytes / 1024U),
             (unsigned)(flash_bytes / (1024U * 1024U)),
             info.has_nvs, info.has_otadata,
             (unsigned)(info.ota_0_size / 1024U),
             (unsigned)(info.ota_1_size / 1024U),
             info.ota_ready);

    if (!info.ota_ready) {
        ESP_LOGW(TAG, "Dual-OTA disabled: Flash >= 4MB and dual OTA partitions required");
    }

    if (out_info) *out_info = info;
    return info.ota_ready;
}
