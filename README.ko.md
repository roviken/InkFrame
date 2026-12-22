# InkFrame

이미지 편집, 멀티 컬러 변환, BLE 이미지 전송 및 ESP32-C3 펌웨어 OTA 관리를 위한 크로스 플랫폼 전자종이 크리에이티브 스튜디오.

[English](README.md) | [简体中文](README.zh-CN.md) | [繁體中文](README.zh-TW.md) | [日本語](README.ja.md) | **한국어**

**[이미지 편집](#studio)** · [지원 패널](#panels) · [SSD1683 · 배선도](#ssd1683) · [JD79668 · 배선도](#jd79668) · [ESP-IDF](firmware/esp32c3/README.md)

<a id="studio"></a>

## 이미지 편집

PNG, JPG, WebP를 자르고 회전하거나 색상을 조정하고 텍스트와 도형을 추가한 후 400 × 300 PNG로 내보냅니다. Floyd–Steinberg, Atkinson, Bayer 4×4 또는 디더링 없음을 선택할 수 있습니다.

![InkFrame Studio](docs/studio.png)

Flutter 앱은 Dart 이미지 처리 및 통신 모듈을 공유합니다. ESP-IDF 5.5+ 및 NimBLE 기반 펌웨어는 BLE 검색, 연결, 이미지 전송과 서명된 `.ifw` 업데이트 및 이중 파티션 롤백을 지원합니다. Wi-Fi는 필요하지 않습니다.

[Desktop](apps/desktop) · [Android / iOS](apps/mobile) · [Dart](packages) · [ESP32-C3](firmware/esp32c3)

<a id="panels"></a>

## 지원 패널

InkFrame은 ESP32-C3 Pro Mini와 4.2인치 전자종이 디스플레이를 사용합니다. 패널이나 어댑터에 표시된 드라이버 모델에 따라 배선도를 선택하세요.

| 패널 | 색상 | 지원 기능 |
| --- | --- | --- |
| [**C3** · SSD1683](#ssd1683) · 4.2″ · 400 × 300 | 검정·흰색·빨강 | BLE 이미지 전송 및 전체 갱신 · 실기 검증 대기 |
| [**C4** · JD79668](#jd79668) · 4.2″ · 400 × 300 | 검정·흰색·노랑·빨강 | BLE 이미지 전송 및 화면 갱신 |

<a id="wiring"></a>
<a id="ssd1683"></a>

## C3 배선도 · 4.2인치 3색 · SSD1683 · 400 × 300

> **C3 전용 펌웨어를 사용하세요. 기준 패널은 GDEY042Z98이며 BUSY가 High이면 동작 중입니다. 연결 전에 어댑터를 확인하세요.**

[ESP32-C3 · SSD1683](firmware/esp32c3/README.md#ssd1683) · `python3 scripts/build.py --flash 4mb --panel C3`

> **USB와 배터리를 분리한 후 배선하세요. 어댑터와 신호선에는 3.3 V만 사용하고 5 V를 연결하지 마세요.**

[![ESP32-C3 Pro Mini ↔ C3 · SSD1683 참고 배선](docs/wiring-c3.svg)](docs/wiring-c3.svg)

3.3 V SPI 어댑터의 CLK는 GPIO4, DIN은 GPIO5, BUSY는 GPIO10에 연결하세요. 그림은 핀의 실제 위치가 아닌 연결 관계를 나타냅니다.

| 번호 | ESP32-C3 | 어댑터 표시 | 기능 |
| --- | --- | --- | --- |
| 01 | `GND` (G) | `GND` | 공통 접지 |
| 02 | `3V3` (3.3) | `VCC` | 3.3 V 전원 |
| 03 | `GPIO4` (4) | `CLK` / `SCK` | SPI 클록 |
| 04 | `GPIO5` (5) | `DIN` / `SDA` | SPI 데이터(MOSI) |
| 05 | `GPIO3` (3) | `RST` / `RES` | 리셋 |
| 06 | `GPIO7` (7) | `DC` / `D/C` | 데이터 / 명령 선택 |
| 07 | `GPIO6` (6) | `CS` | 칩 선택 |
| 08 | `GPIO10` (10) | `BUSY` | BUSY → GPIO10 |

<a id="jd79668"></a>

## C4 배선도 · 4.2인치 4색 · JD79668 · 400 × 300

> **USB와 배터리를 분리한 후 배선하세요. 어댑터와 신호선에는 3.3 V만 사용하고 5 V를 연결하지 마세요.**

왼쪽은 ESP32-C3, 오른쪽은 파란색 어댑터입니다. 가운데 01–08은 전선 번호입니다. 실제 핀 위치는 기판에 인쇄된 표시로 확인하고 한 줄에 한 가닥씩 연결하세요.

[![ESP32-C3 Pro Mini ↔ JD79668 · 핀 연결표](docs/wiring-c4.svg)](docs/wiring-c4.svg)

Mini V1.0 뒷면이 보이도록 USB-C 포트를 아래로 놓으세요. 접지와 전원(01–02), 클록과 데이터(03–04), 제어선(05–08) 순서로 연결하세요.

| 번호 | ESP32-C3 | 어댑터 표시 | 기능 |
| --- | --- | --- | --- |
| 01 | `GND` (G) | `GND` | 공통 접지 |
| 02 | `3V3` (3.3) | `3.3V` / `VCC` | 3.3 V 전원 |
| 03 | `GPIO4` (4) | `SCL` / `CLK` / `SCK` | SPI 클록 |
| 04 | `GPIO5` (5) | `SDI` / `DIN` / `SDA` | SPI 데이터(MOSI) |
| 05 | `GPIO3` (3) | `RES` / `RST` | 리셋 |
| 06 | `GPIO7` (7) | `D/C` / `DC` | 데이터 / 명령 선택 |
| 07 | `GPIO6` (6) | `CS` | 칩 선택 |
| 08 | `GPIO10` (10) | `BUSY` | GPIO10으로 상태 반환, Low일 때 동작 중 |

**전원 연결 전 확인**　SCL은 4번, SDI는 5번에 연결합니다. 어댑터에서 제어기로 돌아오는 신호는 BUSY뿐입니다.

[펌웨어 핀 정의 · c3_mini.c](firmware/esp32c3/main/c3_mini.c) · [HARDWARE.md](firmware/esp32c3/HARDWARE.md)

## 문서 및 자료

- [문서 목차](docs/README.md) · [사용자 및 개발자 가이드](docs/guide.md)
- [하드웨어 기준](firmware/esp32c3/HARDWARE.md) · [펌웨어 README](firmware/esp32c3/README.md)
- [OTA 아키텍처](docs/ota/ota-architecture.md) · [BLE OTA 프로토콜](docs/ota/ota-protocol.md) · [IFW 패키지 사양](docs/ota/firmware-package.md)
- [브랜드 가이드라인 및 로고](docs/logo/README.md) · [브랜드 리소스 팩](docs/InkFrame-Brand.zip)
- [아키텍처](docs/architecture.md) · [기여 가이드](docs/CONTRIBUTING.md) · [변경 로그](docs/CHANGELOG.md)

이 프로젝트는 [MIT 라이선스](LICENSE)를 따릅니다.
