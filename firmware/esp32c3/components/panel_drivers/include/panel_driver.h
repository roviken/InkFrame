#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// A board supplies static bindings after panel, waveform and memory validation.
// The adapter owns power, SPI, pixel layout checks and refresh sequencing.
typedef struct {
    const char *id;
    const char *ic;
    bool (*init)(void *context);
    bool (*write)(void *context, const uint8_t *payload, size_t length);
    bool (*refresh)(void *context);
} panel_adapter_t;

typedef struct {
    const char *profile_id;
    unsigned width, height;
    const char *color_id;
    unsigned color_count;
    const char *encoding;
    unsigned encoding_version;
    size_t max_frame;
    const panel_adapter_t *adapter;
    void *context;
} panel_binding_t;
