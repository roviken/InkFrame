#include "identity.h"
#include "esp_log.h"
#include "display_manager.h"
#include "c3_mini.h"

#ifdef PANEL_TEST_CLEAR
static void run_fixture(void) {
    jd_bus_t bus;
    display_manager_t display;
    const panel_binding_t panel = {
        .profile_id="epaper_4_2_c4", .width=400, .height=300,
        .color_id="C4", .color_count=4, .encoding="jd79668_bwry_msb",
        .encoding_version=1, .max_frame=30000, .adapter=&jd79668_c4, .context=&bus
    };
    if (!c3_mini_open(&bus) || !display_bind(&display,&panel,1,panel.profile_id)) {
        ESP_LOGE("panel", "E001 fixture initialization failed");
        return;
    }
    ESP_LOGI("panel", "Test pattern: %s", PANEL_TEST_CLEAR ? "white" : "black white yellow red");
    if (!jd_test_frame(&bus,PANEL_TEST_CLEAR)) {
        ESP_LOGE("panel", "E008 test refresh failed");
        return;
    }
    if (!jd_sleep(&bus)) {
        ESP_LOGE("panel", "Sleep failed");
        return;
    }
    ESP_LOGI("panel", "Sequence complete; verify panel visually");
}
#endif

void app_main(void) {
    char id[17];
    if (!read_device_id(id)) {
        ESP_LOGE("inkframe", "E015 identity unavailable");
        return;
    }
    ESP_LOGI("inkframe", "InkFrame-C4-%.8s", id);
#ifdef PANEL_TEST_CLEAR
    run_fixture();
#else
    ESP_LOGI("inkframe", "Panel test disabled");
#endif
}
