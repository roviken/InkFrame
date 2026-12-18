#ifndef INKFRAME_OTA_BLE_SERVICE_H
#define INKFRAME_OTA_BLE_SERVICE_H

#include <stdbool.h>

#include "image_receiver.h"

void ota_ble_service_set_image_presenter(img_present_fn present_fn, void *ctx);

/**
 * @brief Initialize NimBLE stack (if enabled) and register InkFrame OTA & Image GATT Services.
 *        Returns true if BLE & OTA service initialized or BLE is disabled in sdkconfig.
 */
bool ota_ble_service_start(const char *device_name,
                           const char *device_model,
                           const char *public_key_pem);

#endif
