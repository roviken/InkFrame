#include "ssd1683.h"
#include <string.h>

// GDEY042Z98 full update only. Each RAM plane has 50 bytes per row.
enum { PLANE = 50 * 300, TIMEOUT_MS = 35000 };
static bool window(panel_bus_t *b) {
    const uint8_t entry = 3, x[] = {0,49}, y[] = {0,0,43,1};
    return b->command(0x11,&entry,1) && b->command(0x44,x,2) &&
           b->command(0x45,y,4) && b->command(0x4e,x,1) && b->command(0x4f,y,2);
}

static bool init(void *ctx) {
    panel_bus_t *b = ctx;
    if (!b || !b->reset_level || !b->delay_ms || !b->ready ||
        !b->wait_busy || !b->command || !b->data) return false;
    b->awake = b->pending = false;
    if (!b->reset_level(true)) return false;
    b->delay_ms(10);
    if (!b->reset_level(false)) return false;
    b->delay_ms(10);
    if (!b->reset_level(true)) return false;
    b->delay_ms(10);
    if (!b->ready(2000) || !b->command(0x12,NULL,0)) return false;
    b->delay_ms(10);
    const uint8_t gate[] = {43,1,0}, border = 5, sensor = 0x80;
    b->awake = b->ready(2000) && b->command(1,gate,3) &&
        b->command(0x3c,&border,1) && b->command(0x18,&sensor,1);
    return b->awake;
}

static bool frame(void *ctx, const uint8_t *bytes, size_t n) {
    panel_bus_t *b = ctx;
    if (!b || !b->awake || b->pending || !bytes || n != PLANE*2) return false;
    b->pending = window(b) && b->command(0x24,NULL,0) && b->data(bytes,PLANE) &&
        window(b) && b->command(0x26,NULL,0) && b->data(bytes+PLANE,PLANE);
    b->awake = b->pending;
    return b->pending;
}

static bool refresh(void *ctx) {
    panel_bus_t *b = ctx;
    if (!b || !b->pending) return false;
    b->pending = b->awake = false;
    const uint8_t full = 0xf7;
    if (!b->command(0x22,&full,1) || !b->command(0x20,NULL,0)) return false;
    // An unplugged, pulled-down line must never count as a completed refresh.
    b->awake = b->wait_busy(1000) && b->ready(TIMEOUT_MS);
    return b->awake;
}

bool ssd1683_sleep(panel_bus_t *b) {
    const uint8_t deep = 0x11;
    if (!b || !b->awake || b->pending) return false;
    b->awake = false;
    return b->command(0x10,&deep,1);
}

bool ssd1683_test_frame(panel_bus_t *b, bool clear) {
    if (!b || !b->awake || b->pending) return false;
    uint8_t row[50];
    b->awake = false;
    for (unsigned red = 0; red < 2; ++red) {
        memset(row,red ? 0 : 0xff,sizeof row);
        if (!clear) memset(row + (red ? 33 : 0),red ? 0xff : 0,17);
        if (!window(b) || !b->command(red ? 0x26 : 0x24,NULL,0)) return false;
        for (unsigned y = 0; y < 300; ++y)
            if (!b->data(row,sizeof row)) return false;
    }
    b->pending = true;
    return refresh(b);
}

const panel_adapter_t ssd1683_c3 = {"ssd1683_420_bwr","SSD1683",init,frame,refresh};
