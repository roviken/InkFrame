# 设备能力协议 v1

以下为计划中的图片能力协议。客户端现阶段校验 BLE OTA 服务，尚未通过 GATT 获取图片能力。协议要求传输实现读取完整 UTF-8 JSON。negotiate 等待上限 5 秒，允许 1 到 4096 字节。BLE GATT 的特征 UUID、实际分片和重组尚未实现。下例为测试向量。

```json
{
  "protocol": 1,
  "profile_id": "epaper_4_2_c3",
  "width": 400,
  "height": 300,
  "color_id": "C3",
  "color_count": 3,
  "encoding": null,
  "encoding_version": null,
  "adapter_id": null,
  "max_chunk": 180,
  "max_frame": 480000,
  "print": false
}
```

- profile_id 只允许本地面板目录的完整 ID。尺寸、色彩、编码和适配器必须一致。驱动选择权在设备端，客户端不能通过消息替换硬件驱动。
- max_chunk 表示单包有效载荷的字节上限，取值 1 至 65535。max_frame 表示帧载荷上限，至少为 max_chunk，最多 2147483647 字节。示例数值只用于测试，不代表 ESP32-C3 内存预算或真实码流长度。
- 未验证的配置只能声明 print 为 false。真实输出还须校验当前作品的面板、编码器和实际编码长度。未知面板或协议不兼容时仅允许离线编辑。
- 固件未绑定硬件时 display_capabilities 返回 0，传输层不得发送残缺响应。display_present 只接收传输层已完成重组与校验的帧。驱动必须再次核对具体格式和精确长度。写入失败时禁止刷新。
- 客户端不会根据广播名称推断面板分辨率或打印能力。缺少图片传输服务时只提供本地导出。
