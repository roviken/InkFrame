#ifndef INKFRAME_OTA_ROLLBACK_H
#define INKFRAME_OTA_ROLLBACK_H

#include <stdbool.h>

typedef bool (*ota_self_test_fn)(void);

/**
 * @brief Check if the running OTA image is pending verification; run self-test
 *        and either confirm validity or roll back to the previous OTA partition.
 */
bool ota_confirm_or_rollback_on_boot(ota_self_test_fn self_test);

#endif
