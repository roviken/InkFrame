# InkFrame `.ifw` 固件包规范

`.ifw`（InkFrame Firmware Package）是基于标准 ZIP 的专属固件升级包，命名格式：`InkFrame-<Model>-v<SemVer>.ifw`。

## 包内结构
```text
InkFrame-C4-v1.1.0.ifw
├── manifest.json
├── firmware.bin
├── firmware.sig
└── release-notes.md
```

## `manifest.json` 字段（`format_version: 1`）
- `format`: 固定 `"IFW"`
- `format_version`: 固定 `1`
- `product`: 固定 `"InkFrame"`
- `model`: 设备型号（如 `"C4"`）
- `hardware_revision`: 硬件版本（如 `"1.0"`）
- `mcu`: 目标芯片（如 `"ESP32-C3"`）
- `firmware_version`: 语义化版本号（如 `"1.1.0"`）
- `minimum_firmware_version`: 允许升级的最低基线版本
- `protocol_version`: 兼容的通信协议版本（整数）
- `display`: `{ "width": 400, "height": 300, "driver": "JD79668", "color_count": 4 }`
- `firmware`: `{ "file": "firmware.bin", "size": <bytes>, "sha256": "<64-hex>" }`
- `security`: `{ "signature_algorithm": "ECDSA-P256-SHA256", "signature_file": "firmware.sig", "key_id": "<id>" }`

## 校验顺序
1. 解析 `manifest.json` 并核对 `product`、`model`、`mcu`、`hardware_revision`、`protocol_version`。
2. 校验 `firmware.bin` 字节长度与 `manifest.firmware.size` 一致且不超过目标 OTA 分区容量。
3. 计算 `firmware.bin` 的 SHA-256 并与 `manifest.firmware.sha256` 比对。
4. 使用内置发布公钥验证 `firmware.sig`，失败则拒绝升级。
