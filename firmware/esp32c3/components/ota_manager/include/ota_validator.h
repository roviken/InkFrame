#ifndef INKFRAME_OTA_VALIDATOR_H
#define INKFRAME_OTA_VALIDATOR_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "esp_partition.h"

/**
 * @brief Verify SHA-256 of written firmware in an OTA partition, then verify ECDSA P-256 signature.
 */
bool ota_validate_partition_image(const esp_partition_t *partition,
                                  uint32_t image_size,
                                  const uint8_t expected_sha256[32],
                                  const uint8_t *signature_der,
                                  size_t signature_len,
                                  const char *public_key_pem);

#endif
