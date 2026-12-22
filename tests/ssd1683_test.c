#include <assert.h>
#include <string.h>
#include "ssd1683.h"

static unsigned ram, count, refreshes;
static bool timeout, disconnected;
static bool wait_busy(unsigned ms) {
    assert(ms == 1000 && refreshes > 0);
    return !disconnected;
}
static bool reset(bool high) { (void)high; return true; }
static void delay(unsigned ms) { assert(ms > 0); }
static bool ready(unsigned ms) { return !(timeout && ms > 2000); }
static bool cmd(uint8_t op,const uint8_t *p,size_t n) {
    if (op == 0x44) assert(n == 2 && p[1] == 49);
    if (op == 0x45) assert(n == 4 && p[2] == 43 && p[3] == 1);
    if (op == 0x24) { ram = 1; count = 0; }
    if (op == 0x26) { assert(ram == 1 && count == 15000); ram = 2; count = 0; }
    if (op == 0x22) assert(n == 1 && *p == 0xf7 && ram == 2 && count == 15000);
    if (op == 0x20) ++refreshes;
    return true;
}
static bool data(const uint8_t *p, size_t n) {
    if (n == 15000) assert(*p == (ram == 1 ? 0x7f : 0x20));
    else assert(n == 50 && p[0] == 0 && p[49] == 255);
    count += (unsigned)n;
    return true;
}
int main(void) {
    panel_bus_t b = {reset,delay,ready,cmd,data,false,false,wait_busy};
    const panel_adapter_t *a = &ssd1683_c3;
    static uint8_t frame[30000];
    frame[0] = 0x7f;
    frame[15000] = 0x20;
    assert(a->init(&b));
    assert(!a->write(&b,frame,29999) && !a->refresh(&b));
    assert(a->write(&b,frame,sizeof frame) && a->refresh(&b));
    assert(ssd1683_sleep(&b) && !a->write(&b,frame,sizeof frame));
    assert(a->init(&b) && ssd1683_test_frame(&b,false));
    timeout = true;
    assert(a->write(&b,frame,sizeof frame) && !a->refresh(&b));
    assert(!b.awake && refreshes == 3);
    timeout = false;
    disconnected = true;
    assert(a->init(&b) && a->write(&b,frame,sizeof frame));
    assert(!a->refresh(&b) && !b.awake && !b.pending);
    assert(!ssd1683_sleep(&b));
    return 0;
}
