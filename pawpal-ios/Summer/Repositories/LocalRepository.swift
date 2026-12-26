import Foundation

/// 本地文件持久化实现（JSON 写入 App 的 Documents 目录）
final class LocalRepository: Repository {
    private let fileURL: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            self.fileURL = dir.appendingPathComponent("summer_state.json")
        }
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    }

    func load() -> AppData {
        guard let data = try? Data(contentsOf: fileURL) else {
            return SeedData.makeAppData()
        }
        guard let decoded = try? decoder.decode(AppData.self, from: data) else {
            let backup = fileURL.deletingPathExtension().appendingPathExtension("corrupted.json")
            try? FileManager.default.copyItem(at: fileURL, to: backup)
            return SeedData.makeAppData()
        }
        return decoded
    }

    func save(_ data: AppData) {
        guard let encoded = try? encoder.encode(data) else { return }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try? encoded.write(to: fileURL, options: [.atomic])
    }
}
