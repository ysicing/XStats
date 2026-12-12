<div align="center">

<img src="Assets/icon.png" alt="XStats" width="96" height="96">
<img src="Packages/XStatsKit/Sources/DockIcons/Resources/xstats.png" alt="XStats 손그림 캐릭터" width="96" height="96">

# XStats

**오픈 소스 macOS 네이티브 시스템 모니터링 도구 모음.**

기본 창에서 실시간 지표와 추이를 보고, 맞춤 설정한 메뉴 막대에서 Mac 상태를 빠르게 확인할 수 있습니다. AI 사용량 통계, 앱 관리, 명령 모음, Launchpad를 제공하며 Mole과도 연동됩니다.

[![Release](https://img.shields.io/github/v/release/ysicing/xstats?filter=v%2A&label=version&style=flat-square)](https://github.com/ysicing/xstats/releases/latest)
[![CI](https://github.com/ysicing/xstats/actions/workflows/ci.yml/badge.svg)](https://github.com/ysicing/xstats/actions/workflows/ci.yml)
[![macOS](https://img.shields.io/badge/macOS-14%2B%20%C2%B7%20Apple%20Silicon-black)](https://github.com/ysicing/xstats/releases)
[![License](https://img.shields.io/badge/license-AGPL--3.0--or--later-blue)](LICENSE)
[![Twitter](https://img.shields.io/badge/follow-YsiCing-red?style=flat-square&logo=Twitter)](https://twitter.com/YsiCing)

[최신 버전 다운로드](https://github.com/ysicing/xstats/releases/latest) · [기능](#기능) · [설치](#설치) · [데이터와 개인정보](#데이터와-개인정보) · [변경 기록(중국어)](CHANGELOG.md)

[简体中文](README.md) · [English](README.en.md) · [日本語](README.ja.md) · **한국어**

<img src="Assets/readme/menubar-layouts-zh-Hans-dark.png" width="760" alt="XStats 메뉴 막대 레이아웃: 개별, 통합, 세 가지 지표 아이콘">

</div>

스크린샷의 계정, 주소, 프로세스, 지표, 사용량과 정리 결과는 데모 데이터입니다. 메인 윈도우의 Mac 모델과 하드웨어 기능은 이 Mac에서 읽은 정보이며, 지원 여부는 모델에 따라 다릅니다.

## 설치

**Apple Silicon Mac과 macOS 14 이상**이 필요합니다.

[XStats 릴리스 페이지](https://github.com/ysicing/xstats/releases/latest)에서 DMG를 받아 XStats를 ‘응용 프로그램’으로 드래그하세요. 앱이 업데이트를 확인하며, 설치 여부는 사용자가 선택합니다.

Homebrew로도 설치할 수 있습니다.

```bash
brew tap ysicing/tap
brew trust ysicing/tap
brew install --cask xstats
```

## 기능

XStats는 Swift, AppKit, SwiftUI로 만든 무료 오픈소스 네이티브 앱입니다. 계정 등록이 필요 없습니다.

### 메뉴 막대와 기능 활성화

지표를 **개별 표시**, **통합 모드** 또는 자유롭게 조합하는 **세 가지 지표 아이콘**으로 표시할 수 있습니다. 항목, 순서와 스타일을 바꾸고 개요에서 상세 정보를 열 수 있습니다. 실행 중인 앱의 Dock 아이콘은 표준 또는 손그림을 선택하거나 실시간 상태를 표시할 수 있습니다.

모니터링과 도구는 필요에 따라 켜고 메뉴 막대 항목은 별도로 설정합니다. 항목을 숨겨도 기능은 꺼지지 않습니다. 모니터링을 끄면 실시간 수집, 관련 알림과 새 기록 저장을 중단하며 기존 기록은 유지합니다.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Assets/readme/combined-overview-zh-Hans-dark.png">
    <img src="Assets/readme/combined-overview-zh-Hans-light.png" width="360" alt="통합 메뉴 막대 개요">
  </picture>
</p>

### 시스템 모니터링

| 모듈 | 내용 |
|---|---|
| **CPU** | 전체 및 코어별 사용률, 부하, 주파수, 온도 |
| **GPU** | 그래픽 사용률, 온도, 소비 전력 |
| **메모리** | 메모리 압력, 사용량 구성, 스왑 |
| **디스크** | 용량, 읽기/쓰기 속도, 앱별 I/O, SMART 상태 |
| **네트워크** | 업로드/다운로드 속도, 인터페이스, 연결 개요 |
| **에너지** | 온도, 소비 전력, 앱 에너지, 배터리와 Bluetooth 기기 잔량 |
| **팬** | 회전수와 지원 기종의 속도 조절 |
| **디스플레이** | 해상도, 주사율, DDC/CI 외부 화면 조절 |
| **시스템 정보** | 기종, macOS, Apple Intelligence 상태, 로컬 모델 용량 |

주파수, 온도, 소비 전력 등의 수치는 기종과 macOS가 제공하는 경우에 표시됩니다.

실험적 [모니터링 대시보드](docs/DEVELOPMENT.md#监控大屏)로 로컬 네트워크의 브라우저에서 이 Mac의 실시간 지표를 확인할 수 있습니다. 기본값은 꺼짐이며, 켜면 로그인 없는 읽기 전용 페이지와 로컬 MCP 엔드포인트가 제공됩니다. 두 엔드포인트 모두 Tailscale 접근을 선택적으로 허용할 수 있습니다.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Assets/readme/overview-dark.png">
    <img src="Assets/readme/overview-light.png" width="760" alt="XStats 시스템 모니터링 대시보드">
  </picture>
</p>

### <img src="Assets/branding/network-monitor/xstats-network-logo-128.png" width="28" height="28" alt=""> 네트워크 모니터

**macOS 15 이상에서 선택적으로 사용하며 기본적으로 꺼져 있고, 별도 네트워크 구성요소가 필요합니다.** 관찰 중 새로 발생한 연결, 지도상의 목적지와 업로드·다운로드 추이를 앱, 프로세스, 도메인 또는 지역별로 확인합니다. 트래픽 순으로 앱을 정렬하고 연결을 필터링해 각 연결의 데이터 사용량과 지속 시간을 확인할 수 있습니다. 트래픽이나 연결 수에 따른 도메인 순위를 CSV 또는 JSON으로 내보낼 수 있습니다.

읽기 전용으로 모든 통신을 허용하며 통신 내용은 읽지 않습니다. 페이지가 보이고 일시 정지하지 않은 동안만 수집합니다. 이 Mac에 연결 세부 정보는 15분간, 도메인별 일일 합계는 30일간 저장되며 언제든지 지울 수 있습니다. 지도 데이터베이스는 처음 사용할 때 내려받고 이후 오프라인으로 조회하며, 위치는 지역의 대표 지점입니다.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Assets/readme/connections-zh-Hans-dark.png">
    <img src="Assets/readme/connections-zh-Hans-light.png" width="760" alt="네트워크 모니터 연결 개요, 데모 데이터">
  </picture>
</p>

### AI

이 Mac 또는 원격 서버에서 실행 중인 [Magpie](https://usemagpie.ai)에 연결하면 메뉴 막대에서 AI 서비스 사용량을 확인할 수 있습니다.

- **사용량 추이**: 토큰, 요청 수, 생성 속도와 미국 달러 추정 비용. 추정액은 구독 청구액이 아닙니다.
- **구독 계정**: 요금제, 한도 사용량과 초기화 시각.

토큰은 선택한 Magpie를 거친 요청만 집계합니다.

### 도구

명령 모음, Launchpad와 Finder의 새 문서 만들기는 각각 독립적으로 켜는 실험적 기능입니다.

| 도구 | 설명 |
|---|---|
| **명령 모음** | 앱·파일·작업 검색, 프로세스·포트·패키지 조회 · [사용 안내서(중국어)](docs/COMMAND_BAR.md) |
| **Launchpad** | **macOS 26 이상 전용**. 격자·목록·분류·폴더와 앱 배치 설정 |
| **Finder 새 문서** | 우클릭 메뉴에서 텍스트·Office·iWork 문서 만들기 |
| <img src="Assets/branding/capture/xstats-capture-logo-128.png" width="28" height="28" alt=""> **XStats Capture** | 스크린샷 주석·로컬 정보 가리기, 소리 포함 화면 녹화. [독립 앱](https://github.com/ysicing/XStats/releases/tag/capture-v0.1.14)도 제공 |
| **이미지 업로드** | 메뉴 막대, Finder 또는 공유 메뉴에서 S3, R2, MinIO로 이미지 업로드 · [설정 방법(중국어)](docs/CAPTURE.md#图片上传) |
| **팬 제어** | 지원되는 기기에서 자동 / 수동 제어 전환 |
| **잠자기 방지** | 덮개를 닫은 상태를 포함해 시스템이나 화면을 깨어 있게 유지 |
| **앱 및 서비스** | 앱, Homebrew 패키지, 시작 항목과 서비스를 관리하고 설치된 AI 도구를 확인합니다. 실험적 앱 복제 기능을 켜면 지원되는 앱을 별도 프로필로 사용할 수 있습니다. |
| **앱 활동(선택 기능)** | 일·주·월별로 포그라운드 앱 사용 시간과 카테고리 순위를 확인합니다. 동기화를 켜면 Mac별 기록이나 여러 기기의 합계를 볼 수 있습니다. |
| **정리 및 최적화** | 캐시와 빌드 결과물 검토, Mole도 지원 · [정리 범위](docs/CLEANUP.md) |
| **네트워크 진단** | 속도, DNS, 외부 연결 경로, 공인 IP, 연결 상태 검사. Hosts 환경 전환과 빠른 Ping은 선택 기능 |
| **달력** | 음력, 중국 공휴일과 대체 근무일, 역서, 일정, 미리 알림과 선택형 일정 알림 |
| **오디오** | 음량·기기 전환. macOS 14.4 이상에서 앱별 음량·출력 조절 |
| **타이머 및 휴식** | 타이머와 휴식을 각각 켤 수 있습니다. 타이머는 카운트다운, 뽀모도로, 스톱워치, 세계 시계를 지원합니다. 휴식에는 로컬 집중 통계, 멀리 보기와 일어서기 알림, 손그림 캐릭터가 있습니다. |
| **프로세스 관리** | 검색, 정렬, 앱별 그룹화, 프로세스 종료 |

### 연동

- **데스크톱 위젯**: 시스템 개요, AI 한도와 토큰, 달력, 타이머, 시간대와 네트워크 정보.
- **시스템 연동**: 단축어에서 지표 조회, 잠자기 방지 전환, 뽀모도로 제어 및 페이지 열기를 지원합니다. 데스크톱 위젯에서 잠자기 방지와 뽀모도로를 제어할 수 있으며, macOS 26 이상에서는 제어 센터에서 두 기능과 Hosts 환경 전환을 사용할 수 있습니다.
- **자동화** 기능으로 시스템 상태나 시간에 따라 이 Mac에서 동작을 실행하거나 알림을 보낼 수 있습니다. Wi-Fi 이름 확인에는 위치 접근 권한이 필요하며 이 Mac에서만 처리됩니다.
- **[xstats CLI](docs/DEVELOPMENT.md#xstats-cli)** 로 시스템 지표를 조회하고 실행 중인 XStats에 동작을 요청할 수 있습니다. JSON 출력도 지원합니다.
- **언어**: 简体中文, 繁體中文, English, 日本語, 한국어, Deutsch, Español, Français, العربية.
- **딥 링크**: 런처, 단축어 또는 터미널에서 자주 쓰는 화면 열기 · [프로토콜(중국어)](docs/DEVELOPMENT.md#xstats-深链).

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Assets/readme/widgets-zh-Hans-dark.png">
    <img src="Assets/readme/widgets-zh-Hans-light.png" width="760" alt="데스크톱 위젯: 구독 한도, 누적 토큰, 달력과 월 달력">
  </picture>
</p>

<details>
<summary>더 많은 스크린샷</summary>

<p align="center">
  <img src="Assets/readme/monitoring-features-zh-Hans-light.png" width="760" alt="기본 기능: 활성화와 메뉴 막대 표시를 별도로 설정">
</p>
<p align="center">
  <img src="Assets/readme/popover-cpu-light.png" width="360" alt="CPU 사용률과 코어 세부 정보">
</p>
<p align="center">
  <img src="Assets/readme/popover-memory-dark.png" width="360" alt="메모리 구성과 압력">
</p>
<p align="center">
  <img src="Assets/readme/component-install-zh-Hans-light.png" width="760" alt="네트워크 구성요소 최초 설치 화면, 데모 상태">
</p>
<p align="center">
  <img src="Assets/readme/component-management-zh-Hans-light.png" width="760" alt="네트워크 구성요소 관리 화면, 데모 버전 정보">
</p>
<p align="center">
  <img src="Assets/readme/trio-settings-zh-Hans-light.png" width="720" alt="세 가지 지표 아이콘의 내용 및 모양 설정">
</p>
<p align="center">
  <img src="Assets/readme/popover-order-zh-Hans-light.png" width="600" alt="팝오버 섹션과 표시 순서 사용자 지정">
</p>
<p align="center">
  <img src="Assets/readme/wifi-details-zh-Hans-light.png" width="360" alt="Wi-Fi 신호, 링크 및 보안 상세 정보">
</p>
<p align="center">
  <img src="Assets/readme/thermal-dark.png" width="760" alt="온도 및 시스템 열 압력">
</p>
<p align="center">
  <img src="Assets/readme/keepawake-light.png" width="760" alt="잠자기 방지 설정">
</p>
<p align="center">
  <img src="Assets/readme/cleaner-light.png" width="760" alt="정리 미리보기">
</p>
<p align="center">
  <img src="Assets/readme/ip-purity-light.png" width="760" alt="공인 IP 및 순도 확인">
</p>
<p align="center">
  <img src="Assets/readme/ai-usage-zh-Hans-light.png" width="760" alt="Magpie AI 사용량, 서비스 선택 및 구독 한도">
</p>
<p align="center">
  <img src="Assets/readme/history-zh-Hans-dark.png" width="760" alt="기록 추이">
</p>
<p align="center">
  <img src="Assets/readme/audio-zh-Hans-light.png" width="760" alt="오디오와 앱 믹서">
</p>
<p align="center">
  <img src="Assets/readme/displays-zh-Hans-dark.png" width="760" alt="외부 디스플레이 제어">
</p>
<p align="center">
  <img src="Assets/readme/calendar-zh-Hans-light.png" width="360" alt="메뉴 막대 달력">
</p>
<p align="center">
  <img src="Assets/readme/calendar-almanac-zh-Hans-light.png" width="520" alt="달력 날짜 상세 및 역서">
</p>

</details>

## 선택 구성요소와 권한

- **네트워크 모니터**: 안내에 따라 별도 구성요소를 설치합니다. 관리자 계정과 macOS의 시스템 확장·네트워크 필터 승인이 필요하며, 구성요소는 독립적으로 업데이트됩니다 · [설치와 업그레이드(중국어)](docs/DEVELOPMENT.md#网络连接试验模块).
- **보조 도구**: 시스템 hosts 변경, 팬 제어, 덮개를 닫은 상태의 잠자기 방지에는 보조 도구 승인이 필요합니다. 기능을 꺼도 적용된 매핑은 유지됩니다. 제거하려면 [XStats Hosts 비활성화(중국어)](docs/DEVELOPMENT.md#hosts-切换与快速-ping)를 선택하세요.
- **Finder 새 문서**: 시스템 설정에서 Finder 확장을 켜야 합니다 · [설정 안내(중국어)](docs/DEVELOPMENT.md#finder-新建文档).
- **XStats Capture**: 스크린샷과 화면 녹화의 권한 범위는 [사용법과 권한(중국어)](docs/CAPTURE.md)을 참고하세요.

기본 정리는 미리 보기·선택·확인 후 실행하며, 유형과 설정에 따라 휴지통으로 옮기거나 직접 삭제합니다. Mole은 미리 보기 없이도 확인 후 실행할 수 있고 자체 규칙으로 영구 정리합니다. 기본 엔진의 선택·제외 항목과 휴지통 설정은 적용되지 않습니다. 앱 제거는 확인 후 휴지통으로 옮깁니다.

## 데이터와 개인정보

모니터링 데이터, 기록, AI 사용량은 기기에서 처리합니다.

- **업데이트 확인**: 버전과 설치 ID의 해시를 보내 업데이트 정보를 가져옵니다.
- **AI 사용량**: 로컬 또는 원격 Magpie에서 한도와 통계를 읽습니다.
- **앱 활동**: 설정 → 기능 → 선택 기능에서 기록을 켜면 앱 사용 구간과 기기 정보는 기본적으로 이 Mac에만 암호화해 저장됩니다. 동기화를 별도로 켜면 iCloud Drive를 통해 Mac 간에 암호화된 기록을 공유할 수 있습니다.
- **기기 간 동기화**: 각 Mac의 설정 → 동기화에서 동기화를 켜면 iCloud Drive를 통해 동기화합니다. 같은 화면에서 참여 기기를 확인하고 동기화 주기를 바꿀 수 있습니다. 환경설정 동기화는 별도로 켤 수 있습니다. 첫 동기화에서 차이가 있는 항목을 확인하고, 같은 항목에 서로 다른 변경이 동시에 생기면 사용할 값을 선택합니다. [동기화 구조(영어)](docs/ARCHITECTURE.md#cross-device-sync)
- **온라인 기능**: 구성요소와 지리 데이터베이스 다운로드, 네트워크 진단은 해당 서비스에 연결합니다. 글로벌 프로브의 대상과 결과는 다른 사람이 조회할 수 있습니다.
- **메뉴 막대 접기**: macOS 27의 실험적 기능으로, 선택한 앱을 숨기고 복원하기 위해 시스템 설정 파일 하나에 대한 접근 권한이 필요합니다.

자세한 내용은 [개인정보 처리방침(영어)](Packages/XStatsKit/Sources/XStatsUI/Resources/Legal/Privacy.en.md)과 [서비스 약관(영어)](Packages/XStatsKit/Sources/XStatsUI/Resources/Legal/Terms.en.md)을 확인하세요.

## 빌드와 기여

Issue와 Pull Request를 환영합니다. 환경 설정과 릴리스 과정은 [DEVELOPMENT.md(중국어)](docs/DEVELOPMENT.md), 모듈 경계와 구현 제약은 [ARCHITECTURE.md(영어)](docs/ARCHITECTURE.md)을 참고하세요.

## 변경 기록

최신 변경 사항은 [CHANGELOG.md(중국어)](CHANGELOG.md)를 확인하세요.

## 감사와 라이선스

XStats는 [OpenStats](https://github.com/gentpan/OpenStats)를 기반으로 개발되었습니다. 원 프로젝트와 [ThirdPartyNotices.md](ThirdPartyNotices.md)에 명시한 다른 오픈 소스 프로젝트에 감사드립니다. XStats는 Apple 및 본문에 언급한 회사와 관계없는 독립적인 서드파티 앱입니다.

XStats의 새 코드와 수정 부분에는 **AGPL-3.0-or-later**가 적용됩니다. [LICENSE](LICENSE)와 [LICENSING.md(중국어)](LICENSING.md)를 확인하세요. 기존 OpenStats 코드는 [MIT 라이선스](LICENSES/OpenStats-MIT.txt)를 유지합니다.
