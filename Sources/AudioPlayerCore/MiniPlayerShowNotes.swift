import Foundation

public struct MiniPlayerShowNoteTimestamp: Equatable, Sendable, Identifiable {
    public var time: TimeInterval
    public var stamp: String
    public var label: String
    public var lineIndex: Int

    public var id: String { "\(lineIndex)|\(stamp)|\(Int(time))" }

    public init(time: TimeInterval, stamp: String, label: String, lineIndex: Int) {
        self.time = time
        self.stamp = stamp
        self.label = label
        self.lineIndex = lineIndex
    }
}

public struct MiniPlayerShowNoteSection: Equatable, Sendable, Identifiable {
    public var index: Int
    public var start: TimeInterval?
    public var lines: [String]
    public var isCurrent: Bool

    public var id: Int { index }

    public init(index: Int, start: TimeInterval?, lines: [String], isCurrent: Bool) {
        self.index = index
        self.start = start
        self.lines = lines
        self.isCurrent = isCurrent
    }

    public var text: String {
        lines.joined(separator: "\n")
    }
}

public enum MiniPlayerShowNotesParser {
    public static func timestamps(in text: String) -> [MiniPlayerShowNoteTimestamp] {
        var result: [MiniPlayerShowNoteTimestamp] = []
        let lines = EpisodeNote.normalizedText(text).components(separatedBy: "\n")
        for (lineIndex, line) in lines.enumerated() {
            for found in stamps(in: line) {
                result.append(
                    MiniPlayerShowNoteTimestamp(
                        time: found.time,
                        stamp: found.stamp,
                        label: label(in: line, removing: found.range),
                        lineIndex: lineIndex
                    )
                )
            }
        }
        return result
    }

    static func stamps(in line: String) -> [(time: TimeInterval, stamp: String, range: Range<String.Index>)] {
        let characters = Array(line)
        let indices = Array(line.indices) + [line.endIndex]
        var result: [(TimeInterval, String, Range<String.Index>)] = []
        var index = 0
        while index < characters.count {
            if index > 0, isStampNeighbor(characters[index - 1]) {
                index += 1
                continue
            }
            var cursor = index
            let bracketed = characters[cursor] == "["
            if bracketed { cursor += 1 }
            let digitsStart = cursor
            var groups: [String] = []
            var current = ""
            while cursor < characters.count {
                let character = characters[cursor]
                if character.isASCII, character.isNumber {
                    current.append(character)
                    cursor += 1
                } else if character == ":", !current.isEmpty {
                    groups.append(current)
                    current = ""
                    cursor += 1
                } else {
                    break
                }
            }
            if !current.isEmpty { groups.append(current) }
            guard groups.count == 2 || groups.count == 3, let time = seconds(groups) else {
                index += 1
                continue
            }
            var end = cursor
            if bracketed {
                guard end < characters.count, characters[end] == "]" else {
                    index += 1
                    continue
                }
                end += 1
            }
            if end < characters.count, isStampNeighbor(characters[end]) {
                index += 1
                continue
            }
            let stamp = String(characters[digitsStart..<cursor])
            result.append((time, stamp, indices[index]..<indices[end]))
            index = end
        }
        return result
    }

    private static func isStampNeighbor(_ character: Character) -> Bool {
        (character.isASCII && character.isNumber) || character == ":" || character == "." || character == "["
    }

    static func seconds(_ groups: [String]) -> TimeInterval? {
        let numbers = groups.compactMap { Int($0) }
        guard numbers.count == groups.count else { return nil }
        if numbers.count == 2 {
            guard groups[1].count == 2, numbers[1] < 60 else { return nil }
            return TimeInterval(numbers[0] * 60 + numbers[1])
        }
        guard numbers.count == 3 else { return nil }
        guard groups[1].count == 2, groups[2].count == 2, numbers[1] < 60, numbers[2] < 60 else { return nil }
        return TimeInterval(numbers[0] * 3600 + numbers[1] * 60 + numbers[2])
    }

    static func label(in line: String, removing range: Range<String.Index>) -> String {
        var rest = line
        rest.removeSubrange(range)
        let trimmed = rest.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "-–—:|•*")))
        return trimmed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    public static func sections(in text: String, at currentTime: TimeInterval) -> [MiniPlayerShowNoteSection] {
        let normalized = EpisodeNote.normalizedText(text)
        guard !normalized.isEmpty else { return [] }
        let lines = normalized.components(separatedBy: "\n")
        var built: [(start: TimeInterval?, lines: [String])] = []
        for line in lines {
            let first = stamps(in: line).first?.time
            if let first {
                built.append((first, [line]))
            } else if built.isEmpty {
                built.append((nil, [line]))
            } else {
                built[built.count - 1].lines.append(line)
            }
        }
        let current = currentSectionIndex(starts: built.map(\.start), at: currentTime)
        return built.enumerated().map { offset, section in
            MiniPlayerShowNoteSection(index: offset, start: section.start, lines: section.lines, isCurrent: offset == current)
        }
    }

    static func currentSectionIndex(starts: [TimeInterval?], at currentTime: TimeInterval) -> Int? {
        guard !starts.isEmpty else { return nil }
        let time = currentTime.isFinite ? max(0, currentTime) : 0
        var best: Int?
        for (index, start) in starts.enumerated() {
            guard let start else { continue }
            if start <= time, best == nil || start >= (starts[best!] ?? 0) {
                best = index
            }
        }
        if let best { return best }
        return 0
    }

    public static func filtered(_ sections: [MiniPlayerShowNoteSection], query: String) -> [MiniPlayerShowNoteSection] {
        let key = EpisodeNote.searchKey(query)
        guard !key.isEmpty else { return sections }
        return sections.filter { EpisodeNote.searchKey($0.text).contains(key) }
    }
}

public enum MiniPlayerShowNotesText {
    public static let title = "Show Notes"
    public static let idleBadge = "Notes"
    public static let editorPlaceholder = "Write show notes for this episode"
    public static let filterPlaceholder = "Filter notes"
    public static let currentSectionOnlyTitle = "Current Section Only"
    public static let saveTitle = "Save Notes"
    public static let clearTitle = "Clear Notes"
    public static let noTrack = "Play a track to read or write its show notes"
    public static let noNotes = "No show notes for this episode yet"
    public static let noMatches = "No show notes match this filter"
    public static let noTimestamps = "No timestamps in these show notes"
    public static let nothingToSave = "Show notes are already saved"
    public static let nothingToClear = "There are no show notes to clear"
    public static let savedStatus = "Saved show notes for this episode"
    public static let clearedStatus = "Cleared show notes for this episode"
    public static let insertedStatus = "Added the current time to the show notes"

    public static func insertTimestampTitle(at time: TimeInterval) -> String {
        "Insert \(MiniPlayerTimeText.clock(time))"
    }

    public static func badge(timestampCount: Int) -> String {
        timestampCount > 0 ? "\(timestampCount)" : idleBadge
    }

    public static func timestampCountText(_ count: Int) -> String {
        switch count {
        case 0: return noTimestamps
        case 1: return "1 timestamp"
        default: return "\(count) timestamps"
        }
    }

    public static func jumpedStatus(stamp: String, label: String) -> String {
        label.isEmpty ? "Jumped to \(stamp)" : "Jumped to \(stamp) \(label)"
    }

    public static func buttonHelp(hasNotes: Bool, timestampCount: Int) -> String {
        guard hasNotes else { return "Show Notes" }
        return timestampCount > 0 ? "Show Notes, \(timestampCountText(timestampCount))" : "Show Notes, saved"
    }
}
