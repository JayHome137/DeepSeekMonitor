<div align="center">

<img src="Resources/app-icon.svg" width="96" height="96" alt="DeepSeek Monitor App Icon" />

# DeepSeek Monitor

**Native macOS menu bar app for monitoring DeepSeek balance, token usage, and spending**

Menu Bar Dashboard · WidgetKit Widget · Silent Official Export Sync · Signed Sparkle Updates

<p>
  <a href="https://github.com/JayHome137/DeepSeekMonitor/releases/latest"><img src="https://img.shields.io/github/v/release/JayHome137/DeepSeekMonitor?style=flat-square&label=Release&color=4D6BFE" alt="Latest Release" /></a>
  <a href="https://github.com/JayHome137/DeepSeekMonitor/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/JayHome137/DeepSeekMonitor/ci.yml?branch=main&style=flat-square&label=CI" alt="CI Status" /></a>
  <img src="https://img.shields.io/badge/macOS-14%2B%20(Apple%20Silicon%20%7C%20Intel)-111827?style=flat-square&logo=apple&logoColor=white" alt="macOS 14+ Apple Silicon & Intel" />
  <img src="https://img.shields.io/badge/Swift-5.9%2B-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 5.9+" />
  <a href="./LICENSE"><img src="https://img.shields.io/badge/License-MIT-6B7280?style=flat-square" alt="MIT License" /></a>
</p>

<p>
  <a href="#screenshots">Screenshots</a> ·
  <a href="#installation">Install</a> ·
  <a href="#features">Features</a> ·
  <a href="#usage-sync--billing">Usage &amp; Billing</a> ·
  <a href="#security--privacy">Security</a> ·
  <a href="#building-from-source">Build</a> ·
  <a href="./README.md">简体中文</a>
</p>

</div>

---

## Screenshots

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="Resources/screenshots/main-panel.png" width="240" alt="Menu bar dashboard" /><br />
      <sub><b>Menu Bar Dashboard</b><br />Account balance, daily/monthly spend &amp; 7-day trend</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="Resources/screenshots/model-detail.png" width="240" alt="Model detail panel" /><br />
      <sub><b>Model Detail Panel</b><br />Daily requests, cache hit/miss &amp; output breakdown</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="Resources/screenshots/settings.png" width="240" alt="Settings window" /><br />
      <sub><b>Settings</b><br />Keychain API key, refresh cadence &amp; auto-export</sub>
    </td>
  </tr>
</table>

<div align="center">
  <img src="Resources/screenshots/widget-medium.png" width="420" alt="Native WidgetKit medium widget" /><br />
  <sub><b>Native WidgetKit Desktop Widget (Medium)</b> — Syncs balance and per-model cost with deep links to model details</sub>
</div>

---

## Features

- **Native & Lightweight**: Built with SwiftUI, AppKit, and WidgetKit as a menu-bar-only app (`LSUIElement`, hidden from the Dock) with Sparkle as the sole third-party runtime dependency.
- **Live Balance & Midnight Rollover**: Polls the DeepSeek balance endpoint as frequently as every 5 seconds and automatically recomputes daily spend, monthly spend, and 7-day model cards across midnight and month boundaries.
- **Authoritative Billing Costs**: Uses official `cost` files from DeepSeek Usage exports as the source of truth—accurately reflecting off-peak/peak pricing and cache-hit tiers without overriding with local hard-coded rates.
- **Silent Web Sync & Bounded Memory**: After a one-time sign-in, silently downloads current-month ZIP exports on schedule, deduplicates identical exports via streaming SHA-256 hashing, and tears down idle `WKWebView` instances to keep memory bounded.
- **WidgetKit Integration**: Medium desktop widget reads a shared App Group snapshot (without the API key) and opens the matching model detail side panel on click.
- **Security-First Design**: Keychain-backed API key storage, strict pre-extraction ZIP validation, and manual Sparkle updates verified by Ed25519 signatures on both Appcast and DMG.

---

## Installation

> Requirements: **macOS 14.0 or later**. Universal Binary supporting both Apple Silicon and Intel Macs.

### Homebrew (Recommended)

```bash
brew install --cask JayHome137/tap/deepseekmonitor
```

### Direct DMG Download

Download the latest `DeepSeekMonitor-v<version>.dmg` from [GitHub Releases](https://github.com/JayHome137/DeepSeekMonitor/releases/latest), drag `DeepSeekMonitor.app` into `/Applications`, and launch it once from Applications.

### Getting Started

1. **Add your API key**: Click the DeepSeek menu bar icon, open Settings, paste your DeepSeek API key, and click Verify & Save (`验证并保存`).
2. **Enable usage sync**: Open the sign-in window once to authenticate with DeepSeek Platform, then enable automatic export—or import official Usage ZIP/CSV exports manually at any time.
3. **Add the desktop widget (optional)**: Keep Native Widget Data (`启用原生小组件数据`) enabled in Settings, then add the medium DeepSeek Monitor widget from the macOS widget gallery.

---

## Usage Sync & Billing

- **API + Official Export Fallback**: Balance is fetched directly from the DeepSeek API. When `/v1/usage` returns `404` for an account, balance polling continues normally while usage is populated from official Usage ZIP/CSV exports.
- **Automatic & Manual Imports**: Scheduled background exports validate and ingest official current-month ZIP archives; manual import also supports official last-7-day, last-30-day, and historical ZIP/CSV exports. Dates follow the export's embedded time zone (platform usage data may lag by ~5 minutes).
- **Model Grouping**: Official export records are grouped into two active model families, while unknown future models are skipped without modifying source exports:
  - **V4.1 Flash** (`deepseek-flash`): includes `deepseek-v4.1-flash`, `deepseek-v4.1-flash-1017`, `deepseek-flash-1017`, `deepseek-v4-flash`, `deepseek-v4-flash-vision-exp`, and `deepseek-chat`.
  - **V4 Pro** (`deepseek-v4-pro`): includes `deepseek-v4-pro-0813` and `deepseek-reasoner`.
- **Pricing Authority**: Billing rules and time-window rates are maintained on the [official DeepSeek pricing page](https://api-docs.deepseek.com/zh-cn/quick_start/pricing/); imported `cost` values remain authoritative.
- **Failed Import Quarantine**: Failed automatic imports are moved to `~/Library/Application Support/DeepSeekMonitor/usage-sync/failed/` (retaining up to the 20 newest files) for inspection or manual retry. Treat original `amount` CSV exports as sensitive because they may include an `api_key` column.

---

## Security & Privacy

- **Local-Only & Zero Telemetry**: No analytics, ads, or third-party tracking. Parsing, aggregation, and caching stay entirely on your Mac.
- **Isolated Credentials**: The API key is stored in the macOS login Keychain (`com.deepseek.monitor`) and is never written to caches, WidgetKit snapshots, or logs. Any `api_key` column present in official `amount` CSVs is ignored during import.
- **Hardened Import Boundaries**: Web automation is restricted to main-frame HTTPS pages on `platform.deepseek.com`. Downloads and imports enforce a 64 MiB limit and inspect ZIP central directories before extraction to block path traversal, absolute paths, symlinks, special files, duplicate entries, and zip bombs.
- **Signed Software Updates**: Update checks are strictly manual over HTTPS; Sparkle verifies Ed25519 signatures on both the Appcast feed and the downloaded DMG prior to extraction. Only the public key lives in the repository.

See [PRIVACY.md](./PRIVACY.md) and [SECURITY.md](./SECURITY.md) for full details. Please report security vulnerabilities privately rather than opening a public issue.

---

## Building from Source

Requires Xcode (with Command Line Tools) and a macOS code-signing identity for the main app and WidgetKit extension.

```bash
git clone https://github.com/JayHome137/DeepSeekMonitor.git
cd DeepSeekMonitor

swift test             # Run unit tests
./build.sh run         # Build and launch a signed Debug build
./build.sh release     # Build Universal Release app and DMG
```

<details>
<summary>Architecture, CI Unsigned Build, Release Tooling &amp; Repository Layout</summary>

### Data Flow

```text
DeepSeek API (/user/balance) ───────────────┐
                                            ▼
Official ZIP/CSV Export ──> Validation ──> DashboardViewModel
                                            │
                                            ▼
                                       LocalCache
                                       ┌────┴────┐
                                       ▼         ▼
                              Menu Bar Panel   App Group -> WidgetKit
```

See [docs/MEMORY-OPTIMIZATION.md](./docs/MEMORY-OPTIMIZATION.md) for details on idle `WKWebView` teardown and memory benchmarks.

### CI-Equivalent Unsigned Build

```bash
xcodebuild \
  -project DeepSeekMonitor.xcodeproj \
  -scheme DeepSeekMonitor \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath .build/ci-derived \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  build
```

### Maintainer Release Commands

```bash
./build.sh signed-release                        # Build Release, DMG, and signed appcast.xml locally
./build.sh package-remote <DeepSeekMonitor.app>  # Sign and package an unsigned CI app artifact into a DMG
./build.sh appcast                               # Generate and verify Sparkle-signed appcast.xml for an existing DMG
```

### Repository Layout

```text
Sources/DeepSeekMonitor/       Main app, menu bar manager, API client, web export & CSV/ZIP importer
Sources/WidgetSupport/         WidgetKit extension target
Tests/DeepSeekMonitorTests/    Keychain, model compatibility, import security, icon & ViewModel tests
Resources/                     App icons, Info.plist, Asset Catalog & README screenshots
docs/                          Engineering notes & memory optimization report
appcast.xml                    Sparkle Ed25519-signed update feed
build.sh                       Build, signing, DMG & appcast packaging script
```

</details>

---

## Feedback & License

Bug reports and feature requests are welcome via [GitHub Issues](https://github.com/JayHome137/DeepSeekMonitor/issues). Please sanitize reports and never upload API keys, cookies, raw usage exports, or unredacted personal paths.

Released under the [MIT License](./LICENSE). DeepSeek Monitor is an independent community project and is not affiliated with DeepSeek or Apple.
