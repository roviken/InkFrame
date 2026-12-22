#pragma once
#include "panel_bus.h"

extern const panel_adapter_t ssd1683_c3;
bool ssd1683_sleep(panel_bus_t *bus);
bool ssd1683_test_frame(panel_bus_t *bus, bool clear);
