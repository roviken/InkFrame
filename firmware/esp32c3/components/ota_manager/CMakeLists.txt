set(OTA_SRCS
    "ota_flash_check.c"
    "ota_protocol.c"
    "ota_validator.c"
    "ota_rollback.c"
    "ota_receiver.c"
    "ota_ble_service.c"
)

set(OTA_REQS spi_flash app_update esp_partition mbedtls esp_system log)
if(CONFIG_BT_ENABLED AND CONFIG_BT_NIMBLE_ENABLED)
    list(APPEND OTA_REQS bt)
endif()

idf_component_register(
    SRCS ${OTA_SRCS}
    INCLUDE_DIRS "include"
    REQUIRES ${OTA_REQS}
)
