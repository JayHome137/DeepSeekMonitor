<div align="center">

<img src="Resources/app-icon.svg" width="96" height="96" alt="DeepSeek Monitor App Icon" />

# DeepSeek Monitor

**面向 macOS 的原生 DeepSeek 余额、Token 用量与费用监控工具**

菜单栏面板 · WidgetKit 桌面小组件 · 静默官方账单同步 · Sparkle 签名更新

<p>
  <a href="https://github.com/JayHome137/DeepSeekMonitor/releases/latest"><img src="https://img.shields.io/github/v/release/JayHome137/DeepSeekMonitor?style=flat-square&label=Release&color=4D6BFE" alt="Latest Release" /></a>
  <a href="https://github.com/JayHome137/DeepSeekMonitor/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/JayHome137/DeepSeekMonitor/ci.yml?branch=main&style=flat-square&label=CI" alt="CI Status" /></a>
  <img src="https://img.shields.io/badge/macOS-14%2B%20(Apple%20Silicon%20%7C%20Intel)-111827?style=flat-square&logo=apple&logoColor=white" alt="macOS 14+ Apple Silicon & Intel" />
  <img src="https://img.shields.io/badge/Swift-5.9%2B-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 5.9+" />
  <a href="./LICENSE"><img src="https://img.shields.io/badge/License-MIT-6B7280?style=flat-square" alt="MIT License" /></a>
</p>

<p>
  <a href="#界面预览">界面预览</a> ·
  <a href="#安装与快速开始">安装</a> ·
  <a href="#核心特性">核心特性</a> ·
  <a href="#用量同步与计费口径">同步与计费</a> ·
  <a href="#安全与隐私">安全与隐私</a> ·
  <a href="#从源码构建">源码构建</a> ·
  <a href="./README_EN.MD">English</a>
</p>

</div>

---

## 界面预览

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="Resources/screenshots/main-panel.png" width="240" alt="菜单栏主面板" /><br />
      <sub><b>菜单栏主面板</b><br />账户余额、今日/本月消费与近 7 日趋势</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="Resources/screenshots/model-detail.png" width="240" alt="模型详情侧页" /><br />
      <sub><b>模型详情侧页</b><br />按日请求次数、缓存命中与输出拆解</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="Resources/screenshots/settings.png" width="240" alt="应用设置" /><br />
      <sub><b>偏好设置</b><br />Keychain 密钥管理、刷新频率与自动导出</sub>
    </td>
  </tr>
</table>

<div align="center">
  <img src="Resources/screenshots/widget-medium.png" width="420" alt="原生 WidgetKit 桌面小组件" /><br />
  <sub><b>原生 WidgetKit 桌面小组件（Medium）</b> — 实时同步余额与模型费用，点击直达对应模型详情</sub>
</div>

---

## 核心特性

- **原生轻量体验**：完全使用 SwiftUI、AppKit 与 WidgetKit 构建，纯菜单栏常驻（`LSUIElement`，不占 Dock），仅引入 Sparkle 一个第三方运行时依赖。
- **实时余额与跨日统计**：定时轮询 DeepSeek 余额接口，支持最低 5 秒刷新；跨午夜与跨月自动重算今日消费、本月消费与近 7 日模型汇总。
- **官方账单口径精准费用**：以 DeepSeek 官方导出的 `cost` 文件作为唯一权威费用来源，兼容峰谷分时定价与缓存命中阶梯计费，不使用本地硬编码价格覆盖。
- **静默后台同步与内存控制**：首次登录后按设定频率静默导出本月官方 ZIP；采用流式 SHA-256 内容去重并在空闲时自动回收 `WKWebView`，避免后台渲染进程内存持续增长。
- **桌面小组件联动**：提供原生 macOS 中号 WidgetKit 小组件，通过 App Group 共享只读快照（不含 API Key），点击模型行可直接唤起主应用对应详情侧页。
- **端到端安全设计**：API Key 存于 macOS 登录钥匙串；ZIP 解压前执行大小、路径穿越、符号链接与重复条目校验；更新检查采用人工触发 + Sparkle Ed25519 双向签名验证。

---

## 安装与快速开始

> 系统要求：**macOS 14.0 或更高版本**，Universal Binary 原生支持 Apple Silicon 与 Intel Mac。

### 通过 Homebrew 安装（推荐）

```bash
brew install --cask JayHome137/tap/deepseekmonitor
```

### 手动下载 DMG

前往 [GitHub Releases](https://github.com/JayHome137/DeepSeekMonitor/releases/latest) 下载最新的 `DeepSeekMonitor-v<version>.dmg`，将 `DeepSeekMonitor.app` 拖入 `/Applications`，首次从“应用程序”启动即可。

### 首次配置

1. **配置 API Key**：点击菜单栏 DeepSeek 图标进入“设置”，粘贴 DeepSeek API Key 并点击“验证并保存”。
2. **启用用量同步**：点击“打开登录页”完成一次 DeepSeek 平台登录，随后开启“启用自动导出”；也可在故障或补录历史数据时手动导入官方 Usage ZIP/CSV。
3. **添加桌面小组件（可选）**：确认设置中已开启“启用原生小组件数据”，再从 macOS 桌面小组件库添加 DeepSeek Monitor（中号）。

---

## 用量同步与计费口径

- **双数据源互补**：账户余额优先通过 DeepSeek API 获取；当 `/v1/usage` 对部分账户返回 `404` 时，应用自动回退至官方 Usage ZIP/CSV 数据，余额刷新不受影响。
- **自动同步与手动兜底**：后台静默任务仅处理官方当月 ZIP；手动导入额外支持官方近 7 天、近 30 天及历史 ZIP/CSV 补录。统计日期严格遵循导出文件自带时区（官方网页数据可能存在约 5 分钟延迟）。
- **模型分组规则**：面板按官方 `model` 标识汇总为两张主力模型卡，未知未来模型会被静默忽略且不修改原始文件：
  - **V4.1 Flash**（`deepseek-flash`）：兼容 `deepseek-v4.1-flash`、`deepseek-v4.1-flash-1017`、`deepseek-flash-1017`、`deepseek-v4-flash`、`deepseek-v4-flash-vision-exp` 及 `deepseek-chat`。
  - **V4 Pro**（`deepseek-v4-pro`）：兼容 `deepseek-v4-pro-0813` 与 `deepseek-reasoner`。
- **计费说明**：具体模型费率与分时规则以 [DeepSeek 官方定价文档](https://api-docs.deepseek.com/zh-cn/quick_start/pricing/) 为准；导入的官方 `cost` 数值具有最高优先级。
- **失败文件隔离**：自动导入失败的文件会移入 `~/Library/Application Support/DeepSeekMonitor/usage-sync/failed/`（最多保留最近 20 份）以便排查或重新导入。官方原始 `amount` CSV 可能包含 `api_key` 列，请按敏感文件妥善保管。

---

## 安全与隐私

- **零遥测与本地处理**：无统计分析、无广告、无第三方追踪；所有解析、聚合与缓存均在本机完成。
- **最小权限凭据隔离**：API Key 保存在 macOS 登录钥匙串（`com.deepseek.monitor`），绝不写入应用缓存、WidgetKit 快照或日志；解析 `amount` CSV 时自动忽略其中的 `api_key` 列。
- **严格输入边界**：网页自动化主框架仅允许 HTTPS `platform.deepseek.com`；ZIP/CSV 下载与导入均限制 64 MiB，解压前验证中央目录并拒绝路径穿越、绝对路径、符号链接、特殊文件与解压炸弹。
- **签名更新验证**：软件更新仅支持手动检查与 HTTPS 源，Sparkle 在解压安装前同时校验 Appcast 与 DMG 的 Ed25519 签名；仓库内仅包含公钥。

完整声明请参阅 [隐私政策](./PRIVACY.md) 与 [安全策略](./SECURITY.md)。安全漏洞请遵循安全策略私下反馈，切勿在公开 Issue 中披露。

---

## 从源码构建

需要 Xcode（含 Command Line Tools）及用于签名主应用与 WidgetKit 扩展的 macOS 签名身份。

```bash
git clone https://github.com/JayHome137/DeepSeekMonitor.git
cd DeepSeekMonitor

swift test             # 运行单元测试
./build.sh run         # 构建并启动稳定签名的 Debug 应用
./build.sh release     # 构建 Universal Release App 与 DMG
```

<details>
<summary>架构概览、CI 无签名构建、发布命令与目录结构</summary>

### 数据流架构

```text
DeepSeek API (/user/balance) ───────────────┐
                                            ▼
官方网页导出 ZIP/CSV ──> 安全校验与解析 ──> DashboardViewModel
                                            │
                                            ▼
                                     LocalCache (本地持久化)
                                       ┌────┴────┐
                                       ▼         ▼
                                菜单栏主面板   App Group -> WidgetKit
```

关于后台 `WKWebView` 内存回收策略与实测数据，详见 [docs/MEMORY-OPTIMIZATION.md](./docs/MEMORY-OPTIMIZATION.md)。

### CI 等价的无签名构建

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

### 维护者签名发布命令

```bash
./build.sh signed-release                        # 本地构建 Release、生成 DMG 并签发 appcast.xml
./build.sh package-remote <DeepSeekMonitor.app>  # 对 CI 无签名构建产物执行本地签名并打包 DMG
./build.sh appcast                               # 对已有 DMG 生成并校验 Sparkle 签名 appcast.xml
```

### 仓库结构

```text
Sources/DeepSeekMonitor/       主应用、菜单栏管理、API 服务、网页导出与 CSV/ZIP 导入
Sources/WidgetSupport/         WidgetKit 桌面小组件扩展
Tests/DeepSeekMonitorTests/    Keychain、模型兼容、导入校验、图标与 ViewModel 单元测试
Resources/                     图标资源、Info.plist、Asset Catalog 与界面截图
docs/                          工程设计与内存优化记录
appcast.xml                    Sparkle Ed25519 签名更新清单
build.sh                       构建、签名、DMG 打包与 Appcast 工具脚本
```

</details>

---

## 反馈与许可证

欢迎通过 [GitHub Issues](https://github.com/JayHome137/DeepSeekMonitor/issues) 提交缺陷报告或功能建议。提交前请务必脱敏，切勿上传 API Key、Cookie、完整官方导出文件或包含个人路径的原始日志。

本项目以 [MIT License](./LICENSE) 开源发布。DeepSeek Monitor 为独立社区项目，与 DeepSeek 或 Apple 无官方关联，相关名称与商标归各自权利人所有。
