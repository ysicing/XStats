<div align="center">

<img src="Assets/icon.png" alt="XStats" width="96" height="96">
<img src="Packages/XStatsKit/Sources/DockIcons/Resources/xstats.png" alt="XStats hand-drawn mascot" width="96" height="96">

# XStats

**An open-source, native system monitoring toolkit for macOS.**

See live metrics and trends in the main window or check your Mac at a glance from the customizable menu bar. XStats also includes AI usage statistics, app management, a Command Bar, Launchpad and Mole integration.

[![Release](https://img.shields.io/github/v/release/ysicing/xstats?filter=v%2A&label=version&style=flat-square)](https://github.com/ysicing/xstats/releases/latest)
[![CI](https://github.com/ysicing/xstats/actions/workflows/ci.yml/badge.svg)](https://github.com/ysicing/xstats/actions/workflows/ci.yml)
[![macOS](https://img.shields.io/badge/macOS-14%2B%20%C2%B7%20Apple%20silicon-black)](https://github.com/ysicing/xstats/releases)
[![License](https://img.shields.io/badge/license-AGPL--3.0--or--later-blue)](LICENSE)
[![Twitter](https://img.shields.io/badge/follow-YsiCing-red?style=flat-square&logo=Twitter)](https://twitter.com/YsiCing)

[Download the latest release](https://github.com/ysicing/xstats/releases/latest) · [Features](#features) · [Install](#install) · [Data and privacy](#data-and-privacy) · [Changelog](CHANGELOG.md)

[简体中文](README.md) · **English** · [日本語](README.ja.md) · [한국어](README.ko.md)

<img src="Assets/readme/menubar-layouts-zh-Hans-dark.png" width="760" alt="XStats menu bar layouts: separate, aggregated and three-in-one">

</div>

Accounts, addresses, processes, metrics, usage and cleanup results in screenshots are demo data. The main window’s Mac model and hardware capabilities come from read-only information on this Mac; support varies by model.

## Install

Requires an **Apple silicon Mac with macOS 14 or later**.

Download the DMG from the [XStats release page](https://github.com/ysicing/xstats/releases/latest) and drag XStats into Applications. XStats checks for updates, and you decide whether to install them.

Or install with Homebrew:

```bash
brew tap ysicing/tap
brew trust ysicing/tap
brew install --cask xstats
```

## Features

XStats is a free, open-source native app built with Swift, AppKit and SwiftUI. No account is required.

### Menu bar and optional features

Show metrics **separately**, in **Aggregated Mode**, or as **a three-in-one icon** with freely combined sources. Customize items, order and styles, and open metric details from the overview. The running app’s Dock icon can use standard or hand-drawn artwork, or show live status.

Enable monitoring and tools as needed, and configure menu bar entries separately. Hiding an entry leaves the feature running. Disabling monitoring stops live collection, related alerts and new history while keeping existing records.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Assets/readme/combined-overview-zh-Hans-dark.png">
    <img src="Assets/readme/combined-overview-zh-Hans-light.png" width="360" alt="Aggregated menu bar overview">
  </picture>
</p>

### System monitoring

| Module | Details |
|---|---|
| **CPU** | Overall and per-core utilization, load, frequency and temperature |
| **GPU** | Graphics utilization, temperature and power |
| **Memory** | Memory pressure, usage breakdown and swap |
| **Disk** | Capacity, read/write rates, per-app I/O and SMART health |
| **Network** | Upload/download rates, interfaces and connection summary |
| **Energy** | Temperatures, power, app energy, battery and Bluetooth device charge |
| **Fans** | Fan speeds and adjustment on supported Macs |
| **Displays** | Resolution, refresh rate and DDC/CI external display controls |
| **System info** | Mac, macOS, Apple Intelligence status and on-device model storage |

Frequency, temperature and power readings depend on what the Mac model and macOS expose.

The experimental [Monitoring Dashboard](docs/DEVELOPMENT.md#监控大屏) shows this Mac’s live metrics in a browser on the local network. It is off by default and provides a read-only page without sign-in and a local MCP endpoint when enabled. Tailscale access to both endpoints is optional.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Assets/readme/overview-dark.png">
    <img src="Assets/readme/overview-light.png" width="760" alt="XStats system monitoring dashboard">
  </picture>
</p>

### <img src="Assets/branding/network-monitor/xstats-network-logo-128.png" width="28" height="28" alt=""> Network Monitor

**Optional on macOS 15+, disabled by default, and requires a separate network component.** Explore newly observed connections, map destinations and upload/download trends by app, process, domain or region. Rank apps by traffic and filter connections to inspect their data usage and duration. Rank domains by traffic or connection count and export the results as CSV or JSON.

Observation is read-only: all traffic is allowed and communication content is never inspected. Collection runs only while the page is visible and not paused. This Mac keeps connection details for 15 minutes and daily domain totals for 30 days. You can clear both at any time. The map database downloads on first use, then works offline. Locations represent areas, not precise device positions.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Assets/readme/connections-zh-Hans-dark.png">
    <img src="Assets/readme/connections-zh-Hans-light.png" width="760" alt="Network Monitor connection overview, demo data">
  </picture>
</p>

### AI

Connect to a local or remote [Magpie](https://usemagpie.ai) instance to see AI service usage in the menu bar.

- **Usage trends**: tokens, requests, generation speed and estimated USD costs. Estimates are not subscription bills.
- **Subscription accounts**: plans, quota usage and reset times.

Only requests routed through the selected Magpie instance count toward token usage.

### Tools

Command Bar, Launchpad and new documents in Finder are experimental features, each enabled independently.

| Tool | Description |
|---|---|
| **Command Bar** | Search apps, files and actions; look up processes, ports and packages · [Guide in Chinese](docs/COMMAND_BAR.md) |
| **Launchpad** | **macOS 26+ only**; grid, list, categories, folders and custom app layouts |
| **Finder documents** | Create text, Office and iWork documents from the context menu |
| <img src="Assets/branding/capture/xstats-capture-logo-128.png" width="28" height="28" alt=""> **XStats Capture** | Annotate and redact screenshots locally, record with audio; also a [standalone app](https://github.com/ysicing/XStats/releases/tag/capture-v0.1.15) |
| **Image Upload** | Upload images to S3, R2, or MinIO from the menu bar, Finder, or the share menu · [Setup](docs/CAPTURE.md#图片上传) |
| **Fan control** | Switch between automatic and manual control on supported Macs |
| **Keep awake** | Keep the system or display awake, including with the lid closed |
| **Apps & Services** | Manage apps, Homebrew packages, startup items and services, and browse installed AI tools. Enable experimental App Clones to give supported apps separate profiles. |
| **App Activity (optional)** | See time spent in foreground apps and category rankings by day, week or month. With sync enabled, view one Mac or totals across devices. |
| **Clean & Optimize** | Review caches and build artifacts, with optional Mole support · [Scope](docs/CLEANUP.md) |
| **Diagnostics** | Speed, DNS, egress, public IP and connectivity checks, with optional Hosts profiles and Quick Ping |
| **Calendar** | Chinese lunar dates, holidays, make-up workdays, almanac, events, reminders, and optional event notifications |
| **Audio** | Volume and device switching; per-app volume and output on macOS 14.4+ |
| **Timers & Breaks** | Enable timers and breaks independently. Timers include countdown, Pomodoro, stopwatch and world clocks. Breaks include local focus statistics, reminders to look away or stand up and a hand-drawn companion |
| **Process manager** | Search, sort, group by app and end processes |

### Integrations

- **Desktop widgets**: system overview, AI quotas and tokens, calendar, timers, time zones and network information.
- **System controls**: Use Shortcuts to read metrics, toggle Keep Awake, control Pomodoro or open a page. Use desktop widgets for Keep Awake and Pomodoro. On macOS 26 or later, Control Center also offers both actions and Hosts profile switching.
- **Automation** runs an action or sends a notification on this Mac based on system conditions or a schedule. Matching a Wi-Fi network name requires Location access and happens only on this Mac.
- **[xstats CLI](docs/DEVELOPMENT.md#xstats-cli)** reads system metrics and sends commands to a running XStats instance, with optional JSON output.
- **Languages**: 简体中文, 繁體中文, English, 日本語, 한국어, Deutsch, Español, Français, العربية.
- **Deep links**: open common views from launchers, Shortcuts or the terminal · [Protocol](docs/DEVELOPMENT.md#xstats-深链).

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Assets/readme/widgets-zh-Hans-dark.png">
    <img src="Assets/readme/widgets-zh-Hans-light.png" width="760" alt="Desktop widgets: subscription quotas, cumulative tokens, calendar and month view">
  </picture>
</p>

<details>
<summary>More screenshots</summary>

<p align="center">
  <img src="Assets/readme/monitoring-features-zh-Hans-light.png" width="760" alt="Basic Features: separate activation and menu bar display controls">
</p>
<p align="center">
  <img src="Assets/readme/popover-cpu-light.png" width="360" alt="CPU utilization and core details">
</p>
<p align="center">
  <img src="Assets/readme/popover-memory-dark.png" width="360" alt="Memory composition and pressure">
</p>
<p align="center">
  <img src="Assets/readme/component-install-zh-Hans-light.png" width="760" alt="First-time network component installation panel, demo state">
</p>
<p align="center">
  <img src="Assets/readme/component-management-zh-Hans-light.png" width="760" alt="Network component management panel, demo version information">
</p>
<p align="center">
  <img src="Assets/readme/trio-settings-zh-Hans-light.png" width="720" alt="Three-in-one icon sources and appearance">
</p>
<p align="center">
  <img src="Assets/readme/popover-order-zh-Hans-light.png" width="600" alt="Custom popover sections and ordering">
</p>
<p align="center">
  <img src="Assets/readme/wifi-details-zh-Hans-light.png" width="360" alt="Wi-Fi signal, link and security details">
</p>
<p align="center">
  <img src="Assets/readme/thermal-dark.png" width="760" alt="Temperature and system thermal pressure">
</p>
<p align="center">
  <img src="Assets/readme/keepawake-light.png" width="760" alt="Keep-awake settings">
</p>
<p align="center">
  <img src="Assets/readme/cleaner-light.png" width="760" alt="Cleanup preview">
</p>
<p align="center">
  <img src="Assets/readme/ip-purity-light.png" width="760" alt="Public IP and purity checks">
</p>
<p align="center">
  <img src="Assets/readme/ai-usage-zh-Hans-light.png" width="760" alt="Magpie AI usage, service selection and subscription quotas">
</p>
<p align="center">
  <img src="Assets/readme/history-zh-Hans-dark.png" width="760" alt="History trends">
</p>
<p align="center">
  <img src="Assets/readme/audio-zh-Hans-light.png" width="760" alt="Audio and app mixing">
</p>
<p align="center">
  <img src="Assets/readme/displays-zh-Hans-dark.png" width="760" alt="External display controls">
</p>
<p align="center">
  <img src="Assets/readme/calendar-zh-Hans-light.png" width="360" alt="Menu bar calendar">
</p>
<p align="center">
  <img src="Assets/readme/calendar-almanac-zh-Hans-light.png" width="520" alt="Calendar date details and almanac">
</p>

</details>

## Optional components and permissions

- **Network Monitor**: follow the separate component’s installation guide. An administrator account and macOS approval for the system extension and network filter are required. The component updates independently · [Installation and upgrades (Chinese)](docs/DEVELOPMENT.md#网络连接试验模块).
- **Helper**: privileged actions such as changing the system hosts file, fan control and lid-closed keep-awake require an authorized helper. Active mappings stay in effect when you turn off the feature. Remove them with [Disable XStats Hosts](docs/DEVELOPMENT.md#hosts-切换与快速-ping).
- **Finder documents**: enable the Finder extension in System Settings · [Setup (Chinese)](docs/DEVELOPMENT.md#finder-新建文档).
- **XStats Capture**: see [Capture usage and permissions](docs/CAPTURE.md) for screenshot and recording access.

Native cleanup requires preview, selection and confirmation; items go to Trash or are deleted directly depending on type and settings. Mole can run after confirmation without a preview and permanently cleans using its own rules; native selections, exclusions and Trash settings do not apply. Uninstall requires confirmation and uses Trash.

## Data and privacy

Monitoring data, history and AI usage are processed locally.

- **Update checks**: send the version and a hashed installation ID to retrieve the update feed.
- **AI usage**: reads quotas and statistics from a local or remote Magpie instance.
- **App Activity**: enable recording in Settings → Features → Optional Features. Usage intervals and device information are encrypted and stay on this Mac by default. Turn on Sync separately to exchange encrypted records across your Macs via iCloud Drive.
- **Cross-device sync**: Turn on sync in Settings → Sync on each Mac to sync via iCloud Drive. On the same page, you can view participating devices and adjust the sync frequency. Preference sync is a separate opt-in. Review any differences on the first sync and choose a value when concurrent edits to the same field conflict. See the [sync architecture](docs/ARCHITECTURE.md#cross-device-sync).
- **Online features**: component and geography database downloads, along with network diagnostics, connect to their respective services. Global-probe targets and results may be queried by others.
- **Menu bar folding**: this experimental macOS 27 feature requires access to one system configuration file to hide and restore selected apps.

See the [Privacy Policy](Packages/XStatsKit/Sources/XStatsUI/Resources/Legal/Privacy.en.md) and [Terms of Service](Packages/XStatsKit/Sources/XStatsUI/Resources/Legal/Terms.en.md) for details.

## Build and contribute

Issues and pull requests are welcome. See [DEVELOPMENT.md](docs/DEVELOPMENT.md) for setup and releases, and [ARCHITECTURE.md](docs/ARCHITECTURE.md) for module boundaries and implementation constraints.

## Releases

<!-- changelog:start -->
<!-- Generated from CHANGELOG.md by scripts/sync_changelog.py. Do not edit by hand. -->

Latest release **1.10.0** (2026-12-31) · [full changelog](CHANGELOG.md) (kept in Chinese)

<!-- changelog:end -->

## Credits and license

XStats builds on [OpenStats](https://github.com/gentpan/OpenStats). Thanks to its maintainers and the other open-source projects listed in [ThirdPartyNotices.md](ThirdPartyNotices.md), which includes their licenses and copyright notices. XStats is an independent third-party app, not affiliated with Apple or the other companies mentioned.

New XStats code and modifications are licensed under **AGPL-3.0-or-later**; see [LICENSE](LICENSE) and [LICENSING.md](LICENSING.md). Upstream OpenStats code retains its [MIT license](LICENSES/OpenStats-MIT.txt).
