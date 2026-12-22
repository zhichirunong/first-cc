import AVFoundation
import AppKit
import SleepCore
import SwiftUI

/// 承载 AVPlayerLayer 的 NSView，视频按比例居中显示在黑底上。
final class PlayerLayerNSView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        let playerLayer = AVPlayerLayer()
        playerLayer.videoGravity = .resizeAspect
        playerLayer.backgroundColor = NSColor.black.cgColor
        layer = playerLayer
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var playerLayer: AVPlayerLayer? {
        layer as? AVPlayerLayer
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer?.frame = bounds
        CATransaction.commit()
    }

    func setPlayer(_ player: AVPlayer) {
        if playerLayer?.player !== player {
            playerLayer?.player = player
        }
    }
}

struct VideoSurface: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> PlayerLayerNSView {
        let view = PlayerLayerNSView()
        view.setPlayer(player)
        return view
    }

    func updateNSView(_ nsView: PlayerLayerNSView, context: Context) {
        nsView.setPlayer(player)
    }
}

/// 视频画面区域：黑色圆角容器 + 时间角标 / 片段名 + 空档占位提示。
struct VideoPane: View {
    @ObservedObject var playback: PlaybackController
    let window: SleepDayWindow

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.black)

            VideoSurface(player: playback.player)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .opacity(playback.isInGap ? 0 : 1)

            if playback.isInGap {
                gapOverlay
            }

            VStack {
                HStack(alignment: .top) {
                    timeBadge
                    Spacer(minLength: 8)
                    if !playback.isInGap, let clip = playback.currentClip {
                        clipBadge(clip)
                    }
                }
                .padding(12)
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.14), radius: 14, x: 0, y: 6)
    }

    private var timeBadge: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(SleepTheme.playhead)
                .frame(width: 7, height: 7)
            Text(SleepFormat.dayAwareTime(playback.playhead, in: window, withSeconds: true))
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
            if playback.isPlaying {
                Text("\(rateText(playback.rate)) 倍速")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.white.opacity(0.14)))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(Color.black.opacity(playback.isInGap ? 0.0 : 0.48)))
    }

    private func clipBadge(_ clip: ClipInfo) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "film")
                .font(.system(size: 10, weight: .semibold))
            Text(clip.fileName)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .foregroundStyle(.white.opacity(0.82))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(Color.black.opacity(0.48)))
        .frame(maxWidth: 260, alignment: .trailing)
        .help(clip.path)
    }

    private var gapOverlay: some View {
        VStack(spacing: 9) {
            Image(systemName: "video.slash.fill")
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(.white.opacity(0.32))
            Text("这个时刻没有录像")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.82))
            Text(gapSubtitle)
                .font(.system(size: 12, weight: .regular, design: .rounded))
                .foregroundStyle(.white.opacity(0.48))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(maxWidth: 360)
        }
        .padding(20)
    }

    private var gapSubtitle: String {
        if playback.clips.isEmpty {
            return "当前睡眠日没有录像片段。请确认 NAS 转存目录，或点击右上角「刷新」重新扫描。"
        }
        if let next = playback.nextClip(atOrAfter: playback.playhead) {
            let start = TimelineMath.effectiveRange(of: next, in: window)?.start ?? max(next.start, window.start)
            return "按播放键将跳到下一段录像（\(SleepFormat.dayAwareTime(start, in: window))）。"
        }
        return "后面已经没有录像了，按播放键会从当天最早的一段开始。"
    }
}

func rateText(_ rate: Float) -> String {
    rate == rate.rounded() ? String(format: "%.0f", rate) : String(format: "%.1f", rate)
}
