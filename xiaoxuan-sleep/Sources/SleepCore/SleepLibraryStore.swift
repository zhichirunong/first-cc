import Foundation

/// 资料库的 JSON 持久化。默认放在 `~/Library/Application Support/XiaoXuanSleep/library.json`。
public final class SleepLibraryStore {
    public let fileURL: URL
    private let fileManager: FileManager

    public init(fileURL: URL, fileManager: FileManager = .default) {
        self.fileURL = fileURL
        self.fileManager = fileManager
    }

    public convenience init(directory: URL? = nil, fileManager: FileManager = .default) {
        let dir = directory ?? SleepLibraryStore.defaultDirectory(fileManager: fileManager)
        self.init(fileURL: dir.appendingPathComponent("library.json", isDirectory: false), fileManager: fileManager)
    }

    public static func defaultDirectory(fileManager: FileManager = .default) -> URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("XiaoXuanSleep", isDirectory: true)
    }

    /// 读取资料库；文件不存在或损坏时返回空资料库，不抛错。
    public func load() -> SleepLibrary {
        guard let data = try? Data(contentsOf: fileURL) else {
            return SleepLibrary()
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let library = try? decoder.decode(SleepLibrary.self, from: data) else {
            return SleepLibrary()
        }
        return library
    }

    public func save(_ library: SleepLibrary) throws {
        let directory = fileURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(library)
        try data.write(to: fileURL, options: .atomic)
    }
}
