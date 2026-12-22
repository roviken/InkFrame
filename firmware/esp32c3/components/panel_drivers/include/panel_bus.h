#pragma once
#include "panel_driver.h"

// Board callbacks are synchronous. ready waits for the configured idle level.
typedef struct {
    bool (*reset_level)(bool high);
    void (*delay_ms)(unsigned ms);
    bool (*ready)(unsigned timeout_ms);
    bool (*command)(uint8_t cmd, const uint8_t *bytes, size_t count);
    bool (*data)(const uint8_t *bytes, size_t count);
    bool awake, pending;
    // Optional for panels that do not require an observed BUSY assertion.
    bool (*wait_busy)(unsigned timeout_ms);
} panel_bus_t;
