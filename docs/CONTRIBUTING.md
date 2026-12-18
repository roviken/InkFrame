# 参与开发

按 [使用与开发指南](guide.md) 初始化所需模块。每次变更聚焦一个功能，提交说明写明影响范围和验证结果。

- Dart 修改后，在 apps/desktop 下执行 `dart format lib test bootstrap.dart ../../packages/image-engine/lib`、`flutter analyze` 和 `flutter test`。
- 修改固件后执行 `idf.py build`。涉及实屏时记录面板型号、接线、固件版本及显示照片。
- 更改编码规则时提供输入像素、预期字节和对应面板资料。避免在界面中实现硬件编码。
- 不提交本机 SDK、构建产物、签名密钥或设备凭据。
