# InkFrame 固件发布流程

1. 使用 ESP-IDF 在确认物理 Flash 容量后编译固件（`sdkconfig.defaults` + 对应 `sdkconfig.defaults.4mb` / `.8mb`）。
2. 运行 `tools/firmware-packager/generate_manifest.py` 生成包含版本、硬件兼容信息与 `SHA-256` 的 `manifest.json`。
3. 在受保护的发布环境中使用发布私钥对 `firmware.bin` 生成 `firmware.sig`（严禁将私钥提交到仓库或客户端）。
4. 运行 `tools/firmware-packager/build_package.py` 打包生成 `InkFrame-<Model>-v<SemVer>.ifw`。
5. 运行 `tools/firmware-packager/verify_package.py` 验证包结构、摘要、大小与签名。
6. 发布到 GitHub Releases（Tag 格式：`v<SemVer>`，附带 `.ifw` 与更新日志）。
7. InkFrame Studio 通过 GitHub Releases API 检查最新版本并下载 `.ifw`，与本地升级共用同一套验证与 BLE OTA 传输流程。
