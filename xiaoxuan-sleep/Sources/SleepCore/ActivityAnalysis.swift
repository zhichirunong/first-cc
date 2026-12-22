import AVFoundation
import CoreGraphics
import CryptoKit
import Foundation

// MARK: - 数据结构

/// 一个采样点的画面活动强度（0...1），offset 为相对片段开始的秒数。
public struct ActivitySample: Codable, Equatable, Sendable {
    public let offset: TimeInterval
    public let score: Double

    public init(offset: TimeInterval, score: Double) {
        self.offset = offset
        self.score = score
    }
}

/// 一段录像的活动分析结果，会缓存到磁盘。
public struct ClipAnalysis: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public static let defaultInterval: TimeInterval = 5

    public let version: Int
    public let sampleInterval: TimeInterval
    public let duration: TimeInterval
    public let fileSize: Int64
    public let modificationTime: TimeInterval
    public let samples: [ActivitySample]

    public init(
        version: Int = ClipAnalysis.currentVersion,
        sampleInterval: TimeInterval = ClipAnalysis.defaultInterval,
        duration: TimeInterval,
        fileSize: Int64,
        modificationTime: TimeInterval,
        samples: [ActivitySample]
    ) {
        self.version = version
        self.sampleInterval = sampleInterval
        self.duration = duration
        self.fileSize = fileSize
        self.modificationTime = modificationTime
        self.samples = samples
    }

    /// 缓存是否仍然对应当前文件和当前算法版本。
    public func isValid(for clip: ClipInfo, sampleInterval: TimeInterval = ClipAnalysis.defaultInterval) -> Bool {
        version == ClipAnalysis.currentVersion
            && abs(self.sampleInterval - sampleInterval) < 0.0001
            && fileSize == clip.fileSize
            && abs(modificationTime - clip.modificationDate.timeIntervalSince1970) < 0.001
            && abs(duration - clip.duration) < 0.6
    }
}

/// 出现在绝对时间轴上的活动采样点。
public struct TimedActivity: Equatable, Sendable {
    public let time: Date
    public let score: Double

    public init(time: Date, score: Double) {
        self.time = time
        self.score = score
    }
}

// MARK: - 运动强度计算

/// 把视频帧缩成很小的灰度网格并比较相邻采样帧，得到与光照整体变化无关的活动强度。
///
/// 只用于辅助标注：即使误判，也不会自动写入任何睡眠记录。
public enum ActivityMath {
    public static let gridWidth = 40
    public static let gridHeight = 30
    /// 平均绝对差达到该值（0...255 灰度）时活动强度记为 1。
    public static let fullScaleDifference: Double = 48

    /// 灰度像素 → 零均值向量（抵消整体亮度变化 / 红外夜视切换造成的整帧亮度跳变）。
    public static func normalizedVector(fromGray pixels: [UInt8]) -> [Float] {
        guard !pixels.isEmpty else { return [] }
        var vector = pixels.map { Float($0) }
        let mean = vector.reduce(0, +) / Float(vector.count)
        for index in vector.indices {
            vector[index] -= mean
        }
        return vector
    }

    /// 分位数（线性插值）；输入必须已升序排序。
    public static func quantile(sorted: [Double], p: Double) -> Double {
        guard !sorted.isEmpty else { return 0 }
        let clamped = min(max(p, 0), 1)
        let position = clamped * Double(sorted.count - 1)
        let lower = Int(position.rounded(.down))
        let upper = Int(position.rounded(.up))
        if lower == upper { return sorted[lower] }
        let weight = position - Double(lower)
        return sorted[lower] * (1 - weight) + sorted[upper] * weight
    }

    /// 两个零均值向量之间的平均绝对差，映射到 0...1。
    public static func motionScore(previous: [Float], current: [Float]) -> Double {
        guard !previous.isEmpty, previous.count == current.count else { return 0 }
        var sum: Float = 0
        for index in previous.indices {
            sum += abs(previous[index] - current[index])
        }
        let meanAbsoluteDifference = Double(sum) / Double(previous.count)
        return min(1, max(0, meanAbsoluteDifference / fullScaleDifference))
    }

    public static func motionScore(previousGray: [UInt8], currentGray: [UInt8]) -> Double {
        motionScore(
            previous: normalizedVector(fromGray: previousGray),
            current: normalizedVector(fromGray: currentGray)
        )
    }
}

/// 可复用的灰度网格提取器：颜色空间、像素缓冲和 CGContext 只分配一次，
/// 供 `ActivityAnalyzer` 连续处理成百上千帧时使用。
public final class GrayGridExtractor {
    public let width: Int
    public let height: Int
    private let buffer: UnsafeMutablePointer<UInt8>
    private let context: CGContext

    public init?(width: Int = ActivityMath.gridWidth, height: Int = ActivityMath.gridHeight) {
        guard width > 0, height > 0 else { return nil }
        let colorSpace = CGColorSpaceCreateDeviceGray()
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: width * height)
        guard let context = CGContext(
            data: buffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            buffer.deallocate()
            return nil
        }
        context.interpolationQuality = .medium
        self.width = width
        self.height = height
        self.buffer = buffer
        self.context = context
    }

    deinit {
        buffer.deallocate()
    }

    public func grayPixels(from image: CGImage) -> [UInt8] {
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return Array(UnsafeBufferPointer(start: buffer, count: width * height))
    }

    public func normalizedVector(from image: CGImage) -> [Float] {
        ActivityMath.normalizedVector(fromGray: grayPixels(from: image))
    }
}

// MARK: - 安静候选段

/// 从活动曲线里找出「长时间没有明显动静」的候选段，仅作为人工回看时的导航提示。
///
/// 这些候选段永远不会被当成睡眠记录；用户确认后才会写入标注。
public enum QuietSegmentDetector {
    /// - Parameters:
    ///   - activity: 按时间排序的活动采样。
    ///   - sampleInterval: 采样间隔（秒）。
    ///   - minDuration: 候选段的最短持续时间，默认 15 分钟。
    ///   - coverage: 有录像的区间；候选段不会超出这些区间。
    ///   - smoothingRadius: 中值滤波半径（采样点个数），用来忽略偶尔的短暂翻身 / 走动。
    public static func detect(
        activity: [TimedActivity],
        sampleInterval: TimeInterval = ClipAnalysis.defaultInterval,
        minDuration: TimeInterval = 15 * 60,
        coverage: [DateInterval]? = nil,
        smoothingRadius: Int = 2
    ) -> [DateInterval] {
        let sorted = activity.sorted { $0.time < $1.time }
        guard !sorted.isEmpty, sorted.count >= 2 else { return [] }

        // 只保留落在录像覆盖范围内的采样。
        let samples: [TimedActivity]
        if let coverage, !coverage.isEmpty {
            samples = sorted.filter { sample in
                coverage.contains { $0.start <= sample.time && sample.time < $0.end }
            }
        } else {
            samples = sorted
        }
        guard samples.count >= 2 else { return [] }

        // 按采样间隙切分成连续片段，间隙通常来自录像缺失。
        let maxGap = sampleInterval * 2.5
        var runs: [[TimedActivity]] = []
        var currentRun: [TimedActivity] = []
        for sample in samples {
            if let last = currentRun.last, sample.time.timeIntervalSince(last.time) > maxGap {
                runs.append(currentRun)
                currentRun = []
            }
            currentRun.append(sample)
        }
        if !currentRun.isEmpty {
            runs.append(currentRun)
        }

        // 先对每段做中值滤波（滤掉一两个采样点的抖动），再基于全部平滑值求安静 / 活跃两簇的阈值。
        let smoothing = max(0, smoothingRadius)
        let smoothedRuns = runs.map { medianSmooth($0.map(\.score), radius: smoothing) }
        let allSmoothed = smoothedRuns.flatMap { $0 }.sorted()
        let threshold: Double
        if ActivityMath.quantile(sorted: allSmoothed, p: 0.9) <= 0.025 {
            // 整段录像都很安静（例如整夜只有呼吸起伏），全部视为安静。
            threshold = .infinity
        } else if let split = twoClusterThreshold(sorted: allSmoothed) {
            threshold = split
        } else {
            // 活动水平整体偏高或没有明显的安静 / 活跃分界，不给出候选。
            return []
        }

        // 安静段里允许夹着短暂动作（例如陪睡的大人翻身）：间隔不超过 2 分钟就接起来。
        let bridgeSamples = max(1, Int((120 / sampleInterval).rounded()))
        var results: [DateInterval] = []

        for (run, smoothed) in zip(runs, smoothedRuns) {
            guard let firstTime = run.first?.time, let lastTime = run.last?.time else { continue }
            guard lastTime.timeIntervalSince(firstTime) + sampleInterval >= minDuration else { continue }

            var quietRuns: [(start: Int, end: Int)] = []
            var quietStart: Int?
            for index in smoothed.indices {
                if smoothed[index] <= threshold {
                    if quietStart == nil { quietStart = index }
                } else if let start = quietStart {
                    quietRuns.append((start, index - 1))
                    quietStart = nil
                }
            }
            if let start = quietStart {
                quietRuns.append((start, smoothed.count - 1))
            }
            guard !quietRuns.isEmpty else { continue }

            var merged: [(start: Int, end: Int)] = []
            for quiet in quietRuns {
                if let last = merged.last, quiet.start - last.end - 1 <= bridgeSamples {
                    merged[merged.count - 1] = (last.start, quiet.end)
                } else {
                    merged.append(quiet)
                }
            }

            for group in merged {
                let start = run[group.start].time
                var end = run[group.end].time.addingTimeInterval(sampleInterval)
                if let coverage, let containing = coverage.first(where: { $0.start <= start && start < $0.end }) {
                    end = min(end, containing.end)
                }
                guard end.timeIntervalSince(start) >= minDuration - 0.001 else { continue }
                results.append(DateInterval(start: start, end: end))
            }
        }
        return results.sorted { $0.start < $1.start }
    }

    /// 对平滑后的活动值做一维 2-means 聚类，返回安静簇与活跃簇之间的分界值。
    /// 如果两簇靠得太近、安静簇本身偏高，或没有明显分界，则返回 nil。
    private static func twoClusterThreshold(sorted: [Double]) -> Double? {
        guard let minimum = sorted.first, let maximum = sorted.last, maximum > minimum else { return nil }
        var quietCenter = ActivityMath.quantile(sorted: sorted, p: 0.2)
        var activeCenter = max(ActivityMath.quantile(sorted: sorted, p: 0.9), quietCenter + 1e-6)

        for _ in 0..<12 {
            var quietSum = 0.0, quietCount = 0.0
            var activeSum = 0.0, activeCount = 0.0
            let split = (quietCenter + activeCenter) / 2
            for value in sorted {
                if value <= split {
                    quietSum += value
                    quietCount += 1
                } else {
                    activeSum += value
                    activeCount += 1
                }
            }
            guard quietCount > 0, activeCount > 0 else { return nil }
            let newQuiet = quietSum / quietCount
            let newActive = activeSum / activeCount
            if abs(newQuiet - quietCenter) < 1e-9 && abs(newActive - activeCenter) < 1e-9 {
                quietCenter = newQuiet
                activeCenter = newActive
                break
            }
            quietCenter = newQuiet
            activeCenter = newActive
        }

        guard activeCenter > quietCenter else { return nil }
        // 安静簇必须确实的低，活跃簇必须明显更高，避免把一直在动的画面误当成安静。
        guard quietCenter <= 0.12, activeCenter >= quietCenter * 1.6 + 0.004 else { return nil }
        return (quietCenter + activeCenter) / 2
    }

    private static func medianSmooth(_ values: [Double], radius: Int) -> [Double] {
        guard radius > 0, values.count > 1 else { return values }
        var output = [Double](repeating: 0, count: values.count)
        for index in values.indices {
            let lower = max(0, index - radius)
            let upper = min(values.count - 1, index + radius)
            let window = values[lower...upper].sorted()
            output[index] = window[window.count / 2]
        }
        return output
    }

}

// MARK: - 时间轴合并

public enum ActivityTimeline {
    /// 把属于窗口的片段的采样映射到绝对时间轴。
    public static func timedActivity(
        for clips: [ClipInfo],
        in window: SleepDayWindow,
        analyses: [String: ClipAnalysis]
    ) -> [TimedActivity] {
        var result: [TimedActivity] = []
        for clip in clips {
            guard let analysis = analyses[clip.path] else { continue }
            for sample in analysis.samples {
                let time = clip.start.addingTimeInterval(sample.offset)
                if window.contains(time) {
                    result.append(TimedActivity(time: time, score: sample.score))
                }
            }
        }
        return result.sorted { $0.time < $1.time }
    }
}

// MARK: - AVFoundation 分析器（带磁盘缓存）

public enum ActivityAnalyzerError: Error, LocalizedError {
    case unreadableVideo

    public var errorDescription: String? {
        switch self {
        case .unreadableVideo: return "无法读取视频画面"
        }
    }
}

public final class ActivityAnalyzer {
    public let cacheDirectory: URL
    public let sampleInterval: TimeInterval
    private let fileManager: FileManager
    private let codecLock = NSLock()
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    public init(
        cacheDirectory: URL,
        sampleInterval: TimeInterval = ClipAnalysis.defaultInterval,
        fileManager: FileManager = .default
    ) {
        self.cacheDirectory = cacheDirectory
        self.sampleInterval = sampleInterval
        self.fileManager = fileManager
    }

    /// 读取仍然有效的缓存；文件变化或算法版本变化后自动失效。
    public func cachedAnalysis(for clip: ClipInfo) -> ClipAnalysis? {
        let url = cacheURL(for: clip)
        guard let data = try? Data(contentsOf: url) else { return nil }
        codecLock.lock()
        let decoded = try? decoder.decode(ClipAnalysis.self, from: data)
        codecLock.unlock()
        guard let analysis = decoded, analysis.isValid(for: clip, sampleInterval: sampleInterval) else { return nil }
        return analysis
    }

    /// 分析片段：每 5 秒取一帧低分辨率灰度图，计算相邻采样帧的运动强度。
    public func analyze(clip: ClipInfo, progress: ((Double) -> Void)? = nil) async throws -> ClipAnalysis {
        if let cached = cachedAnalysis(for: clip) {
            progress?(1)
            return cached
        }
        let asset = AVURLAsset(url: clip.url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 64, height: 64)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)

        guard let extractor = GrayGridExtractor() else { throw ActivityAnalyzerError.unreadableVideo }

        let duration = clip.duration
        var times: [CMTime] = []
        var offset = 0.0
        while offset < duration {
            times.append(CMTime(seconds: offset, preferredTimescale: 600))
            offset += sampleInterval
        }

        // images(for:) 让 AVFoundation 以批量流水线方式解码，比每 5 秒单独 await 一次取帧快得多。
        var frames: [(offset: TimeInterval, vector: [Float])] = []
        frames.reserveCapacity(times.count)
        let progressStep = max(1, times.count / 100)
        var processed = 0

        for await result in generator.images(for: times) {
            try Task.checkCancellation()
            processed += 1
            if case .success(let requestedTime, let image, _) = result {
                let frameOffset = requestedTime.seconds
                if frameOffset.isFinite, frameOffset >= 0 {
                    frames.append((frameOffset, extractor.normalizedVector(from: image)))
                }
            }
            // 个别时间点取帧失败（例如片尾越界）时跳过，不中断整段分析。
            if processed % progressStep == 0 {
                progress?(Double(processed) / Double(max(1, times.count)))
            }
        }
        guard !frames.isEmpty else { throw ActivityAnalyzerError.unreadableVideo }
        progress?(1)

        frames.sort { $0.offset < $1.offset }
        var samples: [ActivitySample] = []
        samples.reserveCapacity(frames.count)
        var previousVector: [Float]?
        for frame in frames {
            let score = previousVector.map { ActivityMath.motionScore(previous: $0, current: frame.vector) } ?? 0
            samples.append(ActivitySample(offset: frame.offset, score: score))
            previousVector = frame.vector
        }

        let analysis = ClipAnalysis(
            sampleInterval: sampleInterval,
            duration: duration,
            fileSize: clip.fileSize,
            modificationTime: clip.modificationDate.timeIntervalSince1970,
            samples: samples
        )
        save(analysis, to: cacheURL(for: clip))
        return analysis
    }

    private func cacheURL(for clip: ClipInfo) -> URL {
        let key = "\(clip.path)|\(clip.fileSize)|\(Int64(clip.modificationDate.timeIntervalSince1970))|\(ClipAnalysis.currentVersion)|\(sampleInterval)"
        let digest = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return cacheDirectory.appendingPathComponent(digest + ".json", isDirectory: false)
    }

    private func save(_ analysis: ClipAnalysis, to url: URL) {
        do {
            try fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            codecLock.lock()
            defer { codecLock.unlock() }
            let data = try encoder.encode(analysis)
            try data.write(to: url, options: .atomic)
        } catch {
            // 缓存写入失败不影响本次分析结果。
        }
    }
}
