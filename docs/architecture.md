# InkFrame Architecture v1.0

状态为已采纳。此处的 v1.0 表示架构版本，独立于桌面应用发布版本和能力协议版本。

## 决策

屏幕尺寸、色彩模型和驱动各自声明。只有登记的整块面板可以供用户选择，驱动绑定由板级配置控制。新增面板前先核对[兼容性清单](display-compatibility/README.md)。每一款面板用不可变的 profile_id 标识。相同尺寸与颜色的面板如果编码、时序或驱动不同，必须有不同 ID。

## 模块接口

| 模块 | 职责及入口 |
| --- | --- |
| [Studio](../apps/desktop/lib/) | 从目录选择面板。Artwork.switchPanel 迁移图层，compose 按目标尺寸栅格化。设备能力独立于当前作品。 |
| [Display Profiles](../packages/display-profiles/lib/display_profiles.dart) | 纯 Dart 模型与受控目录。DisplayProfile.resolve 解析持久化 ID。toJson 导出描述，外部 JSON 无权注册硬件。 |
| [Engine](../packages/inkframe-engine/lib/) | convertFrame 接收不透明 RGBA、面板与抖动选项，返回同尺寸 RGBA。FrameEncoder 按格式与版本注册，负责将量化结果编码为硬件字节。 |
| [Protocol](../packages/ble-protocol/lib/ble_protocol.dart) | CapabilityTransport 读取能力，negotiate 检查本地目录和对端字段。详见[协议](protocol/README.md)。 |
| [Display Manager](../firmware/esp32c3/components/display_manager/) | 根据板级 ID 绑定唯一驱动，生成能力消息并验证写帧条件。 |
| [Panel Drivers](../firmware/esp32c3/components/panel_drivers/include/panel_driver.h) | 通过静态回调表注入初始化、写帧与刷新操作。SPI、GPIO、BUSY、电源时序、波形和内存预算由具体适配器负责。 |

Studio 依赖 Engine 与 Protocol，二者只共享 Display Profiles。三个 Dart 包都不依赖 Flutter。BLE 是主机到设备的传输路径，SPI 是设备内部总线，二者的实现不进入量化代码。

## 数据契约

- DisplaySize 保存像素宽高和物理对角线英寸。画布纵横比、裁切、缩放、二维码边界和 PNG 尺寸由像素宽高计算。示例风景等模板仍使用自身的 400 × 300 原稿坐标，合成时与导入照片一样适配目标。
- ColorProfile 包含具名墨色、显示标签、不透明 ARGB、明暗角色、RGB 距离权重和允许的抖动算法。颜色数量由列表推导。预览校准以面板 ID 隔离，不参与设备编码。二维码按颜色角色还原，不能依赖色板下标。
- DisplayProfile 组合尺寸、颜色、可选 PixelEncoding 与 PanelDriver。编码格式、版本、可选位深和驱动适配器 ID 独立于颜色数。未验证的编码和驱动字段为 null。
- 作品保存 profile_id，另保留 profile 供旧历史缩略图读取。旧版 c3、c4 仅作为本地迁移别名，能力消息要求完整 ID。未知 ID 拒绝打开，禁止静默降级。尺寸变化时按相对位置映射图层，保持物体比例，并重置底图取景。
- 目前硬件编码器注册表为空。未验证面板、未注册编码器、错误帧长和不匹配的设备能力均不得触发真实传输。

## 扩展与验收

1. 收集供应商型号、修订号、数据手册、排线定义和样板。优先复用尺寸或颜色对象。增加新颜色模型时测量色值并验证量化权重和抖动算法。
2. 根据手册实现 FrameEncoder，明确色码、位序、方向、行补齐和分平面规则。以纯色格、跨字节色条、四角标记验证编码字节。
3. 在固件注册与实际板卡相符的 panel_binding_t 和适配器，验证初始化、写帧失败、刷新超时、功耗、内存上限与实屏照片。完成后才登记已验证面板。
4. 接入真实 BLE 时实现能力读取、分包、完整性校验与重试，并测试未知 ID、版本不符、断连和错误载荷。不能仅凭连接成功启用打印。

## 自动验证

在 apps/desktop 执行 `flutter pub get`、`flutter analyze` 和 `flutter test`。其中 profiles_test.dart 用非标准尺寸与合成色板检验通用逻辑，不发布假硬件。CI 还会运行 [C 端测试](../tests/display_manager_test.c) 和 ESP-IDF 构建。以上测试不能替代面板电气与实屏验收。
