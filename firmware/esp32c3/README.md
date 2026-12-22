# InkFrame Firmware · ESP32-C3

[需求基线](REQUIREMENTS.md) · [硬件核查](HARDWARE.md) · [BLE 协议](../../docs/protocol/README.md) · [OTA 设计](OTA.md)

## SSD1683

C3 指黑白红三色屏。ESP32-C3 是两种屏幕共用的主控。每块主控只运行对应面板的固件，省略 `--panel` 时默认选择 C4。C3 已通过主机与构建测试，尚待实屏验收。

1. 核实屏幕、Flash 容量及[接线图](../../docs/wiring-c3.svg)。仅在断电状态下接线。参考程序 HINK-E042A13_SSD1683.ino 选择 GxEPD2 的 GDEY042Z98 全刷模式。BUSY 高电平忙，与 JD79668 相反。
2. 在本目录使用 ESP-IDF 5.5.3 构建。4 MB 板执行 `python3 scripts/build.py --flash 4mb --panel C3`。8 MB 板将 4mb 换为 8mb。三色产物目录为 `build/4mb-c3` 或 `build/8mb-c3`。首次有线烧录前备份原固件，使用该目录完整的 flash_args 及配套二进制文件。切勿混用 C4 镜像和分区文件。
3. 启动后在 Studio 选择 C3，连接 `InkFrame-C3-xxxxxxxx`，发送黑、白、红三条竖条测试图。核对颜色、左右方向和四角。再发送全白图及另一张图片，确认刷新后休眠和再次唤醒。也可单独构建 `--panel C3 --panel-test bars` 或 `--panel C3 --panel-test clear` 做上电自检。

C3 使用独立开始命令 0x18，C4 沿用 0x11。数据和 CRC32 分包流程相同。两个型号都传输 30,000 字节，不能依长度识别。SSD1683 数据逐行高位在前，先写黑白层 15,000 字节到 0x24（0 表示黑），再写红色层 15,000 字节到 0x26（1 表示红）。红色像素在黑白层置 1。固件不接受另一种面板的开始命令。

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
    cc -std=c11 -Wall -Wextra -Werror -I"$p/include" tests/ssd1683_test.c "$p/ssd1683.c" -o ssdtest
    ./ssdtest

测试覆盖复位、命令顺序、分辨率、四色条、全白、错误帧长、写入失败、BUSY 超时和休眠。通过条件为退出码 0。模拟测试不能验证电平或波形。

## C4 实屏测试构建

在本目录使用 ESP-IDF v5.5.3。为避免 CMake 缓存与 `sdkconfig` 沿用测试模式或容量配置，请通过 `--panel-test` 隔离到 `build/<flash>-<mode>`（以 4MB 为例）：

    python3 scripts/build.py --flash 4mb --panel-test bars
    python3 scripts/build.py --flash 4mb --panel-test clear
    python3 scripts/build.py --flash 4mb --panel-test disabled

每种构建的应用镜像均为对应目录下的 `inkframe.bin`。两个测试版本每次启动均执行一次复位、初始化、刷新和休眠。默认版本按 BLE 请求刷新。测试前核对[接线表](HARDWARE.md)、模组型号、实际 Flash 和端口。测试镜像仅用于台架，不发布为 OTA 包。

先测 bars，目视应为从左到右黑、白、黄、红四条等宽竖条。再测 clear，应整屏白色。重新启动 bars 验证唤醒。记录刷新时长、残影及日志。BUSY 持续低电平将超时退出，检查供电、接线和极性。仅在实测验收后启用日常打印。

说明：正式烧录与发布前仍须通过 `esptool.py flash_id` 与运行时 `esp_flash_get_size()` 核对目标板卡的实际物理 Flash 容量（4MB / 8MB）。
