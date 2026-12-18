#ifndef INKFRAME_OTA_RECEIVER_H
#define INKFRAME_OTA_RECEIVER_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "ota_protocol.h"

typedef enum {
    OTA_STATE_IDLE = 0,
    OTA_STATE_RECEIVING,
    OTA_STATE_PAUSED,
    OTA_STATE_VERIFIED,
    OTA_STATE_ERROR,
} ota_receiver_state_t;

typedef void (*ota_send_response_fn)(const uint8_t *data, size_t len, void *ctx);

void ota_receiver_init(const char *device_model,
                       const char *public_key_pem,
                       ota_send_response_fn send_fn,
                       void *send_ctx);

bool ota_receiver_is_active(void);
ota_receiver_state_t ota_receiver_state(void);

void ota_receiver_on_control(const uint8_t *buf, size_t len);
void ota_receiver_on_data(const uint8_t *buf, size_t len);
void ota_receiver_on_ble_disconnect(void);

#endif
