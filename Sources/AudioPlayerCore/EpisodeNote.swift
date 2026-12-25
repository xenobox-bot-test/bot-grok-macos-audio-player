import Foundation

public struct EpisodeNote: Codable, Equatable, Sendable, Identifiable {
    public var trackID: UUID
    public var text: String
    public var updatedAt: Date

    public var id: UUID { trackID }

    public init(trackID: UUID, text: String, updatedAt: Date = Date()) {
        self.trackID = trackID
        self.text = EpisodeNote.normalizedText(text)
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case trackID
        case text
        case updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let trackID = try container.decode(UUID.self, forKey: .trackID)
        let text = try container.decodeIfPresent(String.self, forKey: .text) ?? ""
        let updatedAt = (try? container.decodeIfPresent(Date.self, forKey: .updatedAt)) ?? nil
        self.init(trackID: trackID, text: text, updatedAt: updatedAt ?? Date(timeIntervalSinceReferenceDate: 0))
    }

    public var isEmpty: Bool {
        EpisodeNote.normalizedText(text).isEmpty
    }

    public var preview: String {
        text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
    }

    public static func normalizedText(_ text: String) -> String {
        let unified = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        return unified.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func matches(search: String) -> Bool {
        let query = EpisodeNote.searchKey(search)
        guard !query.isEmpty else { return true }
        return EpisodeNote.searchKey(text).contains(query)
    }

    public static func searchKey(_ value: String) -> String {
        value
            .replacingOccurrences(of: "​", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}

public enum EpisodeNoteTimestamp {
    public static func stamp(for time: TimeInterval) -> String {
        "[" + clock(time) + "]"
    }

    public static func clock(_ time: TimeInterval) -> String {
        let safe = time.isFinite ? max(0, time) : 0
        let total = Int(safe.rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    public static func appending(_ time: TimeInterval, to text: String) -> String {
        let stamp = stamp(for: time)
        guard !text.isEmpty else { return stamp + " " }
        if let last = text.last, last.isWhitespace {
            return text + stamp + " "
        }
        return text + " " + stamp + " "
    }

    public static func timestamps(in text: String) -> [TimeInterval] {
        var seen = Set<Int>()
        var result: [TimeInterval] = []
        for match in matches(in: text) where seen.insert(Int(match.time)).inserted {
            result.append(match.time)
        }
        return result
    }

    private static func matches(in text: String) -> [(range: Range<String.Index>, time: TimeInterval)] {
        let characters = Array(text)
        let indices = Array(text.indices) + [text.endIndex]
        var result: [(Range<String.Index>, TimeInterval)] = []
        var index = 0
        while index < characters.count {
            guard characters[index] == "[" else {
                index += 1
                continue
            }
            var cursor = index + 1
            while cursor < characters.count, characters[cursor] != "]", characters[cursor] != "[" {
                cursor += 1
            }
            if cursor < characters.count, characters[cursor] == "]",
               let time = parse(String(characters[(index + 1)..<cursor])) {
                result.append((indices[index]..<indices[cursor + 1], time))
                index = cursor + 1
            } else {
                index += 1
            }
        }
        return result
    }

    static func parse(_ body: String) -> TimeInterval? {
        let parts = body.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3 else { return nil }
        var numbers: [Int] = []
        for (offset, part) in parts.enumerated() {
            guard !part.isEmpty, part.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Int(part) else { return nil }
            if offset > 0, part.count != 2 { return nil }
            if offset > 0, value >= 60 { return nil }
            numbers.append(value)
        }
        if numbers.count == 2 {
            return TimeInterval(numbers[0] * 60 + numbers[1])
        }
        return TimeInterval(numbers[0] * 3600 + numbers[1] * 60 + numbers[2])
    }
}

public enum EpisodeNoteLog {
    public static func normalized(_ notes: [EpisodeNote]) -> [EpisodeNote] {
        var byTrack: [UUID: EpisodeNote] = [:]
        var order: [UUID] = []
        for note in notes where !note.isEmpty {
            if let existing = byTrack[note.trackID] {
                if note.updatedAt >= existing.updatedAt {
                    byTrack[note.trackID] = note
                }
            } else {
                byTrack[note.trackID] = note
                order.append(note.trackID)
            }
        }
        return order.compactMap { byTrack[$0] }
    }

    public static func note(for trackID: UUID, in notes: [EpisodeNote]) -> EpisodeNote? {
        notes.first { $0.trackID == trackID }
    }

    public static func setting(_ text: String, for trackID: UUID, at date: Date, in notes: [EpisodeNote]) -> [EpisodeNote] {
        let normalized = EpisodeNote.normalizedText(text)
        guard !normalized.isEmpty else { return removing(trackID: trackID, from: notes) }
        var result = notes
        if let index = result.firstIndex(where: { $0.trackID == trackID }) {
            guard result[index].text != normalized else { return result }
            result[index] = EpisodeNote(trackID: trackID, text: normalized, updatedAt: date)
            return result
        }
        result.append(EpisodeNote(trackID: trackID, text: normalized, updatedAt: date))
        return result
    }

    public static func removing(trackID: UUID, from notes: [EpisodeNote]) -> [EpisodeNote] {
        notes.filter { $0.trackID != trackID }
    }

    public static func droppingNotes(notIn present: Set<UUID>, from notes: [EpisodeNote]) -> [EpisodeNote] {
        notes.filter { present.contains($0.trackID) }
    }
}

struct SkippedEpisodeNoteEntry: Decodable {
    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { self.intValue = intValue; self.stringValue = String(intValue) }
    }

    init(from decoder: Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            while !unkeyed.isAtEnd {
                _ = try unkeyed.decode(SkippedEpisodeNoteEntry.self)
            }
            return
        }
        if let keyed = try? decoder.container(keyedBy: AnyKey.self) {
            for key in keyed.allKeys {
                _ = try keyed.decode(SkippedEpisodeNoteEntry.self, forKey: key)
            }
            return
        }
        _ = try decoder.singleValueContainer()
    }
}
