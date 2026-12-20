#ifndef INKFRAME_OTA_PROTOCOL_H
#define INKFRAME_OTA_PROTOCOL_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define OTA_CTRL_MAGIC_0 0x49u /* 'I' */
#define OTA_CTRL_MAGIC_1 0x46u /* 'F' */
#define OTA_CTRL_HEADER_SIZE 7u
#define OTA_DATA_HEADER_SIZE 11u
#define OTA_CRC_SIZE 4u

typedef enum {
    OTA_OP_BEGIN    = 0x01,
    OTA_OP_INFO     = 0x02,
    OTA_OP_DATA     = 0x03,
    OTA_OP_ACK      = 0x04,
    OTA_OP_PROGRESS = 0x05,
    OTA_OP_PAUSE    = 0x06,
    OTA_OP_RESUME   = 0x07,
    OTA_OP_ABORT    = 0x08,
    OTA_OP_VERIFY   = 0x09,
    OTA_OP_COMMIT   = 0x0A,
    OTA_OP_RESULT   = 0x0B,
} ota_opcode_t;

typedef enum {
    OTA_STATUS_OK                = 0x00,
    OTA_ERR_BUSY                 = 0x01,
    OTA_ERR_NO_SPACE             = 0x02,
    OTA_ERR_BAD_STATE            = 0x03,
    OTA_ERR_CRC_MISMATCH         = 0x04,
    OTA_ERR_SEQ_MISMATCH         = 0x05,
    OTA_ERR_OFFSET_MISMATCH      = 0x06,
    OTA_ERR_SHA256_MISMATCH      = 0x07,
    OTA_ERR_SIGNATURE_INVALID    = 0x08,
    OTA_ERR_MODEL_INCOMPATIBLE   = 0x09,
    OTA_ERR_FLASH_WRITE          = 0x0A,
    OTA_ERR_SESSION_MISMATCH     = 0x0B,
    OTA_ERR_NOT_READY            = 0x0C,
} ota_status_t;

typedef struct {
    ota_opcode_t opcode;
    uint16_t seq;
    uint16_t len;
    const uint8_t *payload;
} ota_ctrl_frame_t;

typedef struct {
    uint32_t seq;
    uint32_t offset;
    uint16_t len;
    const uint8_t *data;
} ota_data_frame_t;

uint32_t ota_crc32(const uint8_t *data, size_t len);

bool ota_decode_ctrl_frame(const uint8_t *buf, size_t buf_len, ota_ctrl_frame_t *out);
size_t ota_encode_ctrl_frame(ota_opcode_t opcode, uint16_t seq, const uint8_t *payload,
                             uint16_t len, uint8_t *out_buf, size_t out_cap);

bool ota_decode_data_frame(const uint8_t *buf, size_t buf_len, ota_data_frame_t *out);
size_t ota_encode_data_frame(uint32_t seq, uint32_t offset, const uint8_t *data,
                             uint16_t len, uint8_t *out_buf, size_t out_cap);

#endif
