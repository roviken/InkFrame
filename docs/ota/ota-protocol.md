# InkFrame BLE OTA 协议规范

## 1. GATT 服务规划
- **OTA Control Characteristic**（Write / Indicate）：传输控制指令与状态响应。
- **OTA Data Characteristic**（Write Without Response / Write）：传输 `OTA_DATA` 固件分片。

## 2. 帧格式（小端序）
- **Control 帧**：`[magic: 2B (0x49,0x46)] [opcode: 1B] [seq: 2B] [len: 2B] [payload: len B] [crc32: 4B]`
- **Data 帧**：`[opcode: 1B (0x03)] [seq: 4B] [offset: 4B] [len: 2B] [data: len B] [crc32: 4B]`

## 3. Opcode 列表
| Opcode | 名称 | 方向 | 说明 |
| --- | --- | --- | --- |
| `0x01` | `OTA_BEGIN` | Client → ESP32 | 发起会话（session_id、大小、SHA-256、签名、型号、版本） |
| `0x02` | `OTA_INFO` | ESP32 → Client | 返回当前槽位、最大可用分区大小、分片大小、窗口与偏移 |
| `0x03` | `OTA_DATA` | Client → ESP32 | 发送固件分片 |
| `0x04` | `OTA_ACK` | ESP32 → Client | 确认已写入 Flash 的偏移与下一序号，或返回错误码 |
| `0x05` | `OTA_PROGRESS` | ESP32 → Client | 上报当前升级进度与状态 |
| `0x06` | `OTA_PAUSE` | Client → ESP32 | 暂停传输并保留会话 |
| `0x07` | `OTA_RESUME` | Client → ESP32 | 重连或暂停后恢复传输 |
| `0x08` | `OTA_ABORT` | Client ↔ ESP32 | 中止并清理会话，保持原固件运行 |
| `0x09` | `OTA_VERIFY` | Client → ESP32 | 触发整包 SHA-256 与数字签名验证 |
| `0x0A` | `OTA_COMMIT` | Client → ESP32 | 切换启动分区并重启 |
| `0x0B` | `OTA_RESULT` | ESP32 → Client | 返回最终结果与重连后的实际运行版本 |

## 4. 流控与断线续传
- 初始采用小窗口（4–8 包）+ `OTA_ACK` 确认，超时重传最多 3 次。
- BLE 断开后立即停止写入；重连后通过 `OTA_RESUME(session_id)` 核对已写入偏移继续传输。
