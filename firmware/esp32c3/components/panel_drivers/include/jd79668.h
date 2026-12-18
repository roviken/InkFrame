#pragma once
#include "panel_driver.h"

// Board callbacks are synchronous. ready waits for BUSY high.
typedef struct {
    bool (*reset_level)(bool high);
    void (*delay_ms)(unsigned ms);
    bool (*ready)(unsigned timeout_ms);
    bool (*command)(uint8_t cmd, const uint8_t *bytes, size_t count);
    bool (*data)(const uint8_t *bytes, size_t count);
    bool awake, pending;
} jd_bus_t;

extern const panel_adapter_t jd79668_c4;
bool jd_sleep(jd_bus_t *bus);
bool jd_test_frame(jd_bus_t *bus, bool clear);
