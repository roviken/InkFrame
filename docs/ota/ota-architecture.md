# InkFrame OTA 架构设计

## 1. 系统定位与边界
- **客户端（InkFrame Studio）**：负责本地 `.ifw` 选择、GitHub Releases 在线检查与下载、`.ifw` 元数据/SHA-256/数字签名校验，以及通过 BLE 分包发送固件。
- **设备端（ESP32-C3）**：无需 Wi-Fi，不直接访问互联网；负责接收 BLE OTA 数据、校验完整性与签名、写入非活动 OTA 分区、切换启动槽位并在首次启动自检后确认或自动回滚。
- **USB 救援**：始终保留有线 USB/UART 烧录恢复能力；OTA 仅更新应用程序分区，不修改 Bootloader、Partition Table 和 NVS 布局。

## 2. Flash 与双分区策略
- 正式烧录与发布前必须先通过 `esptool.py flash_id` 与运行时 `esp_flash_get_size()` 核对物理 Flash 容量（4MB / 8MB）。
- 分区配置位于 `firmware/esp32c3/partitions/`：
  - `partitions_4mb.csv`：`ota_0` / `ota_1` 各 1728 KB（`0x1B0000`），保留 `nvs`（24 KB）、`otadata`（8 KB）、`phy_init`（4 KB）及 512 KB 预留区。
  - `partitions_8mb.csv`：`ota_0` / `ota_1` 各 2560 KB（`0x280000`），另提供 2944 KB `storage` 分区。
- 启用 `CONFIG_BOOTLOADER_APP_ROLLBACK_ENABLE=y`。

## 3. 互斥与安全基线
- OTA 会话与 `display_manager` 图片打印互斥。
- 设备身份 `read_device_id()` 基于出厂 eFuse MAC 派生，升级与 NVS 清理均不改变 Device ID。
- 签名私钥严禁进入客户端或 Git 仓库。
