import AppKit
import Foundation
import PomodoroCore
import UserNotifications

/// 负责阶段结束时的提示音与系统通知。
@MainActor
final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationService()

    private var isConfigured = false
    private var hasRequestedAuthorization = false

    private override init() {
        super.init()
    }

    /// 注册通知代理，使 App 在前台时也能显示横幅通知。
    func configure() {
        guard !isConfigured else { return }
        isConfigured = true
        UNUserNotificationCenter.current().delegate = self
    }

    /// 首次开始计时或打开通知开关时请求权限，系统只会弹出一次授权框。
    func requestAuthorizationIfNeeded() {
        configure()
        guard !hasRequestedAuthorization else { return }
        hasRequestedAuthorization = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func notify(_ completion: SessionCompletion, soundEnabled: Bool, notificationsEnabled: Bool) {
        if soundEnabled {
            playSound(for: completion.finished)
        }
        guard notificationsEnabled else { return }
        configure()

        let content = UNMutableNotificationContent()
        switch completion.finished {
        case .focus:
            content.title = "专注完成 🍅"
            if completion.autoStarted {
                content.body = "已完成第 \(completion.todaySessions) 个番茄，休息一下吧。"
            } else {
                let breakName = completion.next == .longBreak ? "长休息" : "短休息"
                content.body = "已完成第 \(completion.todaySessions) 个番茄，开始\(breakName)吧。"
            }
        case .shortBreak, .longBreak:
            content.title = "休息结束"
            content.body = completion.autoStarted
                ? "新的专注已经开始，加油！"
                : "准备好开始下一个番茄了吗？"
        }

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    private func playSound(for finishedPhase: Phase) {
        let soundName = finishedPhase == .focus ? "Glass" : "Hero"
        if let sound = NSSound(named: NSSound.Name(soundName)) {
            sound.stop()
            _ = sound.play()
        } else {
            NSSound.beep()
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }
}
