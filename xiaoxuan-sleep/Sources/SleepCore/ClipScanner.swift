import AVFoundation
import Foundation

public struct ClipProbe: Equatable, Sendable {
    public let duration: TimeInterval
    public let metadataDate: Date?
    public let width: Int?
    public let height: Int?

    public init(duration: TimeInterval, metadataDate: Date?, width: Int?, height: Int?) {
        self.duration = duration
        self.metadataDate = metadataDate
        self.width = width
        self.height = height
    }
}

public struct ClipFileAttributes: Equatable, Sendable {
    public let fileSize: Int64
    public let creationDate: Date?
    public let modificationDate: Date

    public init(fileSize: Int64, creationDate: Date?, modificationDate: Date) {
        self.fileSize = fileSize
        self.creationDate = creationDate
        self.modificationDate = modificationDate
    }
}

public struct ClipProbeCacheEntry: Equatable, Sendable {
    public let attributes: ClipFileAttributes
    public let probe: ClipProbe

    public init(attributes: ClipFileAttributes, probe: ClipProbe) {
        self.attributes = attributes
        self.probe = probe
    }
}

public struct ClipScanIssue: Identifiable, Equatable, Sendable {
    public var id: String { path }
    public let path: String
    public let fileName: String
    public let reason: String

    public init(path: String, fileName: String, reason: String) {
        self.path = path
        self.fileName = fileName
        self.reason = reason
    }
}

public struct ClipScanResult: Sendable {
    public let clips: [ClipInfo]
    public let issues: [ClipScanIssue]
    public let probeCache: [String: ClipProbeCacheEntry]

    public init(clips: [ClipInfo], issues: [ClipScanIssue], probeCache: [String: ClipProbeCacheEntry]) {
        self.clips = clips
        self.issues = issues
        self.probeCache = probeCache
    }
}

public enum ClipScanError: Error, LocalizedError {
    case invalidDuration

    public var errorDescription: String? {
        switch self {
        case .invalidDuration: return "视频时长无效"
        }
    }
}

/// 扫描录像文件夹：读取每个视频的时长、内嵌时间与尺寸，并推断它在真实时间轴上的开始时间。
public enum ClipScanner {
    public static let supportedExtensions: Set<String> = ["mp4", "mov", "m4v"]

    /// 递归列出支持的视频文件（忽略隐藏文件和扩展名不匹配的文件）。
    public static func videoFileURLs(in folder: URL, fileManager: FileManager = .default) -> [URL] {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return []
        }
        let keys: [URLResourceKey] = [.isRegularFileKey, .isHiddenKey]
        guard let enumerator = fileManager.enumerator(
            at: folder,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }

        var urls: [URL] = []
        for case let url as URL in enumerator {
            guard supportedExtensions.contains(url.pathExtension.lowercased()) else { continue }
            guard
                let values = try? url.resourceValues(forKeys: Set(keys)),
                values.isRegularFile == true,
                values.isHidden != true
            else { continue }
            urls.append(url)
        }
        return urls.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    public static func fileAttributes(for url: URL) -> ClipFileAttributes? {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .creationDateKey, .contentModificationDateKey, .isRegularFileKey]
        guard
            let values = try? url.resourceValues(forKeys: keys),
            values.isRegularFile == true,
            let size = values.fileSize,
            let modification = values.contentModificationDate
        else { return nil }
        return ClipFileAttributes(
            fileSize: Int64(size),
            creationDate: values.creationDate,
            modificationDate: modification
        )
    }

    /// 用 AVFoundation 读取视频元数据（时长、创建时间、尺寸并行加载）。
    public static func probe(url: URL) async throws -> ClipProbe {
        let asset = AVURLAsset(url: url)
        async let durationTask = asset.load(.duration)
        async let creationTask = try? await asset.load(.creationDate)
        async let videoTrackTask = try? await asset.loadTracks(withMediaType: .video).first

        let duration = try await durationTask.seconds
        guard duration.isFinite, duration > 0.05 else {
            throw ClipScanError.invalidDuration
        }

        var metadataDate: Date?
        if let item = await creationTask {
            metadataDate = try? await item.load(.dateValue)
        }

        var width: Int?
        var height: Int?
        if let track = await videoTrackTask {
            async let naturalSizeTask = try? await track.load(.naturalSize)
            async let transformTask = try? await track.load(.preferredTransform)
            if let naturalSize = await naturalSizeTask {
                let transform = await transformTask ?? .identity
                let transformed = naturalSize.applying(transform)
                width = Int(abs(transformed.width).rounded())
                height = Int(abs(transformed.height).rounded())
            }
        }
        return ClipProbe(duration: duration, metadataDate: metadataDate, width: width, height: height)
    }

    /// 根据探测结果、文件属性和校时设置生成片段信息。
    public static func makeClip(
        url: URL,
        attributes: ClipFileAttributes,
        probe: ClipProbe,
        library: SleepLibrary,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> ClipInfo {
        let manualBase = library.manualClipStarts[url.path]
        let resolution = ClipTimeResolver.resolve(
            fileName: url.lastPathComponent,
            metadataDate: probe.metadataDate,
            fileCreationDate: attributes.creationDate,
            fileModificationDate: attributes.modificationDate,
            duration: probe.duration,
            manualStart: manualBase,
            globalOffset: library.globalClipOffset,
            now: now,
            calendar: calendar
        )
        let detected = ClipTimeResolver.resolve(
            fileName: url.lastPathComponent,
            metadataDate: probe.metadataDate,
            fileCreationDate: attributes.creationDate,
            fileModificationDate: attributes.modificationDate,
            duration: probe.duration,
            manualStart: nil,
            globalOffset: 0,
            now: now,
            calendar: calendar
        ).start
        return ClipInfo(
            path: url.path,
            fileName: url.lastPathComponent,
            start: resolution.start,
            detectedStart: detected,
            startSource: resolution.source,
            duration: probe.duration,
            fileSize: attributes.fileSize,
            modificationDate: attributes.modificationDate,
            width: probe.width,
            height: probe.height
        )
    }

    /// 片段在时间轴上的排序：开始时间升序，相同时按路径。
    public static func timelineOrder(_ lhs: ClipInfo, _ rhs: ClipInfo) -> Bool {
        if lhs.start != rhs.start { return lhs.start < rhs.start }
        return lhs.path < rhs.path
    }

    /// 用缓存的探测结果和当前校时设置重新生成片段列表（不访问磁盘）。
    public static func clips(
        fromProbeCache probeCache: [String: ClipProbeCacheEntry],
        library: SleepLibrary,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [ClipInfo] {
        probeCache.map { path, entry in
            makeClip(
                url: URL(fileURLWithPath: path),
                attributes: entry.attributes,
                probe: entry.probe,
                library: library,
                now: now,
                calendar: calendar
            )
        }.sorted(by: timelineOrder)
    }

    /// 同时探测的文件数量上限，避免首次扫描几百个 SD 卡片段时把磁盘 / 解码器打满。
    public static let maxConcurrentProbes = 4

    /// 扫描整个文件夹。未变化的文件直接复用 `previousProbeCache`，新文件并发探测。
    public static func scan(
        folder: URL,
        library: SleepLibrary,
        previousProbeCache: [String: ClipProbeCacheEntry] = [:],
        now: Date = Date(),
        calendar: Calendar = .current
    ) async -> ClipScanResult {
        let urls = videoFileURLs(in: folder)
        var clips: [ClipInfo] = []
        var issues: [ClipScanIssue] = []
        var newCache: [String: ClipProbeCacheEntry] = [:]
        var pending: [(url: URL, attributes: ClipFileAttributes)] = []

        for url in urls {
            if Task.isCancelled { break }
            guard let attributes = fileAttributes(for: url) else {
                issues.append(ClipScanIssue(path: url.path, fileName: url.lastPathComponent, reason: "无法读取文件信息"))
                continue
            }
            if let cached = previousProbeCache[url.path], cached.attributes == attributes {
                newCache[url.path] = cached
                clips.append(makeClip(url: url, attributes: attributes, probe: cached.probe, library: library, now: now, calendar: calendar))
            } else {
                pending.append((url, attributes))
            }
        }

        if !pending.isEmpty {
            var probes: [String: Result<ClipProbe, Error>] = [:]
            await withTaskGroup(of: (String, Result<ClipProbe, Error>).self) { group in
                var nextIndex = 0
                let initialCount = min(Self.maxConcurrentProbes, pending.count)

                func addProbe(for item: (url: URL, attributes: ClipFileAttributes)) {
                    group.addTask {
                        do {
                            return (item.url.path, .success(try await Self.probe(url: item.url)))
                        } catch {
                            return (item.url.path, .failure(error))
                        }
                    }
                }

                for _ in 0..<initialCount {
                    let item = pending[nextIndex]
                    nextIndex += 1
                    addProbe(for: item)
                }

                while let (path, result) = await group.next() {
                    probes[path] = result
                    if Task.isCancelled {
                        group.cancelAll()
                        break
                    }
                    if nextIndex < pending.count {
                        let item = pending[nextIndex]
                        nextIndex += 1
                        addProbe(for: item)
                    }
                }
            }

            for item in pending {
                let path = item.url.path
                switch probes[path] {
                case .success(let probe):
                    newCache[path] = ClipProbeCacheEntry(attributes: item.attributes, probe: probe)
                    clips.append(makeClip(url: item.url, attributes: item.attributes, probe: probe, library: library, now: now, calendar: calendar))
                case .failure:
                    issues.append(ClipScanIssue(path: path, fileName: item.url.lastPathComponent, reason: "无法读取视频（可能仍在复制或已损坏）"))
                case .none:
                    break // 任务被取消，未完成探测的文件留到下次扫描
                }
            }
        }

        clips.sort(by: timelineOrder)
        issues.sort { $0.path < $1.path }
        return ClipScanResult(clips: clips, issues: issues, probeCache: newCache)
    }
}
