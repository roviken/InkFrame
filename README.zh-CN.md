# InkFrame

跨平台电子纸创作工作室，集图像编辑、多色转换、BLE 传图与 ESP32-C3 固件 OTA 管理于一体。

[English](README.md) | **简体中文** | [繁體中文](README.zh-TW.md) | [日本語](README.ja.md) | [한국어](README.ko.md)

**[创作工具](#studio)** · [支持的屏幕](#panels) · [SSD1683 · 接线图](#ssd1683) · [JD79668 · 接线图](#jd79668) · [ESP-IDF](firmware/esp32c3/README.md)

<a id="studio"></a>

## 创作工具

导入 PNG、JPG 或 WebP 后，可裁剪、旋转、调色、叠加文字和图形，导出 400 × 300 PNG。可选 Floyd–Steinberg、Atkinson、Bayer 4×4 或关闭抖动。

![InkFrame Studio](docs/studio.png)

桌面端与移动端使用 Flutter，共享 Dart 图像和协议模块。固件基于 ESP-IDF 5.5+ 和 NimBLE，支持 BLE 扫描、连接、传图及签名 `.ifw` 升级，双分区支持回滚，无需 Wi-Fi。

[Desktop](apps/desktop) · [Android / iOS](apps/mobile) · [Dart](packages) · [ESP32-C3](firmware/esp32c3)

<a id="panels"></a>

## 支持的屏幕

InkFrame 使用 ESP32-C3 Pro Mini 主控，搭配 4.2 英寸墨水屏。请根据屏幕或转接板标注的驱动型号选择接线图。

| 屏幕 | 颜色 | 当前支持 |
| --- | --- | --- |
| [**C3** · SSD1683](#ssd1683) · 4.2″ · 400 × 300 | 黑、白、红 | BLE 传图与全刷，待实屏验证 |
| [**C4** · JD79668](#jd79668) · 4.2″ · 400 × 300 | 黑、白、黄、红 | BLE 传图与刷新 |

<a id="wiring"></a>
<a id="ssd1683"></a>

## C3 三色屏接线图 · 4.2 英寸 · SSD1683 · 400 × 300

> **使用 C3 专用固件。参考面板为 GDEY042Z98，BUSY 高电平表示忙。接线前请确认转接板型号。**

[ESP32-C3 · SSD1683](firmware/esp32c3/README.md#ssd1683) · `python3 scripts/build.py --flash 4mb --panel C3`

> **接线前拔掉 USB，断开电池。转接板和信号线只用 3.3 V，切勿接 5 V。**

[![ESP32-C3 Pro Mini ↔ C3 三色屏 · SSD1683 参考接线](docs/wiring-c3.svg)](docs/wiring-c3.svg)

适用于 3.3 V SPI 转接板。时钟 CLK 接 GPIO4，数据 DIN 接 GPIO5，BUSY 从转接板返回 GPIO10。请按引脚名称接线，图中位置不代表排针顺序。

| 线号 | ESP32-C3 | 转接板印字 | 用途 |
| --- | --- | --- | --- |
| 01 | `GND` (G) | `GND` | 共地 |
| 02 | `3V3` (3.3) | `VCC` | 3.3 V 供电 |
| 03 | `GPIO4` (4) | `CLK` / `SCK` | SPI 时钟 |
| 04 | `GPIO5` (5) | `DIN` / `SDA` | SPI 数据（MOSI） |
| 05 | `GPIO3` (3) | `RST` / `RES` | 复位 |
| 06 | `GPIO7` (7) | `DC` / `D/C` | 数据 / 命令选择 |
| 07 | `GPIO6` (6) | `CS` | 片选 |
| 08 | `GPIO10` (10) | `BUSY` | BUSY → GPIO10 |

<a id="jd79668"></a>

## C4 四色屏接线图 · 4.2 英寸 · JD79668 · 400 × 300

> **接线前拔掉 USB，断开电池。转接板和信号线只用 3.3 V，切勿接 5 V。**

左边是 ESP32-C3 主控，右边是蓝色转接板。每一行接一根线，中间的 01–08 是线号。按板上印字找引脚，图中位置不代表实际排针位置。

[![ESP32-C3 Pro Mini ↔ JD79668 · 引脚对照](docs/wiring-c4.svg)](docs/wiring-c4.svg)

查看 Mini V1.0 背面时，将 USB-C 口朝下。先接地线和电源线（01–02），再接时钟和数据线（03–04），最后接四根控制线（05–08）。

| 线号 | ESP32-C3 | 转接板印字 | 用途 |
| --- | --- | --- | --- |
| 01 | `GND` (G) | `GND` | 共地 |
| 02 | `3V3` (3.3) | `3.3V` / `VCC` | 3.3 V 供电 |
| 03 | `GPIO4` (4) | `SCL` / `CLK` / `SCK` | SPI 时钟 |
| 04 | `GPIO5` (5) | `SDI` / `DIN` / `SDA` | SPI 数据（MOSI） |
| 05 | `GPIO3` (3) | `RES` / `RST` | 复位 |
| 06 | `GPIO7` (7) | `D/C` / `DC` | 数据 / 命令选择 |
| 07 | `GPIO6` (6) | `CS` | 片选 |
| 08 | `GPIO10` (10) | `BUSY` | 状态返回 GPIO10，低电平表示忙 |

**上电前复查**　时钟 SCL 接 4，数据 SDI 接 5，别接反。只有 BUSY 的信号从转接板返回主控。

[固件引脚定义 · c3_mini.c](firmware/esp32c3/main/c3_mini.c) · [HARDWARE.md](firmware/esp32c3/HARDWARE.md)

## 项目资料

- [文档目录](docs/README.md) · [使用与开发指南](docs/guide.md)
- [硬件基线](firmware/esp32c3/HARDWARE.md) · [固件说明](firmware/esp32c3/README.md)
- [OTA 架构](docs/ota/ota-architecture.md) · [BLE OTA 协议](docs/ota/ota-protocol.md) · [IFW 固件包规范](docs/ota/firmware-package.md)
- [品牌规范与 Logo](docs/logo/README.md) · [品牌资源包](docs/InkFrame-Brand.zip)
- [架构说明](docs/architecture.md) · [贡献指南](docs/CONTRIBUTING.md) · [更新日志](docs/CHANGELOG.md)

本项目采用 [MIT 许可证](LICENSE)。
