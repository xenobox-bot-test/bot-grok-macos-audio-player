import Foundation

public struct MiniPlayerTranscriptEpisodeSession: Equatable, Sendable {
    public private(set) var trackID: UUID?
    public private(set) var isInitialized: Bool

    public init() {
        trackID = nil
        isInitialized = false
    }

    public mutating func update(trackID newID: UUID?) -> Bool {
        guard isInitialized else {
            trackID = newID
            isInitialized = true
            return false
        }
        guard trackID != newID else { return false }
        trackID = newID
        return true
    }
}

public enum MiniPlayerTranscriptExportFormat: String, Codable, CaseIterable, Equatable, Sendable, Identifiable {
    case markdown
    case plainText
    case webVTT

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .markdown: return "Markdown"
        case .plainText: return "Plain Text"
        case .webVTT: return "WebVTT Subtitles"
        }
    }

    public var fileExtension: String {
        switch self {
        case .markdown: return "md"
        case .plainText: return "txt"
        case .webVTT: return "vtt"
        }
    }
}

public enum MiniPlayerTranscriptExportScope: String, Codable, CaseIterable, Equatable, Sendable, Identifiable {
    case visible
    case entireTranscript

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .visible: return "Visible Lines"
        case .entireTranscript: return "Entire Transcript"
        }
    }
}

public struct MiniPlayerTranscriptExportPreferences: Codable, Equatable, Sendable {
    public var format: MiniPlayerTranscriptExportFormat
    public var scope: MiniPlayerTranscriptExportScope
    public var appliesTimingOffset: Bool
    public var lastDirectoryPath: String?

    public init(
        format: MiniPlayerTranscriptExportFormat = .markdown,
        scope: MiniPlayerTranscriptExportScope = .visible,
        appliesTimingOffset: Bool = false,
        lastDirectoryPath: String? = nil
    ) {
        self.format = format
        self.scope = scope
        self.appliesTimingOffset = appliesTimingOffset
        self.lastDirectoryPath = lastDirectoryPath
    }
}

public enum MiniPlayerTranscriptExportError: Error, Equatable, LocalizedError {
    case noTrack
    case noLines
    case missingCue
    case invalidTiming
    case invalidDestination
    case wrongExtension(String)
    case protectedFile
    case episodeChanged

    public var errorDescription: String? {
        switch self {
        case .noTrack: return MiniPlayerTranscriptText.noTrack
        case .noLines: return "No transcript lines are available to export"
        case .missingCue: return "The transcript changed before it could be exported. Try exporting again"
        case .invalidTiming: return "The transcript contains a line with invalid timing"
        case .invalidDestination: return "Choose a local file as the export destination"
        case .wrongExtension(let expected): return "Use a file name ending in .\(expected)"
        case .protectedFile: return "Choose another file to keep the original audio and transcript unchanged"
        case .episodeChanged: return "The episode changed, so the transcript was not exported"
        }
    }
}

public struct MiniPlayerTranscriptExportDocument: Equatable, Sendable {
    public let trackID: UUID
    public let format: MiniPlayerTranscriptExportFormat
    public let fileName: String
    public let content: String
    public let lineCount: Int

    public init(trackID: UUID, format: MiniPlayerTranscriptExportFormat, fileName: String, content: String, lineCount: Int) {
        self.trackID = trackID
        self.format = format
        self.fileName = fileName
        self.content = content
        self.lineCount = lineCount
    }
}

public enum MiniPlayerTranscriptExport {
    public static func fileName(
        episodeTitle: String,
        format: MiniPlayerTranscriptExportFormat,
        filter: MiniPlayerTranscriptSavedFilter,
        search: String
    ) -> String {
        var slug = ""
        var pendingSeparator = false
        for character in episodeTitle.lowercased() {
            if character.isLetter || character.isNumber {
                let addition = (pendingSeparator && !slug.isEmpty ? "-" : "") + String(character)
                if slug.utf8.count + addition.utf8.count > 100 { break }
                slug += addition
                pendingSeparator = false
            } else {
                pendingSeparator = true
            }
        }
        var parts = [slug.isEmpty ? "episode" : slug, "transcript"]
        switch filter {
        case .all: break
        case .saved: parts.append("saved")
        case .bookmarked: parts.append("bookmarked")
        case .inJournal: parts.append("journal")
        }
        if !TranscriptSearch.normalized(search).isEmpty {
            parts.append("search")
        }
        return parts.joined(separator: "-") + "." + format.fileExtension
    }

    public static func milliseconds(_ time: TimeInterval) throws -> Int {
        guard time.isFinite, time >= 0, time <= 359_999_999 else {
            throw MiniPlayerTranscriptExportError.invalidTiming
        }
        return Int((time * 1000).rounded())
    }

    public static func webVTTTimestamp(_ time: TimeInterval) throws -> String {
        let total = try milliseconds(time)
        let hours = total / 3_600_000
        let minutes = (total / 60_000) % 60
        let seconds = (total / 1000) % 60
        let millis = total % 1000
        return String(format: "%02d:%02d:%02d.%03d", hours, minutes, seconds, millis)
    }

    public static func markdownEscaped(_ text: String) -> String {
        let backslash = Character("\u{5C}")
        let special: Set<Character> = [backslash, "*", "_", Character("\u{60}"), "[", "]", "<", ">", "#", "|", "~"]
        var result = ""
        for character in MiniPlayerTranscriptList.singleLine(text) {
            if special.contains(character) {
                result.append(backslash)
            }
            result.append(character)
        }
        return result
    }

    public static func webVTTEscaped(_ text: String) -> String {
        MiniPlayerTranscriptList.singleLine(text)
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    public static func document(
        trackID: UUID,
        episodeTitle: String,
        rows: [MiniPlayerTranscriptRow],
        cues: [TranscriptCue],
        format: MiniPlayerTranscriptExportFormat,
        filter: MiniPlayerTranscriptSavedFilter,
        search: String,
        timingOffset: TimeInterval = 0,
        bookmarkedCueIDs: Set<Int> = [],
        journalCueIDs: Set<Int> = []
    ) throws -> MiniPlayerTranscriptExportDocument {
        guard !rows.isEmpty else { throw MiniPlayerTranscriptExportError.noLines }
        guard timingOffset.isFinite else { throw MiniPlayerTranscriptExportError.invalidTiming }
        var cuesByID: [Int: TranscriptCue] = [:]
        for cue in cues {
            cuesByID[cue.id] = cue
        }
        var selected: [TranscriptCue] = []
        for row in rows {
            guard let cue = cuesByID[row.cueID] else { throw MiniPlayerTranscriptExportError.missingCue }
            guard cue.startTime.isFinite, cue.endTime.isFinite, cue.startTime >= 0, cue.endTime > cue.startTime else {
                throw MiniPlayerTranscriptExportError.invalidTiming
            }
            _ = try milliseconds(cue.endTime)
            let text = MiniPlayerTranscriptList.singleLine(cue.text)
            guard !text.isEmpty else { continue }
            let adjustedEnd = cue.endTime - timingOffset
            if adjustedEnd <= 0 { continue }
            let adjustedStart = max(0, cue.startTime - timingOffset)
            _ = try milliseconds(adjustedEnd)
            selected.append(TranscriptCue(id: cue.id, startTime: adjustedStart, endTime: adjustedEnd, text: text))
        }
        guard !selected.isEmpty else { throw MiniPlayerTranscriptExportError.noLines }
        let cleanTitle = MiniPlayerTranscriptList.singleLine(episodeTitle)
        let title = cleanTitle.isEmpty ? "Episode" : cleanTitle
        let cleanSearch = MiniPlayerTranscriptList.singleLine(search)
        var selection: [String] = []
        if filter != .all {
            selection.append("Filter: \(filter.title)")
        }
        if !TranscriptSearch.normalized(cleanSearch).isEmpty {
            selection.append("Search: \(cleanSearch)")
        }
        var blocks: [String] = []
        switch format {
        case .markdown:
            blocks.append("# \(markdownEscaped(title))")
            if !selection.isEmpty {
                blocks.append(markdownEscaped(selection.joined(separator: ", ")))
            }
            let lines = selected.map { cue -> String in
                var labels: [String] = []
                if bookmarkedCueIDs.contains(cue.id) { labels.append("Bookmarked") }
                if journalCueIDs.contains(cue.id) { labels.append("In Journal") }
                let suffix = labels.isEmpty ? "" : " (\(labels.joined(separator: ", ")))"
                return "- **\(MiniPlayerTimeText.clock(cue.startTime))** \(markdownEscaped(cue.text))\(suffix)"
            }
            blocks.append(lines.joined(separator: "\n"))
        case .plainText:
            blocks.append(title)
            if !selection.isEmpty {
                blocks.append(selection.joined(separator: ", "))
            }
            blocks.append(selected.map { "[\(MiniPlayerTimeText.clock($0.startTime))] \($0.text)" }.joined(separator: "\n"))
        case .webVTT:
            blocks.append("WEBVTT")
            for (index, cue) in selected.enumerated() {
                let start = try milliseconds(cue.startTime)
                let end = max(start + 1, try milliseconds(cue.endTime))
                let startText = try webVTTTimestamp(TimeInterval(start) / 1000)
                let endText = try webVTTTimestamp(TimeInterval(end) / 1000)
                blocks.append("\(index + 1)\n\(startText) --> \(endText)\n\(webVTTEscaped(cue.text))")
            }
        }
        return MiniPlayerTranscriptExportDocument(
            trackID: trackID,
            format: format,
            fileName: fileName(episodeTitle: title, format: format, filter: filter, search: search),
            content: blocks.joined(separator: "\n\n") + "\n",
            lineCount: selected.count
        )
    }

    public static func validateDestination(
        _ url: URL,
        format: MiniPlayerTranscriptExportFormat,
        protectedURLs: [URL]
    ) throws {
        guard url.isFileURL, !url.lastPathComponent.isEmpty else {
            throw MiniPlayerTranscriptExportError.invalidDestination
        }
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
            throw MiniPlayerTranscriptExportError.invalidDestination
        }
        guard url.pathExtension.lowercased() == format.fileExtension else {
            throw MiniPlayerTranscriptExportError.wrongExtension(format.fileExtension)
        }
        let destination = url.standardizedFileURL.resolvingSymlinksInPath().path
        for protected in protectedURLs {
            if protected.standardizedFileURL.resolvingSymlinksInPath().path == destination {
                throw MiniPlayerTranscriptExportError.protectedFile
            }
        }
    }

    public static func write(_ document: MiniPlayerTranscriptExportDocument, to url: URL) throws {
        try Data(document.content.utf8).write(to: url, options: .atomic)
    }
}
