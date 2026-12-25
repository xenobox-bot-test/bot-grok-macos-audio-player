import Foundation

public struct TranscriptCue: Identifiable, Equatable, Hashable, Sendable {
    public let id: Int
    public let startTime: TimeInterval
    public let endTime: TimeInterval
    public let text: String

    public init(id: Int, startTime: TimeInterval, endTime: TimeInterval, text: String) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.text = text
    }

    public func contains(_ time: TimeInterval) -> Bool {
        time >= startTime && time < endTime
    }
}

public enum TranscriptFormat: String, Equatable, Sendable, CaseIterable {
    case subRip
    case webVTT

    public static func format(forFileExtension fileExtension: String) -> TranscriptFormat? {
        switch fileExtension.lowercased() {
        case "srt": return .subRip
        case "vtt": return .webVTT
        default: return nil
        }
    }
}

public enum TranscriptParser {
    public static func parse(_ rawText: String, format: TranscriptFormat) -> [TranscriptCue] {
        let normalized = rawText
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let blocks = normalized.components(separatedBy: "\n\n")
        var parsed: [(start: TimeInterval, end: TimeInterval, text: String)] = []
        for block in blocks {
            let lines = block.components(separatedBy: "\n")
            guard let timingIndex = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            if format == .webVTT, isWebVTTNonCueBlock(lines) { continue }
            guard let timing = parseTimingLine(lines[timingIndex], format: format) else { continue }
            let body = lines[(timingIndex + 1)...]
                .map { cleanedCueText($0) }
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
            guard !body.isEmpty, timing.end > timing.start else { continue }
            parsed.append((timing.start, timing.end, body))
        }
        let ordered = parsed.enumerated().sorted { lhs, rhs in
            if lhs.element.start != rhs.element.start { return lhs.element.start < rhs.element.start }
            return lhs.offset < rhs.offset
        }
        return ordered.enumerated().map { index, item in
            TranscriptCue(id: index, startTime: item.element.start, endTime: item.element.end, text: item.element.text)
        }
    }

    static func isWebVTTNonCueBlock(_ lines: [String]) -> Bool {
        guard let first = lines.first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return true }
        let head = first.trimmingCharacters(in: .whitespaces)
        if head.hasPrefix("WEBVTT") { return true }
        for keyword in ["NOTE", "STYLE", "REGION"] where head == keyword || head.hasPrefix(keyword + " ") || head.hasPrefix(keyword + "\t") {
            return true
        }
        return false
    }

    static func parseTimingLine(_ line: String, format: TranscriptFormat) -> (start: TimeInterval, end: TimeInterval)? {
        let parts = line.components(separatedBy: "-->")
        guard parts.count == 2 else { return nil }
        guard let start = parseTimestamp(parts[0].trimmingCharacters(in: .whitespaces), format: format) else { return nil }
        let endToken = parts[1].trimmingCharacters(in: .whitespaces)
            .split(whereSeparator: { $0 == " " || $0 == "\t" })
            .first
            .map(String.init) ?? ""
        guard let end = parseTimestamp(endToken, format: format) else { return nil }
        return (start, end)
    }

    public static func parseTimestamp(_ token: String, format: TranscriptFormat) -> TimeInterval? {
        guard !token.isEmpty else { return nil }
        let separator: Character = token.contains(",") ? "," : "."
        if format == .webVTT, separator == "," { return nil }
        let pieces = token.split(separator: separator, omittingEmptySubsequences: false)
        guard pieces.count == 2 else { return nil }
        let fractionText = pieces[1]
        guard fractionText.count == 3, fractionText.allSatisfy(\.isNumber), let millis = Int(fractionText) else { return nil }
        let clock = pieces[0].split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard clock.count == 2 || clock.count == 3 else { return nil }
        if format == .subRip, clock.count != 3 { return nil }
        guard clock.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
        let values = clock.compactMap { Int($0) }
        guard values.count == clock.count else { return nil }
        let hours: Int
        let minutes: Int
        let seconds: Int
        if values.count == 3 {
            hours = values[0]
            minutes = values[1]
            seconds = values[2]
        } else {
            hours = 0
            minutes = values[0]
            seconds = values[1]
        }
        guard minutes < 60 || values.count == 2, seconds < 60 else { return nil }
        if values.count == 3, minutes >= 60 { return nil }
        return TimeInterval(hours * 3600 + minutes * 60 + seconds) + TimeInterval(millis) / 1000
    }

    static func cleanedCueText(_ line: String) -> String {
        var text = line
        if let voice = voiceSpeaker(in: text) {
            text = voice.remainder
            text = stripTags(text)
            text = decodeEntities(text)
            let spoken = text.trimmingCharacters(in: .whitespaces)
            return spoken.isEmpty ? voice.speaker : "\(voice.speaker): \(spoken)"
        }
        text = stripTags(text)
        text = decodeEntities(text)
        return text.trimmingCharacters(in: .whitespaces)
    }

    static func voiceSpeaker(in line: String) -> (speaker: String, remainder: String)? {
        guard let open = line.range(of: "<v"), open.upperBound < line.endIndex else { return nil }
        let marker = line[open.upperBound]
        guard marker == " " || marker == "." else { return nil }
        guard let close = line.range(of: ">", range: open.upperBound..<line.endIndex) else { return nil }
        var annotation = String(line[line.index(after: open.upperBound)..<close.lowerBound])
        if marker == "." {
            let pieces = annotation.split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "\t" })
            annotation = pieces.count == 2 ? String(pieces[1]) : ""
        }
        let speaker = decodeEntities(annotation).trimmingCharacters(in: .whitespaces)
        guard !speaker.isEmpty else { return nil }
        let remainder = String(line[..<open.lowerBound]) + String(line[close.upperBound...])
        return (speaker, remainder)
    }

    static func stripTags(_ text: String) -> String {
        var result = ""
        var insideTag = false
        for character in text {
            if character == "<" {
                insideTag = true
            } else if character == ">", insideTag {
                insideTag = false
            } else if !insideTag {
                result.append(character)
            }
        }
        return result
    }

    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = ""
        var index = text.startIndex
        while index < text.endIndex {
            if text[index] == "&", let semicolon = text[index...].firstIndex(of: ";"),
               text.distance(from: index, to: semicolon) <= 10 {
                let entity = String(text[text.index(after: index)..<semicolon])
                if let decoded = decodedEntity(entity) {
                    result.append(decoded)
                    index = text.index(after: semicolon)
                    continue
                }
            }
            result.append(text[index])
            index = text.index(after: index)
        }
        return result
    }

    static func decodedEntity(_ entity: String) -> String? {
        switch entity {
        case "amp": return "&"
        case "lt": return "<"
        case "gt": return ">"
        case "quot": return "\""
        case "apos": return "'"
        case "nbsp": return " "
        case "lrm", "rlm": return ""
        default: break
        }
        if entity.hasPrefix("#x") || entity.hasPrefix("#X") {
            guard let value = UInt32(entity.dropFirst(2), radix: 16), let scalar = Unicode.Scalar(value) else { return nil }
            return String(Character(scalar))
        }
        if entity.hasPrefix("#") {
            guard let value = UInt32(entity.dropFirst()), let scalar = Unicode.Scalar(value) else { return nil }
            return String(Character(scalar))
        }
        return nil
    }
}

public enum TranscriptTextDecoder {
    public static func decode(_ data: Data) -> String? {
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            return String(data: data.dropFirst(3), encoding: .utf8)
        }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16)
        }
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        return String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .isoLatin1)
    }
}

public struct TranscriptDocument: Equatable, Sendable {
    public enum Status: Equatable, Sendable {
        case missing
        case unreadable
        case empty
        case loaded
    }

    public var sourceFileName: String?
    public var cues: [TranscriptCue]
    public var status: Status

    public init(sourceFileName: String?, cues: [TranscriptCue], status: Status) {
        self.sourceFileName = sourceFileName
        self.cues = cues
        self.status = status
    }

    public static let missing = TranscriptDocument(sourceFileName: nil, cues: [], status: .missing)
}

public enum TranscriptSidecarLoader {
    public static func sidecarCandidates(for audioURL: URL, fileNames: [String]) -> [String] {
        let audioName = audioURL.lastPathComponent.lowercased()
        let stem = audioURL.deletingPathExtension().lastPathComponent.lowercased()
        guard !stem.isEmpty else { return [] }
        var exact: [String] = []
        var suffixed: [String] = []
        for name in fileNames.sorted() {
            let fileExtension = (name as NSString).pathExtension
            guard TranscriptFormat.format(forFileExtension: fileExtension) != nil else { continue }
            let base = (name as NSString).deletingPathExtension.lowercased()
            if base == stem || base == audioName {
                exact.append(name)
            } else if base.hasPrefix(stem + ".") {
                let tag = base.dropFirst(stem.count + 1)
                if !tag.isEmpty, tag.allSatisfy({ $0.isLetter || $0 == "-" || $0 == "_" }) {
                    suffixed.append(name)
                }
            }
        }
        func rank(_ name: String) -> Int {
            let lower = name.lowercased()
            let stemMatch = (lower as NSString).deletingPathExtension == stem
            let vtt = lower.hasSuffix(".vtt")
            switch (stemMatch, vtt) {
            case (true, true): return 0
            case (true, false): return 1
            case (false, true): return 2
            case (false, false): return 3
            }
        }
        exact = exact.enumerated().sorted { lhs, rhs in
            if rank(lhs.element) != rank(rhs.element) { return rank(lhs.element) < rank(rhs.element) }
            return lhs.offset < rhs.offset
        }.map(\.element)
        return exact + suffixed
    }

    public static func load(beside audioURL: URL, fileManager: FileManager = .default) -> TranscriptDocument {
        let directory = audioURL.deletingLastPathComponent()
        guard let names = try? fileManager.contentsOfDirectory(atPath: directory.path) else { return .missing }
        let candidates = sidecarCandidates(for: audioURL, fileNames: names)
        guard let chosen = candidates.first else { return .missing }
        let sidecarURL = directory.appendingPathComponent(chosen)
        guard let data = try? Data(contentsOf: sidecarURL), let text = TranscriptTextDecoder.decode(data) else {
            return TranscriptDocument(sourceFileName: chosen, cues: [], status: .unreadable)
        }
        guard let format = TranscriptFormat.format(forFileExtension: sidecarURL.pathExtension) else { return .missing }
        let cues = TranscriptParser.parse(text, format: format)
        return TranscriptDocument(sourceFileName: chosen, cues: cues, status: cues.isEmpty ? .empty : .loaded)
    }
}

public enum TranscriptTimeline {
    public static func activeCueIndex(in cues: [TranscriptCue], at time: TimeInterval) -> Int? {
        guard time.isFinite else { return nil }
        var best: Int?
        for (index, cue) in cues.enumerated() where cue.contains(time) {
            if let current = best {
                if cue.startTime >= cues[current].startTime { best = index }
            } else {
                best = index
            }
        }
        return best
    }

    public static func cueIndexToFollow(in cues: [TranscriptCue], at time: TimeInterval) -> Int? {
        if let active = activeCueIndex(in: cues, at: time) { return active }
        var previous: Int?
        for (index, cue) in cues.enumerated() where cue.startTime <= time {
            previous = index
        }
        return previous
    }

    public static func nextCueStart(in cues: [TranscriptCue], after time: TimeInterval) -> TimeInterval? {
        cues.first(where: { $0.startTime > time + 0.001 })?.startTime
    }

    public static func previousCueStart(in cues: [TranscriptCue], before time: TimeInterval) -> TimeInterval? {
        guard time.isFinite else { return nil }
        if let active = activeCueIndex(in: cues, at: time) {
            if time - cues[active].startTime > 2 {
                return cues[active].startTime
            }
            return active > 0 ? cues[active - 1].startTime : nil
        }
        var latestStarted: Int?
        for (index, cue) in cues.enumerated() where cue.startTime < time - 0.001 {
            if let current = latestStarted, cues[current].startTime > cue.startTime { continue }
            latestStarted = index
        }
        return latestStarted.map { cues[$0].startTime }
    }
}

public enum TranscriptSearch {
    public static func normalized(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\u{200B}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .precomposedStringWithCanonicalMapping
    }

    public static func matchingCues(in cues: [TranscriptCue], query: String) -> [TranscriptCue] {
        let needle = normalized(query)
        guard !needle.isEmpty else { return cues }
        return cues.filter { normalized($0.text).contains(needle) }
    }

    public static func matchRanges(in text: String, query: String) -> [Range<String.Index>] {
        let needle = normalized(query)
        guard !needle.isEmpty else { return [] }
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        guard folded.count == text.count else {
            return simpleRanges(in: text, needle: needle)
        }
        var ranges: [Range<String.Index>] = []
        var searchStart = folded.startIndex
        while searchStart < folded.endIndex, let found = folded.range(of: needle, range: searchStart..<folded.endIndex) {
            let lowerOffset = folded.distance(from: folded.startIndex, to: found.lowerBound)
            let upperOffset = folded.distance(from: folded.startIndex, to: found.upperBound)
            let lower = text.index(text.startIndex, offsetBy: lowerOffset)
            let upper = text.index(text.startIndex, offsetBy: upperOffset)
            ranges.append(lower..<upper)
            searchStart = found.upperBound
        }
        return ranges
    }

    static func simpleRanges(in text: String, needle: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        var searchStart = text.startIndex
        while searchStart < text.endIndex,
              let found = text.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive], range: searchStart..<text.endIndex) {
            ranges.append(found)
            searchStart = found.upperBound
        }
        return ranges
    }
}
