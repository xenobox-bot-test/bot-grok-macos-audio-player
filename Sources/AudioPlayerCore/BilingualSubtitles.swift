import Foundation

public enum BilingualDisplayMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case both
    case original
    case translation

    public var id: String { rawValue }
}

public enum BilingualPlaybackMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case continuous
    case pauseAfterLine
    case untranslatedOnly

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .continuous: return "Play Entire Episode"
        case .pauseAfterLine: return "Pause After Each Line"
        case .untranslatedOnly: return "Play Untranslated Lines Only"
        }
    }
}

public enum BilingualExportFormat: String, CaseIterable, Identifiable, Sendable {
    case srt
    case vtt
    case json

    public var id: String { rawValue }
}

public struct BilingualSubtitleLine: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var start: TimeInterval
    public var end: TimeInterval
    public var original: String
    public var translation: String
    public var reviewed: Bool

    public init(id: UUID = UUID(), start: TimeInterval, end: TimeInterval, original: String,
                translation: String = "", reviewed: Bool = false) {
        self.id = id
        self.start = start
        self.end = end
        self.original = original
        self.translation = translation
        self.reviewed = reviewed
    }
}

public struct BilingualSubtitleDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var originalLanguage: String
    public var translationLanguage: String
    public var lines: [BilingualSubtitleLine]

    public init(originalLanguage: String, translationLanguage: String, lines: [BilingualSubtitleLine]) {
        self.format = "audio-player-bilingual-subtitles"
        self.version = 1
        self.originalLanguage = originalLanguage
        self.translationLanguage = translationLanguage
        self.lines = lines
    }
}

public struct BilingualSubtitleProject: AudioProject {
    public static let kindName = "bilingual subtitles"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var originalLanguage = "English"
    public var translationLanguage = "Spanish"
    public var lines: [BilingualSubtitleLine] = []
    public var display = BilingualDisplayMode.both
    public var mode = BilingualPlaybackMode.continuous
    public var position: TimeInterval = 0
    public var finished = false
    public var focusedID: UUID?
    public var repetitions = 1
    public var completedRepetitions = 0
    public var pausedAfterID: UUID?

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public var currentLine: BilingualSubtitleLine? {
        lines.first { position >= $0.start && position < $0.end }
    }

    public var translatedCount: Int {
        lines.filter { !$0.translation.isEmpty }.count
    }

    public var reviewedCount: Int {
        lines.filter(\.reviewed).count
    }

    public var displayedText: [String] {
        guard let line = currentLine else { return [] }
        switch display {
        case .original:
            return [line.original]
        case .translation:
            return [line.translation.isEmpty ? line.original : line.translation]
        case .both:
            return line.translation.isEmpty ? [line.original] : [line.original, line.translation]
        }
    }

    public func validate() throws {
        try audio.validate()
        for language in [originalLanguage, translationLanguage] {
            guard try AudioToolText.name(language, label: "language", limit: 60) == language else {
                throw AudioToolError.invalid("Remove surrounding whitespace from language names")
            }
        }
        guard originalLanguage.caseInsensitiveCompare(translationLanguage) != .orderedSame else {
            throw AudioToolError.invalid("Choose two different languages")
        }
        guard lines.count <= 2000, Set(lines.map(\.id)).count == lines.count else {
            throw AudioToolError.invalid("An episode can contain up to 2000 subtitle lines with unique identifiers")
        }
        for (index, line) in lines.enumerated() {
            guard AudioToolText.validTime(line.start), AudioToolText.validTime(line.end),
                  line.start >= audio.start, line.end <= audio.end, line.end - line.start >= 0.1 else {
                throw AudioToolError.invalid("Each subtitle must be inside the episode and last at least 0.1 seconds")
            }
            guard try AudioToolText.name(line.original, label: "original subtitle", limit: 2000) == line.original,
                  line.translation == AudioToolText.clean(line.translation),
                  line.translation.count <= 2000 else {
                throw AudioToolError.invalid("Subtitle text must contain up to 2000 characters without surrounding whitespace")
            }
            if line.reviewed && line.translation.isEmpty {
                throw AudioToolError.invalid("Add a translation before marking the subtitle as reviewed")
            }
            if index > 0 && lines[index - 1].end > line.start {
                throw AudioToolError.invalid("Subtitle lines must be in time order and cannot overlap")
            }
        }
        guard position.isFinite, position >= audio.start, position <= audio.end else {
            throw AudioToolError.invalid("The saved position is outside the episode")
        }
        guard (1...10).contains(repetitions), completedRepetitions >= 0,
              completedRepetitions <= repetitions else {
            throw AudioToolError.invalid("Choose between 1 and 10 repetitions")
        }
        if let focusedID {
            guard let line = lines.first(where: { $0.id == focusedID }),
                  position >= line.start, position <= line.end else {
                throw AudioToolError.invalid("The selected subtitle does not match the saved position")
            }
        }
        if let pausedAfterID, !lines.contains(where: { $0.id == pausedAfterID }) {
            throw AudioToolError.invalid("The paused subtitle no longer exists")
        }
        if finished && position != audio.end && focusedID == nil {
            throw AudioToolError.invalid("The finished subtitle project has an invalid position")
        }
    }

    private mutating func change(_ body: (inout BilingualSubtitleProject) throws -> Void) throws {
        var next = self
        try body(&next)
        next.lines.sort { $0.start < $1.start }
        try next.validate()
        self = next
    }

    private mutating func clearFocus() {
        focusedID = nil
        repetitions = 1
        completedRepetitions = 0
    }

    private static func normalized(_ line: BilingualSubtitleLine) -> BilingualSubtitleLine {
        var value = line
        value.original = AudioToolText.clean(value.original)
        value.translation = AudioToolText.clean(value.translation)
        if value.translation.isEmpty { value.reviewed = false }
        return value
    }

    public mutating func setLanguages(original: String, translation: String) throws {
        let first = try AudioToolText.name(original, label: "original language", limit: 60)
        let second = try AudioToolText.name(translation, label: "translation language", limit: 60)
        try change { next in
            next.originalLanguage = first
            next.translationLanguage = second
        }
    }

    public mutating func save(_ line: BilingualSubtitleLine) throws {
        var value = Self.normalized(line)
        if let old = lines.first(where: { $0.id == value.id }),
           old.original != value.original || old.translation != value.translation ||
            old.start != value.start || old.end != value.end {
            value.reviewed = false
        } else if line.reviewed && value.translation.isEmpty {
            throw AudioToolError.invalid("Add a translation before marking the subtitle as reviewed")
        }
        let saved = value
        try change { next in
            if let index = next.lines.firstIndex(where: { $0.id == saved.id }) {
                next.lines[index] = saved
            } else {
                next.lines.append(saved)
            }
            if next.focusedID == saved.id {
                next.clearFocus()
                next.finished = false
            }
        }
    }

    public mutating func remove(_ id: UUID) throws {
        try change { next in
            guard next.lines.contains(where: { $0.id == id }) else {
                throw AudioToolError.invalid("This subtitle line no longer exists")
            }
            next.lines.removeAll { $0.id == id }
            if next.focusedID == id {
                next.clearFocus()
                next.finished = false
            }
            if next.pausedAfterID == id { next.pausedAfterID = nil }
        }
    }

    public mutating func setReviewed(_ id: UUID, reviewed: Bool) throws {
        try change { next in
            guard let index = next.lines.firstIndex(where: { $0.id == id }) else {
                throw AudioToolError.invalid("This subtitle line no longer exists")
            }
            next.lines[index].reviewed = reviewed
        }
    }

    public mutating func split(_ id: UUID, at time: TimeInterval) throws {
        try change { next in
            guard let index = next.lines.firstIndex(where: { $0.id == id }) else {
                throw AudioToolError.invalid("This subtitle line no longer exists")
            }
            let line = next.lines[index]
            guard time.isFinite, time - line.start >= 0.1, line.end - time >= 0.1 else {
                throw AudioToolError.invalid("Split at least 0.1 seconds inside the subtitle line")
            }
            let words = line.original.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard words.count >= 2 else {
                throw AudioToolError.invalid("Only a subtitle with at least two words can be split")
            }
            let fraction = (time - line.start) / (line.end - line.start)
            let count = min(words.count - 1, max(1, Int((Double(words.count) * fraction).rounded())))
            let translated = line.translation.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            var firstTranslation = line.translation
            var secondTranslation = ""
            if translated.count >= 2 {
                let translatedCount = min(translated.count - 1,
                                          max(1, Int((Double(translated.count) * fraction).rounded())))
                firstTranslation = translated.prefix(translatedCount).joined(separator: " ")
                secondTranslation = translated.dropFirst(translatedCount).joined(separator: " ")
            }
            let first = BilingualSubtitleLine(id: line.id, start: line.start, end: time,
                                              original: words.prefix(count).joined(separator: " "),
                                              translation: firstTranslation)
            let second = BilingualSubtitleLine(start: time, end: line.end,
                                               original: words.dropFirst(count).joined(separator: " "),
                                               translation: secondTranslation)
            next.lines.replaceSubrange(index...index, with: [first, second])
            if next.pausedAfterID == id {
                next.pausedAfterID = nil
            }
            if next.focusedID == id {
                next.clearFocus()
                next.finished = false
            }
        }
    }

    public mutating func mergeWithNext(_ id: UUID) throws {
        try change { next in
            guard let index = next.lines.firstIndex(where: { $0.id == id }), index + 1 < next.lines.count else {
                throw AudioToolError.invalid("There is no following subtitle line to merge")
            }
            let first = next.lines[index]
            let second = next.lines[index + 1]
            let translation = [first.translation, second.translation].filter { !$0.isEmpty }.joined(separator: " ")
            let merged = BilingualSubtitleLine(id: first.id, start: first.start, end: second.end,
                                               original: first.original + " " + second.original,
                                               translation: translation)
            next.lines.replaceSubrange(index...(index + 1), with: [merged])
            if next.focusedID == first.id || next.focusedID == second.id {
                next.clearFocus()
                next.finished = false
            }
            if next.pausedAfterID == first.id || next.pausedAfterID == second.id {
                next.pausedAfterID = nil
            }
        }
    }

    public mutating func shift(by offset: TimeInterval) throws {
        guard offset.isFinite else {
            throw AudioToolError.invalid("Enter a valid time offset")
        }
        try change { next in
            for index in next.lines.indices {
                next.lines[index].start += offset
                next.lines[index].end += offset
            }
            next.clearFocus()
            next.pausedAfterID = nil
            next.finished = false
        }
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            if removeOutOfRange {
                next.lines.removeAll { $0.end > track.duration }
            }
            next.clearFocus()
            next.position = 0
            next.finished = false
            next.pausedAfterID = nil
        }
    }

    public mutating func setMode(_ value: BilingualPlaybackMode) {
        mode = value
        clearFocus()
        pausedAfterID = nil
        if finished && position < audio.end { finished = false }
    }

    public mutating func focus(_ id: UUID, repetitions: Int = 1) throws {
        guard let line = lines.first(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This subtitle line no longer exists")
        }
        guard (1...10).contains(repetitions) else {
            throw AudioToolError.invalid("Choose between 1 and 10 repetitions")
        }
        focusedID = id
        self.repetitions = repetitions
        completedRepetitions = 0
        position = line.start
        finished = false
        pausedAfterID = nil
    }

    public mutating func restart() {
        clearFocus()
        position = audio.start
        finished = false
        pausedAfterID = nil
    }

    private func nextUntranslated(from time: TimeInterval) -> BilingualSubtitleLine? {
        lines.first { $0.translation.isEmpty && $0.end - time >= 0.001 && ($0.start >= time || time < $0.end) }
    }

    public mutating func preparePlayback() throws {
        pausedAfterID = nil
        if let focusedID {
            guard let line = lines.first(where: { $0.id == focusedID }) else {
                throw AudioToolError.invalid("This subtitle line no longer exists")
            }
            if finished || position >= line.end - 0.001 {
                position = line.start
                completedRepetitions = 0
            }
            finished = false
            return
        }
        if finished || position >= audio.end - 0.001 {
            position = audio.start
            finished = false
        }
        if mode == .untranslatedOnly {
            guard let line = nextUntranslated(from: position) ?? lines.first(where: { $0.translation.isEmpty }) else {
                throw AudioToolError.invalid("There are no untranslated subtitle lines")
            }
            if position < line.start || position >= line.end {
                position = line.start
            }
        }
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        if let focusedID {
            guard let line = lines.first(where: { $0.id == focusedID }) else {
                throw AudioToolError.invalid("This subtitle line no longer exists")
            }
            var segment = audio
            segment.start = line.start
            segment.end = line.end
            return AudioProjectCursor(segment: segment, position: position)
        }
        var segment = audio
        switch mode {
        case .continuous:
            break
        case .pauseAfterLine:
            if let line = lines.first(where: { $0.end > position + 0.001 }) {
                segment.end = line.end
            }
        case .untranslatedOnly:
            guard let line = currentLine, line.translation.isEmpty else {
                if finished { return AudioProjectCursor(segment: audio, position: position) }
                if let next = nextUntranslated(from: position) {
                    segment.start = next.start
                    segment.end = next.end
                    return AudioProjectCursor(segment: segment, position: max(position, next.start))
                }
                return AudioProjectCursor(segment: audio, position: position)
            }
            segment.start = line.start
            segment.end = line.end
        }
        return AudioProjectCursor(segment: segment, position: position)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        guard position.isFinite else { return }
        self.position = min(audio.end, max(audio.start, position))
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        if let focusedID {
            guard let line = lines.first(where: { $0.id == focusedID }) else {
                throw AudioToolError.invalid("This subtitle line no longer exists")
            }
            completedRepetitions += 1
            if completedRepetitions < repetitions {
                position = line.start
                return .continuePlaying
            }
            position = line.end
            finished = true
            return .stop("Finished playing the subtitle line")
        }
        if mode == .untranslatedOnly {
            if let next = lines.first(where: { $0.translation.isEmpty && $0.start >= position - 0.001 }) {
                position = next.start
                return .continuePlaying
            }
            position = audio.end
            finished = true
            return .stop("Finished the untranslated subtitle lines")
        }
        if position >= audio.end - 0.001 {
            position = audio.end
            finished = true
            return .stop("Finished the episode")
        }
        if mode == .pauseAfterLine,
           let line = lines.last(where: { abs($0.end - position) <= 0.001 }) {
            pausedAfterID = line.id
            return .stop("Paused after a subtitle line")
        }
        return .continuePlaying
    }

    public mutating func seekPlayback(to position: TimeInterval) throws {
        guard position.isFinite, position >= audio.start, position < audio.end else {
            throw AudioToolError.invalid("Choose a position inside the episode")
        }
        self.position = position
        finished = false
        pausedAfterID = nil
        if let focusedID, let line = lines.first(where: { $0.id == focusedID }),
           position < line.start || position >= line.end {
            clearFocus()
        }
        if focusedID == nil && mode == .untranslatedOnly {
            if let line = nextUntranslated(from: position) {
                self.position = max(position, line.start)
            } else {
                self.position = audio.end
                finished = true
            }
        }
    }

    public func playbackBoundaryChanged(from segment: AudioToolSegment) -> AudioProjectSeekAction {
        if finished { return .stop }
        guard let cursor = try? playbackCursor() else { return .stop }
        if cursor.segment != segment || position < segment.start || position >= segment.end {
            return .restart
        }
        return .keep
    }

    public static func parseSubtitles(_ data: Data, format: TranscriptFormat) throws -> [TranscriptCue] {
        guard let text = String(data: data, encoding: .utf8) else {
            throw AudioToolError.invalid("The subtitle file must use UTF-8")
        }
        let cleaned = text.replacingOccurrences(of: "\u{FEFF}", with: "")
        if format == .webVTT && !cleaned.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("WEBVTT") {
            throw AudioToolError.invalid("The WebVTT file must begin with WEBVTT")
        }
        let cues = TranscriptParser.parse(cleaned, format: format)
        guard !cues.isEmpty else {
            throw AudioToolError.invalid("The file does not contain any readable subtitles")
        }
        return cues
    }

    public mutating func importOriginal(_ data: Data, format: TranscriptFormat) throws {
        let cues = try Self.parseSubtitles(data, format: format)
        try change { next in
            next.lines = cues.map {
                BilingualSubtitleLine(start: $0.startTime, end: $0.endTime,
                                      original: AudioToolText.clean($0.text))
            }
            next.clearFocus()
            next.pausedAfterID = nil
            next.finished = false
        }
    }

    @discardableResult
    public mutating func importTranslation(_ data: Data, format: TranscriptFormat, overwrite: Bool) throws -> Int {
        let cues = try Self.parseSubtitles(data, format: format)
        guard !lines.isEmpty else {
            throw AudioToolError.invalid("Add or import original subtitles before importing a translation")
        }
        var assigned: [Int: [String]] = [:]
        for cue in cues {
            var best: Int?
            var bestOverlap = 0.0
            for (index, line) in lines.enumerated() {
                let overlap = min(line.end, cue.endTime) - max(line.start, cue.startTime)
                if overlap > bestOverlap {
                    best = index
                    bestOverlap = overlap
                }
            }
            if let best {
                assigned[best, default: []].append(cue.text)
            }
        }
        var changed = 0
        try change { next in
            for index in next.lines.indices {
                guard let parts = assigned[index] else { continue }
                if !overwrite && !next.lines[index].translation.isEmpty { continue }
                let translation = AudioToolText.clean(parts.joined(separator: " "))
                if next.lines[index].translation != translation {
                    next.lines[index].translation = translation
                    next.lines[index].reviewed = false
                    changed += 1
                }
            }
            guard !assigned.isEmpty else {
                throw AudioToolError.invalid("None of the translated subtitles overlap the original subtitles")
            }
        }
        return changed
    }

    public mutating func importDocument(_ data: Data) throws {
        let document: BilingualSubtitleDocument
        do {
            document = try JSONDecoder().decode(BilingualSubtitleDocument.self, from: data)
        } catch {
            throw AudioToolError.invalid("This file is not a valid bilingual subtitles document")
        }
        guard document.format == "audio-player-bilingual-subtitles", document.version == 1 else {
            throw AudioToolError.invalid("This bilingual subtitles format or version is not supported")
        }
        try change { next in
            next.originalLanguage = AudioToolText.clean(document.originalLanguage)
            next.translationLanguage = AudioToolText.clean(document.translationLanguage)
            next.lines = document.lines.map {
                var line = Self.normalized($0)
                line.id = UUID()
                return line
            }
            next.clearFocus()
            next.pausedAfterID = nil
            next.finished = false
        }
    }

    private static func timestamp(_ time: TimeInterval, format: BilingualExportFormat) -> String {
        let milliseconds = Int((max(0, time) * 1000).rounded())
        let hours = milliseconds / 3_600_000
        let minutes = (milliseconds / 60_000) % 60
        let seconds = (milliseconds / 1000) % 60
        let fraction = milliseconds % 1000
        let clock = String(format: "%02d:%02d:%02d", hours, minutes, seconds)
        return clock + (format == .srt ? "," : ".") + String(format: "%03d", fraction)
    }

    private static func subtitleText(_ text: String, format: BilingualExportFormat) -> String {
        var value = text.components(separatedBy: .newlines)
            .map { AudioToolText.clean($0) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        if format == .vtt {
            value = value.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
        } else if format == .srt {
            var result = ""
            var index = value.startIndex
            while index < value.endIndex {
                let character = value[index]
                if character == "<" {
                    result += "&lt;"
                } else if character == "&",
                          let semicolon = value[index...].firstIndex(of: ";"),
                          value.distance(from: index, to: semicolon) <= 10 {
                    result += "&amp;"
                } else {
                    result.append(character)
                }
                index = value.index(after: index)
            }
            value = result
        }
        return value
    }

    public func exportData(_ format: BilingualExportFormat, display selected: BilingualDisplayMode? = nil) throws -> Data {
        try validate()
        if format == .json {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            return try encoder.encode(BilingualSubtitleDocument(originalLanguage: originalLanguage,
                                                                translationLanguage: translationLanguage,
                                                                lines: lines))
        }
        guard !lines.isEmpty else {
            throw AudioToolError.invalid("Add subtitle lines before exporting")
        }
        let chosen = selected ?? display
        var blocks: [String] = format == .vtt ? ["WEBVTT"] : []
        var number = 0
        for line in lines {
            var body: [String] = []
            if chosen != .translation { body.append(line.original) }
            if chosen != .original && !line.translation.isEmpty { body.append(line.translation) }
            if body.isEmpty { continue }
            number += 1
            let timing = Self.timestamp(line.start, format: format) + " --> " + Self.timestamp(line.end, format: format)
            let text = body.map { Self.subtitleText($0, format: format) }.joined(separator: "\n")
            blocks.append("\(number)\n\(timing)\n\(text)")
        }
        guard number > 0 else {
            throw AudioToolError.invalid("There are no translated subtitles to export")
        }
        return Data((blocks.joined(separator: "\n\n") + "\n").utf8)
    }
}
