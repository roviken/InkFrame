#ifndef INKFRAME_IMAGE_RECEIVER_H
#define INKFRAME_IMAGE_RECEIVER_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define IMG_FRAME_BYTES 30000u

typedef enum {
    IMG_OP_BEGIN  = 0x11,
    IMG_OP_BEGIN_BWR = 0x18,
    IMG_OP_INFO   = 0x12,
    IMG_OP_DATA   = 0x13,
    IMG_OP_ACK    = 0x14,
    IMG_OP_COMMIT = 0x15,
    IMG_OP_ABORT  = 0x16,
    IMG_OP_RESULT = 0x17,
} img_opcode_t;

typedef enum {
    IMG_STATUS_OK              = 0x00,
    IMG_ERR_BUSY               = 0x01,
    IMG_ERR_BAD_SIZE           = 0x02,
    IMG_ERR_CRC_MISMATCH       = 0x03,
    IMG_ERR_SEQ_MISMATCH       = 0x04,
    IMG_ERR_OFFSET_MISMATCH    = 0x05,
    IMG_ERR_DISPLAY_FAIL       = 0x06,
    IMG_ERR_BAD_STATE          = 0x07,
} img_status_t;

typedef void (*img_send_response_fn)(const uint8_t *data, size_t len, void *ctx);
typedef bool (*img_present_fn)(const uint8_t *frame, size_t len, void *ctx);

void image_receiver_init(img_send_response_fn send_fn, void *send_ctx,
                         img_present_fn present_fn, void *present_ctx);

bool image_receiver_is_active(void);
void image_receiver_on_control(const uint8_t *buf, size_t len);
void image_receiver_on_data(const uint8_t *buf, size_t len);
void image_receiver_on_ble_disconnect(void);

#endif
