#include "ota_receiver.h"

#include <string.h>

#include "esp_log.h"
#include "esp_ota_ops.h"
#include "esp_system.h"
#include "image_receiver.h"
#include "ota_flash_check.h"
#include "ota_validator.h"

static const char *TAG = "ota_receiver";

#define OTA_MAX_SIG_LEN 128u
#define OTA_CHUNK_SIZE 240u
#define OTA_WINDOW_SIZE 4u

typedef struct {
    ota_receiver_state_t state;
    char device_model[16];
    const char *public_key_pem;
    ota_send_response_fn send_fn;
    void *send_ctx;

    uint32_t session_id;
    uint32_t total_size;
    uint32_t received_bytes;
    uint32_t expected_seq;
    uint8_t expected_sha256[32];
    uint8_t signature[OTA_MAX_SIG_LEN];
    uint16_t signature_len;

    const esp_partition_t *target_part;
    esp_ota_handle_t ota_handle;
    bool handle_open;
} ota_ctx_t;

static ota_ctx_t s_ota = {0};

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

static uint32_t read_u32_le(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) |
           ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static void send_ctrl(ota_opcode_t op, uint16_t seq, const uint8_t *payload, uint16_t len) {
    if (!s_ota.send_fn) return;
    uint8_t buf[128];
    size_t n = ota_encode_ctrl_frame(op, seq, payload, len, buf, sizeof(buf));
    if (n > 0) {
        s_ota.send_fn(buf, n, s_ota.send_ctx);
    }
}

static void send_ack(uint16_t seq, ota_status_t status) {
    uint8_t p[9];
    p[0] = (uint8_t)status;
    write_u32_le(&p[1], s_ota.received_bytes);
    write_u32_le(&p[5], s_ota.expected_seq);
    send_ctrl(OTA_OP_ACK, seq, p, sizeof(p));
}

static void send_progress(uint16_t seq) {
    uint8_t p[9];
    uint8_t pct = (s_ota.total_size > 0)
                      ? (uint8_t)((uint64_t)s_ota.received_bytes * 100u / s_ota.total_size)
                      : 0u;
    p[0] = pct;
    write_u32_le(&p[1], s_ota.received_bytes);
    write_u32_le(&p[5], s_ota.total_size);
    send_ctrl(OTA_OP_PROGRESS, seq, p, sizeof(p));
}

static void send_info(uint16_t seq) {
    uint8_t p[15];
    uint32_t max_slot = s_ota.target_part ? s_ota.target_part->size : 0u;
    p[0] = (uint8_t)s_ota.state;
    write_u32_le(&p[1], max_slot);
    write_u16_le(&p[5], OTA_CHUNK_SIZE);
    write_u16_le(&p[7], OTA_WINDOW_SIZE);
    write_u32_le(&p[9], s_ota.received_bytes);
    write_u16_le(&p[13], (uint16_t)(s_ota.expected_seq & 0xFFFFu));
    send_ctrl(OTA_OP_INFO, seq, p, sizeof(p));
}

static void send_result(uint16_t seq, ota_status_t status) {
    uint8_t p[1] = {(uint8_t)status};
    send_ctrl(OTA_OP_RESULT, seq, p, sizeof(p));
}

static void cleanup_session(void) {
    if (s_ota.handle_open) {
        esp_ota_abort(s_ota.ota_handle);
        s_ota.handle_open = false;
    }
    s_ota.state = OTA_STATE_IDLE;
    s_ota.session_id = 0;
    s_ota.total_size = 0;
    s_ota.received_bytes = 0;
    s_ota.expected_seq = 0;
    s_ota.signature_len = 0;
    s_ota.target_part = NULL;
}

void ota_receiver_init(const char *device_model,
                       const char *public_key_pem,
                       ota_send_response_fn send_fn,
                       void *send_ctx) {
    memset(&s_ota, 0, sizeof(s_ota));
    if (device_model) {
        strncpy(s_ota.device_model, device_model, sizeof(s_ota.device_model) - 1);
    }
    s_ota.public_key_pem = public_key_pem;
    s_ota.send_fn = send_fn;
    s_ota.send_ctx = send_ctx;
    s_ota.state = OTA_STATE_IDLE;
}

bool ota_receiver_is_active(void) {
    return s_ota.state == OTA_STATE_RECEIVING ||
           s_ota.state == OTA_STATE_PAUSED ||
           s_ota.state == OTA_STATE_VERIFIED;
}

ota_receiver_state_t ota_receiver_state(void) {
    return s_ota.state;
}

void ota_receiver_on_ble_disconnect(void) {
    if (s_ota.state == OTA_STATE_RECEIVING) {
        s_ota.state = OTA_STATE_PAUSED;
        ESP_LOGW(TAG, "BLE disconnected during OTA; paused at %u/%u bytes",
                 (unsigned)s_ota.received_bytes, (unsigned)s_ota.total_size);
    }
}

void ota_receiver_on_control(const uint8_t *buf, size_t len) {
    ota_ctrl_frame_t frame;
    if (!ota_decode_ctrl_frame(buf, len, &frame)) {
        send_ack(0, OTA_ERR_CRC_MISMATCH);
        return;
    }

    switch (frame.opcode) {
        case OTA_OP_BEGIN: {
            /* Payload: [session_id:4][total_size:4][sha256:32][model_len:1][model][sig_len:2][sig] */
            if (frame.len < 43) {
                send_result(frame.seq, OTA_ERR_BAD_STATE);
                return;
            }
            if (image_receiver_is_active() ||
                (s_ota.state != OTA_STATE_IDLE && s_ota.state != OTA_STATE_ERROR)) {
                send_result(frame.seq, OTA_ERR_BUSY);
                return;
            }

            ota_flash_info_t flash_info;
            if (!ota_check_flash_and_partitions(&flash_info)) {
                send_result(frame.seq, OTA_ERR_NO_SPACE);
                return;
            }

            uint32_t session_id = read_u32_le(&frame.payload[0]);
            uint32_t total_size = read_u32_le(&frame.payload[4]);
            uint8_t model_len = frame.payload[40];
            if (41u + model_len + 2u > frame.len) {
                send_result(frame.seq, OTA_ERR_BAD_STATE);
                return;
            }
            if (model_len != strlen(s_ota.device_model) ||
                memcmp(&frame.payload[41], s_ota.device_model, model_len) != 0) {
                send_result(frame.seq, OTA_ERR_MODEL_INCOMPATIBLE);
                return;
            }

            size_t sig_off = 41u + model_len;
            uint16_t sig_len = (uint16_t)frame.payload[sig_off] |
                               ((uint16_t)frame.payload[sig_off + 1] << 8);
            if (sig_len == 0 || sig_len > OTA_MAX_SIG_LEN ||
                sig_off + 2u + sig_len > frame.len) {
                send_result(frame.seq, OTA_ERR_SIGNATURE_INVALID);
                return;
            }

            const esp_partition_t *next = esp_ota_get_next_update_partition(NULL);
            if (!next || total_size == 0 || total_size > next->size) {
                send_result(frame.seq, OTA_ERR_NO_SPACE);
                return;
            }

            esp_ota_handle_t handle = 0;
            if (esp_ota_begin(next, OTA_SIZE_UNKNOWN, &handle) != ESP_OK) {
                send_result(frame.seq, OTA_ERR_FLASH_WRITE);
                return;
            }

            s_ota.session_id = session_id;
            s_ota.total_size = total_size;
            s_ota.received_bytes = 0;
            s_ota.expected_seq = 0;
            memcpy(s_ota.expected_sha256, &frame.payload[8], 32);
            memcpy(s_ota.signature, &frame.payload[sig_off + 2u], sig_len);
            s_ota.signature_len = sig_len;
            s_ota.target_part = next;
            s_ota.ota_handle = handle;
            s_ota.handle_open = true;
            s_ota.state = OTA_STATE_RECEIVING;

            send_info(frame.seq);
            break;
        }
        case OTA_OP_PAUSE:
            if (s_ota.state == OTA_STATE_RECEIVING) {
                s_ota.state = OTA_STATE_PAUSED;
                send_ack(frame.seq, OTA_STATUS_OK);
            } else {
                send_ack(frame.seq, OTA_ERR_BAD_STATE);
            }
            break;
        case OTA_OP_RESUME: {
            if (frame.len < 4 || s_ota.state != OTA_STATE_PAUSED) {
                send_result(frame.seq, OTA_ERR_BAD_STATE);
                return;
            }
            uint32_t sid = read_u32_le(frame.payload);
            if (sid != s_ota.session_id) {
                send_result(frame.seq, OTA_ERR_SESSION_MISMATCH);
                return;
            }
            s_ota.state = OTA_STATE_RECEIVING;
            send_info(frame.seq);
            break;
        }
        case OTA_OP_ABORT:
            cleanup_session();
            send_result(frame.seq, OTA_STATUS_OK);
            break;
        case OTA_OP_VERIFY:
            if (s_ota.state != OTA_STATE_RECEIVING ||
                s_ota.received_bytes != s_ota.total_size ||
                !s_ota.handle_open) {
                send_result(frame.seq, OTA_ERR_NOT_READY);
                return;
            }
            if (esp_ota_end(s_ota.ota_handle) != ESP_OK) {
                s_ota.handle_open = false;
                cleanup_session();
                send_result(frame.seq, OTA_ERR_FLASH_WRITE);
                return;
            }
            s_ota.handle_open = false;

            if (!ota_validate_partition_image(
                    s_ota.target_part, s_ota.total_size, s_ota.expected_sha256,
                    s_ota.signature, s_ota.signature_len, s_ota.public_key_pem)) {
                cleanup_session();
                send_result(frame.seq, OTA_ERR_SIGNATURE_INVALID);
                return;
            }
            s_ota.state = OTA_STATE_VERIFIED;
            send_result(frame.seq, OTA_STATUS_OK);
            break;
        case OTA_OP_COMMIT:
            if (s_ota.state != OTA_STATE_VERIFIED || !s_ota.target_part) {
                send_result(frame.seq, OTA_ERR_BAD_STATE);
                return;
            }
            if (esp_ota_set_boot_partition(s_ota.target_part) != ESP_OK) {
                cleanup_session();
                send_result(frame.seq, OTA_ERR_FLASH_WRITE);
                return;
            }
            send_result(frame.seq, OTA_STATUS_OK);
            ESP_LOGI(TAG, "Boot partition switched to %s; restarting...",
                     s_ota.target_part->label);
            esp_restart();
            break;
        default:
            send_result(frame.seq, OTA_ERR_BAD_STATE);
            break;
    }
}

void ota_receiver_on_data(const uint8_t *buf, size_t len) {
    if (s_ota.state != OTA_STATE_RECEIVING || !s_ota.handle_open) {
        send_ack(0, OTA_ERR_BAD_STATE);
        return;
    }

    ota_data_frame_t df;
    if (!ota_decode_data_frame(buf, len, &df)) {
        send_ack((uint16_t)(s_ota.expected_seq & 0xFFFFu), OTA_ERR_CRC_MISMATCH);
        return;
    }

    if (df.seq < s_ota.expected_seq) {
        send_ack((uint16_t)((s_ota.expected_seq - 1u) & 0xFFFFu), OTA_STATUS_OK);
        return;
    }
    if (df.seq > s_ota.expected_seq) {
        send_ack((uint16_t)(s_ota.expected_seq & 0xFFFFu), OTA_ERR_SEQ_MISMATCH);
        return;
    }
    if (df.offset != s_ota.received_bytes || df.len == 0u ||
        df.len > s_ota.total_size - s_ota.received_bytes) {
        send_ack((uint16_t)(s_ota.expected_seq & 0xFFFFu), OTA_ERR_OFFSET_MISMATCH);
        return;
    }

    if (esp_ota_write(s_ota.ota_handle, df.data, df.len) != ESP_OK) {
        cleanup_session();
        send_result((uint16_t)(df.seq & 0xFFFFu), OTA_ERR_FLASH_WRITE);
        return;
    }

    s_ota.received_bytes += df.len;
    s_ota.expected_seq += 1u;

    if ((s_ota.expected_seq % OTA_WINDOW_SIZE) == 0u ||
        s_ota.received_bytes == s_ota.total_size) {
        send_ack((uint16_t)(df.seq & 0xFFFFu), OTA_STATUS_OK);
        send_progress((uint16_t)(df.seq & 0xFFFFu));
    }
}
