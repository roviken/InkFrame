# InkFrame

A cross-platform e-paper creative studio for image editing, multi-color conversion, BLE image transfer, and ESP32-C3 firmware OTA management.

**English** | [简体中文](README.zh-CN.md) | [繁體中文](README.zh-TW.md) | [日本語](README.ja.md) | [한국어](README.ko.md)

**[Studio](#studio)** · [Hardware](#panels) · [SSD1683 · Wiring](#ssd1683) · [JD79668 · Wiring](#jd79668) · [ESP-IDF](firmware/esp32c3/README.md)

<a id="studio"></a>

## Studio

Edit PNG, JPG or WebP images, crop and rotate them, add text or shapes and export a 400 × 300 PNG. Choose Floyd–Steinberg, Atkinson, Bayer 4×4 or no dithering.

![InkFrame Studio](docs/studio.png)

Flutter clients share Dart image and protocol packages. ESP-IDF 5.5+ firmware uses NimBLE for discovery, image transfer and signed `.ifw` updates with dual-slot rollback. No Wi-Fi required.

[Desktop](apps/desktop) · [Android / iOS](apps/mobile) · [Dart](packages) · [ESP32-C3](firmware/esp32c3)

<a id="panels"></a>

## Hardware

InkFrame pairs an ESP32-C3 Pro Mini with a 4.2″ e-paper display. Choose the wiring diagram by the driver printed on your panel or adapter.

| Panel | Colors | Support |
| --- | --- | --- |
| [**C3** · SSD1683](#ssd1683) · 4.2″ · 400 × 300 | Black, white, red | BLE transfer and full refresh · hardware validation pending |
| [**C4** · JD79668](#jd79668) · 4.2″ · 400 × 300 | Black, white, yellow, red | BLE image transfer and refresh |

<a id="wiring"></a>
<a id="ssd1683"></a>

## C3 wiring · 4.2″ tri-color · SSD1683 · 400 × 300

> **Use the C3 build for the GDEY042Z98 reference panel. BUSY is active high. Check the adapter before connecting.**

[ESP32-C3 · SSD1683](firmware/esp32c3/README.md#ssd1683) · `python3 scripts/build.py --flash 4mb --panel C3`

> **Disconnect USB and battery power first. Use 3.3 V only. Keep 5 V off the adapter and signal pins.**

[![ESP32-C3 Pro Mini ↔ C3 · SSD1683 proposed wiring](docs/wiring-c3.svg)](docs/wiring-c3.svg)

For a 3.3 V SPI adapter, connect CLK to GPIO4 and DIN to GPIO5. BUSY returns to GPIO10. The diagram shows signal names, not header positions.

| Wire | ESP32-C3 | Adapter | Function |
| --- | --- | --- | --- |
| 01 | `GND` (G) | `GND` | Common ground |
| 02 | `3V3` (3.3) | `VCC` | 3.3 V supply |
| 03 | `GPIO4` (4) | `CLK` / `SCK` | SPI clock |
| 04 | `GPIO5` (5) | `DIN` / `SDA` | SPI data (MOSI) |
| 05 | `GPIO3` (3) | `RST` / `RES` | Reset |
| 06 | `GPIO7` (7) | `DC` / `D/C` | Data / command |
| 07 | `GPIO6` (6) | `CS` | Chip select |
| 08 | `GPIO10` (10) | `BUSY` | BUSY → GPIO10 |

<a id="jd79668"></a>

## C4 wiring · 4.2″ four-color · JD79668 · 400 × 300

> **Disconnect USB and battery power first. Use 3.3 V only. Keep 5 V off the adapter and signal pins.**

Read each row from the ESP32-C3 on the left to the blue adapter on the right. Match the printed labels, not the physical pin positions. The numbers in the middle identify wires.

[![ESP32-C3 Pro Mini ↔ JD79668 · Pin labels](docs/wiring-c4.svg)](docs/wiring-c4.svg)

On the Mini V1.0, turn the back toward you with USB-C pointing down. Connect ground and power (01–02), then clock and data (03–04), then the four control lines (05–08).

| Wire | ESP32-C3 | Adapter | Function |
| --- | --- | --- | --- |
| 01 | `GND` (G) | `GND` | Common ground |
| 02 | `3V3` (3.3) | `3.3V` / `VCC` | 3.3 V supply |
| 03 | `GPIO4` (4) | `SCL` / `CLK` / `SCK` | SPI clock |
| 04 | `GPIO5` (5) | `SDI` / `DIN` / `SDA` | SPI data (MOSI) |
| 05 | `GPIO3` (3) | `RES` / `RST` | Reset |
| 06 | `GPIO7` (7) | `D/C` / `DC` | Data / command |
| 07 | `GPIO6` (6) | `CS` | Chip select |
| 08 | `GPIO10` (10) | `BUSY` | Status to GPIO10 · low means busy |

**Check before powering on**　Check that SCL goes to 4 and SDI to 5. BUSY is the only signal sent back to the controller.

[Pin definitions · c3_mini.c](firmware/esp32c3/main/c3_mini.c) · [HARDWARE.md](firmware/esp32c3/HARDWARE.md)

## Documentation & Resources

- [Documentation Index](docs/README.md) · [User & Developer Guide](docs/guide.md)
- [Hardware Baseline](firmware/esp32c3/HARDWARE.md) · [Firmware README](firmware/esp32c3/README.md)
- [OTA Architecture](docs/ota/ota-architecture.md) · [BLE OTA Protocol](docs/ota/ota-protocol.md) · [IFW Package Spec](docs/ota/firmware-package.md)
- [Brand Guidelines & Logo](docs/logo/README.md) · [Brand Assets Pack](docs/InkFrame-Brand.zip)
- [Architecture](docs/architecture.md) · [Contributing](docs/CONTRIBUTING.md) · [Changelog](docs/CHANGELOG.md)

This project is licensed under the [MIT License](LICENSE).
