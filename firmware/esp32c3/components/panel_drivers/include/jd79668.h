#pragma once
#include "panel_bus.h"
typedef panel_bus_t jd_bus_t;

extern const panel_adapter_t jd79668_c4;
bool jd_sleep(jd_bus_t *bus);
bool jd_test_frame(jd_bus_t *bus, bool clear);
