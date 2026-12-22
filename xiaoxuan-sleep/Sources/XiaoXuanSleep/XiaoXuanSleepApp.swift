import AppKit
import SleepCore
import SwiftUI

@main
struct XiaoXuanSleepApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("小萱睡眠记录", id: "main") {
            ContentView(model: model)
        }
        .defaultSize(width: 1220, height: 760)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) { }
            SleepCommands(model: model)
        }
    }
}

/// 菜单栏命令与快捷键：全部作用于当前睡眠日和回放。
struct SleepCommands: Commands {
    @ObservedObject var model: AppModel
    @ObservedObject var playback: PlaybackController

    init(model: AppModel) {
        self.model = model
        self.playback = model.playback
    }

    var body: some Commands {
        CommandMenu("标注") {
            Button(model.pendingSleepStart == nil ? "标记入睡" : "更新入睡点") {
                model.markAsleepHere()
            }
            .keyboardShortcut("i", modifiers: [])
            .disabled(!model.hasFolder)

            Button("标记醒来") {
                model.markAwakeHere()
            }
            .keyboardShortcut("o", modifiers: [])
            .disabled(model.pendingSleepStart == nil)

            Button("取消待定的入睡点") {
                model.cancelPending()
            }
            .disabled(model.pendingSleepStart == nil)

            Divider()

            Button("添加一段 30 分钟的记录") {
                model.addManualEpisode()
            }
            .disabled(!model.hasFolder)

            Button("删除选中的睡眠记录") {
                model.deleteSelectedEpisode()
            }
            .keyboardShortcut(.delete, modifiers: [])
            .disabled(model.selectedEpisodeID == nil)
        }

        CommandMenu("播放") {
            Button(playback.isPlaying ? "暂停" : "播放") {
                playback.togglePlay()
            }
            .keyboardShortcut(.space, modifiers: [])
            .disabled(playback.clips.isEmpty)

            Divider()

            Button("后退 10 秒") {
                playback.step(by: -10)
            }
            .keyboardShortcut(.leftArrow, modifiers: [])
            .disabled(playback.clips.isEmpty)

            Button("前进 10 秒") {
                playback.step(by: 10)
            }
            .keyboardShortcut(.rightArrow, modifiers: [])
            .disabled(playback.clips.isEmpty)

            Button("后退 1 分钟") {
                playback.step(by: -60)
            }
            .keyboardShortcut(.leftArrow, modifiers: [.shift])
            .disabled(playback.clips.isEmpty)

            Button("前进 1 分钟") {
                playback.step(by: 60)
            }
            .keyboardShortcut(.rightArrow, modifiers: [.shift])
            .disabled(playback.clips.isEmpty)
        }
    }
}
