#include <stdio.h>

#include "identity.h"
#include "esp_log.h"
#include "nvs_flash.h"
#include "display_manager.h"
#include "ota_ble_service.h"
#include "ota_flash_check.h"
#include "ota_rollback.h"
#include "ota_pubkey.h"
#include "c3_mini.h"

#ifdef INKFRAME_SSD1683
#include "ssd1683.h"
#define MODEL "C3"
#define panel_sleep ssd1683_sleep
#define panel_test ssd1683_test_frame
static const panel_binding_t binding = {
    "epaper_4_2_c3",400,300,MODEL,3,"ssd1683_bwr_planes",1,30000,&ssd1683_c3,NULL
};
#else
#include "jd79668.h"
#define MODEL "C4"
#define panel_sleep jd_sleep
#define panel_test jd_test_frame
static const panel_binding_t binding = {
    "epaper_4_2_c4",400,300,MODEL,4,"jd79668_bwry_msb",1,30000,&jd79668_c4,NULL
};
#endif

#ifdef PANEL_TEST_CLEAR
static void run_fixture(void) {
    panel_bus_t bus;
    display_manager_t display;
    panel_binding_t panel = binding;
    panel.context = &bus;
    if (!c3_mini_open(&bus) || !display_bind(&display,&panel,1,panel.profile_id)) {
        ESP_LOGE("panel", "E001 fixture initialization failed");
        return;
    }
    ESP_LOGI("panel", "Test pattern: %s", PANEL_TEST_CLEAR ? "white" : MODEL " bars");
    if (!panel_test(&bus,PANEL_TEST_CLEAR)) {
        ESP_LOGE("panel", "E008 test refresh failed");
        return;
    }
    if (!panel_sleep(&bus)) {
        ESP_LOGE("panel", "Sleep failed");
        return;
    }
    ESP_LOGI("panel", "Sequence complete; verify panel visually");
}
#endif

static bool present_panel_frame(const uint8_t *frame, size_t len, void *ctx) {
    (void)ctx;
    panel_bus_t bus;
    display_manager_t display;
    panel_binding_t panel = binding;
    panel.context = &bus;
    if (!c3_mini_open(&bus) || !display_bind(&display, &panel, 1, panel.profile_id)) {
        ESP_LOGE("panel", "Failed to initialize display");
        return false;
    }
    bool ok = display_present(&display, panel.profile_id, panel.encoding,
                              panel.encoding_version, frame, len);
    panel_sleep(&bus);
    return ok;
}

static bool boot_self_test(void) {
    char id[17];
    if (!read_device_id(id)) return false;
    panel_bus_t bus;
    if (!c3_mini_open(&bus)) return false;
    return true;
}

void app_main(void) {
    esp_err_t nvs_rc = nvs_flash_init();
    if (nvs_rc == ESP_ERR_NVS_NO_FREE_PAGES || nvs_rc == ESP_ERR_NVS_NEW_VERSION_FOUND) {
        nvs_flash_erase();
        nvs_rc = nvs_flash_init();
    }
    if (nvs_rc != ESP_OK) {
        ESP_LOGE("inkframe", "NVS init failed: %d", (int)nvs_rc);
    }

    char id[17];
    if (!read_device_id(id)) {
        ESP_LOGE("inkframe", "E015 identity unavailable");
        return;
    }
    char device_name[32];
    snprintf(device_name, sizeof(device_name), "InkFrame-" MODEL "-%.8s", id);
    ESP_LOGI("inkframe", "%s", device_name);

    ota_flash_info_t flash_info;
    ota_check_flash_and_partitions(&flash_info);
    ota_confirm_or_rollback_on_boot(boot_self_test);
    ota_ble_service_set_image_presenter(present_panel_frame, NULL);
    ota_ble_service_start(device_name, MODEL, INKFRAME_RELEASE_PUBKEY_PEM);
#ifdef PANEL_TEST_CLEAR
    run_fixture();
#else
    ESP_LOGI("inkframe", "Panel test disabled");
#endif
}
