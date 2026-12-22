import AVFoundation
import Combine
import Foundation
import SleepCore

/// 管理录像回放：把一天的多个片段映射到连续的真实时间轴上，支持跨片段连续播放、倍速和空档跳转。
@MainActor
final class PlaybackController: ObservableObject {
    static let availableRates: [Float] = [1, 2, 4, 8, 16]

    let player = AVPlayer()

    /// 当前睡眠日的时间窗口。
    @Published private(set) var window: SleepDayWindow = SleepDayWindow(start: Date(), end: Date())
    /// 与当前睡眠日有交集的录像片段，按开始时间排序。
    @Published private(set) var clips: [ClipInfo] = []
    /// 当前播放位置（真实时间）。
    @Published private(set) var playhead: Date = Date()
    @Published private(set) var isPlaying = false
    @Published private(set) var rate: Float = 1
    @Published private(set) var currentClip: ClipInfo?
    /// 当前播放位置没有录像（位于空档）。界面显示「该时间没有录像」。
    @Published private(set) var isInGap = true

    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var currentItemClipID: String?

    init() {
        player.isMuted = true
        player.actionAtItemEnd = .pause
        player.automaticallyWaitsToMinimizeStalling = false
        let interval = CMTime(seconds: 0.15, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                self?.handleTimeObserver(time)
            }
        }
    }

    // MARK: - 配置

    /// 切换睡眠日或录像发生变化时重新配置。
    /// - Parameters:
    ///   - window: 当前睡眠日窗口。
    ///   - clips: 已按 `TimelineMath.clips(in:from:)` 过滤并排序的片段。
    ///   - initialTime: 初始播放位置；传 nil 时停在当天最早一段录像的开头。
    func configure(window: SleepDayWindow, clips: [ClipInfo], initialTime: Date? = nil) {
        self.window = window
        self.clips = clips
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        currentItemClipID = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        isPlaying = false

        let target: Date
        if let initialTime {
            target = window.clamped(initialTime)
        } else if let first = clips.first, let range = TimelineMath.effectiveRange(of: first, in: window) {
            target = range.start
        } else {
            target = window.start
        }
        loadAndSeek(to: target, shouldPlay: false)
    }

    /// 指定时刻之后（含该时刻，容忍 0.5 秒的片段边界误差）最近开始的片段。
    func nextClip(atOrAfter date: Date) -> ClipInfo? {
        TimelineMath.nextClip(atOrAfter: date, in: clips, window: window)
    }

    // MARK: - 播放控制

    func togglePlay() {
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    func play() {
        guard !clips.isEmpty else { return }

        if isInGap || currentClip == nil {
            // 空档：从当前位置之后最近的一段录像开始；如果已经过了当天所有录像，则从头开始。
            if let target = nextClip(atOrAfter: playhead) ?? clips.first,
               let range = TimelineMath.effectiveRange(of: target, in: window) {
                loadAndSeek(to: range.start, shouldPlay: true)
            }
            return
        }

        guard let clip = currentClip, let range = TimelineMath.effectiveRange(of: clip, in: window) else { return }
        if playhead >= range.end.addingTimeInterval(-0.25) {
            // 已到当前片段末尾：跳到下一段，否则回到当天开头。
            if let target = nextClip(atOrAfter: range.end) ?? clips.first,
               let targetRange = TimelineMath.effectiveRange(of: target, in: window) {
                loadAndSeek(to: targetRange.start, shouldPlay: true)
            }
            return
        }

        // 确保衔接在正确位置
        if currentItemClipID != clip.id {
            loadAndSeek(to: max(playhead, range.start), shouldPlay: true)
            return
        }
        isPlaying = true
        player.playImmediately(atRate: rate)
    }

    func pause() {
        isPlaying = false
        player.pause()
        synchronizePlayheadFromPlayer()
    }

    func setRate(_ newRate: Float) {
        rate = newRate
        if isPlaying {
            player.rate = newRate
        }
    }

    /// 跳到指定真实时间。`resume` 为 nil 时保持当前播放 / 暂停状态；跳到空档时总是暂停。
    func seek(to date: Date, resume: Bool? = nil) {
        let shouldPlay = resume ?? isPlaying
        loadAndSeek(to: date, shouldPlay: shouldPlay)
    }

    func step(by seconds: TimeInterval) {
        seek(to: playhead.addingTimeInterval(seconds))
    }

    // MARK: - 内部：加载与跳转

    private func loadAndSeek(to date: Date, shouldPlay: Bool) {
        let target = window.clamped(date)

        guard
            let targetClip = TimelineMath.clip(containing: target, in: clips),
            let range = TimelineMath.effectiveRange(of: targetClip, in: window)
        else {
            clearForGap(at: target)
            return
        }

        isInGap = false
        currentClip = targetClip
        playhead = target

        if currentItemClipID != targetClip.id {
            let item = AVPlayerItem(url: targetClip.url)
            observeEnd(of: item)
            currentItemClipID = targetClip.id
            player.replaceCurrentItem(with: item)
        }

        // 片段可能早于睡眠日开始（比如从 11:30 录到 12:30），需要按绝对时间换算偏移。
        let offset = max(0, target.timeIntervalSince(targetClip.start))
        let maxOffset = target >= range.end.addingTimeInterval(-0.05)
            ? max(0, targetClip.duration - 0.05)
            : targetClip.duration
        let clampedOffset = min(offset, maxOffset)
        let time = CMTime(seconds: clampedOffset, preferredTimescale: 600)
        let clipID = targetClip.id

        if shouldPlay {
            isPlaying = true
            player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.isPlaying, self.currentItemClipID == clipID else { return }
                    self.player.playImmediately(atRate: self.rate)
                }
            }
        } else {
            isPlaying = false
            player.pause()
            player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
        }
    }

    private func clearForGap(at target: Date) {
        isInGap = true
        currentClip = nil
        currentItemClipID = nil
        isPlaying = false
        player.pause()
        player.replaceCurrentItem(with: nil)
        playhead = target
    }

    private func observeEnd(of item: AVPlayerItem) {
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self, weak item] _ in
            Task { @MainActor [weak self] in
                guard
                    let self,
                    let item,
                    self.player.currentItem === item,
                    let clip = self.currentClip,
                    self.isPlaying
                else { return }
                self.handleReachedClipEnd(clip)
            }
        }
    }

    private func handleTimeObserver(_ time: CMTime) {
        guard
            !isInGap,
            let clip = currentClip,
            currentItemClipID == clip.id,
            let range = TimelineMath.effectiveRange(of: clip, in: window)
        else { return }
        let seconds = time.seconds
        guard seconds.isFinite else { return }
        let absolute = clip.start.addingTimeInterval(seconds)

        if isPlaying && absolute >= range.end.addingTimeInterval(-0.06) {
            handleReachedClipEnd(clip)
            return
        }
        playhead = min(max(absolute, range.start), range.end)
    }

    private func handleReachedClipEnd(_ clip: ClipInfo) {
        guard let range = TimelineMath.effectiveRange(of: clip, in: window) else { return }
        if isPlaying,
           let next = nextClip(atOrAfter: range.end),
           let nextRange = TimelineMath.effectiveRange(of: next, in: window) {
            // 自动跳到下一段（跳过中间空档）并继续播放。
            loadAndSeek(to: nextRange.start, shouldPlay: true)
            return
        }
        // 当天最后一段播完：停在片段末尾。
        isPlaying = false
        player.pause()
        playhead = range.end
    }

    private func synchronizePlayheadFromPlayer() {
        guard
            !isInGap,
            let clip = currentClip,
            let range = TimelineMath.effectiveRange(of: clip, in: window)
        else { return }
        let seconds = player.currentTime().seconds
        guard seconds.isFinite else { return }
        playhead = min(max(clip.start.addingTimeInterval(seconds), range.start), range.end)
    }
}
