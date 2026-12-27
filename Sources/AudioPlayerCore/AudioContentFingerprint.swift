import CryptoKit
import Foundation

public enum AudioContentError: Error, Equatable, LocalizedError {
    case notLocalFile(String)
    case missing(String)
    case notRegularFile(String)
    case unreadable(String)
    case changedDuringRead(String)

    public var errorDescription: String? {
        switch self {
        case .notLocalFile(let name): return "\(name) is not a local file"
        case .missing(let name): return "\(name) could not be found"
        case .notRegularFile(let name): return "\(name) is not a regular file"
        case .unreadable(let name): return "\(name) cannot be read"
        case .changedDuringRead(let name): return "\(name) changed while it was being read"
        }
    }
}

public struct AudioContentFingerprint: Codable, Equatable, Sendable {
    public let sha256: String
    public let byteCount: Int64

    public init(sha256: String, byteCount: Int64) {
        self.sha256 = sha256
        self.byteCount = byteCount
    }
}

public enum AudioContentHasher {
    public static func regularFileSize(_ url: URL) throws -> Int64 {
        guard url.isFileURL else { throw AudioContentError.notLocalFile(url.absoluteString) }
        let resolved = url.resolvingSymlinksInPath()
        let manager = FileManager.default
        guard manager.fileExists(atPath: resolved.path) else {
            throw AudioContentError.missing(url.lastPathComponent)
        }
        let attributes = try manager.attributesOfItem(atPath: resolved.path)
        guard (attributes[.type] as? FileAttributeType) == .typeRegular else {
            throw AudioContentError.notRegularFile(url.lastPathComponent)
        }
        guard manager.isReadableFile(atPath: resolved.path) else {
            throw AudioContentError.unreadable(url.lastPathComponent)
        }
        return (attributes[.size] as? NSNumber)?.int64Value ?? 0
    }

    public static func fingerprint(of url: URL, isCancelled: () -> Bool = { false }) throws -> AudioContentFingerprint {
        let expected = try regularFileSize(url)
        let handle = try FileHandle(forReadingFrom: url.resolvingSymlinksInPath())
        defer { try? handle.close() }
        var hasher = SHA256()
        var count: Int64 = 0
        while true {
            if isCancelled() { throw CancellationError() }
            guard let data = try handle.read(upToCount: 256 * 1024), !data.isEmpty else { break }
            hasher.update(data: data)
            count += Int64(data.count)
        }
        let after = try regularFileSize(url)
        guard count == expected, after == expected else {
            throw AudioContentError.changedDuringRead(url.lastPathComponent)
        }
        let hex = hasher.finalize().map { String(format: "%02x", Int($0)) }.joined()
        return AudioContentFingerprint(sha256: hex, byteCount: count)
    }
}
