#include "jd79668.h"
#include <string.h>

// JD79668_420_BWRY, from the Arduino reference documented in HARDWARE.md.
static bool window(jd_bus_t *b) {
    static const uint8_t full[] = {0,0,1,0x8f,0,0,1,0x2b,1};
    return b->command(0x83, full, sizeof full);
}

static bool init(void *ctx) {
    jd_bus_t *b = ctx;
    if (!b || !b->reset_level || !b->delay_ms || !b->ready ||
        !b->command || !b->data) return false;
    b->awake = b->pending = false;
    if (!b->reset_level(true)) return false;
    b->delay_ms(20);
    if (!b->reset_level(false)) return false;
    b->delay_ms(40);
    if (!b->reset_level(true)) return false;
    b->delay_ms(50);
    if (!b->ready(180000)) return false;
    static const struct { uint8_t cmd, len, bytes[7]; } seq[] = {
        {0x4d,1,{0x78}}, {0,2,{0x0f,0x29}},
        {6,7,{0x0d,0x12,0x24,0x25,0x12,0x29,0x10}},
        {0x30,1,{8}}, {0x50,1,{0x37}}, {0x61,4,{1,0x90,1,0x2c}},
        {0xae,1,{0xcf}}, {0xb0,1,{0x13}}, {0xbd,1,{7}},
        {0xbe,1,{0xfe}}, {0xe9,1,{1}}, {4,0,{0}}
    };
    for (size_t i = 0; i < sizeof seq / sizeof seq[0]; ++i)
        if (!b->command(seq[i].cmd, seq[i].bytes, seq[i].len)) return false;
    b->awake = b->ready(180000) && window(b);
    return b->awake;
}

static bool frame(void *ctx, const uint8_t *bytes, size_t n) {
    jd_bus_t *b = ctx;
    if (!b || !b->awake || b->pending || !bytes || n != 30000) return false;
    b->pending = b->command(0x10, NULL, 0) && b->data(bytes,n);
    b->awake = b->pending;
    return b->pending;
}

static bool refresh(void *ctx) {
    jd_bus_t *b = ctx;
    const uint8_t zero = 0;
    if (!b || !b->pending) return false;
    b->pending = b->awake = false;
    if (!window(b) || !b->command(0x12,&zero,1)) return false;
    b->delay_ms(100);
    b->awake = b->ready(180000);
    return b->awake;
}

bool jd_sleep(jd_bus_t *b) {
    const uint8_t zero = 0, key = 0xa5;
    if (!b || !b->awake || b->pending) return false;
    b->awake = false;
    if (!b->ready(180000) || !b->command(2,&zero,1) || !b->ready(180000)) return false;
    b->delay_ms(100);
    return b->command(7,&key,1);
}

bool jd_test_frame(jd_bus_t *b, bool clear) {
    uint8_t row[100];
    if (!b || !b->awake || b->pending) return false;
    for (unsigned i = 0; i < 4; ++i)
        memset(row + i*25, clear ? 0x55 : i*0x55, 25);
    b->awake = false;
    if (!b->command(0x10,NULL,0)) return false;
    for (int y = 0; y < 300; ++y)
        if (!b->data(row,sizeof row)) return false;
    b->pending = true;
    return refresh(b);
}

const panel_adapter_t jd79668_c4 = {"jd79668_420_bwry","JD79668",init,frame,refresh};
