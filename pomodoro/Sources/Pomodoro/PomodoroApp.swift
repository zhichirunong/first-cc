import AppKit
import PomodoroCore
import SwiftUI

@main
struct PomodoroApp: App {
    @StateObject private var engine = PomodoroEngine()
    private let notifier = NotificationService.shared

    var body: some Scene {
        Window("番茄时钟", id: "main") {
            ContentView(engine: engine)
                .onAppear { bootstrap() }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.center)
        .commands {
            CommandGroup(replacing: .newItem) { }
            TimerCommands(engine: engine)
        }

        MenuBarExtra {
            MenuBarView(engine: engine)
                .onAppear { bootstrap() }
        } label: {
            MenuBarLabel(engine: engine)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(engine: engine, notifier: notifier)
        }
    }

    /// 两个场景谁先出现都可以完成初始化；重复调用是安全的。
    @MainActor
    private func bootstrap() {
        notifier.configure()
        engine.startClock()
        engine.onTimerStarted = { [notifier] notificationsEnabled in
            if notificationsEnabled {
                notifier.requestAuthorizationIfNeeded()
            }
        }
        engine.onSessionComplete = { [notifier] completion, settings in
            notifier.notify(
                completion,
                soundEnabled: settings.soundEnabled,
                notificationsEnabled: settings.notificationsEnabled
            )
        }
    }
}

/// 「计时」菜单：提供不依赖窗口焦点的全局快捷键。
struct TimerCommands: Commands {
    @ObservedObject var engine: PomodoroEngine

    var body: some Commands {
        CommandMenu("计时") {
            Button(primaryTitle) {
                engine.toggle()
            }
            .keyboardShortcut(.space, modifiers: [])

            Button("重置当前计时") {
                engine.reset()
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(!engine.hasStartedCurrentSession && !engine.isRunning)

            Button("跳过当前阶段") {
                engine.skip()
            }
            .keyboardShortcut(.rightArrow, modifiers: .command)
        }
    }

    private var primaryTitle: String {
        if engine.isRunning { return "暂停" }
        if engine.hasStartedCurrentSession { return "继续" }
        return engine.phase.actionTitle
    }
}
