import Foundation

public struct ListeningJournalEntry: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var dayKey: String
    public var text: String
    public var trackID: UUID?
    public var createdAt: Date
    public var updatedAt: Date
    public var position: TimeInterval?

    public init(
        id: UUID = UUID(),
        dayKey: String,
        text: String,
        trackID: UUID? = nil,
        createdAt: Date = Date(),
        updatedAt: Date? = nil,
        position: TimeInterval? = nil
    ) {
        self.id = id
        self.dayKey = dayKey
        self.text = ListeningJournalLog.cleanedText(text)
        self.trackID = trackID
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.position = ListeningJournalLog.normalizedPosition(position)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case dayKey
        case text
        case trackID
        case createdAt
        case updatedAt
        case position
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        dayKey = try container.decode(String.self, forKey: .dayKey)
        text = ListeningJournalLog.cleanedText(((try? container.decodeIfPresent(String.self, forKey: .text)) ?? nil) ?? "")
        trackID = (try? container.decodeIfPresent(UUID.self, forKey: .trackID)) ?? nil
        createdAt = ((try? container.decodeIfPresent(Date.self, forKey: .createdAt)) ?? nil) ?? Date(timeIntervalSince1970: 0)
        updatedAt = ((try? container.decodeIfPresent(Date.self, forKey: .updatedAt)) ?? nil) ?? createdAt
        position = ListeningJournalLog.normalizedPosition((try? container.decodeIfPresent(TimeInterval.self, forKey: .position)) ?? nil)
    }
}

public enum ListeningJournalError: Error, Equatable, Sendable {
    case emptyText
    case textTooLong
    case invalidDay
    case entryMissing
    case trackMissing

    public var message: String {
        switch self {
        case .emptyText: return "Write something before saving the journal entry"
        case .textTooLong: return "Journal entries can be up to \(ListeningJournalLog.maximumTextLength) characters"
        case .invalidDay: return "Choose a valid day for the journal entry"
        case .entryMissing: return "That journal entry no longer exists"
        case .trackMissing: return "That track is no longer in the library"
        }
    }
}

public enum ListeningJournalLog {
    public static let maximumTextLength = 2000
    public static let maximumCount = 1000

    public static func normalizedPosition(_ position: TimeInterval?) -> TimeInterval? {
        guard let position, position.isFinite, position >= 0 else { return nil }
        return position
    }

    public static func cleanedText(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func isValidDayKey(_ key: String) -> Bool {
        guard key.count == 10 else { return false }
        let parts = key.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              parts.allSatisfy({ $0.allSatisfy(\.isNumber) }) else { return false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        guard let date = calendar.date(from: components) else { return false }
        let checked = calendar.dateComponents([.year, .month, .day], from: date)
        return checked.year == year && checked.month == month && checked.day == day
    }

    public static func validate(text: String, dayKey: String) -> ListeningJournalError? {
        let cleaned = cleanedText(text)
        if cleaned.isEmpty { return .emptyText }
        if cleaned.count > maximumTextLength { return .textTooLong }
        if !isValidDayKey(dayKey) { return .invalidDay }
        return nil
    }

    public static func normalized(_ entries: [ListeningJournalEntry]) -> [ListeningJournalEntry] {
        var seen = Set<UUID>()
        let valid = entries.filter { entry in
            seen.insert(entry.id).inserted
                && !cleanedText(entry.text).isEmpty
                && isValidDayKey(entry.dayKey)
        }
        return Array(sorted(valid).prefix(maximumCount))
    }

    public static func sorted(_ entries: [ListeningJournalEntry]) -> [ListeningJournalEntry] {
        entries.sorted { lhs, rhs in
            if lhs.dayKey != rhs.dayKey { return lhs.dayKey > rhs.dayKey }
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    public static func adding(_ entry: ListeningJournalEntry, to entries: [ListeningJournalEntry]) -> [ListeningJournalEntry] {
        normalized(normalized(entries).filter { $0.id != entry.id } + [entry])
    }

    public static func updating(id: UUID, text: String, dayKey: String, at date: Date, in entries: [ListeningJournalEntry]) -> [ListeningJournalEntry] {
        var updated = normalized(entries)
        guard let index = updated.firstIndex(where: { $0.id == id }) else { return updated }
        updated[index].text = cleanedText(text)
        updated[index].dayKey = dayKey
        updated[index].updatedAt = date
        return normalized(updated)
    }

    public static func removing(id: UUID, from entries: [ListeningJournalEntry]) -> [ListeningJournalEntry] {
        normalized(entries).filter { $0.id != id }
    }

    public static func clearingTrack(_ trackID: UUID, in entries: [ListeningJournalEntry]) -> [ListeningJournalEntry] {
        normalized(entries).map { entry in
            var copy = entry
            if copy.trackID == trackID { copy.trackID = nil }
            return copy
        }
    }

    public static func keepingTracks(present: Set<UUID>, in entries: [ListeningJournalEntry]) -> [ListeningJournalEntry] {
        normalized(entries).map { entry in
            var copy = entry
            if let trackID = copy.trackID, !present.contains(trackID) { copy.trackID = nil }
            return copy
        }
    }

    public static func matching(search: String, in entries: [ListeningJournalEntry], title: (UUID) -> String?) -> [ListeningJournalEntry] {
        let query = cleanedText(search)
        let sorted = normalized(entries)
        guard !query.isEmpty else { return sorted }
        return sorted.filter { entry in
            if entry.text.localizedCaseInsensitiveContains(query) { return true }
            if entry.dayKey.contains(query) { return true }
            if let trackID = entry.trackID, let name = title(trackID), name.localizedCaseInsensitiveContains(query) { return true }
            return false
        }
    }

    public static func entries(onDay dayKey: String, in entries: [ListeningJournalEntry]) -> [ListeningJournalEntry] {
        normalized(entries).filter { $0.dayKey == dayKey }
    }

    public static func dayCount(in entries: [ListeningJournalEntry]) -> Int {
        Set(normalized(entries).map(\.dayKey)).count
    }

    public static func exportText(_ entries: [ListeningJournalEntry], title: (UUID) -> String?) -> String {
        let sorted = normalized(entries)
        guard !sorted.isEmpty else { return "" }
        var lines: [String] = []
        var currentDay: String?
        for entry in sorted {
            if entry.dayKey != currentDay {
                if currentDay != nil { lines.append("") }
                lines.append(entry.dayKey)
                currentDay = entry.dayKey
            }
            if let trackID = entry.trackID, let name = title(trackID) {
                lines.append("- \(name): \(entry.text)")
            } else {
                lines.append("- \(entry.text)")
            }
        }
        return lines.joined(separator: "\n")
    }

    public static func summaryText(entryCount: Int, dayCount: Int) -> String {
        if entryCount == 0 { return "No journal entries" }
        let entries = entryCount == 1 ? "1 entry" : "\(entryCount) entries"
        let days = dayCount == 1 ? "1 day" : "\(dayCount) days"
        return "\(entries) across \(days)"
    }
}

struct SkippedListeningJournalEntry: Decodable {
    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { self.intValue = intValue; self.stringValue = String(intValue) }
    }

    init(from decoder: Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            while !unkeyed.isAtEnd {
                _ = try unkeyed.decode(SkippedListeningJournalEntry.self)
            }
            return
        }
        if let keyed = try? decoder.container(keyedBy: AnyKey.self) {
            for key in keyed.allKeys {
                _ = try keyed.decode(SkippedListeningJournalEntry.self, forKey: key)
            }
            return
        }
        _ = try decoder.singleValueContainer()
    }
}

enum LibrarySnapshotListeningJournalKeys: String, CodingKey {
    case listeningJournal
}

extension LibrarySnapshot {
    static func decodeListeningJournal(from decoder: Decoder) -> [ListeningJournalEntry] {
        guard let container = try? decoder.container(keyedBy: LibrarySnapshotListeningJournalKeys.self),
              var array = try? container.nestedUnkeyedContainer(forKey: .listeningJournal) else { return [] }
        var entries: [ListeningJournalEntry] = []
        while !array.isAtEnd {
            if let item = try? array.decode(ListeningJournalEntry.self) {
                entries.append(item)
            } else if (try? array.decode(SkippedListeningJournalEntry.self)) == nil {
                break
            }
        }
        return ListeningJournalLog.normalized(entries)
    }
}
