import Foundation

public struct ListeningReminder: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var trackID: UUID
    public var remindAt: Date
    public var note: String
    public var createdAt: Date
    public var completedAt: Date?

    public init(
        id: UUID = UUID(),
        trackID: UUID,
        remindAt: Date,
        note: String = "",
        createdAt: Date = Date(),
        completedAt: Date? = nil
    ) {
        self.id = id
        self.trackID = trackID
        self.remindAt = remindAt
        self.note = ListeningReminderLog.cleanedNote(note)
        self.createdAt = createdAt
        self.completedAt = completedAt
    }

    public var isCompleted: Bool {
        completedAt != nil
    }

    public func isDue(at date: Date) -> Bool {
        !isCompleted && remindAt <= date
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case trackID
        case remindAt
        case note
        case createdAt
        case completedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        trackID = try container.decode(UUID.self, forKey: .trackID)
        remindAt = try container.decode(Date.self, forKey: .remindAt)
        note = ListeningReminderLog.cleanedNote(((try? container.decodeIfPresent(String.self, forKey: .note)) ?? nil) ?? "")
        createdAt = ((try? container.decodeIfPresent(Date.self, forKey: .createdAt)) ?? nil) ?? remindAt
        completedAt = (try? container.decodeIfPresent(Date.self, forKey: .completedAt)) ?? nil
    }
}

public enum ListeningReminderError: Error, Equatable, Sendable {
    case trackMissing
    case reminderMissing
    case timeNotInFuture
    case noteTooLong
    case alreadyCompleted
    case notCompleted

    public var message: String {
        switch self {
        case .trackMissing: return "That track is no longer in the library"
        case .reminderMissing: return "That reminder no longer exists"
        case .timeNotInFuture: return "Choose a reminder time in the future"
        case .noteTooLong: return "Reminder notes can be up to \(ListeningReminderLog.maximumNoteLength) characters"
        case .alreadyCompleted: return "That reminder is already done"
        case .notCompleted: return "That reminder is not done yet"
        }
    }
}

public enum ListeningReminderPreset: String, CaseIterable, Identifiable, Sendable {
    case inOneHour
    case thisEvening
    case tomorrowMorning
    case nextWeek

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .inOneHour: return "In 1 Hour"
        case .thisEvening: return "This Evening"
        case .tomorrowMorning: return "Tomorrow Morning"
        case .nextWeek: return "Next Week"
        }
    }

    public func date(from now: Date, calendar: Calendar = .current) -> Date {
        switch self {
        case .inOneHour:
            return now.addingTimeInterval(3600)
        case .thisEvening:
            let evening = calendar.date(bySettingHour: 19, minute: 0, second: 0, of: now) ?? now
            if evening > now { return evening }
            return calendar.date(byAdding: .day, value: 1, to: evening) ?? evening.addingTimeInterval(86400)
        case .tomorrowMorning:
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now.addingTimeInterval(86400)
            return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        case .nextWeek:
            let nextWeek = calendar.date(byAdding: .day, value: 7, to: now) ?? now.addingTimeInterval(7 * 86400)
            return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: nextWeek) ?? nextWeek
        }
    }
}

public enum ListeningReminderSnooze: String, CaseIterable, Identifiable, Sendable {
    case tenMinutes
    case oneHour
    case oneDay

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .tenMinutes: return "Snooze 10 Minutes"
        case .oneHour: return "Snooze 1 Hour"
        case .oneDay: return "Snooze 1 Day"
        }
    }

    public var seconds: TimeInterval {
        switch self {
        case .tenMinutes: return 600
        case .oneHour: return 3600
        case .oneDay: return 86400
        }
    }
}

public enum ListeningReminderFilter: String, CaseIterable, Identifiable, Sendable {
    case open
    case due
    case upcoming
    case done

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .open: return "Open"
        case .due: return "Due"
        case .upcoming: return "Upcoming"
        case .done: return "Done"
        }
    }

    public func includes(_ reminder: ListeningReminder, now: Date) -> Bool {
        switch self {
        case .open: return !reminder.isCompleted
        case .due: return reminder.isDue(at: now)
        case .upcoming: return !reminder.isCompleted && reminder.remindAt > now
        case .done: return reminder.isCompleted
        }
    }
}

public enum ListeningReminderLog {
    public static let maximumNoteLength = 300

    public static func cleanedNote(_ note: String) -> String {
        note
            .replacingOccurrences(of: "\u{200B}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func normalized(_ reminders: [ListeningReminder]) -> [ListeningReminder] {
        var seenIDs = Set<UUID>()
        var openTracks = Set<UUID>()
        var result: [ListeningReminder] = []
        for reminder in reminders where seenIDs.insert(reminder.id).inserted {
            if !reminder.isCompleted {
                guard openTracks.insert(reminder.trackID).inserted else { continue }
            }
            result.append(reminder)
        }
        return result
    }

    public static func openReminder(for trackID: UUID, in reminders: [ListeningReminder]) -> ListeningReminder? {
        reminders.first { $0.trackID == trackID && !$0.isCompleted }
    }

    public static func reminder(id: UUID, in reminders: [ListeningReminder]) -> ListeningReminder? {
        reminders.first { $0.id == id }
    }

    public static func upserting(_ reminder: ListeningReminder, in reminders: [ListeningReminder]) -> [ListeningReminder] {
        var result = normalized(reminders)
        if let index = result.firstIndex(where: { $0.id == reminder.id }) {
            result[index] = reminder
        } else {
            if !reminder.isCompleted {
                result.removeAll { $0.trackID == reminder.trackID && !$0.isCompleted }
            }
            result.append(reminder)
        }
        return normalized(result)
    }

    public static func removing(ids: Set<UUID>, from reminders: [ListeningReminder]) -> [ListeningReminder] {
        normalized(reminders).filter { !ids.contains($0.id) }
    }

    public static func removingCompleted(from reminders: [ListeningReminder]) -> [ListeningReminder] {
        normalized(reminders).filter { !$0.isCompleted }
    }

    public static func keeping(trackIDs present: Set<UUID>, in reminders: [ListeningReminder]) -> [ListeningReminder] {
        normalized(reminders).filter { present.contains($0.trackID) }
    }

    public static func snoozed(_ reminder: ListeningReminder, by snooze: ListeningReminderSnooze, now: Date) -> ListeningReminder {
        var copy = reminder
        copy.remindAt = max(reminder.remindAt, now).addingTimeInterval(snooze.seconds)
        copy.completedAt = nil
        return copy
    }

    public static func filtered(_ reminders: [ListeningReminder], filter: ListeningReminderFilter, now: Date, search: String, titles: (UUID) -> String?) -> [ListeningReminder] {
        let query = search
            .replacingOccurrences(of: "\u{200B}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .precomposedStringWithCanonicalMapping
            .lowercased()
        return normalized(reminders)
            .filter { filter.includes($0, now: now) }
            .filter { reminder in
                guard !query.isEmpty else { return true }
                let title = (titles(reminder.trackID) ?? "").precomposedStringWithCanonicalMapping.lowercased()
                let note = reminder.note.precomposedStringWithCanonicalMapping.lowercased()
                return title.contains(query) || note.contains(query)
            }
            .sorted { lhs, rhs in
                if filter == .done {
                    let left = lhs.completedAt ?? lhs.remindAt
                    let right = rhs.completedAt ?? rhs.remindAt
                    if left != right { return left > right }
                } else if lhs.remindAt != rhs.remindAt {
                    return lhs.remindAt < rhs.remindAt
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    public static func dueCount(_ reminders: [ListeningReminder], now: Date) -> Int {
        reminders.filter { $0.isDue(at: now) }.count
    }

    public static func openCount(_ reminders: [ListeningReminder]) -> Int {
        reminders.filter { !$0.isCompleted }.count
    }
}

struct SkippedListeningReminderEntry: Decodable {
    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { self.intValue = intValue; self.stringValue = String(intValue) }
    }

    init(from decoder: Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            while !unkeyed.isAtEnd {
                _ = try unkeyed.decode(SkippedListeningReminderEntry.self)
            }
            return
        }
        if let keyed = try? decoder.container(keyedBy: AnyKey.self) {
            for key in keyed.allKeys {
                _ = try keyed.decode(SkippedListeningReminderEntry.self, forKey: key)
            }
            return
        }
        _ = try decoder.singleValueContainer()
    }
}

enum LibrarySnapshotListeningReminderKeys: String, CodingKey {
    case listeningReminders
}

extension LibrarySnapshot {
    static func decodeListeningReminders(from decoder: Decoder) -> [ListeningReminder] {
        guard let container = try? decoder.container(keyedBy: LibrarySnapshotListeningReminderKeys.self),
              var array = try? container.nestedUnkeyedContainer(forKey: .listeningReminders) else { return [] }
        var reminders: [ListeningReminder] = []
        while !array.isAtEnd {
            if let reminder = try? array.decode(ListeningReminder.self) {
                reminders.append(reminder)
            } else if (try? array.decode(SkippedListeningReminderEntry.self)) == nil {
                break
            }
        }
        return ListeningReminderLog.normalized(reminders)
    }
}
