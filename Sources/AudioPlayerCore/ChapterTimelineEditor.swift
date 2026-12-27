import Foundation

public enum ChapterTimelineFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    case podcastJSON
    case ffmpeg
    case podlove
    case timestamps

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .podcastJSON: return "Podcast Chapters JSON"
        case .ffmpeg: return "FFmpeg Metadata"
        case .podlove: return "Podlove Simple Chapters"
        case .timestamps: return "Text Timestamps"
        }
    }

    public var fileExtension: String {
        switch self {
        case .podcastJSON: return "json"
        case .ffmpeg: return "ffmeta"
        case .podlove: return "xml"
        case .timestamps: return "txt"
        }
    }
}

public enum ChapterTimelineImportMode: String, CaseIterable, Identifiable, Sendable {
    case replace
    case keepExisting
    case useImported

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .replace: return "Replace All Chapters"
        case .keepExisting: return "Merge, Keeping Existing Chapters"
        case .useImported: return "Merge, Preferring Imported Chapters"
        }
    }
}

public struct ChapterTimelineIssue: Identifiable, Equatable, Sendable {
    public var id: String
    public var chapterID: UUID?
    public var message: String
}

private struct PodcastTimelineFile: Codable {
    struct Entry: Codable {
        var startTime: Double
        var endTime: Double?
        var title: String?
    }
    var version: String?
    var chapters: [Entry]
}

public enum ChapterTimelineEditor {
    public static let minimumLength: TimeInterval = 0.5
    public static let maximumChapters = 1_000

    public static func ordered(_ chapters: [Chapter]) -> [Chapter] {
        chapters.enumerated().sorted { lhs, rhs in
            if lhs.element.startTime != rhs.element.startTime {
                return lhs.element.startTime < rhs.element.startTime
            }
            return lhs.offset < rhs.offset
        }.map { $0.element }
    }

    public static func issues(_ chapters: [Chapter], trackID: UUID, duration: TimeInterval) -> [ChapterTimelineIssue] {
        var result: [ChapterTimelineIssue] = []
        guard duration.isFinite, duration > 0 else {
            return [ChapterTimelineIssue(id: "duration", chapterID: nil, message: "The length of this episode is unknown")]
        }
        if chapters.count > maximumChapters {
            result.append(ChapterTimelineIssue(id: "count", chapterID: nil, message: "An episode can have up to 1,000 chapters"))
        }
        let sorted = ordered(chapters)
        var ids = Set<UUID>()
        for (index, chapter) in sorted.enumerated() {
            func add(_ suffix: String, _ message: String) {
                result.append(ChapterTimelineIssue(id: "\(index)-\(suffix)", chapterID: chapter.id, message: message))
            }
            if chapter.trackID != trackID || !ids.insert(chapter.id).inserted {
                add("identity", "A chapter belongs to another episode or is duplicated")
            }
            if !chapter.startTime.isFinite || chapter.startTime < 0 || chapter.startTime >= duration {
                add("range", "\(chapter.title) starts outside the episode")
            } else if duration - chapter.startTime < minimumLength {
                add("end", "\(chapter.title) starts less than half a second before the end")
            }
            let title = chapter.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty || title.count > 200 {
                add("title", "Chapter titles must contain between 1 and 200 characters")
            }
            if index + 1 < sorted.count {
                let next = sorted[index + 1]
                if next.startTime - chapter.startTime < minimumLength {
                    add("overlap", "\(chapter.title) and \(next.title) start less than half a second apart")
                }
            }
        }
        return result
    }

    public static func validate(_ chapters: [Chapter], trackID: UUID, duration: TimeInterval) throws {
        if let first = issues(chapters, trackID: trackID, duration: duration).first {
            throw ChapterPlaylistError.invalid(first.message)
        }
    }

    public static func end(of id: UUID, in chapters: [Chapter], duration: TimeInterval) -> TimeInterval {
        let sorted = ordered(chapters)
        guard let index = sorted.firstIndex(where: { $0.id == id }) else { return duration }
        if index + 1 < sorted.count { return min(duration, sorted[index + 1].startTime) }
        return duration
    }

    public static func adding(to chapters: [Chapter], trackID: UUID, title: String, at time: TimeInterval, duration: TimeInterval) throws -> [Chapter] {
        let chapter = try make(trackID: trackID, title: title, time: time)
        let result = ordered(chapters + [chapter])
        try validate(result, trackID: trackID, duration: duration)
        return result
    }

    public static func updating(_ chapters: [Chapter], id: UUID, title: String, time: TimeInterval, trackID: UUID, duration: TimeInterval) throws -> [Chapter] {
        guard let index = chapters.firstIndex(where: { $0.id == id }) else {
            throw ChapterPlaylistError.invalid("Choose a chapter to edit")
        }
        let checked = try make(trackID: trackID, title: title, time: time)
        var result = chapters
        result[index] = Chapter(id: id, trackID: trackID, title: checked.title, startTime: checked.startTime)
        result = ordered(result)
        try validate(result, trackID: trackID, duration: duration)
        return result
    }

    public static func splitting(_ chapters: [Chapter], id: UUID, at time: TimeInterval, title: String, trackID: UUID, duration: TimeInterval) throws -> [Chapter] {
        guard let chapter = chapters.first(where: { $0.id == id }) else {
            throw ChapterPlaylistError.invalid("Choose a chapter to split")
        }
        let finish = end(of: id, in: chapters, duration: duration)
        guard time.isFinite, time - chapter.startTime >= minimumLength, finish - time >= minimumLength else {
            throw ChapterPlaylistError.invalid("Split at least half a second inside the selected chapter")
        }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return try adding(to: chapters, trackID: trackID, title: name.isEmpty ? String(chapter.title.prefix(190)) + " (Part 2)" : name, at: time, duration: duration)
    }

    public static func merging(_ chapters: [Chapter], ids: Set<UUID>, title: String? = nil) throws -> [Chapter] {
        let sorted = ordered(chapters)
        let indices = sorted.indices.filter { ids.contains(sorted[$0].id) }
        guard indices.count >= 2, let first = indices.first, let last = indices.last else {
            throw ChapterPlaylistError.invalid("Select at least two adjacent chapters to merge")
        }
        guard last - first + 1 == indices.count else {
            throw ChapterPlaylistError.invalid("Only adjacent chapters can be merged")
        }
        let original = sorted[first]
        let requested = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = requested.isEmpty ? original.title : requested
        guard name.count <= 200 else {
            throw ChapterPlaylistError.invalid("Chapter titles must contain between 1 and 200 characters")
        }
        var result = sorted
        result.replaceSubrange(first...last, with: [
            Chapter(id: original.id, trackID: original.trackID, title: name, startTime: original.startTime)
        ])
        return result
    }

    public static func shifting(_ chapters: [Chapter], ids: Set<UUID>, by offset: TimeInterval, trackID: UUID, duration: TimeInterval) throws -> [Chapter] {
        guard offset.isFinite else {
            throw ChapterPlaylistError.invalid("Enter a valid time offset")
        }
        var result: [Chapter] = []
        for chapter in chapters {
            if ids.isEmpty || ids.contains(chapter.id) {
                let time = chapter.startTime + offset
                guard time.isFinite, time >= 0, time < duration else {
                    throw ChapterPlaylistError.invalid("Moving \(chapter.title) would put it outside the episode")
                }
                result.append(Chapter(id: chapter.id, trackID: chapter.trackID, title: chapter.title, startTime: time))
            } else {
                result.append(chapter)
            }
        }
        result = ordered(result)
        try validate(result, trackID: trackID, duration: duration)
        return result
    }

    public static func dividing(trackID: UUID, duration: TimeInterval, every interval: TimeInterval, prefix: String) throws -> [Chapter] {
        guard duration.isFinite, duration >= minimumLength, interval.isFinite, interval >= minimumLength else {
            throw ChapterPlaylistError.invalid("Choose a chapter length of at least half a second")
        }
        guard duration / interval <= Double(maximumChapters) else {
            throw ChapterPlaylistError.invalid("This would create more than 1,000 chapters")
        }
        let name = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        let root = name.isEmpty ? "Chapter" : name
        var result: [Chapter] = []
        var time: TimeInterval = 0
        while duration - time >= minimumLength {
            result.append(try make(trackID: trackID, title: "\(root) \(result.count + 1)", time: time))
            time += interval
        }
        try validate(result, trackID: trackID, duration: duration)
        return result
    }

    public static func replacingTitles(_ chapters: [Chapter], ids: Set<UUID>, find: String, replacement: String) throws -> [Chapter] {
        guard !find.isEmpty else {
            throw ChapterPlaylistError.invalid("Enter the text to find in chapter titles")
        }
        return try chapters.map { chapter in
            guard ids.isEmpty || ids.contains(chapter.id) else { return chapter }
            let title = chapter.title.replacingOccurrences(of: find, with: replacement, options: [.caseInsensitive])
            let checked = try make(trackID: chapter.trackID, title: title, time: chapter.startTime)
            return Chapter(id: chapter.id, trackID: chapter.trackID, title: checked.title, startTime: chapter.startTime)
        }
    }

    public static func repairing(_ chapters: [Chapter], trackID: UUID, duration: TimeInterval) throws -> [Chapter] {
        guard duration.isFinite, duration >= minimumLength else {
            throw ChapterPlaylistError.invalid("The length of this episode is unknown or too short")
        }
        var result: [Chapter] = []
        var ids = Set<UUID>()
        for chapter in ordered(chapters) {
            guard chapter.trackID == trackID, chapter.startTime.isFinite,
                  chapter.startTime >= 0, duration - chapter.startTime >= minimumLength else { continue }
            if let last = result.last, chapter.startTime - last.startTime < minimumLength { continue }
            let id = ids.insert(chapter.id).inserted ? chapter.id : UUID()
            ids.insert(id)
            let title = String(chapter.title.prefix(200))
            result.append(Chapter(id: id, trackID: trackID, title: title, startTime: chapter.startTime))
            if result.count == maximumChapters { break }
        }
        try validate(result, trackID: trackID, duration: duration)
        return result
    }

    public static func importing(_ imported: [Chapter], into existing: [Chapter], mode: ChapterTimelineImportMode, trackID: UUID, duration: TimeInterval) throws -> [Chapter] {
        guard !imported.isEmpty else {
            throw ChapterPlaylistError.invalid("There are no chapters to import")
        }
        let incoming = ordered(imported)
        try validate(incoming, trackID: trackID, duration: duration)
        var result: [Chapter]
        switch mode {
        case .replace:
            result = incoming.map { chapter in
                if let same = existing.first(where: { abs($0.startTime - chapter.startTime) < 0.001 }) {
                    return Chapter(id: same.id, trackID: trackID, title: chapter.title, startTime: chapter.startTime)
                }
                return chapter
            }
        case .keepExisting:
            result = existing
            for chapter in incoming where !existing.contains(where: { abs($0.startTime - chapter.startTime) < minimumLength }) {
                result.append(chapter)
            }
        case .useImported:
            result = existing.filter { old in
                !incoming.contains(where: { abs($0.startTime - old.startTime) < minimumLength })
            }
            for chapter in incoming {
                if let same = existing.first(where: { abs($0.startTime - chapter.startTime) < minimumLength }),
                   !result.contains(where: { $0.id == same.id }) {
                    result.append(Chapter(id: same.id, trackID: trackID, title: chapter.title, startTime: chapter.startTime))
                } else {
                    result.append(chapter)
                }
            }
        }
        result = ordered(result)
        try validate(result, trackID: trackID, duration: duration)
        return result
    }

    static func make(trackID: UUID, title: String, time: TimeInterval) throws -> Chapter {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 200 else {
            throw ChapterPlaylistError.invalid("Chapter titles must contain between 1 and 200 characters")
        }
        guard time.isFinite, time >= 0 else {
            throw ChapterPlaylistError.invalid("Enter a chapter start time of zero or later")
        }
        return Chapter(trackID: trackID, title: name, startTime: time)
    }
}

extension ChapterTimelineEditor {
    public static func detectFormat(_ text: String) -> ChapterTimelineFormat {
        let value = clean(text)
        if value.hasPrefix("{") { return .podcastJSON }
        if value.hasPrefix("[") {
            let rest = value.dropFirst().trimmingCharacters(in: .whitespacesAndNewlines)
            if rest.isEmpty || rest.hasPrefix("{") || rest.hasPrefix("]") || rest.hasPrefix("\"") {
                return .podcastJSON
            }
            return .timestamps
        }
        if value.hasPrefix(";FFMETADATA") { return .ffmpeg }
        if value.hasPrefix("<") { return .podlove }
        return .timestamps
    }

    public static func parse(_ text: String, format: ChapterTimelineFormat?, trackID: UUID) throws -> [Chapter] {
        guard text.utf8.count <= 2_000_000 else {
            throw ChapterPlaylistError.invalid("The chapter file is larger than 2 MB")
        }
        let value = clean(text)
        guard !value.isEmpty else {
            throw ChapterPlaylistError.invalid("Enter or open chapters to import")
        }
        let chosen = format ?? detectFormat(value)
        var entries: [(TimeInterval, String)] = []
        switch chosen {
        case .podcastJSON:
            let data = Data(value.utf8)
            let decoded: [PodcastTimelineFile.Entry]
            do {
                if value.hasPrefix("[") {
                    decoded = try JSONDecoder().decode([PodcastTimelineFile.Entry].self, from: data)
                } else {
                    decoded = try JSONDecoder().decode(PodcastTimelineFile.self, from: data).chapters
                }
            } catch {
                throw ChapterPlaylistError.invalid("The JSON chapters could not be read. Each chapter needs a numeric startTime")
            }
            for entry in decoded {
                if let end = entry.endTime {
                    guard end.isFinite, end > entry.startTime else {
                        throw ChapterPlaylistError.invalid("A JSON chapter ends before or at its start")
                    }
                }
                entries.append((entry.startTime, entry.title ?? ""))
            }
        case .ffmpeg:
            entries = try parseFFmpeg(value)
        case .podlove:
            let delegate = ChapterTimelineXMLReader()
            let parser = XMLParser(data: Data(value.utf8))
            parser.shouldProcessNamespaces = false
            parser.shouldResolveExternalEntities = false
            parser.delegate = delegate
            let parsed = parser.parse()
            if let failure = delegate.failure {
                throw ChapterPlaylistError.invalid(failure)
            }
            guard parsed else {
                throw ChapterPlaylistError.invalid("The Podlove XML could not be read: \(parser.parserError?.localizedDescription ?? "Invalid XML")")
            }
            entries = delegate.entries
        case .timestamps:
            entries = try parseTimestamps(value)
        }
        guard !entries.isEmpty else {
            throw ChapterPlaylistError.invalid("No chapters were found in \(chosen.title)")
        }
        guard entries.count <= maximumChapters else {
            throw ChapterPlaylistError.invalid("An episode can have up to 1,000 chapters")
        }
        let sorted = entries.enumerated().sorted { lhs, rhs in
            if lhs.element.0 != rhs.element.0 { return lhs.element.0 < rhs.element.0 }
            return lhs.offset < rhs.offset
        }.map { $0.element }
        return try sorted.enumerated().map { index, entry in
            let title = entry.1.trimmingCharacters(in: .whitespacesAndNewlines)
            return try make(trackID: trackID, title: title.isEmpty ? "Chapter \(index + 1)" : title, time: entry.0)
        }
    }

    public static func export(_ chapters: [Chapter], format: ChapterTimelineFormat, trackID: UUID, duration: TimeInterval) throws -> String {
        try validate(chapters, trackID: trackID, duration: duration)
        let sorted = ordered(chapters)
        guard !sorted.isEmpty else {
            throw ChapterPlaylistError.invalid("There are no chapters to export")
        }
        switch format {
        case .podcastJSON:
            let entries = sorted.enumerated().map { index, chapter in
                PodcastTimelineFile.Entry(
                    startTime: chapter.startTime,
                    endTime: index + 1 < sorted.count ? sorted[index + 1].startTime : duration,
                    title: chapter.title
                )
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(PodcastTimelineFile(version: "1.2.0", chapters: entries))
            guard let text = String(data: data, encoding: .utf8) else {
                throw ChapterPlaylistError.invalid("Could not encode the chapters")
            }
            return text + "\n"
        case .ffmpeg:
            var lines = [";FFMETADATA1"]
            for (index, chapter) in sorted.enumerated() {
                let end = index + 1 < sorted.count ? sorted[index + 1].startTime : duration
                guard end < 1_000_000_000 else {
                    throw ChapterPlaylistError.invalid("The episode is too long to export")
                }
                lines.append("[CHAPTER]")
                lines.append("TIMEBASE=1/1000")
                lines.append("START=\(Int64((chapter.startTime * 1_000).rounded()))")
                lines.append("END=\(Int64((end * 1_000).rounded()))")
                lines.append("title=" + escapeFFmpeg(chapter.title))
            }
            return lines.joined(separator: "\n") + "\n"
        case .podlove:
            guard sorted.allSatisfy({ $0.startTime < 1_000_000_000 }) else {
                throw ChapterPlaylistError.invalid("The episode is too long to export")
            }
            var lines = ["<?xml version=\"1.0\" encoding=\"UTF-8\"?>", "<psc:chapters version=\"1.2\" xmlns:psc=\"http://podlove.org/simple-chapters\">"]
            for chapter in sorted {
                lines.append("  <psc:chapter start=\"\(podloveTime(chapter.startTime))\" title=\"\(escapeXML(chapter.title))\"/>")
            }
            lines.append("</psc:chapters>")
            return lines.joined(separator: "\n") + "\n"
        case .timestamps:
            return sorted.map { chapter in
                let title = chapter.title.components(separatedBy: .newlines).joined(separator: " ")
                return "\(PracticeTime.format(chapter.startTime)) \(title)"
            }.joined(separator: "\n") + "\n"
        }
    }

    private static func clean(_ text: String) -> String {
        var value = text
        if value.hasPrefix("\u{FEFF}") { value.removeFirst() }
        return value.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func podloveTime(_ time: TimeInterval) -> String {
        let milliseconds = Int64((time * 1_000).rounded())
        return String(format: "%02lld:%02lld:%02lld.%03lld", milliseconds / 3_600_000, (milliseconds / 60_000) % 60, (milliseconds / 1_000) % 60, milliseconds % 1_000)
    }

    private static func escapeXML(_ text: String) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "'": result += "&apos;"
            case "\n": result += "&#10;"
            case "\r": result += "&#13;"
            case "\t": result += "&#9;"
            default:
                if scalar.value >= 32, scalar.value != 0xFFFE, scalar.value != 0xFFFF {
                    result.unicodeScalars.append(scalar)
                }
            }
        }
        return result
    }

    private static func escapeFFmpeg(_ text: String) -> String {
        var result = ""
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        for character in normalized {
            if character == "=" || character == ";" || character == "#" || character == "\\" || character == "\n" {
                result.append("\\")
            }
            result.append(character)
        }
        return result
    }

    private static func parseFFmpeg(_ text: String) throws -> [(TimeInterval, String)] {
        var lines: [String] = []
        var current = ""
        var escaped = false
        for character in text {
            if escaped {
                current.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
                current.append(character)
            } else if character == "\n" {
                lines.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        if escaped {
            throw ChapterPlaylistError.invalid("The FFmpeg metadata ends with an incomplete escape")
        }
        lines.append(current)
        guard lines.first == ";FFMETADATA1" else {
            throw ChapterPlaylistError.invalid("FFmpeg metadata must begin with ;FFMETADATA1")
        }

        var result: [(TimeInterval, String)] = []
        var chapter: [String: String]?
        func finish() throws {
            guard let values = chapter else { return }
            let base = (values["TIMEBASE"] ?? "1/1000").split(separator: "/", omittingEmptySubsequences: false)
            guard base.count == 2,
                  let numerator = Double(base[0]), let denominator = Double(base[1]),
                  numerator.isFinite, denominator.isFinite, numerator > 0, denominator > 0 else {
                throw ChapterPlaylistError.invalid("An FFmpeg chapter has an invalid TIMEBASE")
            }
            guard let startText = values["START"], let startValue = Double(startText), startValue.isFinite else {
                throw ChapterPlaylistError.invalid("An FFmpeg chapter is missing a valid START")
            }
            let start = startValue * numerator / denominator
            if let endText = values["END"] {
                guard let endValue = Double(endText), endValue.isFinite, endValue > startValue else {
                    throw ChapterPlaylistError.invalid("An FFmpeg chapter has an invalid END")
                }
            }
            result.append((start, values["title"] ?? ""))
            chapter = nil
        }

        for line in lines.dropFirst() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix(";") || trimmed.hasPrefix("#") { continue }
            if trimmed.hasPrefix("[") && trimmed.hasSuffix("]") {
                try finish()
                if trimmed == "[CHAPTER]" { chapter = [:] }
                continue
            }
            guard chapter != nil else { continue }
            var key = ""
            var value = ""
            var foundEquals = false
            var escaping = false
            for character in line {
                if escaping {
                    if foundEquals { value.append(character) } else { key.append(character) }
                    escaping = false
                } else if character == "\\" {
                    escaping = true
                } else if character == "=" && !foundEquals {
                    foundEquals = true
                } else if foundEquals {
                    value.append(character)
                } else {
                    key.append(character)
                }
            }
            guard foundEquals else {
                throw ChapterPlaylistError.invalid("Invalid FFmpeg metadata line: \(line)")
            }
            let normalized = ["TIMEBASE", "START", "END"].contains(key.uppercased()) ? key.uppercased() : key.lowercased()
            if chapter?[normalized] != nil {
                throw ChapterPlaylistError.invalid("An FFmpeg chapter repeats \(key)")
            }
            chapter?[normalized] = value
        }
        try finish()
        return result
    }

    private static func parseTimestamps(_ text: String) throws -> [(TimeInterval, String)] {
        let pattern = #"^(?:[-*]\s+)?(?:\[([^\]]+)\]|\(([^)]+)\)|([0-9]+(?::[0-9]+)*(?:[.,][0-9]+)?))(?:\s*[-–—|]?\s*)(.*)$"#
        let regex = try NSRegularExpression(pattern: pattern)
        var result: [(TimeInterval, String)] = []
        for (index, raw) in text.components(separatedBy: "\n").enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            guard let match = regex.firstMatch(in: line, range: range) else {
                throw ChapterPlaylistError.invalid("Line \(index + 1) does not begin with a timestamp")
            }
            func group(_ number: Int) -> String? {
                guard let range = Range(match.range(at: number), in: line) else { return nil }
                return String(line[range])
            }
            guard let timestamp = group(1) ?? group(2) ?? group(3),
                  let time = try? PracticeTime.parse(timestamp) else {
                throw ChapterPlaylistError.invalid("Line \(index + 1) has an invalid timestamp")
            }
            result.append((time, group(4) ?? ""))
        }
        return result
    }
}

private final class ChapterTimelineXMLReader: NSObject, XMLParserDelegate {
    var entries: [(TimeInterval, String)] = []
    var failure: String?
    private var groups = 0

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
        if local == "chapters" {
            groups += 1
            if groups > 1 {
                fail(parser, "This file contains several chapter lists. Import one episode's chapters at a time")
            }
        } else if local == "chapter" {
            guard groups > 0 else {
                fail(parser, "The XML chapter is not inside a Podlove chapters element")
                return
            }
            guard let start = attributeDict["start"], let time = try? PracticeTime.parse(start) else {
                fail(parser, "A Podlove chapter has a missing or invalid start time")
                return
            }
            entries.append((time, attributeDict["title"] ?? ""))
            if entries.count > ChapterTimelineEditor.maximumChapters {
                fail(parser, "An episode can have up to 1,000 chapters")
            }
        }
    }

    private func fail(_ parser: XMLParser, _ message: String) {
        if failure == nil { failure = message }
        parser.abortParsing()
    }
}

public struct ChapterTimelineDraft: Codable, Equatable, Sendable {
    public var chapters: [Chapter]
    public var baseline: [Chapter]

    public init(chapters: [Chapter], baseline: [Chapter]) {
        self.chapters = chapters
        self.baseline = baseline
    }
}

public struct ChapterTimelineVersion: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var date: Date
    public var chapters: [Chapter]

    public init(id: UUID = UUID(), date: Date = Date(), chapters: [Chapter]) {
        self.id = id
        self.date = date
        self.chapters = chapters
    }
}

public struct ChapterTimelineRecord: Codable, Equatable, Identifiable, Sendable {
    public var trackID: UUID
    public var applied: [Chapter]?
    public var draft: ChapterTimelineDraft?
    public var versions: [ChapterTimelineVersion] = []

    public var id: UUID { trackID }

    public init(trackID: UUID) {
        self.trackID = trackID
    }
}

public struct ChapterTimelineEditorState: StudyPersistedState {
    public var records: [ChapterTimelineRecord] = []
    public var selectedTrackID: UUID?
    public var exportFormat: ChapterTimelineFormat = .podcastJSON
    public var previewPlaylistID: UUID?

    public init() {}

    public func record(for trackID: UUID) -> ChapterTimelineRecord {
        records.first { $0.trackID == trackID } ?? ChapterTimelineRecord(trackID: trackID)
    }

    public mutating func set(_ record: ChapterTimelineRecord) {
        if let index = records.firstIndex(where: { $0.trackID == record.trackID }) {
            records[index] = record
        } else {
            records.append(record)
        }
    }

    public func validate() throws {
        var ids = Set<UUID>()
        for record in records {
            guard ids.insert(record.trackID).inserted else {
                throw ChapterPlaylistError.invalid("The saved chapter timelines contain duplicate episodes")
            }
            let groups = [record.applied ?? [], record.draft?.chapters ?? [], record.draft?.baseline ?? []] + record.versions.map { $0.chapters }
            for group in groups {
                guard group.allSatisfy({ $0.trackID == record.trackID && $0.startTime.isFinite && $0.startTime >= 0 }) else {
                    throw ChapterPlaylistError.invalid("A saved chapter timeline contains invalid chapters")
                }
            }
        }
    }
}
