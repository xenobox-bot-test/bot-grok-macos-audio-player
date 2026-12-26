import Foundation

public final class MiniPlayerJSONFileStore<Value: Codable> {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public var backupURL: URL {
        fileURL.appendingPathExtension("corrupt")
    }

    public func load() throws -> Value? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode(Value.self, from: data)
    }

    public func save(_ value: Value) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(value)
        if manager.fileExists(atPath: fileURL.path) {
            let existing = try Data(contentsOf: fileURL)
            do {
                _ = try JSONDecoder().decode(Value.self, from: existing)
            } catch {
                if manager.fileExists(atPath: backupURL.path) {
                    try manager.removeItem(at: backupURL)
                }
                try manager.copyItem(at: fileURL, to: backupURL)
            }
        }
        try data.write(to: fileURL, options: .atomic)
    }
}
