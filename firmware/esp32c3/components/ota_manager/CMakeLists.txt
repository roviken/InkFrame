idf_component_register(
    SRCS
        "ota_flash_check.c"
        "ota_protocol.c"
        "ota_validator.c"
        "ota_rollback.c"
        "ota_receiver.c"
        "image_receiver.c"
        "ota_ble_service.c"
    INCLUDE_DIRS "include"
    REQUIRES spi_flash app_update esp_partition mbedtls esp_system log
    PRIV_REQUIRES bt esp_app_format
)
if(INKFRAME_PANEL STREQUAL "C3")
    target_compile_definitions(${COMPONENT_LIB} PRIVATE INKFRAME_SSD1683=1)
endif()
