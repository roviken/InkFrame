cmake_minimum_required(VERSION 3.16)
set(IDF_TARGET "esp32c3")
set(INKFRAME_PANEL "C4" CACHE STRING "C3 (SSD1683) or C4 (JD79668)")
if(NOT INKFRAME_PANEL MATCHES "^(C3|C4)$")
    message(FATAL_ERROR "INKFRAME_PANEL must be C3 or C4")
endif()

set(_inkframe_defaults_src "")
if(DEFINED SDKCONFIG_DEFAULTS AND NOT "${SDKCONFIG_DEFAULTS}" STREQUAL "")
    set(_inkframe_defaults_src "${SDKCONFIG_DEFAULTS}")
elseif(DEFINED ENV{SDKCONFIG_DEFAULTS} AND NOT "$ENV{SDKCONFIG_DEFAULTS}" STREQUAL "")
    set(_inkframe_defaults_src "$ENV{SDKCONFIG_DEFAULTS}")
endif()

if(DEFINED INKFRAME_FLASH_SIZE AND NOT "${INKFRAME_FLASH_SIZE}" STREQUAL "")
    string(TOLOWER "${INKFRAME_FLASH_SIZE}" _inkframe_flash)
    if(_inkframe_flash STREQUAL "4mb")
        set(_inkframe_other_flash "8mb")
    elseif(_inkframe_flash STREQUAL "8mb")
        set(_inkframe_other_flash "4mb")
    else()
        message(FATAL_ERROR
            "Unsupported INKFRAME_FLASH_SIZE='${INKFRAME_FLASH_SIZE}'. Expected '4mb' or '8mb'.")
    endif()

    if(_inkframe_defaults_src STREQUAL "")
        set(SDKCONFIG_DEFAULTS
            "${CMAKE_CURRENT_LIST_DIR}/sdkconfig.defaults;${CMAKE_CURRENT_LIST_DIR}/sdkconfig.defaults.${_inkframe_flash}")
        set(_inkframe_defaults_src "${SDKCONFIG_DEFAULTS}")
    else()
        string(FIND "${_inkframe_defaults_src}" "sdkconfig.defaults.${_inkframe_flash}" _has_expected_overlay)
        string(FIND "${_inkframe_defaults_src}" "sdkconfig.defaults.${_inkframe_other_flash}" _has_other_overlay)
        if(_has_expected_overlay EQUAL -1 OR NOT _has_other_overlay EQUAL -1)
            message(FATAL_ERROR
                "INKFRAME_FLASH_SIZE='${_inkframe_flash}' conflicts with SDKCONFIG_DEFAULTS='${_inkframe_defaults_src}'.")
        endif()
    endif()

    if(NOT DEFINED SDKCONFIG OR "${SDKCONFIG}" STREQUAL "")
        set(SDKCONFIG "${CMAKE_BINARY_DIR}/sdkconfig")
    endif()
endif()

set(_inkframe_sdkconfig "${CMAKE_CURRENT_LIST_DIR}/sdkconfig")
if(DEFINED SDKCONFIG AND NOT "${SDKCONFIG}" STREQUAL "")
    get_filename_component(_inkframe_sdkconfig "${SDKCONFIG}" ABSOLUTE BASE_DIR "${CMAKE_CURRENT_LIST_DIR}")
endif()

if(_inkframe_defaults_src STREQUAL "" AND NOT EXISTS "${_inkframe_sdkconfig}")
    message(FATAL_ERROR
        "Flash size configuration is required for InkFrame ESP32-C3.\n"
        "Use: python3 scripts/build.py --flash 4mb|8mb|all\n"
        "Or pass: -DINKFRAME_FLASH_SIZE=4mb|8mb (recommended with an isolated -B build/<size> directory).")
endif()

include($ENV{IDF_PATH}/tools/cmake/project.cmake)
project(inkframe)
