#include "ota_ble_service.h"

#include "esp_log.h"
#include "ota_receiver.h"
#include "sdkconfig.h"

static const char *TAG = "ota_ble";

#if defined(CONFIG_BT_ENABLED) && defined(CONFIG_BT_NIMBLE_ENABLED)

#include <string.h>
#include "esp_app_desc.h"
#include "host/ble_hs.h"
#include "nimble/nimble_port.h"
#include "nimble/nimble_port_freertos.h"
#include "services/gap/ble_svc_gap.h"
#include "services/gatt/ble_svc_gatt.h"

/* InkFrame OTA Service: 494E4B46-5241-4D45-0001-000000000000 */
static const ble_uuid128_t gatt_ota_svc_uuid = BLE_UUID128_INIT(
    0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x45, 0x4D,
    0x41, 0x52, 0x46, 0x4B, 0x4E, 0x49, 0x00, 0x01);

static const ble_uuid128_t gatt_ota_ctrl_uuid = BLE_UUID128_INIT(
    0x01, 0x00, 0x00, 0x00, 0x01, 0x00, 0x45, 0x4D,
    0x41, 0x52, 0x46, 0x4B, 0x4E, 0x49, 0x00, 0x01);

static const ble_uuid128_t gatt_ota_data_uuid = BLE_UUID128_INIT(
    0x02, 0x00, 0x00, 0x00, 0x01, 0x00, 0x45, 0x4D,
    0x41, 0x52, 0x46, 0x4B, 0x4E, 0x49, 0x00, 0x01);

/* InkFrame Image Service: 0100494E-4B46-5241-4D45-000200000000 */
static const ble_uuid128_t gatt_img_svc_uuid = BLE_UUID128_INIT(
    0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x45, 0x4D,
    0x41, 0x52, 0x46, 0x4B, 0x4E, 0x49, 0x00, 0x01);

static const ble_uuid128_t gatt_img_ctrl_uuid = BLE_UUID128_INIT(
    0x01, 0x00, 0x00, 0x00, 0x02, 0x00, 0x45, 0x4D,
    0x41, 0x52, 0x46, 0x4B, 0x4E, 0x49, 0x00, 0x01);

static const ble_uuid128_t gatt_img_data_uuid = BLE_UUID128_INIT(
    0x02, 0x00, 0x00, 0x00, 0x02, 0x00, 0x45, 0x4D,
    0x41, 0x52, 0x46, 0x4B, 0x4E, 0x49, 0x00, 0x01);

static uint16_t s_conn_handle = BLE_HS_CONN_HANDLE_NONE;
static uint16_t s_ctrl_val_handle = 0;
static uint16_t s_img_ctrl_val_handle = 0;
static img_present_fn s_img_present_fn = NULL;
static void *s_img_present_ctx = NULL;

void ota_ble_service_set_image_presenter(img_present_fn present_fn, void *ctx) {
    s_img_present_fn = present_fn;
    s_img_present_ctx = ctx;
}

static void ble_send_ctrl_response(const uint8_t *data, size_t len, void *ctx) {
    (void)ctx;
    if (s_conn_handle == BLE_HS_CONN_HANDLE_NONE || s_ctrl_val_handle == 0) return;
    struct os_mbuf *om = ble_hs_mbuf_from_flat(data, (uint16_t)len);
    if (om) {
        ble_gatts_indicate_custom(s_conn_handle, s_ctrl_val_handle, om);
    }
}

static void ble_send_img_response(const uint8_t *data, size_t len, void *ctx) {
    (void)ctx;
    if (s_conn_handle == BLE_HS_CONN_HANDLE_NONE || s_img_ctrl_val_handle == 0) return;
    struct os_mbuf *om = ble_hs_mbuf_from_flat(data, (uint16_t)len);
    if (om) {
        ble_gatts_indicate_custom(s_conn_handle, s_img_ctrl_val_handle, om);
    }
}

static int gatt_ota_access_cb(uint16_t conn_handle, uint16_t attr_handle,
                              struct ble_gatt_access_ctxt *ctxt, void *arg) {
    (void)conn_handle;
    int is_data = (int)(intptr_t)arg;
    if (ctxt->op != BLE_GATT_ACCESS_OP_WRITE_CHR) {
        return BLE_ATT_ERR_UNLIKELY;
    }

    uint16_t len = OS_MBUF_PKTLEN(ctxt->om);
    uint8_t buf[520];
    if (len > sizeof(buf)) return BLE_ATT_ERR_INVALID_ATTR_VALUE_LEN;

    uint16_t copied = 0;
    if (ble_hs_mbuf_to_flat(ctxt->om, buf, sizeof(buf), &copied) != 0) {
        return BLE_ATT_ERR_UNLIKELY;
    }

    if (is_data == 1) {
        ota_receiver_on_data(buf, copied);
    } else if (is_data == 0) {
        (void)attr_handle;
        ota_receiver_on_control(buf, copied);
    } else if (is_data == 2) {
        image_receiver_on_control(buf, copied);
    } else {
        image_receiver_on_data(buf, copied);
    }
    return 0;
}

// Firmware Revision String from the running image, independent of the OTA slot.
static int read_firmware_revision(uint16_t conn, uint16_t attr,
                                  struct ble_gatt_access_ctxt *ctx, void *arg) {
    (void)conn;
    (void)attr;
    (void)arg;
    if (ctx->op != BLE_GATT_ACCESS_OP_READ_CHR) return BLE_ATT_ERR_READ_NOT_PERMITTED;
    const esp_app_desc_t *app = esp_app_get_description();
    size_t len = strnlen(app->version, sizeof(app->version));
    if (!len) return BLE_ATT_ERR_UNLIKELY;
    return os_mbuf_append(ctx->om, app->version, len) == 0
        ? 0 : BLE_ATT_ERR_INSUFFICIENT_RES;
}

static const struct ble_gatt_svc_def gatt_svcs[] = {
    {
        .type = BLE_GATT_SVC_TYPE_PRIMARY,
        .uuid = &gatt_ota_svc_uuid.u,
        .characteristics = (struct ble_gatt_chr_def[]) {
            {
                .uuid = &gatt_ota_ctrl_uuid.u,
                .access_cb = gatt_ota_access_cb,
                .arg = (void *)0,
                .val_handle = &s_ctrl_val_handle,
                .flags = BLE_GATT_CHR_F_WRITE | BLE_GATT_CHR_F_INDICATE,
            },
            {
                .uuid = &gatt_ota_data_uuid.u,
                .access_cb = gatt_ota_access_cb,
                .arg = (void *)1,
                .flags = BLE_GATT_CHR_F_WRITE | BLE_GATT_CHR_F_WRITE_NO_RSP,
            },
            {0}
        },
    },
    {
        .type = BLE_GATT_SVC_TYPE_PRIMARY,
        .uuid = &gatt_img_svc_uuid.u,
        .characteristics = (struct ble_gatt_chr_def[]) {
            {
                .uuid = &gatt_img_ctrl_uuid.u,
                .access_cb = gatt_ota_access_cb,
                .arg = (void *)2,
                .val_handle = &s_img_ctrl_val_handle,
                .flags = BLE_GATT_CHR_F_WRITE | BLE_GATT_CHR_F_INDICATE,
            },
            {
                .uuid = &gatt_img_data_uuid.u,
                .access_cb = gatt_ota_access_cb,
                .arg = (void *)3,
                .flags = BLE_GATT_CHR_F_WRITE | BLE_GATT_CHR_F_WRITE_NO_RSP,
            },
            {0}
        },
    },
    {
        .type = BLE_GATT_SVC_TYPE_PRIMARY,
        .uuid = BLE_UUID16_DECLARE(0x180A),
        .characteristics = (struct ble_gatt_chr_def[]) {
            {
                .uuid = BLE_UUID16_DECLARE(0x2A26),
                .access_cb = read_firmware_revision,
                .flags = BLE_GATT_CHR_F_READ,
            },
            {0}
        },
    },
    {0}
};

static void nimble_on_sync(void);

static int gap_event_cb(struct ble_gap_event *event, void *arg) {
    (void)arg;
    switch (event->type) {
        case BLE_GAP_EVENT_CONNECT:
            if (event->connect.status == 0) {
                s_conn_handle = event->connect.conn_handle;
            }
            break;
        case BLE_GAP_EVENT_DISCONNECT:
            s_conn_handle = BLE_HS_CONN_HANDLE_NONE;
            ota_receiver_on_ble_disconnect();
            image_receiver_on_ble_disconnect();
            nimble_on_sync();
            break;
        default:
            break;
    }
    return 0;
}

static void nimble_on_sync(void) {
    const char *name = ble_svc_gap_device_name();
    struct ble_hs_adv_fields fields = {0};
    fields.flags = BLE_HS_ADV_F_DISC_GEN | BLE_HS_ADV_F_BREDR_UNSUP;
    fields.tx_pwr_lvl_is_present = 1;
    fields.tx_pwr_lvl = BLE_HS_ADV_TX_PWR_LVL_AUTO;
    if (name && name[0] != '\0') {
        fields.name = (uint8_t *)name;
        fields.name_len = (uint8_t)strlen(name);
        fields.name_is_complete = 1;
    }
    int rc = ble_gap_adv_set_fields(&fields);
    if (rc != 0) {
        ESP_LOGE(TAG, "ble_gap_adv_set_fields failed: %d", rc);
    }

    struct ble_hs_adv_fields rsp_fields = {0};
    rsp_fields.uuids128 = (ble_uuid128_t *)&gatt_ota_svc_uuid;
    rsp_fields.num_uuids128 = 1;
    rsp_fields.uuids128_is_complete = 1;
    rc = ble_gap_adv_rsp_set_fields(&rsp_fields);
    if (rc != 0) {
        ESP_LOGW(TAG, "ble_gap_adv_rsp_set_fields failed: %d", rc);
    }

    struct ble_gap_adv_params adv_params = {0};
    adv_params.conn_mode = BLE_GAP_CONN_MODE_UND;
    adv_params.disc_mode = BLE_GAP_DISC_MODE_GEN;
    rc = ble_gap_adv_start(BLE_OWN_ADDR_PUBLIC, NULL, BLE_HS_FOREVER,
                           &adv_params, gap_event_cb, NULL);
    if (rc != 0) {
        ESP_LOGE(TAG, "ble_gap_adv_start failed: %d", rc);
    }
}

static void nimble_host_task(void *param) {
    (void)param;
    nimble_port_run();
    nimble_port_freertos_deinit();
}

bool ota_ble_service_start(const char *device_name,
                           const char *device_model,
                           const char *public_key_pem) {
    ota_receiver_init(device_model, public_key_pem, ble_send_ctrl_response, NULL);
    image_receiver_init(ble_send_img_response, NULL,
                        s_img_present_fn, s_img_present_ctx);

    if (nimble_port_init() != ESP_OK) {
        ESP_LOGE(TAG, "NimBLE port init failed");
        return false;
    }
    ble_svc_gap_init();
    ble_svc_gatt_init();
    ble_svc_gap_device_name_set(device_name ? device_name : "InkFrame");

    if (ble_gatts_count_cfg(gatt_svcs) != 0 || ble_gatts_add_svcs(gatt_svcs) != 0) {
        ESP_LOGE(TAG, "Failed to register OTA GATT service");
        return false;
    }

    ble_hs_cfg.sync_cb = nimble_on_sync;
    nimble_port_freertos_init(nimble_host_task);
    ESP_LOGI(TAG, "NimBLE OTA GATT service started");
    return true;
}

#else

bool ota_ble_service_start(const char *device_name,
                           const char *device_model,
                           const char *public_key_pem) {
    (void)device_name;
    ota_receiver_init(device_model, public_key_pem, NULL, NULL);
    ESP_LOGI(TAG, "NimBLE disabled in sdkconfig; OTA GATT service inactive");
    return true;
}

#endif
