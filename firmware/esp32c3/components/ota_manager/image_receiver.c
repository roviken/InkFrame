#include "image_receiver.h"

#include <string.h>

#include "esp_log.h"
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "ota_protocol.h"
#include "ota_receiver.h"

static const char *TAG = "img_rx";

#define IMG_CTRL_MAGIC_0 0x49u /* 'I' */
#define IMG_CTRL_MAGIC_1 0x4Du /* 'M' */
#define IMG_CTRL_HEADER_SIZE 7u
#define IMG_DATA_HEADER_SIZE 11u
#define IMG_CRC_SIZE 4u
#define IMG_CHUNK_SIZE 200u
#define IMG_WINDOW_SIZE 4u

typedef enum {
    IMG_STATE_IDLE = 0,
    IMG_STATE_RECEIVING,
    IMG_STATE_REFRESHING,
} img_state_t;

static uint8_t s_frame_buf[IMG_FRAME_BYTES];

static struct {
    img_state_t state;
    uint32_t total_size;
    uint32_t expected_crc;
    uint32_t received_bytes;
    uint32_t expected_seq;
    img_send_response_fn send_fn;
    void *send_ctx;
    img_present_fn present_fn;
    void *present_ctx;
} s_img = {0};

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

static void send_ctrl(img_opcode_t op, uint16_t seq, const uint8_t *payload, uint16_t len) {
    if (!s_img.send_fn) return;
    uint8_t buf[64];
    size_t total = IMG_CTRL_HEADER_SIZE + (size_t)len + IMG_CRC_SIZE;
    if (total > sizeof(buf)) return;
    buf[0] = IMG_CTRL_MAGIC_0;
    buf[1] = IMG_CTRL_MAGIC_1;
    buf[2] = (uint8_t)op;
    write_u16_le(&buf[3], seq);
    write_u16_le(&buf[5], len);
    for (uint16_t i = 0; i < len; ++i) buf[IMG_CTRL_HEADER_SIZE + i] = payload[i];
    uint32_t crc = ota_crc32(buf, IMG_CTRL_HEADER_SIZE + len);
    write_u32_le(&buf[IMG_CTRL_HEADER_SIZE + len], crc);
    s_img.send_fn(buf, total, s_img.send_ctx);
}

static void send_result(uint16_t seq, img_status_t st) {
    uint8_t p[1] = {(uint8_t)st};
    send_ctrl(IMG_OP_RESULT, seq, p, 1);
}

static void send_ack(uint16_t seq, img_status_t st) {
    uint8_t p[9];
    p[0] = (uint8_t)st;
    write_u32_le(&p[1], s_img.received_bytes);
    write_u32_le(&p[5], s_img.expected_seq);
    send_ctrl(IMG_OP_ACK, seq, p, sizeof(p));
}

static void refresh_task(void *arg) {
    uint16_t seq = (uint16_t)(uintptr_t)arg;
    bool ok = false;
    if (s_img.present_fn) {
        ok = s_img.present_fn(s_frame_buf, s_img.total_size, s_img.present_ctx);
    }
    s_img.state = IMG_STATE_IDLE;
    send_result(seq, ok ? IMG_STATUS_OK : IMG_ERR_DISPLAY_FAIL);
    vTaskDelete(NULL);
}

void image_receiver_init(img_send_response_fn send_fn, void *send_ctx,
                         img_present_fn present_fn, void *present_ctx) {
    memset(&s_img, 0, sizeof(s_img));
    s_img.send_fn = send_fn;
    s_img.send_ctx = send_ctx;
    s_img.present_fn = present_fn;
    s_img.present_ctx = present_ctx;
    s_img.state = IMG_STATE_IDLE;
}

bool image_receiver_is_active(void) {
    return s_img.state != IMG_STATE_IDLE;
}

void image_receiver_on_ble_disconnect(void) {
    if (s_img.state == IMG_STATE_RECEIVING) {
        s_img.state = IMG_STATE_IDLE;
        s_img.received_bytes = 0;
        s_img.expected_seq = 0;
    }
}

void image_receiver_on_control(const uint8_t *buf, size_t len) {
    if (!buf || len < IMG_CTRL_HEADER_SIZE + IMG_CRC_SIZE) return;
    if (buf[0] != IMG_CTRL_MAGIC_0 || buf[1] != IMG_CTRL_MAGIC_1) return;

    uint16_t plen = read_u16_le(&buf[5]);
    if (len != IMG_CTRL_HEADER_SIZE + (size_t)plen + IMG_CRC_SIZE) return;
    if (read_u32_le(&buf[IMG_CTRL_HEADER_SIZE + plen]) !=
        ota_crc32(buf, IMG_CTRL_HEADER_SIZE + plen)) {
        send_ack(0, IMG_ERR_CRC_MISMATCH);
        return;
    }

    img_opcode_t op = (img_opcode_t)buf[2];
    uint16_t seq = read_u16_le(&buf[3]);
    const uint8_t *payload = (plen > 0) ? &buf[IMG_CTRL_HEADER_SIZE] : NULL;

    switch (op) {
        // Different opcodes prevent same-size C3 and C4 frames being confused.
#ifdef INKFRAME_SSD1683
        case IMG_OP_BEGIN_BWR: {
#else
        case IMG_OP_BEGIN: {
#endif
            if (plen < 12) {
                send_result(seq, IMG_ERR_BAD_STATE);
                return;
            }
            if (ota_receiver_is_active() || s_img.state != IMG_STATE_IDLE) {
                send_result(seq, IMG_ERR_BUSY);
                return;
            }
            uint32_t total = read_u32_le(&payload[0]);
            uint32_t crc = read_u32_le(&payload[4]);
            uint16_t w = read_u16_le(&payload[8]);
            uint16_t h = read_u16_le(&payload[10]);
            if (total != IMG_FRAME_BYTES || w != 400 || h != 300) {
                send_result(seq, IMG_ERR_BAD_SIZE);
                return;
            }
            s_img.total_size = total;
            s_img.expected_crc = crc;
            s_img.received_bytes = 0;
            s_img.expected_seq = 0;
            s_img.state = IMG_STATE_RECEIVING;

            uint8_t info[8];
            write_u32_le(&info[0], IMG_FRAME_BYTES);
            write_u16_le(&info[4], IMG_CHUNK_SIZE);
            write_u16_le(&info[6], IMG_WINDOW_SIZE);
            send_ctrl(IMG_OP_INFO, seq, info, sizeof(info));
            break;
        }
        case IMG_OP_ABORT:
            if (s_img.state == IMG_STATE_RECEIVING) {
                s_img.state = IMG_STATE_IDLE;
                s_img.received_bytes = 0;
                s_img.expected_seq = 0;
            }
            send_result(seq, IMG_STATUS_OK);
            break;
        case IMG_OP_COMMIT: {
            if (s_img.state != IMG_STATE_RECEIVING ||
                s_img.received_bytes != s_img.total_size) {
                send_result(seq, IMG_ERR_BAD_STATE);
                return;
            }
            uint32_t actual_crc = ota_crc32(s_frame_buf, s_img.total_size);
            if (actual_crc != s_img.expected_crc) {
                s_img.state = IMG_STATE_IDLE;
                s_img.received_bytes = 0;
                s_img.expected_seq = 0;
                send_result(seq, IMG_ERR_CRC_MISMATCH);
                return;
            }
            s_img.state = IMG_STATE_REFRESHING;
            ESP_LOGI(TAG, "Image CRC OK (%u B); starting e-paper refresh...",
                     (unsigned)s_img.total_size);
            if (xTaskCreate(refresh_task, "img_refresh", 4096,
                            (void *)(uintptr_t)seq, 5, NULL) != pdPASS) {
                s_img.state = IMG_STATE_IDLE;
                send_result(seq, IMG_ERR_DISPLAY_FAIL);
            }
            break;
        }
        default:
            send_result(seq, IMG_ERR_BAD_STATE);
            break;
    }
}

void image_receiver_on_data(const uint8_t *buf, size_t len) {
    if (s_img.state != IMG_STATE_RECEIVING) {
        send_ack(0, IMG_ERR_BAD_STATE);
        return;
    }
    if (!buf || len < IMG_DATA_HEADER_SIZE + IMG_CRC_SIZE || buf[0] != (uint8_t)IMG_OP_DATA) {
        send_ack((uint16_t)(s_img.expected_seq & 0xFFFFu), IMG_ERR_CRC_MISMATCH);
        return;
    }
    uint16_t plen = read_u16_le(&buf[9]);
    if (len != IMG_DATA_HEADER_SIZE + (size_t)plen + IMG_CRC_SIZE ||
        read_u32_le(&buf[IMG_DATA_HEADER_SIZE + plen]) !=
            ota_crc32(buf, IMG_DATA_HEADER_SIZE + plen)) {
        send_ack((uint16_t)(s_img.expected_seq & 0xFFFFu), IMG_ERR_CRC_MISMATCH);
        return;
    }

    uint32_t seq = read_u32_le(&buf[1]);
    uint32_t offset = read_u32_le(&buf[5]);
    if (seq < s_img.expected_seq) {
        send_ack((uint16_t)((s_img.expected_seq - 1u) & 0xFFFFu), IMG_STATUS_OK);
        return;
    }
    if (seq > s_img.expected_seq) {
        send_ack((uint16_t)(s_img.expected_seq & 0xFFFFu), IMG_ERR_SEQ_MISMATCH);
        return;
    }
    if (offset != s_img.received_bytes || plen == 0u ||
        plen > s_img.total_size - s_img.received_bytes) {
        send_ack((uint16_t)(s_img.expected_seq & 0xFFFFu), IMG_ERR_OFFSET_MISMATCH);
        return;
    }

    memcpy(&s_frame_buf[offset], &buf[IMG_DATA_HEADER_SIZE], plen);
    s_img.received_bytes += plen;
    s_img.expected_seq += 1u;

    if ((s_img.expected_seq % IMG_WINDOW_SIZE) == 0u ||
        s_img.received_bytes == s_img.total_size) {
        send_ack((uint16_t)(seq & 0xFFFFu), IMG_STATUS_OK);
    }
}
