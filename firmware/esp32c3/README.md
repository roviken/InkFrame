# InkFrame Firmware · ESP32-C3

[需求基线](REQUIREMENTS.md) · [硬件核查](HARDWARE.md) · [BLE 协议](../../docs/protocol/README.md) · [OTA 设计](OTA.md)

v1.0.0 是目标版本。本工程处于台架准备阶段，未启用 Wi-Fi。默认入口只读取身份并记录短名称，不操作屏幕引脚，不启动广播。

| 阶段 | 已有代码及验证 | 待验收 |
|---|---|---|
| P0 | Display Manager、JD79668 命令适配器、四色条和清屏，模拟总线通过 | C3 Mini 软件 SPI 已接入，待实测刷新与休眠 |
| P1 | eFuse 原始 6 字节 → SHA-256 前 8 字节 → 大写十六进制，名称取前 8 字符 | 多板重刷、NimBLE、物理配对、绑定与重连 |
| P2 | 客户端能力协商模拟、固件显示入口 | 真机分包、CRC、状态通知 |
| P3 | OTA 方案 | 分区、签名、断电与回滚 |
| P4 | 复位范围见需求第 9 节 | 按键、NVS 清理、电源检测 |

## 复验

ESP-IDF v5.5.3 环境中在本目录使用统一构建入口，显式组合 `sdkconfig.defaults` 与对应容量配置（`sdkconfig.defaults.4mb` / `sdkconfig.defaults.8mb`），并隔离构建目录与 `sdkconfig`：

    python3 scripts/build.py --flash 4mb
    python3 scripts/build.py --flash 8mb
    python3 scripts/build.py --flash all

- 4MB 产物位于 `build/4mb/`（`inkframe.bin`、`bootloader/bootloader.bin`、`partition_table/partition-table.bin`、`sdkconfig`、`build-info.json`）。
- 8MB 产物位于 `build/8mb/`，与 4MB 构建完全隔离，不会在工程根目录写入共享 `sdkconfig`。
- 构建完成后自动校验生成的 `sdkconfig`、Bootloader 大小（<= 32 KB）、双 OTA 分区对齐/无重叠/不超容量及应用镜像大小。
- 仅校验配置组合与分区表（无需 ESP-IDF）：`python3 scripts/build.py --flash all --skip-build`，或运行回归测试 `python3 -m unittest discover -s tests -p "test_*.py" -v`。

如需直接调用 `idf.py`，也请显式指定容量与隔离目录，例如：

    idf.py -B build/4mb -DINKFRAME_FLASH_SIZE=4mb build

主机测试从仓库根目录执行，亦见 CI。

    p=firmware/esp32c3/components/panel_drivers
    cc -std=c11 -Wall -Wextra -Werror -I"$p/include" tests/jd79668_test.c "$p/jd79668.c" -o jdtest
    ./jdtest

测试覆盖复位、命令顺序、分辨率、四色条、全白、错误帧长、写入失败、BUSY 超时和休眠。通过条件为退出码 0。模拟测试不能验证电平或波形。

## 实屏测试构建

在本目录使用 ESP-IDF v5.5.3。为避免 CMake 缓存与 `sdkconfig` 沿用测试模式或容量配置，请通过 `--panel-test` 隔离到 `build/<flash>-<mode>`（以 4MB 为例）：

    python3 scripts/build.py --flash 4mb --panel-test bars
    python3 scripts/build.py --flash 4mb --panel-test clear
    python3 scripts/build.py --flash 4mb --panel-test disabled

每种构建的应用镜像均为对应目录下的 `inkframe.bin`。两个测试版本每次启动均执行一次复位、初始化、刷新和休眠。默认版本不访问屏幕。测试前核对[接线表](HARDWARE.md)、模组型号、实际 Flash 和端口。测试镜像仅用于台架，不发布为 OTA 包。

先测 bars，目视应为从左到右黑、白、黄、红四条等宽竖条。再测 clear，应整屏白色。重新启动 bars 验证唤醒。记录刷新时长、残影及日志。BUSY 持续低电平将超时退出，检查供电、接线和极性。仅在实测验收后启用日常打印。

说明：正式烧录与发布前仍须通过 `esptool.py flash_id` 与运行时 `esp_flash_get_size()` 核对目标板卡的实际物理 Flash 容量（4MB / 8MB）。
