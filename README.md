# 我的桌面应用

本仓库包含两个独立的 macOS 原生应用（SwiftUI + AppKit，无第三方运行时依赖），代码和文件分别放在两个子文件夹中：

| 项目 | 目录 | 说明 | 文档 |
| --- | --- | --- | --- |
| 番茄时钟（Pomodoro） | [`pomodoro/`](pomodoro/) | 专注 / 短休息 / 长休息循环计时，菜单栏倒计时、提示音、系统通知、设置与今日统计 | [pomodoro/README.md](pomodoro/README.md) |
| 小萱睡眠记录（XiaoXuanSleep） | [`xiaoxuan-sleep/`](xiaoxuan-sleep/) | 读取米家摄像头本地录像，辅助标注小萱的入睡 / 醒来时间并统计睡眠时长、导出 CSV | [xiaoxuan-sleep/README.md](xiaoxuan-sleep/README.md) |

## 目录结构

```
.
├── README.md                 # 本索引
├── .gitignore
├── pomodoro/                 # 番茄时钟（独立 Swift Package）
│   ├── Package.swift
│   ├── Sources/              # PomodoroCore（计时引擎）+ Pomodoro（应用界面）
│   ├── Tests/                # 核心单元测试
│   ├── Resources/            # Info.plist、图标
│   ├── Scripts/              # 打包、运行、测试、生成图标
│   ├── build/                # 打包产物 Pomodoro.app（被 git 忽略）
│   └── README.md
└── xiaoxuan-sleep/           # 小萱睡眠记录（独立 Swift Package）
    ├── Package.swift
    ├── Sources/              # SleepCore（分析与标注核心）+ XiaoXuanSleep（应用界面）
    ├── Tests/                # 核心单元测试
    ├── Resources/            # Info.plist、图标
    ├── Scripts/              # 打包、运行、测试、生成图标、生成模拟录像
    ├── build/                # 打包产物 XiaoXuanSleep.app 与模拟录像（被 git 忽略）
    └── README.md
```

## 快速开始

```bash
# 番茄时钟：编译、打包并启动
./pomodoro/Scripts/run.sh
./pomodoro/Scripts/test.sh

# 小萱睡眠记录：编译、打包并启动
./xiaoxuan-sleep/Scripts/run.sh
./xiaoxuan-sleep/Scripts/test.sh
```

两个项目也可以分别用 Xcode 打开各自的 `Package.swift`，或直接进入对应目录执行 `swift build`。
