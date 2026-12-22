# InkFrame

跨平台電子紙創作工作室，集影像編輯、多色轉換、BLE 傳圖與 ESP32-C3 韌體 OTA 管理於一體。

[English](README.md) | [简体中文](README.zh-CN.md) | **繁體中文** | [日本語](README.ja.md) | [한국어](README.ko.md)

**[創作工具](#studio)** · [支援的螢幕](#panels) · [SSD1683 · 接線圖](#ssd1683) · [JD79668 · 接線圖](#jd79668) · [ESP-IDF](firmware/esp32c3/README.md)

<a id="studio"></a>

## 創作工具

匯入 PNG、JPG 或 WebP，裁切、旋轉、調色並加上文字或圖形，匯出 400 × 300 PNG。可選 Floyd–Steinberg、Atkinson、Bayer 4×4 或關閉抖色。

![InkFrame Studio](docs/studio.png)

桌面版與行動版使用 Flutter，共用 Dart 影像和協定模組。韌體使用 ESP-IDF 5.5+ 和 NimBLE，支援 BLE 掃描、連線、傳圖和簽署的 `.ifw` 更新，可透過雙分割區回復，無需 Wi-Fi。

[Desktop](apps/desktop) · [Android / iOS](apps/mobile) · [Dart](packages) · [ESP32-C3](firmware/esp32c3)

<a id="panels"></a>

## 支援的螢幕

InkFrame 使用 ESP32-C3 Pro Mini 主控，搭配 4.2 吋電子紙螢幕。請依螢幕或轉接板標示的驅動型號選擇接線圖。

| 螢幕 | 顏色 | 支援狀態 |
| --- | --- | --- |
| [**C3** · SSD1683](#ssd1683) · 4.2″ · 400 × 300 | 黑、白、紅 | BLE 傳圖與全螢幕更新，待實機驗證 |
| [**C4** · JD79668](#jd79668) · 4.2″ · 400 × 300 | 黑、白、黃、紅 | BLE 傳圖與更新畫面 |

<a id="wiring"></a>
<a id="ssd1683"></a>

## C3 三色螢幕接線圖 · 4.2 吋 · SSD1683 · 400 × 300

> **請使用 C3 專用韌體。參考面板為 GDEY042Z98，BUSY 高電位表示忙碌。請先核對轉接板。**

[ESP32-C3 · SSD1683](firmware/esp32c3/README.md#ssd1683) · `python3 scripts/build.py --flash 4mb --panel C3`

> **接線前拔掉 USB 並斷開電池。轉接板和訊號線僅使用 3.3 V，切勿接 5 V。**

[![ESP32-C3 Pro Mini ↔ C3 三色螢幕 · SSD1683 參考接線](docs/wiring-c3.svg)](docs/wiring-c3.svg)

適用於 3.3 V SPI 轉接板。時脈 CLK 接 GPIO4，資料 DIN 接 GPIO5，BUSY 從轉接板傳回 GPIO10。請依腳位名稱接線，圖中位置不代表排針順序。

| 線號 | ESP32-C3 | 轉接板標示 | 用途 |
| --- | --- | --- | --- |
| 01 | `GND` (G) | `GND` | 共地 |
| 02 | `3V3` (3.3) | `VCC` | 3.3 V 供電 |
| 03 | `GPIO4` (4) | `CLK` / `SCK` | SPI 時脈 |
| 04 | `GPIO5` (5) | `DIN` / `SDA` | SPI 資料（MOSI） |
| 05 | `GPIO3` (3) | `RST` / `RES` | 重設 |
| 06 | `GPIO7` (7) | `DC` / `D/C` | 資料 / 命令選擇 |
| 07 | `GPIO6` (6) | `CS` | 晶片選擇 |
| 08 | `GPIO10` (10) | `BUSY` | BUSY → GPIO10 |

<a id="jd79668"></a>

## C4 四色螢幕接線圖 · 4.2 吋 · JD79668 · 400 × 300

> **接線前拔掉 USB 並斷開電池。轉接板和訊號線僅使用 3.3 V，切勿接 5 V。**

左側為 ESP32-C3 主控，右側為藍色轉接板。每列接一條線，中間的 01–08 是線號。請依板上標示找腳位，圖中位置不代表實際排針位置。

[![ESP32-C3 Pro Mini ↔ JD79668 · 腳位對照](docs/wiring-c4.svg)](docs/wiring-c4.svg)

查看 Mini V1.0 背面時，將 USB-C 連接埠朝下。先接地線和電源線（01–02），再接時脈和資料線（03–04），最後接四條控制線（05–08）。

| 線號 | ESP32-C3 | 轉接板標示 | 用途 |
| --- | --- | --- | --- |
| 01 | `GND` (G) | `GND` | 共地 |
| 02 | `3V3` (3.3) | `3.3V` / `VCC` | 3.3 V 供電 |
| 03 | `GPIO4` (4) | `SCL` / `CLK` / `SCK` | SPI 時脈 |
| 04 | `GPIO5` (5) | `SDI` / `DIN` / `SDA` | SPI 資料（MOSI） |
| 05 | `GPIO3` (3) | `RES` / `RST` | 重設 |
| 06 | `GPIO7` (7) | `D/C` / `DC` | 資料 / 命令選擇 |
| 07 | `GPIO6` (6) | `CS` | 晶片選擇 |
| 08 | `GPIO10` (10) | `BUSY` | 狀態傳回 GPIO10，低電位表示忙碌 |

**通電前檢查**　時脈 SCL 接 4，資料 SDI 接 5，請勿接反。只有 BUSY 的訊號從轉接板傳回主控。

[韌體腳位定義 · c3_mini.c](firmware/esp32c3/main/c3_mini.c) · [HARDWARE.md](firmware/esp32c3/HARDWARE.md)

## 專案資料

- [文件目錄](docs/README.md) · [使用與開發指南](docs/guide.md)
- [硬體基線](firmware/esp32c3/HARDWARE.md) · [韌體說明](firmware/esp32c3/README.md)
- [OTA 架構](docs/ota/ota-architecture.md) · [BLE OTA 協定](docs/ota/ota-protocol.md) · [IFW 韌體包規範](docs/ota/firmware-package.md)
- [品牌規範與 Logo](docs/logo/README.md) · [品牌資源包](docs/InkFrame-Brand.zip)
- [架構說明](docs/architecture.md) · [貢獻指南](docs/CONTRIBUTING.md) · [更新日誌](docs/CHANGELOG.md)

本專案採用 [MIT 授權條款](LICENSE)。
