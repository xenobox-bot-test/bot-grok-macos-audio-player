import AVFoundation
import Foundation

public struct LyricLine: Identifiable, Equatable, Hashable, Sendable {
    public let id: Int
    public let time: TimeInterval?
    public let text: String

    public init(id: Int, time: TimeInterval?, text: String) {
        self.id = id
        self.time = time
        self.text = text
    }

    public var isTimed: Bool { time != nil }
}

public enum LyricsSource: Equatable, Sendable {
    case sidecar(fileName: String)
    case embedded

    public var label: String {
        switch self {
        case let .sidecar(fileName):
            return fileName
        case .embedded:
            return "Embedded in the audio file"
        }
    }
}

public struct LyricsDocument: Equatable, Sendable {
    public enum Status: Equatable, Sendable {
        case missing
        case unreadable
        case empty
        case loaded
    }

    public var status: Status
    public var source: LyricsSource?
    public var lines: [LyricLine]
    public var fileOffset: TimeInterval
    public var title: String?
    public var artist: String?

    public init(
        status: Status,
        source: LyricsSource? = nil,
        lines: [LyricLine] = [],
        fileOffset: TimeInterval = 0,
        title: String? = nil,
        artist: String? = nil
    ) {
        self.status = status
        self.source = source
        self.lines = lines
        self.fileOffset = fileOffset
        self.title = title
        self.artist = artist
    }

    public static let missing = LyricsDocument(status: .missing)

    public var isSynchronized: Bool {
        lines.contains { $0.isTimed }
    }
}

public struct ParsedLyrics: Equatable, Sendable {
    public var lines: [LyricLine]
    public var fileOffset: TimeInterval
    public var title: String?
    public var artist: String?
}

public enum LRCParser {
    private static let metadataKeys: Set<String> = ["ti", "ar", "al", "au", "by", "re", "ve", "length", "offset", "la", "tool"]

    public static func parse(_ text: String) -> ParsedLyrics {
        var timed: [(time: TimeInterval, order: Int, text: String)] = []
        var plain: [String] = []
        var fileOffset: TimeInterval = 0
        var title: String?
        var artist: String?
        var order = 0

        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for rawLine in normalized.components(separatedBy: "\n") {
            var rest = Substring(rawLine.trimmingCharacters(in: .whitespaces))
            var times: [TimeInterval] = []
            var sawMetadata = false
            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                let tag = String(rest[rest.index(after: rest.startIndex)..<close])
                if let time = timestamp(tag) {
                    times.append(time)
                } else if let meta = metadata(tag) {
                    sawMetadata = true
                    switch meta.key {
                    case "offset":
                        if let milliseconds = Double(meta.value.replacingOccurrences(of: "+", with: "")) {
                            fileOffset = milliseconds / 1000
                        }
                    case "ti":
                        title = meta.value.isEmpty ? nil : meta.value
                    case "ar":
                        artist = meta.value.isEmpty ? nil : meta.value
                    default:
                        break
                    }
                } else {
                    break
                }
                rest = rest[rest.index(after: close)...]
            }
            let body = strippingWordTimestamps(String(rest)).trimmingCharacters(in: .whitespaces)
            if !times.isEmpty {
                for time in times {
                    timed.append((time, order, body))
                    order += 1
                }
            } else if !sawMetadata, !body.isEmpty {
                plain.append(body)
            }
        }

        if !timed.isEmpty {
            let sorted = timed.sorted { lhs, rhs in
                if lhs.time != rhs.time { return lhs.time < rhs.time }
                return lhs.order < rhs.order
            }
            let lines = sorted.enumerated().map { LyricLine(id: $0.offset, time: $0.element.time, text: $0.element.text) }
            return ParsedLyrics(lines: lines, fileOffset: fileOffset, title: title, artist: artist)
        }
        let lines = plain.enumerated().map { LyricLine(id: $0.offset, time: nil, text: $0.element) }
        return ParsedLyrics(lines: lines, fileOffset: 0, title: title, artist: artist)
    }

    static func timestamp(_ tag: String) -> TimeInterval? {
        let parts = tag.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2 || parts.count == 3 else { return nil }
        guard parts.allSatisfy({ !$0.isEmpty }) else { return nil }
        if parts.count == 2 {
            guard let minutes = Int(parts[0]), minutes >= 0 else { return nil }
            guard let seconds = secondsValue(parts[1]), seconds < 60 else { return nil }
            return Double(minutes) * 60 + seconds
        }
        let last = parts[2]
        if last.contains(".") {
            guard let hours = Int(parts[0]), let minutes = Int(parts[1]), minutes < 60,
                  let seconds = secondsValue(last), seconds < 60 else { return nil }
            return Double(hours) * 3600 + Double(minutes) * 60 + seconds
        }
        guard let minutes = Int(parts[0]), let seconds = Int(parts[1]), seconds < 60,
              last.allSatisfy(\.isNumber), let fraction = fractionValue(last) else { return nil }
        return Double(minutes) * 60 + Double(seconds) + fraction
    }

    private static func secondsValue(_ text: String) -> TimeInterval? {
        let pieces = text.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard pieces.count <= 2, let whole = Int(pieces[0]), pieces[0].allSatisfy(\.isNumber) else { return nil }
        if pieces.count == 1 { return Double(whole) }
        guard let fraction = fractionValue(pieces[1]) else { return nil }
        return Double(whole) + fraction
    }

    private static func fractionValue(_ digits: String) -> TimeInterval? {
        guard !digits.isEmpty, digits.count <= 3, digits.allSatisfy(\.isNumber), let value = Int(digits) else { return nil }
        return Double(value) / pow(10, Double(digits.count))
    }

    private static func metadata(_ tag: String) -> (key: String, value: String)? {
        guard let colon = tag.firstIndex(of: ":") else { return nil }
        let key = tag[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
        guard metadataKeys.contains(key) else { return nil }
        let value = tag[tag.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        return (key, value)
    }

    static func strippingWordTimestamps(_ text: String) -> String {
        var result = ""
        var rest = Substring(text)
        while let open = rest.firstIndex(of: "<") {
            result += rest[..<open]
            let afterOpen = rest[rest.index(after: open)...]
            guard let close = afterOpen.firstIndex(of: ">"), timestamp(String(afterOpen[..<close])) != nil else {
                result += "<"
                rest = afterOpen
                continue
            }
            rest = afterOpen[afterOpen.index(after: close)...]
        }
        result += rest
        return result
    }
}

public enum LyricsSidecar {
    public static let fileExtensions = ["lrc", "lyrics"]

    public static func candidates(for audioURL: URL, fileNames: [String]) -> [String] {
        let audioName = audioURL.lastPathComponent.lowercased()
        let stem = audioURL.deletingPathExtension().lastPathComponent.lowercased()
        guard !stem.isEmpty else { return [] }
        var matches: [(rank: Int, name: String)] = []
        for name in fileNames {
            let ext = (name as NSString).pathExtension.lowercased()
            guard let extRank = fileExtensions.firstIndex(of: ext) else { continue }
            let base = (name as NSString).deletingPathExtension.lowercased()
            let stemRank: Int
            if base == stem {
                stemRank = 0
            } else if base == audioName {
                stemRank = 1
            } else {
                continue
            }
            matches.append((stemRank * 2 + extRank, name))
        }
        return matches.sorted { lhs, rhs in
            if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
            return lhs.name < rhs.name
        }.map(\.name)
    }

    public static func load(beside audioURL: URL, fileManager: FileManager = .default) -> LyricsDocument? {
        let directory = audioURL.deletingLastPathComponent()
        guard let names = try? fileManager.contentsOfDirectory(atPath: directory.path) else { return nil }
        guard let chosen = candidates(for: audioURL, fileNames: names).first else { return nil }
        let url = directory.appendingPathComponent(chosen)
        guard let data = try? Data(contentsOf: url), let text = TranscriptTextDecoder.decode(data) else {
            return LyricsDocument(status: .unreadable, source: .sidecar(fileName: chosen))
        }
        return document(from: text, source: .sidecar(fileName: chosen))
    }

    public static func document(from text: String, source: LyricsSource) -> LyricsDocument {
        let parsed = LRCParser.parse(text)
        return LyricsDocument(
            status: parsed.lines.isEmpty ? .empty : .loaded,
            source: source,
            lines: parsed.lines,
            fileOffset: parsed.fileOffset,
            title: parsed.title,
            artist: parsed.artist
        )
    }
}

public protocol LyricsReading: Sendable {
    func embeddedLyrics(at audioURL: URL) async -> String?
}

public struct FileLyricsReader: LyricsReading {
    public init() {}

    public func embeddedLyrics(at audioURL: URL) async -> String? {
        guard FileManager.default.fileExists(atPath: audioURL.path) else { return nil }
        let asset = AVURLAsset(url: audioURL)
        var items = (try? await asset.load(.commonMetadata)) ?? []
        if let formats = try? await asset.load(.availableMetadataFormats) {
            for format in formats {
                items.append(contentsOf: (try? await asset.loadMetadata(for: format)) ?? [])
            }
        }
        for item in items where Self.isLyricsItem(identifier: item.identifier?.rawValue, key: item.key as? String) {
            if let value = try? await item.load(.stringValue), !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return value
            }
            if let data = try? await item.load(.dataValue), let value = TranscriptTextDecoder.decode(data),
               !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return value
            }
        }
        return nil
    }

    public static func isLyricsItem(identifier: String?, key: String?) -> Bool {
        let identifier = identifier?.lowercased() ?? ""
        let key = key?.lowercased() ?? ""
        if identifier.contains("uslt") || identifier.contains("©lyr") || identifier.contains("%a9lyr") || identifier.hasSuffix("/lyr") {
            return true
        }
        return key == "uslt" || key == "©lyr" || key == "lyr"
    }
}

public enum LyricsLoader {
    public static func load(for audioURL: URL, reader: any LyricsReading, fileManager: FileManager = .default) async -> LyricsDocument {
        if let sidecar = LyricsSidecar.load(beside: audioURL, fileManager: fileManager) {
            return sidecar
        }
        guard let embedded = await reader.embeddedLyrics(at: audioURL) else { return .missing }
        return LyricsSidecar.document(from: embedded, source: .embedded)
    }
}

public enum LyricsTimeline {
    public static let offsetStep: TimeInterval = 0.5
    public static let offsetLimit: TimeInterval = 10

    public static func clampedOffset(_ offset: TimeInterval) -> TimeInterval {
        guard offset.isFinite else { return 0 }
        let stepped = (offset / offsetStep).rounded() * offsetStep
        return min(max(stepped, -offsetLimit), offsetLimit)
    }

    public static func lyricTime(playbackTime: TimeInterval, fileOffset: TimeInterval, userOffset: TimeInterval) -> TimeInterval {
        playbackTime + fileOffset + userOffset
    }

    public static func activeLineIndex(in lines: [LyricLine], at lyricTime: TimeInterval) -> Int? {
        guard lyricTime.isFinite else { return nil }
        var active: Int?
        for (index, line) in lines.enumerated() {
            guard let time = line.time else { continue }
            if time <= lyricTime + 0.0005 {
                active = index
            } else {
                break
            }
        }
        return active
    }

    public static func playbackTime(for line: LyricLine, fileOffset: TimeInterval, userOffset: TimeInterval) -> TimeInterval? {
        guard let time = line.time else { return nil }
        return max(0, time - fileOffset - userOffset)
    }

    public static func nextLineTime(in lines: [LyricLine], after lyricTime: TimeInterval) -> TimeInterval? {
        lines.compactMap(\.time).first { $0 > lyricTime + 0.0005 }
    }

    public static func previousLineTime(in lines: [LyricLine], before lyricTime: TimeInterval) -> TimeInterval? {
        let times = lines.compactMap(\.time)
        guard let active = times.lastIndex(where: { $0 <= lyricTime + 0.0005 }) else { return nil }
        if lyricTime - times[active] > 2 {
            return times[active]
        }
        return active > 0 ? times[active - 1] : times[active]
    }

    public static func matchingLines(in lines: [LyricLine], query: String) -> [LyricLine] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return lines }
        return lines.filter { $0.text.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    public static func offsetText(_ offset: TimeInterval) -> String {
        if abs(offset) < 0.001 { return "In sync" }
        let direction = offset > 0 ? "earlier" : "later"
        return String(format: "%.1f s %@", abs(offset), direction)
    }

    public static func timestampText(_ time: TimeInterval) -> String {
        let total = max(0, Int(time.rounded(.down)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}

public struct LyricsPreferences: Codable, Equatable, Sendable {
    public var isPanelPresented: Bool
    public var followsPlayback: Bool
    public var offsetsByTrackPath: [String: TimeInterval]

    public init(isPanelPresented: Bool = false, followsPlayback: Bool = true, offsetsByTrackPath: [String: TimeInterval] = [:]) {
        self.isPanelPresented = isPanelPresented
        self.followsPlayback = followsPlayback
        self.offsetsByTrackPath = offsetsByTrackPath
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isPanelPresented = (try? container.decodeIfPresent(Bool.self, forKey: .isPanelPresented)) ?? false
        followsPlayback = (try? container.decodeIfPresent(Bool.self, forKey: .followsPlayback)) ?? true
        let offsets = (try? container.decodeIfPresent([String: TimeInterval].self, forKey: .offsetsByTrackPath)) ?? [:]
        offsetsByTrackPath = offsets.mapValues { LyricsTimeline.clampedOffset($0) }.filter { abs($0.value) >= 0.001 }
    }
}

public protocol LyricsPreferencesStore: AnyObject {
    func loadLyricsPreferences() -> LyricsPreferences
    func saveLyricsPreferences(_ preferences: LyricsPreferences)
}

public final class InMemoryLyricsPreferencesStore: LyricsPreferencesStore {
    private var preferences: LyricsPreferences
    public private(set) var saveCount = 0

    public init(preferences: LyricsPreferences = LyricsPreferences()) {
        self.preferences = preferences
    }

    public func loadLyricsPreferences() -> LyricsPreferences {
        preferences
    }

    public func saveLyricsPreferences(_ preferences: LyricsPreferences) {
        self.preferences = preferences
        saveCount += 1
    }
}

public final class FileLyricsPreferencesStore: LyricsPreferencesStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadLyricsPreferences() -> LyricsPreferences {
        guard let data = try? Data(contentsOf: fileURL) else { return LyricsPreferences() }
        return (try? JSONDecoder().decode(LyricsPreferences.self, from: data)) ?? LyricsPreferences()
    }

    public func saveLyricsPreferences(_ preferences: LyricsPreferences) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(preferences) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
