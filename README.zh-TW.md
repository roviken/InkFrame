# InkFrame
跨平台電子紙創作工作室，集影像編輯、多色轉換、BLE 列印與 ESP32 韌體管理於一體。

[English](README.md) | [简体中文](README.zh-CN.md) | **繁體中文** | [日本語](README.ja.md) | [한국어](README.ko.md)

InkFrame Studio 是本地 Flutter 桌面編輯器，支援 PNG、JPG 與 WebP 匯入、旋轉、文字、調色、三種適配方式與 400 × 300 PNG 匯出。C3 與 C4 共用 Dart 影像引擎，支援 Floyd–Steinberg、Atkinson、Bayer 4×4 與無抖動。支援 BLE 掃描、連線與已簽署的韌體更新。目前韌體尚無圖片接收服務，可將作品匯出為 PNG。

![InkFrame Studio](docs/studio.png)

## 專案資料

- [文件目錄](docs/README.md) · [使用與開發指南](docs/guide.md)
- [品牌規範與 Logo](docs/logo/README.md) · [品牌資源包](docs/InkFrame-Brand.zip)
- [架構說明](docs/architecture.md) · [貢獻指南](docs/CONTRIBUTING.md) · [更新日誌](docs/CHANGELOG.md)

本專案採用 [MIT 授權條款](LICENSE)。
