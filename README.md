# Standoo — 智能护眼与站立健康助手（macOS 原生复刻 LookAway 2.5）

**Standoo** 是一款采用 Swift 5.10 + SwiftUI + AppKit 洁净室开发的原生 macOS 菜单栏健康应用（最低支持 macOS 14.0 Sonoma）。它全面复刻了 **LookAway 2.x（含 2.5 最新特性）** 的核心体验与智能防打断哲学，并进一步强化了「20-20-20 护眼 + 站立拉伸（Stand-Up）」双节奏人体工学提醒。

> 详细的产品与架构拆解见 [`docs/LOOKAWAY_ANALYSIS.md`](docs/LOOKAWAY_ANALYSIS.md)。

---

## 核心特性 / Highlights

- **智能休息引擎（Break Engine）**：短护眼休息、长休息、站立拉伸休息（默认 `Standoo Ergonomic`：每 20 分钟远眺 20 秒，每第 3 次升级为 3 分钟站立拉伸）、任意时长 Custom Break（结束/跳过后自动恢复常规倒计时）；支持 Casual / Balanced / Hardcore 三级跳过难度、End Break 提前结束、每日推迟上限与提前跳过（每次 -4 Screen Score）。
- **双风格多屏休息画面（Break Screen）**：
  - **Cover 覆盖模式**：实时毛玻璃模糊、桌面壁纸、6 款程序化动态背景（Aurora / Vortex / Nebula / Galaxy / Ocean Drift / Warm Dusk）以及自定义图片。
  - **Split the Screen 分屏模式**：将桌面画面上下拉开，露出带纹理的中间休息带（亚麻 Linen / 3 色皮革 Leather / 5 色切割垫 Cutting Mat / 拉丝金属 Brushed Metal），支持无屏幕录制权限自动降级。
  - 多显示器全覆盖、呼吸环动画与 8 秒实时预览。
- **Smart Pause 智能暂停与自然休息判定**：
  - 键鼠空闲、打字/拖拽防打断（自身快捷键不误触发）、麦克风/摄像头会议检测（支持设备与 App 排除）、视频播放（仅前台/含后台）、录屏与共享、全屏游戏、Deep Focus Apps（3 种触发模式）、日历会议（EventKit）与 Focus Filter。
  - 冷却延迟缓冲不重复叠加；离开后回归不再弹模态框，自动判断「重启/恢复会话」并通过非阻塞 Toast 或菜单栏一键反转决策。
- **Planned Breaks & Office Hours**：固定时间计划休息（午休/散步/站立/收工），智能避让会议、抵扣空闲/锁屏时间并抑制相邻间隔休息；按星期配置工作时段，完整支持跨夜班次。
- **Wellness Reminders 健康微提醒**：内置眨眼（Blink）、坐姿（Posture）、起身（Stand-Up），支持最多 5 条自定义提醒（喝水/拉伸等），可勾选停留（折叠顶部玻璃球）、屏幕波纹特效、到期合并与「休息后是否重置计时」选项。
- **Stats & Screen Score**：0–100 屏幕健康分（Session Discipline 60 + Break Adherence 40）、今日统计、7 天趋势图表、活跃应用与隐私优先的浏览器域名分布（仅记录 Hostname，按日 JSON 懒加载）。
- **Quick Look 菜单栏控制中心与原生集成**：仿 LookAway 2.0 迷你控制面板、10 款 `AVAudioEngine` 程序化轻柔提示音（按需启停）、全局快捷键、休息开始/结束自动化钩子（Shortcuts / AppleScript / Shell）、完整 AppleScript `.sdef` 词典、App Intents（Shortcuts / Siri / Spotlight / Focus Filters）与 `standoo://` URL Scheme。

---

## 目录结构 / Structure

```text
Standoo/
├── AGENTS.md                     # 本地校验、测试、覆盖率与打包命令指南
├── .pre-commit-config.yaml       # 本地 Git pre-commit 钩子配置（YAML/JSON/空白/ShellCheck/Swift）
├── .swiftlint.yml                # SwiftLint 严格静态规则配置
├── .swift-format                 # Xcode swift-format 格式化与 lint 规则配置
├── Package.swift                 # SwiftPM 清单 (StandooCore + macOS-only StandooApp + Tests)
├── project.yml                   # XcodeGen 项目定义 (macOS 14.0+, Swift 5.10)
├── Resources/                    # Info.plist, Entitlements, Standoo.sdef, Assets.xcassets
├── Sources/
│   ├── StandooCore/              # 纯 Foundation 领域引擎（零 AppKit 依赖，可完整单测）
│   └── StandooApp/               # 原生 macOS 监控、音频、自动化、浮层、菜单栏与设置 UI
├── Tests/
│   └── StandooCoreTests/         # XCTest 单元测试套件
├── scripts/
│   ├── generate_icon.py          # 纯标准库 PNG 应用图标生成器
│   ├── build_app.sh              # 构建并调用 sign_app.sh 签名 dist/Standoo.app
│   ├── sign_app.sh               # Hardened Runtime 签名、校验与可选公证脚本
│   ├── package_dmg.sh            # 打包 dist/Standoo.dmg
│   └── verify_project.py         # 静态语法、XML/YAML/JSON、sdef、API 安全与仓库卫生检查脚本
├── .github/workflows/
│   ├── lint.yml                  # Linux 静态/卫生/ShellCheck/Python 检查 + macOS SwiftLint/swift-format
│   ├── build-macos.yml           # Linux 核心校验 + macos-15-intel 自动测试与打包流程
│   └── release.yml               # v*.*.* 标签自动发布、SHA256 校验与 SLSA 溯源证明
└── docs/
    └── LOOKAWAY_ANALYSIS.md      # LookAway 全面拆解与复刻架构文档
```

---

## 构建与运行 / Build & Run

### 方式 1：在 Mac 本地使用 XcodeGen 构建（推荐）

```bash
brew install xcodegen
xcodegen generate
open Standoo.xcodeproj
```

或在终端直接编译打包 `.app` 与 `.dmg`：

```bash
./scripts/build_app.sh
./scripts/package_dmg.sh
open dist/Standoo.app
```

### 方式 2：使用 SwiftPM 运行核心测试

```bash
swift test
swift build -c release
```

### 方式 3：通过 GitHub Actions 云端自动构建与发布

仓库包含拆分后的 CI 与发布工作流：
- [`.github/workflows/lint.yml`](.github/workflows/lint.yml)：在每次 `push` / `pull_request` / 手动触发时，于 Linux 运行 `scripts/verify_project.py --require-yaml --check-hygiene`、`bash -n`、`shellcheck` 与 `py_compile`，并于 `macos-15-intel` 运行严格模式的 `swiftlint lint --strict` 与 `swift format lint --strict`。本地可通过 `.pre-commit-config.yaml` 运行相同检查（`pre-commit install && pre-commit run --all-files`）。
- [`.github/workflows/build-macos.yml`](.github/workflows/build-macos.yml)：
  1. **`verify-core`（`ubuntu-latest` / `swift:5.10-jammy` 容器）**：在每次 `push` / `pull_request` / 手动触发时运行 `scripts/verify_project.py --require-yaml`、`bash -n scripts/*.sh` 与 Swift 5.10 `swift test --enable-code-coverage`，输出覆盖率摘要并上传 `dist/coverage.lcov`。
  2. **`build-and-test`（`macos-15-intel`）**：校验下载固定版本 `XcodeGen`、`xcodegen generate`、`xcodebuild test`（`StandooCoreTests`）、通过 `./scripts/build_app.sh`（含 Hardened Runtime 签名与严格校验）与 `./scripts/package_dmg.sh` 构建打包，并在非 PR 构建时上传 `Standoo-macOS.zip`、`Standoo.dmg` 与 `SHA256SUMS.txt`。
- [`.github/workflows/release.yml`](.github/workflows/release.yml)：推送 `v*.*.*` 语义化版本标签（与 `project.yml` 中 `MARKETING_VERSION` 一致）时自动构建、生成 `SHA256SUMS.txt` 与 SLSA 构建溯源证明（`actions/attest-build-provenance`）并发布 GitHub Release；支持 `workflow_dispatch` 演练（不发布正式 Release）。

> 更多本地校验与构建命令请参考 [`AGENTS.md`](AGENTS.md)。

---

## AppleScript 与 URL Scheme 控制

### AppleScript 示例

```applescript
tell application "Standoo" to start next break
tell application "Standoo" to start long break
tell application "Standoo" to start stand break
tell application "Standoo" to start break for 120 with message "起身活动一下，远眺窗外"
tell application "Standoo" to pause temporarily for 600
tell application "Standoo" to postpone break by 300
tell application "Standoo" to resume
tell application "Standoo" to restart standoo
tell application "Standoo" to open settings
tell application "Standoo" to get status
```

### URL Scheme 示例（可用于 Raycast / Alfred / 终端）

```bash
open "standoo://start-break"
open "standoo://start-stand-break"
open "standoo://start-custom-break?seconds=180&message=Drink%20Water"
open "standoo://pause?seconds=900"
open "standoo://postpone?seconds=300"
open "standoo://resume"
open "standoo://skip"
open "standoo://restart"
open "standoo://settings?tab=stats"
open "standoo://quicklook"
```

---

## 隐私与权限说明 / Privacy & Permissions

Standoo **完全本地离线运行，无任何遥测或联网上传**：
- **核心功能（无需权限）**：休息调度、键鼠空闲检测、麦克风/摄像头使用状态（不录音不录像）、全屏/录屏检测、Cover 休息遮罩、提醒音效。
- **屏幕录制（可选）**：仅用于 Split the Screen 模式截取实时桌面画面；未授权时自动降级为壁纸/毛玻璃帘幕。
- **日历（可选）**：仅在开启「日历会议智能暂停」时读取当前是否处于有效日程中。
- **自动化（可选）**：仅用于你主动开启的浏览器域名统计（只保留域名，不存完整 URL）与自定义的 AppleScript 钩子。
