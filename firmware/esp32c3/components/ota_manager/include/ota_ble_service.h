#ifndef INKFRAME_OTA_BLE_SERVICE_H
#define INKFRAME_OTA_BLE_SERVICE_H

#include <stdbool.h>

/**
 * @brief Initialize NimBLE stack (if enabled) and register InkFrame OTA GATT Service.
 *        Returns true if BLE & OTA service initialized or BLE is disabled in sdkconfig.
 */
bool ota_ble_service_start(const char *device_name,
                           const char *device_model,
                           const char *public_key_pem);

#endif
