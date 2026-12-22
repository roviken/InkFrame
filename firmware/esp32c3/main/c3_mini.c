#include "c3_mini.h"
#include "driver/gpio.h"
#include "esp_rom_sys.h"
#include "esp_timer.h"
#include "esp_log.h"
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"

enum { DIN = 5, CLK_PIN = 4, CS_PIN = 6, DC_PIN = 7, RESET_PIN = 3, BUSY_PIN = 10 };

static bool level(gpio_num_t pin, bool high) {
    return gpio_set_level(pin, high) == ESP_OK;
}

static bool reset_level(bool high) { return level(RESET_PIN, high); }

static void delay_ms(unsigned ms) {
    vTaskDelay(pdMS_TO_TICKS(ms) + 1);
}

#ifdef INKFRAME_SSD1683
enum { BUSY_LEVEL = 1 };
#else
enum { BUSY_LEVEL = 0 };
#endif

static bool wait_level(int expected, unsigned timeout_ms) {
    int64_t deadline = esp_timer_get_time() + (int64_t)timeout_ms * 1000;
    while (gpio_get_level(BUSY_PIN) != expected) {
        if (esp_timer_get_time() >= deadline) {
            ESP_LOGE("panel", "BUSY timeout on GPIO%d waiting for %d", BUSY_PIN, expected);
            return false;
        }
        vTaskDelay(1);
    }
    return true;
}

static bool ready(unsigned timeout_ms) {
    return wait_level(!BUSY_LEVEL, timeout_ms);
}

static bool wait_busy(unsigned timeout_ms) {
    return wait_level(BUSY_LEVEL, timeout_ms);
}

// Match the reference software SPI: CS per byte, MSB first, rising edge.
static bool send_byte(uint8_t value, bool is_data) {
    bool ok = level(DC_PIN,is_data) && level(CS_PIN,false);
    for (unsigned mask = 128; ok && mask; mask >>= 1) {
        ok = level(CLK_PIN,false) && level(DIN,(value & mask) != 0);
        esp_rom_delay_us(1);
        ok = ok && level(CLK_PIN,true);
        esp_rom_delay_us(1);
    }
    bool released = level(CS_PIN,true);
    return released && ok && level(DC_PIN,true) && level(DIN,false);
}

static bool data(const uint8_t *bytes, size_t n) {
    for (size_t i = 0; i < n; ++i) {
        if (!send_byte(bytes[i],true)) return false;
        if ((i & 1023) == 1023) vTaskDelay(1);
    }
    return true;
}

static bool command(uint8_t cmd, const uint8_t *args, size_t n) {
    return send_byte(cmd,false) && data(args,n);
}

static bool output(gpio_num_t pin, bool high) {
    return gpio_reset_pin(pin) == ESP_OK && level(pin,high) &&
           gpio_set_direction(pin,GPIO_MODE_OUTPUT) == ESP_OK;
}

bool c3_mini_open(panel_bus_t *bus) {
    const gpio_config_t input = {
        .pin_bit_mask = 1ULL << BUSY_PIN, .mode = GPIO_MODE_INPUT,
#ifdef INKFRAME_SSD1683
        .pull_up_en = GPIO_PULLUP_DISABLE,
        .pull_down_en = GPIO_PULLDOWN_ENABLE
#else
        .pull_up_en = GPIO_PULLUP_ENABLE,
        .pull_down_en = GPIO_PULLDOWN_DISABLE
#endif
    };
    if (!bus || gpio_config(&input) != ESP_OK || !output(CS_PIN,true) ||
        !output(RESET_PIN,true) || !output(DC_PIN,true) ||
        !output(CLK_PIN,true) || !output(DIN,false)) return false;
    *bus = (panel_bus_t){.reset_level=reset_level, .delay_ms=delay_ms,
                      .ready=ready, .wait_busy=wait_busy, .command=command, .data=data};
    delay_ms(300);
    return true;
}
