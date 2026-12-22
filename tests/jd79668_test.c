#include <assert.h>
#include <string.h>
#include "jd79668.h"

static unsigned refreshes, rows, resets, steps;
static bool busy, fail, white;
static bool level(bool high) {
    assert(high == (resets % 3 != 1));
    ++resets;
    return true;
}
static void delay(unsigned ms) { assert(ms == 20 || ms == 40 || ms == 50 || ms == 100); }
static bool ready(unsigned ms) { assert(ms == 180000); return !busy; }
static bool command(uint8_t c, const uint8_t *p, size_t n) {
    static const uint8_t boot[] = {0x4d,0,6,0x30,0x50,0x61,0xae,0xb0,0xbd,0xbe,0xe9,4,0x83};
    if (steps < sizeof boot) assert(c == boot[steps++]);
    if (c == 0x61) assert(n == 4 && !memcmp(p,"\x01\x90\x01\x2c",4));
    if (c == 0x12) { assert(n == 1 && !*p); ++refreshes; }
    if (c == 7) assert(n == 1 && *p == 0xa5);
    return true;
}
static bool data(const uint8_t *p, size_t n) {
    if (n == 100) {
        for (unsigned i = 0; i < 100; ++i)
            assert(p[i] == (white ? 0x55 : (i/25)*0x55));
        ++rows;
    } else assert(n == 30000 && *p == 0x1b);
    return !fail;
}
int main(void) {
    jd_bus_t b = {level,delay,ready,command,data,false,false,NULL};
    static const uint8_t f[30000] = {0x1b};
    const panel_adapter_t *a = &jd79668_c4;
    busy = true;
    assert(!a->init(&b) && !steps);
    busy = false;
    assert(a->init(&b) && steps == 13);
    assert(!a->write(&b,f,29999) && !a->refresh(&b));
    assert(jd_test_frame(&b,false) && rows == 300);
    white = true;
    assert(jd_test_frame(&b,true) && rows == 600);
    assert(a->write(&b,f,sizeof f) && a->refresh(&b));
    assert(jd_sleep(&b) && !a->write(&b,f,sizeof f));
    fail = true;
    assert(a->init(&b) && !a->write(&b,f,sizeof f) && !a->refresh(&b));
    assert(refreshes == 3);
    fail = false;
    assert(a->init(&b) && a->write(&b,f,sizeof f));
    busy = true;
    assert(!a->refresh(&b) && !b.awake);
    return 0;
}
