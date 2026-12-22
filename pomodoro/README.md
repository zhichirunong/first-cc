# 番茄时钟（Pomodoro）

一个原生 macOS 桌面番茄钟，使用 SwiftUI + AppKit 编写，无任何第三方依赖。包含主窗口、菜单栏实时倒计时、偏好设置、系统通知与今日统计。

## 功能

- **三种阶段**：专注（默认 25 分钟）、短休息（5 分钟）、长休息（15 分钟），可在设置中修改；也可以点击顶部的阶段标签手动切换。
- **环形倒计时**：进度环 + 外圈刻度，每个阶段有独立配色（专注珊瑚红、短休息青绿、长休息蓝色），支持浅色 / 深色模式。
- **自动循环**：默认每完成 4 个番茄进入一次长休息；可以分别开启「自动开始休息」和「自动开始专注」。
- **菜单栏面板**：菜单栏实时显示剩余时间，点击后可快速开始 / 暂停 / 重置 / 跳过、查看今日统计、打开主窗口或设置。
- **提醒**：阶段结束时播放系统提示音并发送桌面通知（首次开始计时时请求通知权限，可在设置中关闭）。
- **今日统计**：记录每天完成的番茄数与专注分钟数，跨天自动归零；设置页可清除全部历史记录。
- **本地持久化**：设置与历史统计保存在本机 `UserDefaults` 中，重启后保留。
- **键盘快捷键**：

  | 快捷键 | 操作 |
  | --- | --- |
  | `空格` | 开始 / 暂停（或继续） |
  | `⌘R` | 重置当前计时 |
  | `⌘→` | 跳过当前阶段 |
  | `⌘,` | 打开设置 |
  | `⌘Q` | 退出应用 |

## 运行

系统要求：macOS 14 或更高版本；构建需要 Xcode Command Line Tools（Swift 5.9+）。

```bash
# 编译、打包并启动（产物位于 build/Pomodoro.app）
./Scripts/run.sh

# 或者只打包，然后自己双击 / open
./Scripts/build_app.sh
open build/Pomodoro.app
```

关闭主窗口后应用会继续留在菜单栏运行；点击菜单栏里的时间即可重新打开主窗口。

## 计时规则

- 计时基于「结束时间」计算，而不是逐秒累加；即使界面卡顿或系统休眠，倒计时也不会变慢。
- 专注**自然结束**才会计入今日统计并增加本轮进度；每个番茄结束后，第 4 个番茄后会进入长休息，长休息结束后本轮进度归零。
- 「跳过」当前专注不会获得统计与进度，并直接进入短休息；跳过长休息会把本轮进度归零；跳过休息则进入专注。
- 手动切换阶段会停止当前计时并恢复该阶段的完整时长，不会改变本轮已完成数。
- 计时途中修改时长不会影响正在进行的这一轮；未开始的阶段会立即套用新时长，正在进行的阶段在重置后套用。
- 所有设置都会即时保存；清除统计数据只删除历史记录，不影响设置。

## 测试

```bash
./Scripts/test.sh
# 等价于
swift run PomodoroCoreTests
```

测试覆盖计时状态机、长休息循环、自动开始、跳过、手动切换、设置、持久化、跨天统计和回调事件，共 23 个用例。测试运行器不依赖 XCTest，只安装命令行工具链也能运行。

## 项目结构

```
Sources/
  PomodoroCore/          # 纯逻辑核心（不依赖 SwiftUI，可独立测试）
    Models.swift         # Phase、PomodoroSettings、DayRecord、SessionCompletion
    PomodoroEngine.swift # 计时状态机、持久化、回调
  Pomodoro/              # macOS 应用层
    PomodoroApp.swift    # App 入口、Window / MenuBarExtra / Settings 场景、菜单快捷键
    ContentView.swift    # 主窗口界面与环形倒计时
    SettingsView.swift   # 设置窗口
    MenuBarView.swift    # 菜单栏标签与快捷面板
    NotificationService.swift # 提示音与系统通知
    Theme.swift          # 阶段配色、文案与通用样式
Tests/
  PomodoroCoreTests/     # 测试用例与独立测试运行器
Scripts/
  build_app.sh           # 编译并打包 .app（ad-hoc 签名）
  run.sh                 # 打包并启动
  test.sh                # 运行测试
  generate_icon.swift / generate_icon.sh # 绘制并导出应用图标
Resources/
  Info.plist             # 应用包信息（Bundle ID: com.rebeccali.pomodoro）
  AppIcon.icns           # 应用图标
```

## 说明

- 应用使用本机 ad-hoc 签名，适合在本机直接运行；如需分发给其他用户，请使用自己的开发者证书签名并公证。
- 若菜单栏图标较多被系统折叠，仍可通过 Dock 图标或 `⌘,` 打开设置，主窗口与菜单栏面板共享同一个计时引擎。
- 可通过系统「系统设置 → 通知 → 番茄时钟」调整通知权限。

## 其他项目

- [小萱睡眠记录](../xiaoxuan-sleep/README.md)：独立的 macOS 原生 App，读取米家摄像头本地录像，辅助标注小萱每天的入睡 / 醒来时间并统计睡眠时长。
