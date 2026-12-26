import AVFoundation
import Foundation

public enum TrackArtworkSource: String, Equatable, Sendable {
    case embedded
    case sidecar

    public var label: String {
        switch self {
        case .embedded:
            return "Embedded in the audio file"
        case .sidecar:
            return "Image file next to the audio"
        }
    }
}

public enum TrackArtworkFormat: String, Equatable, Sendable {
    case png
    case jpeg
    case gif
    case tiff
    case bmp
    case webp
    case heic

    public var fileExtension: String {
        switch self {
        case .jpeg:
            return "jpg"
        default:
            return rawValue
        }
    }
}

public struct TrackArtwork: Equatable, Sendable {
    public let data: Data
    public let source: TrackArtworkSource
    public let format: TrackArtworkFormat
    public let sidecarFileName: String?

    public init(data: Data, source: TrackArtworkSource, format: TrackArtworkFormat, sidecarFileName: String? = nil) {
        self.data = data
        self.source = source
        self.format = format
        self.sidecarFileName = sidecarFileName
    }

    public var sourceDescription: String {
        if source == .sidecar, let sidecarFileName {
            return "\(source.label): \(sidecarFileName)"
        }
        return source.label
    }

    public var byteCountText: String {
        ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)
    }
}

public enum TrackArtworkImage {
    public static let maximumByteCount = 20 * 1024 * 1024

    public static func format(of data: Data) -> TrackArtworkFormat? {
        guard !data.isEmpty, data.count <= maximumByteCount else { return nil }
        let bytes = [UInt8](data.prefix(16))
        if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) {
            return .png
        }
        if bytes.starts(with: [0xFF, 0xD8, 0xFF]) {
            return .jpeg
        }
        if bytes.starts(with: Array("GIF87a".utf8)) || bytes.starts(with: Array("GIF89a".utf8)) {
            return .gif
        }
        if bytes.starts(with: [0x49, 0x49, 0x2A, 0x00]) || bytes.starts(with: [0x4D, 0x4D, 0x00, 0x2A]) {
            return .tiff
        }
        if bytes.starts(with: [0x42, 0x4D]) {
            return .bmp
        }
        if bytes.count >= 12, Array(bytes[0..<4]) == Array("RIFF".utf8), Array(bytes[8..<12]) == Array("WEBP".utf8) {
            return .webp
        }
        if bytes.count >= 12, Array(bytes[4..<8]) == Array("ftyp".utf8) {
            let brand = String(decoding: bytes[8..<12], as: UTF8.self)
            if ["heic", "heix", "hevc", "mif1", "msf1"].contains(brand) {
                return .heic
            }
        }
        return nil
    }

    public static func imageData(from raw: Data) -> Data? {
        if format(of: raw) != nil {
            return raw
        }
        if let text = String(data: raw, encoding: .utf8) ?? String(data: raw, encoding: .isoLatin1) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
            if let decoded = Data(base64Encoded: trimmed, options: .ignoreUnknownCharacters), format(of: decoded) != nil {
                return decoded
            }
        }
        let limit = min(raw.count, 4096)
        let bytes = [UInt8](raw.prefix(limit))
        let signatures: [[UInt8]] = [
            [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A],
            [0xFF, 0xD8, 0xFF]
        ]
        for signature in signatures {
            guard bytes.count > signature.count else { continue }
            for offset in 1...(bytes.count - signature.count) where Array(bytes[offset..<(offset + signature.count)]) == signature {
                let candidate = raw.subdata(in: (raw.startIndex + offset)..<raw.endIndex)
                if format(of: candidate) != nil {
                    return candidate
                }
            }
        }
        return nil
    }
}

public enum TrackArtworkSidecar {
    public static let folderCoverNames = [
        "cover", "folder", "front", "artwork", "album", "albumart", "albumartsmall"
    ]
    public static let imageExtensions = ["jpg", "jpeg", "png", "webp", "gif", "heic", "tif", "tiff", "bmp"]

    public static func candidateFileNames(for audioURL: URL) -> [String] {
        let base = audioURL.deletingPathExtension().lastPathComponent
        var names: [String] = []
        if !base.isEmpty {
            names.append(contentsOf: imageExtensions.map { "\(base).\($0)" })
        }
        for cover in folderCoverNames {
            names.append(contentsOf: imageExtensions.map { "\(cover).\($0)" })
        }
        return names
    }

    public static func find(for audioURL: URL, fileManager: FileManager = .default) -> URL? {
        let folder = audioURL.deletingLastPathComponent()
        guard let entries = try? fileManager.contentsOfDirectory(atPath: folder.path) else { return nil }
        var byLowercasedName: [String: String] = [:]
        for entry in entries.sorted() where byLowercasedName[entry.lowercased()] == nil {
            byLowercasedName[entry.lowercased()] = entry
        }
        for candidate in candidateFileNames(for: audioURL) {
            guard let entry = byLowercasedName[candidate.lowercased()] else { continue }
            let url = folder.appendingPathComponent(entry)
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else { continue }
            return url
        }
        return nil
    }
}

public protocol TrackArtworkReading: Sendable {
    func artwork(for audioURL: URL) async -> TrackArtwork?
}

public struct FileTrackArtworkReader: TrackArtworkReading {
    public init() {}

    public func artwork(for audioURL: URL) async -> TrackArtwork? {
        if let embedded = await embeddedArtwork(at: audioURL) {
            return embedded
        }
        return sidecarArtwork(for: audioURL)
    }

    public func embeddedArtwork(at audioURL: URL) async -> TrackArtwork? {
        guard FileManager.default.fileExists(atPath: audioURL.path) else { return nil }
        let asset = AVURLAsset(url: audioURL)
        var items = (try? await asset.load(.commonMetadata)) ?? []
        if let formats = try? await asset.load(.availableMetadataFormats) {
            for format in formats {
                items.append(contentsOf: (try? await asset.loadMetadata(for: format)) ?? [])
            }
        }
        for item in items {
            let isArtwork = item.commonKey == .commonKeyArtwork
                || (item.identifier?.rawValue.lowercased().contains("artwork") ?? false)
                || (item.key as? String)?.uppercased() == "APIC"
            guard isArtwork else { continue }
            guard let raw = try? await item.load(.dataValue), let image = TrackArtworkImage.imageData(from: raw), let format = TrackArtworkImage.format(of: image) else {
                continue
            }
            return TrackArtwork(data: image, source: .embedded, format: format)
        }
        return nil
    }

    public func sidecarArtwork(for audioURL: URL) -> TrackArtwork? {
        guard let sidecar = TrackArtworkSidecar.find(for: audioURL) else { return nil }
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: sidecar.path),
              let size = attributes[.size] as? Int, size <= TrackArtworkImage.maximumByteCount else { return nil }
        guard let data = try? Data(contentsOf: sidecar), let format = TrackArtworkImage.format(of: data) else { return nil }
        return TrackArtwork(data: data, source: .sidecar, format: format, sidecarFileName: sidecar.lastPathComponent)
    }
}

public enum TrackArtworkExport {
    public static func fileName(trackTitle: String, format: TrackArtworkFormat) -> String {
        let invalid = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let cleaned = trackTitle
            .components(separatedBy: invalid)
            .joined(separator: " ")
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let base = cleaned.isEmpty ? "Artwork" : cleaned
        return "\(String(base.prefix(120))) Artwork.\(format.fileExtension)"
    }
}

public struct TrackArtworkPreferences: Codable, Equatable, Sendable {
    public var showsArtwork: Bool

    public init(showsArtwork: Bool = true) {
        self.showsArtwork = showsArtwork
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        showsArtwork = (try? container.decodeIfPresent(Bool.self, forKey: .showsArtwork)) ?? true
    }
}

@MainActor
public protocol TrackArtworkPreferencesStore: AnyObject {
    func loadArtworkPreferences() -> TrackArtworkPreferences
    func saveArtworkPreferences(_ preferences: TrackArtworkPreferences)
}

@MainActor
public final class InMemoryTrackArtworkPreferencesStore: TrackArtworkPreferencesStore {
    private var preferences: TrackArtworkPreferences
    public private(set) var saveCount = 0

    public init(preferences: TrackArtworkPreferences = TrackArtworkPreferences()) {
        self.preferences = preferences
    }

    public func loadArtworkPreferences() -> TrackArtworkPreferences {
        preferences
    }

    public func saveArtworkPreferences(_ preferences: TrackArtworkPreferences) {
        self.preferences = preferences
        saveCount += 1
    }
}

@MainActor
public final class FileTrackArtworkPreferencesStore: TrackArtworkPreferencesStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadArtworkPreferences() -> TrackArtworkPreferences {
        guard let data = try? Data(contentsOf: fileURL) else { return TrackArtworkPreferences() }
        return (try? JSONDecoder().decode(TrackArtworkPreferences.self, from: data)) ?? TrackArtworkPreferences()
    }

    public func saveArtworkPreferences(_ preferences: TrackArtworkPreferences) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(preferences) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
