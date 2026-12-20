#include "ota_protocol.h"

static uint16_t read_u16_le(const uint8_t *p) {
    return (uint16_t)p[0] | ((uint16_t)p[1] << 8);
}

static uint32_t read_u32_le(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) |
           ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static void write_u16_le(uint8_t *p, uint16_t v) {
    p[0] = (uint8_t)(v & 0xFFu);
    p[1] = (uint8_t)((v >> 8) & 0xFFu);
}

static void write_u32_le(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)(v & 0xFFu);
    p[1] = (uint8_t)((v >> 8) & 0xFFu);
    p[2] = (uint8_t)((v >> 16) & 0xFFu);
    p[3] = (uint8_t)((v >> 24) & 0xFFu);
}

uint32_t ota_crc32(const uint8_t *data, size_t len) {
    uint32_t crc = 0xFFFFFFFFu;
    for (size_t i = 0; i < len; ++i) {
        crc ^= data[i];
        for (int b = 0; b < 8; ++b) {
            uint32_t mask = (uint32_t)-(int32_t)(crc & 1u);
            crc = (crc >> 1) ^ (0xEDB88320u & mask);
        }
    }
    return ~crc;
}

bool ota_decode_ctrl_frame(const uint8_t *buf, size_t buf_len, ota_ctrl_frame_t *out) {
    if (!buf || !out || buf_len < OTA_CTRL_HEADER_SIZE + OTA_CRC_SIZE) return false;
    if (buf[0] != OTA_CTRL_MAGIC_0 || buf[1] != OTA_CTRL_MAGIC_1) return false;

    uint16_t len = read_u16_le(&buf[5]);
    if (buf_len != OTA_CTRL_HEADER_SIZE + (size_t)len + OTA_CRC_SIZE) return false;

    uint32_t expected_crc = read_u32_le(&buf[OTA_CTRL_HEADER_SIZE + len]);
    uint32_t actual_crc = ota_crc32(buf, OTA_CTRL_HEADER_SIZE + len);
    if (expected_crc != actual_crc) return false;

    out->opcode = (ota_opcode_t)buf[2];
    out->seq = read_u16_le(&buf[3]);
    out->len = len;
    out->payload = (len > 0) ? &buf[OTA_CTRL_HEADER_SIZE] : NULL;
    return true;
}

size_t ota_encode_ctrl_frame(ota_opcode_t opcode, uint16_t seq, const uint8_t *payload,
                             uint16_t len, uint8_t *out_buf, size_t out_cap) {
    size_t total = OTA_CTRL_HEADER_SIZE + (size_t)len + OTA_CRC_SIZE;
    if (!out_buf || out_cap < total) return 0;
    if (len > 0 && !payload) return 0;

    out_buf[0] = OTA_CTRL_MAGIC_0;
    out_buf[1] = OTA_CTRL_MAGIC_1;
    out_buf[2] = (uint8_t)opcode;
    write_u16_le(&out_buf[3], seq);
    write_u16_le(&out_buf[5], len);
    for (uint16_t i = 0; i < len; ++i) {
        out_buf[OTA_CTRL_HEADER_SIZE + i] = payload[i];
    }
    uint32_t crc = ota_crc32(out_buf, OTA_CTRL_HEADER_SIZE + len);
    write_u32_le(&out_buf[OTA_CTRL_HEADER_SIZE + len], crc);
    return total;
}

bool ota_decode_data_frame(const uint8_t *buf, size_t buf_len, ota_data_frame_t *out) {
    if (!buf || !out || buf_len < OTA_DATA_HEADER_SIZE + OTA_CRC_SIZE) return false;
    if (buf[0] != (uint8_t)OTA_OP_DATA) return false;

    uint16_t len = read_u16_le(&buf[9]);
    if (buf_len != OTA_DATA_HEADER_SIZE + (size_t)len + OTA_CRC_SIZE) return false;

    uint32_t expected_crc = read_u32_le(&buf[OTA_DATA_HEADER_SIZE + len]);
    uint32_t actual_crc = ota_crc32(buf, OTA_DATA_HEADER_SIZE + len);
    if (expected_crc != actual_crc) return false;

    out->seq = read_u32_le(&buf[1]);
    out->offset = read_u32_le(&buf[5]);
    out->len = len;
    out->data = (len > 0) ? &buf[OTA_DATA_HEADER_SIZE] : NULL;
    return true;
}

size_t ota_encode_data_frame(uint32_t seq, uint32_t offset, const uint8_t *data,
                             uint16_t len, uint8_t *out_buf, size_t out_cap) {
    size_t total = OTA_DATA_HEADER_SIZE + (size_t)len + OTA_CRC_SIZE;
    if (!out_buf || out_cap < total) return 0;
    if (len > 0 && !data) return 0;

    out_buf[0] = (uint8_t)OTA_OP_DATA;
    write_u32_le(&out_buf[1], seq);
    write_u32_le(&out_buf[5], offset);
    write_u16_le(&out_buf[9], len);
    for (uint16_t i = 0; i < len; ++i) {
        out_buf[OTA_DATA_HEADER_SIZE + i] = data[i];
    }
    uint32_t crc = ota_crc32(out_buf, OTA_DATA_HEADER_SIZE + len);
    write_u32_le(&out_buf[OTA_DATA_HEADER_SIZE + len], crc);
    return total;
}
