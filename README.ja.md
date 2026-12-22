# InkFrame

画像編集、マルチカラー変換、BLE 画像転送、ESP32-C3 ファームウェア OTA 管理に対応したクロスプラットフォームの電子ペーパークリエイティブスタジオ。

[English](README.md) | [简体中文](README.zh-CN.md) | [繁體中文](README.zh-TW.md) | **日本語** | [한국어](README.ko.md)

**[画像編集](#studio)** · [対応パネル](#panels) · [SSD1683 · 配線図](#ssd1683) · [JD79668 · 配線図](#jd79668) · [ESP-IDF](firmware/esp32c3/README.md)

<a id="studio"></a>

## 画像編集

PNG、JPG、WebP を切り抜き、回転、色調整し、文字や図形を加えて 400 × 300 PNG に書き出せます。ディザリングは Floyd–Steinberg、Atkinson、Bayer 4×4、なしから選択できます。

![InkFrame Studio](docs/studio.png)

Flutter アプリは Dart の画像処理と通信機能を共有します。ESP-IDF 5.5+ と NimBLE で BLE 検索、接続、画像転送、署名付き `.ifw` 更新とデュアルパーティションによるロールバックに対応します。Wi-Fi は不要です。

[Desktop](apps/desktop) · [Android / iOS](apps/mobile) · [Dart](packages) · [ESP32-C3](firmware/esp32c3)

<a id="panels"></a>

## 対応パネル

InkFrame は ESP32-C3 Pro Mini と 4.2 インチの電子ペーパーを使用します。パネルまたは変換基板のドライバー型番で配線図を選んでください。

| パネル | 表示色 | 対応状況 |
| --- | --- | --- |
| [**C3** · SSD1683](#ssd1683) · 4.2″ · 400 × 300 | 黒・白・赤 | BLE 画像転送と全画面更新・実機未確認 |
| [**C4** · JD79668](#jd79668) · 4.2″ · 400 × 300 | 黒・白・黄・赤 | BLE 画像転送と画面更新 |

<a id="wiring"></a>
<a id="ssd1683"></a>

## C3 配線図 · 4.2 インチ 3 色 · SSD1683 · 400 × 300

> **C3 専用ファームウェアを使用します。基準パネルは GDEY042Z98 で、BUSY は High で動作中です。配線前に基板を確認してください。**

[ESP32-C3 · SSD1683](firmware/esp32c3/README.md#ssd1683) · `python3 scripts/build.py --flash 4mb --panel C3`

> **USB とバッテリーを外してから配線してください。変換基板と信号線には 3.3 V のみを使用し、5 V は接続しないでください。**

[![ESP32-C3 Pro Mini ↔ C3 · SSD1683 配線案](docs/wiring-c3.svg)](docs/wiring-c3.svg)

3.3 V SPI 変換基板の CLK は GPIO4、DIN は GPIO5、BUSY は GPIO10 に接続します。図は端子の対応を示します。実際の配置は基板の印字を確認してください。

| 番号 | ESP32-C3 | 変換基板 | 機能 |
| --- | --- | --- | --- |
| 01 | `GND` (G) | `GND` | 共通 GND |
| 02 | `3V3` (3.3) | `VCC` | 3.3 V 電源 |
| 03 | `GPIO4` (4) | `CLK` / `SCK` | SPI クロック |
| 04 | `GPIO5` (5) | `DIN` / `SDA` | SPI データ（MOSI） |
| 05 | `GPIO3` (3) | `RST` / `RES` | リセット |
| 06 | `GPIO7` (7) | `DC` / `D/C` | データ / コマンド |
| 07 | `GPIO6` (6) | `CS` | チップ選択 |
| 08 | `GPIO10` (10) | `BUSY` | BUSY → GPIO10 |

<a id="jd79668"></a>

## C4 配線図 · 4.2 インチ 4 色 · JD79668 · 400 × 300

> **USB とバッテリーを外してから配線してください。変換基板と信号線には 3.3 V のみを使用し、5 V は接続しないでください。**

左は ESP32-C3、右は青い変換基板です。中央の 01–08 は配線番号です。図の位置ではなく、基板の印字を確認し、各行を 1 本ずつ接続します。

[![ESP32-C3 Pro Mini ↔ JD79668 · ピン対応表](docs/wiring-c4.svg)](docs/wiring-c4.svg)

Mini V1.0 の裏面を手前にし、USB-C を下に向けます。電源と GND（01–02）、クロックとデータ（03–04）、制御線（05–08）の順に接続します。

| 番号 | ESP32-C3 | 変換基板 | 機能 |
| --- | --- | --- | --- |
| 01 | `GND` (G) | `GND` | 共通 GND |
| 02 | `3V3` (3.3) | `3.3V` / `VCC` | 3.3 V 電源 |
| 03 | `GPIO4` (4) | `SCL` / `CLK` / `SCK` | SPI クロック |
| 04 | `GPIO5` (5) | `SDI` / `DIN` / `SDA` | SPI データ（MOSI） |
| 05 | `GPIO3` (3) | `RES` / `RST` | リセット |
| 06 | `GPIO7` (7) | `D/C` / `DC` | データ / コマンド |
| 07 | `GPIO6` (6) | `CS` | チップ選択 |
| 08 | `GPIO10` (10) | `BUSY` | GPIO10 に状態を返す（Low でビジー） |

**通電前の確認**　SCL は 4、SDI は 5 です。基板からマイコンに戻る信号は BUSY のみです。

[ピン定義 · c3_mini.c](firmware/esp32c3/main/c3_mini.c) · [HARDWARE.md](firmware/esp32c3/HARDWARE.md)

## ドキュメント・リソース

- [ドキュメント一覧](docs/README.md) · [利用・開発ガイド](docs/guide.md)
- [ハードウェア基準](firmware/esp32c3/HARDWARE.md) · [ファームウェア README](firmware/esp32c3/README.md)
- [OTA アーキテクチャ](docs/ota/ota-architecture.md) · [BLE OTA プロトコル](docs/ota/ota-protocol.md) · [IFW パッケージ仕様](docs/ota/firmware-package.md)
- [ブランドガイドライン・ロゴ](docs/logo/README.md) · [ブランドアセットパック](docs/InkFrame-Brand.zip)
- [アーキテクチャ](docs/architecture.md) · [コントリビューションガイド](docs/CONTRIBUTING.md) · [変更履歴](docs/CHANGELOG.md)

本プロジェクトは [MIT ライセンス](LICENSE) の下で公開されています。
