#include "ota_validator.h"

#include <string.h>

#include "esp_log.h"
#include "mbedtls/md.h"
#include "mbedtls/pk.h"
#include "mbedtls/sha256.h"

static const char *TAG = "ota_validator";

bool ota_validate_partition_image(const esp_partition_t *partition,
                                  uint32_t image_size,
                                  const uint8_t expected_sha256[32],
                                  const uint8_t *signature_der,
                                  size_t signature_len,
                                  const char *public_key_pem) {
    if (!partition || image_size == 0 || image_size > partition->size ||
        !expected_sha256 || !signature_der || signature_len == 0 || !public_key_pem) {
        return false;
    }

    mbedtls_sha256_context sha_ctx;
    mbedtls_sha256_init(&sha_ctx);
    if (mbedtls_sha256_starts(&sha_ctx, 0) != 0) {
        mbedtls_sha256_free(&sha_ctx);
        return false;
    }

    uint8_t buf[1024];
    uint32_t offset = 0;
    while (offset < image_size) {
        uint32_t chunk = image_size - offset;
        if (chunk > sizeof(buf)) chunk = sizeof(buf);
        if (esp_partition_read(partition, offset, buf, chunk) != ESP_OK) {
            ESP_LOGE(TAG, "Partition read failed at offset %u", (unsigned)offset);
            mbedtls_sha256_free(&sha_ctx);
            return false;
        }
        if (mbedtls_sha256_update(&sha_ctx, buf, chunk) != 0) {
            mbedtls_sha256_free(&sha_ctx);
            return false;
        }
        offset += chunk;
    }

    uint8_t actual_sha256[32];
    int sha_rc = mbedtls_sha256_finish(&sha_ctx, actual_sha256);
    mbedtls_sha256_free(&sha_ctx);
    if (sha_rc != 0) return false;

    if (memcmp(actual_sha256, expected_sha256, 32) != 0) {
        ESP_LOGE(TAG, "Firmware SHA-256 mismatch");
        return false;
    }

    mbedtls_pk_context pk;
    mbedtls_pk_init(&pk);
    int pk_rc = mbedtls_pk_parse_public_key(&pk, (const unsigned char *)public_key_pem,
                                            strlen(public_key_pem) + 1);
    if (pk_rc != 0) {
        ESP_LOGE(TAG, "Failed to parse release public key: -0x%04x", (unsigned)(-pk_rc));
        mbedtls_pk_free(&pk);
        return false;
    }

    int ver_rc = mbedtls_pk_verify(&pk, MBEDTLS_MD_SHA256, actual_sha256, 32,
                                   signature_der, signature_len);
    mbedtls_pk_free(&pk);
    if (ver_rc != 0) {
        ESP_LOGE(TAG, "Firmware signature invalid: -0x%04x", (unsigned)(-ver_rc));
        return false;
    }

    ESP_LOGI(TAG, "Firmware SHA-256 and ECDSA P-256 signature verified OK");
    return true;
}
