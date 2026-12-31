# LookAway (1.x → 2.5) 全面拆解与 Standoo 洁净室复刻架构

本文档基于公开的产品文档、更新日志（1.10 → 2.5.3）以及 macOS 原生能力边界，对 **LookAway** 的产品哲学、八大核心子系统、交互细节及技术实现路径进行系统化拆解，并作为 **Standoo**（原生 macOS 护眼 + 站立/坐姿健康管理应用）的洁净室架构蓝图。

> 说明：Standoo 在此基础上进一步强化了「站立 / 伸展（Stand-Up）」人体工学节奏，所有代码、图标、音频合成、视觉纹理与文案均为独立编写。

---

## 一、核心产品哲学

1. **顺势而为，绝不打断心流（Mindful Breaks Without Breaking Flow）**
   传统休息工具最大的问题在于「在错误的时刻弹出」（会议共享屏幕中、录屏中、打字输入句子一半、拖拽图层时、看视频时），最终迫使用户直接退出或长期忽略。LookAway 的核心竞争力不是倒计时器本身，而是围绕 **上下文感知（Smart Pause）+ 无打扰自然休息判定（Natural Break Handling）** 建立的信任感。
2. **20-20-20 护眼原则 + 久坐站立干预**
   - 每 20 分钟远眺 20 英尺外 20 秒，缓解眼肌调节痉挛。
   - 在 Standoo 默认预设（`Standoo Ergonomic`）中，每 3 次短护眼休息自动升级为一次 3 分钟「站立拉伸休息」，兼顾眼健康与腰颈体态。
3. **温柔但有边界（Gentle Yet Accountable）**
   - 从 Casual（随时跳过）→ Balanced（延迟解锁跳过）→ Hardcore（禁止跳过）三级自律策略。
   - 配合「每日推迟次数上限」与「提前跳过扣分（-4 Screen Score）」，既保留人性化空间，又避免无意识跳过所有休息。
4. **原生轻量化与低功耗**
   - LookAway 2.3 将空闲 CPU 占用压至 ~0.5%。
   - Standoo 通过按需启停 `AVAudioEngine`、低频 5 秒浏览器域名采样、按日懒加载统计文件以及纯 SwiftUI `Canvas` 动画保持极低后台资源开销。

---

## 二、八大核心子系统拆解

### 1. Break Engine（核心休息调度引擎）

| 能力 | LookAway 2.x 行为 | Standoo 实现 |
|---|---|---|
| 休息类型 | Short / Long / Custom（任意时长）/ Planned（固定时刻） | 新增一等公民 `StandUp` 站立拉伸休息 |
| 预设模板 | Balanced（20m/20s）/ Deep Focus（45m/30s+5m）/ Eye Care（15m/15s+3m）/ Wellness（25m/45s+5m） | 完整复刻 + 新增默认 `Standoo Ergonomic`（20m/20s + 每 3 次升级 3m 站立休息） |
| 跳过难度 | Casual / Balanced（等待 N 秒解锁）/ Hardcore（禁用跳过） | `SkipDifficulty` 完整支持 |
| 提前结束 | 休息接近完成时将 Skip 替换为 End Break | 默认达到 75% 进度显示 `End Break`；Custom 休息始终提供 `End Break` |
| 自动锁屏 | 休息开始时自动锁定 Mac | `LockScreen` Effect（调用系统锁屏接口，可配置） |
| 推迟上限 | 每日最多推迟次数，超出后温和禁用 | `dailyPostponeLimit` 持久化追踪 |
| 提前跳过 | 2.3 回归，默认关闭，支持每日上限，每次扣 4 分 Screen Score | `allowAdvanceSkip` + `dailyAdvanceSkipLimit` + 精确 `-4` 扣分 |
| Custom Break | 随时发起任意时长休息，可带临时消息，不重置常规周期 | 保存 `savedWorkSecondsBeforeCustom`，结束/跳过后精确恢复 |
| 暂停恢复缓冲 | 2.5 修复：暂停后接近休息点恢复时避免几秒后突袭 | 恢复后保底提供 `min(30, preBreakWarningSeconds)` 缓冲时间 |

### 2. Pre-break HUD & Overtime Nudge（休息前预告与超时提醒）

- **休息前预告**：默认提前 60 秒在屏幕顶部居中显示毛玻璃悬浮胶囊（非抢焦点 `NSPanel`），展示 10 秒后自动淡出，提供「立即开始」「+5m」「+15m / 提前跳过」。
- **光标跟随倒计时**：临近休息（最后 15 秒）在鼠标附近显示极简小型倒计时角标，避免突然黑屏。
- **超时提醒（Overtime Nudge）**：当工作会话持续超过目标时长（如 Smart Pause 结束后或持续跳过）时，显示温和的超时提示胶囊。

### 3. Break Screen Customization（全屏遮罩与视觉风格）

- **Cover 模式（全屏覆盖）**：
  - Desktop Blur（实时毛玻璃模糊）
  - Wallpaper（当前桌面壁纸虚化）
  - 6 款程序化动态背景（`Aurora`、`Vortex`、`Nebula`、`Galaxy`、`Ocean Drift`、`Warm Dusk`），使用 SwiftUI `TimelineView` + `Canvas` 在 macOS 14+ 流畅渲染，无大体积视频资源。
  - Custom Image（自定义本地图片）。
- **Split the Screen 模式（2.5 新增）**：
  - 将当前桌面画面上下分开滑动，在中间展开带有实体质感的休息带，结束时上下画面平滑合拢。
  - 复刻 4 类程序化纹理共 10 个色板：`Linen`（亚麻编织）、`Leather`（Dark / Saddle / Olive 荔枝纹皮革）、`Cutting Mat`（Green / Navy / Charcoal / Terracotta / Sand 切割垫刻度网格）、`Brushed Metal`（拉丝金属）。
  - 权限与 SDK 策略：仅在已获得屏幕录制权限时通过 `ScreenCaptureKit`（`SCScreenshotManager.captureImage`）截取当前画面；无权限时优雅降级为当前壁纸/深色毛玻璃帘幕。**严禁使用 macOS 15 已移除的 `CGDisplayCreateImage`。**
- **多屏协同**：为 `NSScreen.screens` 每个显示器创建独立窗口；主屏展示完整控制与呼吸环，副屏同步渲染氛围背景与简洁倒计时。
- **实时预览**：设置页支持一键启动 8 秒预览模式，不影响真实统计和 Screen Score。

### 4. Smart Pause & Natural Break Handling（智能暂停与自然休息判定）

- **输入防打断**：检测键盘打字、修饰键、鼠标拖拽/按下；触发 Standoo 自身全局快捷键时调用 `markInternalShortcutFired()`，2 秒内不误判为打字。
- **会议与通话检测**：
  - 通过 `CoreAudio` 查询输入流运行状态（支持忽略特定麦克风 UID）。
  - 通过 `CoreMediaIO` 查询摄像头运行状态。
  - 交叉比对常见会议软件（Zoom、Teams、Meet、FaceTime、Slack、Discord、Webex、Feishu/Lark、腾讯会议、钉钉等），支持应用排除列表。
- **视频播放检测**：支持「仅前台」或「后台播放也暂停」两档模式。
- **录屏与共享检测**：识别 OBS、QuickTime、ScreenFlow、CleanShot X、Loom、Kap、Zoom/Discord 共享及系统录屏，支持应用排除列表。
- **全屏游戏检测**：识别常见游戏平台及全屏独占窗口。
- **Deep Focus Apps**：支持自定义应用列表及 3 种触发模式：`When in Foreground & Fullscreen`、`When in Foreground`、`When Open`。
- **日历会议**：通过 `EventKit`（用户显式开启并授权后）检测当前进行中的非全天、未拒绝日程。
- **Focus Filter**：实现 `SetFocusFilterIntent` 供 macOS 专注模式自动联动暂停。
- **冷却缓冲（Cooldown）**：多种暂停原因重叠或先后结束时，正确维持单一冷却计时器，避免 2.5 修复前的「双倍累计暂停时长」bug。
- **Natural Break 智能判定（2.3 新增）**：告别打断人的模态弹窗！空闲回归时综合锁屏信号与空闲时长自动决策「重启会话」或「恢复会话」，并在右上角弹出自动消失的非阻塞 Toast（以及菜单栏快捷开关），支持一键撤销切换。

### 5. Planned Breaks & Office Hours（计划休息与工作时段）

- **Planned Breaks（2.2 新增）**：按固定时间配置（如 12:30 午休、16:00 散步/站立、19:00 收工），支持自定义名称、图标、时长、重复星期与提示语。
  - 遵循 Smart Pause（如会议中自动延后并显示原因）。
  - 自动计入窗口期内的空闲/锁屏时长：若你已离开满 15 分钟则静默完成；若仅离开一部分则提醒剩余时长。
  - 在计划休息临近（默认 3 分钟）时自动抑制常规间隔休息，杜绝连续两次休息。
- **Office Hours（工作时段）**：按星期独立配置开始/结束时间，完整支持 **跨夜班次（Overnight Shifts，如 22:00 → 04:00）**，凌晨时段会自动回溯前一天的跨夜尾段。

### 6. Wellness Reminders（健康微提醒）

- 内置三大独立节奏提醒：**Blink（眨眼）**、**Posture（坐姿）**、**Stand-Up（起身）**。
- 支持最多 **5 条自定义健康提醒**（如喝水、深呼吸、远眺拉伸），每条可配置标题、文案、SF Symbol、间隔、尺寸、屏幕位置、10 款提示音之一。
- **2.5 增强特性**：
  - `staysUntilCheckedOff`：可停留在屏幕上直到用户点击 `Done ✓` 勾选；若有其他提醒同时到期，自动折叠为顶部悬停玻璃球（Orb）。
  - **屏幕边缘波纹（Ripple）** 与毛玻璃球形外观。
  - **`resetTimersAfterBreak`**：默认 `false`，使 30 分钟以上长间隔提醒不被短休息反复重置而饿死。
  - **`combineDueReminders`**：相近到期（10 秒窗口）的提醒合并展示并只播一次提示音。

### 7. Stats & Screen Score（统计与屏幕健康分）

- **Screen Score（0–100）**：
  - **Session Discipline（0–60 分）**：评估最长连续工作时长与中位数会话时长相对于目标间隔的偏离度。
  - **Break Adherence（0–40 分）**：每次常规跳过扣 6 分，每次提前跳过扣 4 分，超过宽限次数后的推迟每次扣 2 分。
- **今日概览与 7 天趋势**：总屏幕时间、完成休息数（短/长/站立细分）、最长会话、中位数会话。
- **应用与网站使用分布**：仅在活跃工作会话期间记录前台应用时长；对用户在设置中显式开启的浏览器，每 5 秒低频异步提取 **仅域名（Domain）**，绝不存储完整 URL 或查询参数。
- **存储设计**：按日拆分保存至 `~/Library/Application Support/Standoo/stats/YYYY-MM-DD.json`，仅按需读取近 7 天或 30 天文件，避免历史数据膨胀影响启动与菜单栏响应。

### 8. Automations & Integrations（自动化与外部集成）

- **事件钩子**：在 `breakStart`、`breakEnd`、`longBreakStart`、`longBreakEnd`、`standBreakStart` 时异步触发：
  - Apple Shortcuts（`/usr/bin/shortcuts run`）
  - AppleScript（`/usr/bin/osascript -e`）
  - Shell Script（`/bin/zsh -c`，注入 `STANDOO_EVENT`、`STANDOO_BREAK_KIND`、`STANDOO_DURATION_SECONDS` 环境变量）
  - 带 15 秒超时保护并记录最近执行状态与报错信息。
- **AppleScript 词典（`Standoo.sdef`）**：支持 `start next break`、`start long break`、`start stand break`、`start break for <sec> with message <text>`、`pause`、`pause temporarily for <sec>`、`postpone break by <sec>`、`resume`、`restart standoo`、`open settings`、`get status`。
- **App Intents（Shortcuts / Siri / Spotlight）**：内置 10 个 Intent 与 `AppShortcutsProvider`，所有短语遵循 Xcode 校验规范包含 `\(.applicationName)`，同时提供 `StandooFocusFilter`。
- **URL Scheme**：`standoo://` 支持 Raycast、Alfred、Terminal、网页脚本一键调用。

---

## 三、原生 macOS 框架与权限边界

| 模块 | 系统框架 / API | 是否需要系统权限 | 无权限降级行为 |
|---|---|---|---|
| 菜单栏、多屏浮层、毛玻璃 | `AppKit`, `SwiftUI` | 否 | 原生可用 |
| 键鼠空闲与输入防打断 | `CoreGraphics` (`CGEventSource`) | 否 | 原生可用 |
| 锁屏 / 休眠感知 | `NSWorkspace`, `DistributedNotificationCenter` | 否 | 原生可用 |
| 会议麦克风 / 摄像头检测 | `CoreAudio`, `CoreMediaIO` | 否（仅读设备运行状态，不采集音视频） | 原生可用 |
| 全屏窗口与录屏应用检测 | `CGWindowListCopyWindowInfo`, `NSWorkspace` | 否 | 原生可用 |
| Split Screen 实时桌面截屏 | `ScreenCaptureKit` (`SCScreenshotManager`) | 是（屏幕录制） | 降级为当前壁纸/毛玻璃帘幕 |
| 日历会议暂停 | `EventKit` | 是（日历完整访问） | 保持禁用，设置页提供授权按钮 |
| 浏览器域名统计 / AppleScript 自动化 | `NSAppleScript` / `osascript` | 是（自动化控制目标应用） | 仍统计浏览器总时长，仅不细分域名 |
| 全局快捷键 | `Carbon` (`RegisterEventHotKey`) | 否 | 原生可用 |
| 提示音合成 | `AVFoundation` (`AVAudioEngine`) | 否 | 按需启停，零空闲 CPU |
| 快捷指令 / Siri / 专注过滤 | `AppIntents` | 否 | 原生可用 |
| 开机自启 | `ServiceManagement` (`SMAppService`) | 否（仅 .app 束内生效） | 开发裸二进制时提示用户 |
| 图表可视化 | `Charts` | 否 | 原生可用 |
| 数据存储 | `Foundation` (JSON in Application Support) | 否 | 完全本地离线存储 |
