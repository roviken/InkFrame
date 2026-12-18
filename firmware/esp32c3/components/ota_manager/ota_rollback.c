#include "ota_rollback.h"

#include "esp_log.h"
#include "esp_ota_ops.h"

static const char *TAG = "ota_rollback";

bool ota_confirm_or_rollback_on_boot(ota_self_test_fn self_test) {
    const esp_partition_t *running = esp_ota_get_running_partition();
    if (!running) {
        ESP_LOGW(TAG, "No running partition handle");
        return false;
    }

    esp_ota_img_states_t ota_state = ESP_OTA_IMG_UNDEFINED;
    if (esp_ota_get_state_partition(running, &ota_state) != ESP_OK) {
        return true;
    }

    if (ota_state != ESP_OTA_IMG_PENDING_VERIFY) {
        ESP_LOGI(TAG, "Running partition %s already confirmed (state=%d)",
                 running->label, (int)ota_state);
        return true;
    }

    ESP_LOGI(TAG, "New OTA image %s pending verification; running boot self-test...",
             running->label);

    bool ok = self_test ? self_test() : true;
    if (ok) {
        if (esp_ota_mark_app_valid_cancel_rollback() == ESP_OK) {
            ESP_LOGI(TAG, "Boot self-test passed; OTA image confirmed");
            return true;
        }
        ESP_LOGE(TAG, "Failed to mark OTA app valid");
        return false;
    }

    ESP_LOGE(TAG, "Boot self-test failed! Rolling back to previous OTA partition...");
    esp_ota_mark_app_invalid_rollback_and_reboot();
    return false;
}
