#include "display_manager.h"
#include <assert.h>
#include <string.h>

static int refreshed;
static bool init(void *ctx) { return ctx != NULL; }
static bool write_frame(void *ctx, const uint8_t *data, size_t n) {
    return ctx && data && n == 2 && data[0] == 7;
}
static bool refresh(void *ctx) { ++refreshed; return ctx != NULL; }

int main(void) {
    display_manager_t m = {0};
    const panel_adapter_t adapter = {"fixture", "test", init, write_frame, refresh};
    const panel_binding_t binding = {"test_1", 3, 1, "test_colors", 2,
                                      "test_fixture", 1, 2, &adapter, &refreshed};
    const panel_binding_t duplicate[] = {binding, binding};
    const uint8_t payload[] = {7, 4};
    char msg[512];
    assert(!display_bind(&m, &binding, 1, "unknown"));
    assert(!display_bind(&m, duplicate, 2, "test_1"));
    assert(!display_capabilities(&m, 1, msg, sizeof msg));
    assert(display_bind(&m, &binding, 1, "test_1"));
    assert(!display_capabilities(&m, 0, msg, sizeof msg));
    assert(!display_capabilities(&m, 1, msg, 4));
    size_t n = display_capabilities(&m, 1, msg, sizeof msg);
    assert(n && n == strlen(msg) && strstr(msg, "\"profile_id\":\"test_1\""));
    assert(!display_present(&m, "other", "test_fixture", 1, payload, 2));
    assert(!display_present(&m, "test_1", "test_fixture", 2, payload, 2));
    assert(!display_present(&m, "test_1", "test_fixture", 1, payload, 3));
    assert(!display_present(&m, "test_1", "test_fixture", 1, payload, 1));
    assert(!refreshed);
    assert(display_present(&m, "test_1", "test_fixture", 1, payload, 2));
    assert(refreshed == 1);
    assert(!display_bind(&m, NULL, 0, NULL) && !m.active);
    return 0;
}
