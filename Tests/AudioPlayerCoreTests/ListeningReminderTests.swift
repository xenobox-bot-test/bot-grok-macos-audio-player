import XCTest
@testable import AudioPlayerCore

@MainActor
final class ListeningReminderTests: XCTestCase {
    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("listening-reminder-core-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func testPresetsAndSnoozeDurations() {
        let calendar = utcCalendar
        let morning = calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 10))!
        XCTAssertEqual(ListeningReminderPreset.inOneHour.date(from: morning, calendar: calendar), morning.addingTimeInterval(3600))
        XCTAssertEqual(ListeningReminderPreset.thisEvening.date(from: morning, calendar: calendar), calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 19)))
        let night = calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 21))!
        XCTAssertEqual(ListeningReminderPreset.thisEvening.date(from: night, calendar: calendar), calendar.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 19)))
        XCTAssertEqual(ListeningReminderPreset.tomorrowMorning.date(from: night, calendar: calendar), calendar.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 9)))
        XCTAssertEqual(ListeningReminderPreset.nextWeek.date(from: morning, calendar: calendar), calendar.date(from: DateComponents(year: 2027, month: 1, day: 2, hour: 9)))
        XCTAssertEqual(ListeningReminderSnooze.tenMinutes.seconds, 600)
        XCTAssertEqual(ListeningReminderSnooze.oneHour.seconds, 3600)
        XCTAssertEqual(ListeningReminderSnooze.oneDay.seconds, 86400)
        XCTAssertEqual(ListeningReminderPreset.allCases.map(\.title), ["In 1 Hour", "This Evening", "Tomorrow Morning", "Next Week"])
    }

    func testNormalizationKeepsOneOpenReminderPerTrack() {
        let track = UUID()
        let other = UUID()
        let open = ListeningReminder(trackID: track, remindAt: Date(timeIntervalSince1970: 100))
        let duplicateOpen = ListeningReminder(trackID: track, remindAt: Date(timeIntervalSince1970: 200))
        let done = ListeningReminder(trackID: track, remindAt: Date(timeIntervalSince1970: 50), completedAt: Date(timeIntervalSince1970: 60))
        let normalized = ListeningReminderLog.normalized([open, duplicateOpen, open, done])
        XCTAssertEqual(normalized.map(\.id), [open.id, done.id])
        XCTAssertEqual(ListeningReminderLog.openReminder(for: track, in: normalized)?.id, open.id)
        XCTAssertNil(ListeningReminderLog.openReminder(for: other, in: normalized))

        let replacement = ListeningReminder(trackID: track, remindAt: Date(timeIntervalSince1970: 300), note: "  later \n")
        let upserted = ListeningReminderLog.upserting(replacement, in: normalized)
        XCTAssertEqual(upserted.map(\.id), [done.id, replacement.id])
        XCTAssertEqual(upserted.last?.note, "later")
        var edited = replacement
        edited.note = "changed"
        XCTAssertEqual(ListeningReminderLog.upserting(edited, in: upserted).first { $0.id == replacement.id }?.note, "changed")
        XCTAssertEqual(ListeningReminderLog.removing(ids: [done.id], from: upserted).map(\.id), [replacement.id])
        XCTAssertEqual(ListeningReminderLog.removingCompleted(from: upserted).map(\.id), [replacement.id])
        XCTAssertEqual(ListeningReminderLog.keeping(trackIDs: [other], in: upserted), [])
        XCTAssertEqual(ListeningReminderLog.reminder(id: done.id, in: upserted)?.id, done.id)
    }

    func testDueStateSnoozeFiltersAndCounts() {
        let a = UUID()
        let b = UUID()
        let c = UUID()
        let now = Date(timeIntervalSince1970: 1000)
        let due = ListeningReminder(trackID: a, remindAt: Date(timeIntervalSince1970: 900), note: "Commute")
        let upcoming = ListeningReminder(trackID: b, remindAt: Date(timeIntervalSince1970: 2000))
        let done = ListeningReminder(trackID: c, remindAt: Date(timeIntervalSince1970: 100), completedAt: Date(timeIntervalSince1970: 500))
        let reminders = [upcoming, done, due]
        XCTAssertTrue(due.isDue(at: now))
        XCTAssertFalse(upcoming.isDue(at: now))
        XCTAssertFalse(done.isDue(at: now))
        XCTAssertEqual(ListeningReminderLog.dueCount(reminders, now: now), 1)
        XCTAssertEqual(ListeningReminderLog.openCount(reminders), 2)
        let titles: [UUID: String] = [a: "Episode A", b: "Song B", c: "Talk C"]
        func filtered(_ filter: ListeningReminderFilter, _ search: String = "") -> [UUID] {
            ListeningReminderLog.filtered(reminders, filter: filter, now: now, search: search, titles: { titles[$0] }).map(\.trackID)
        }
        XCTAssertEqual(filtered(.open), [a, b])
        XCTAssertEqual(filtered(.due), [a])
        XCTAssertEqual(filtered(.upcoming), [b])
        XCTAssertEqual(filtered(.done), [c])
        XCTAssertEqual(filtered(.open, "song"), [b])
        XCTAssertEqual(filtered(.open, "commute"), [a])
        XCTAssertEqual(filtered(.open, "zzz"), [])
        let snoozed = ListeningReminderLog.snoozed(due, by: .oneHour, now: now)
        XCTAssertEqual(snoozed.remindAt, now.addingTimeInterval(3600))
        let reopenedDone = ListeningReminderLog.snoozed(done, by: .tenMinutes, now: now)
        XCTAssertNil(reopenedDone.completedAt)
        XCTAssertEqual(reopenedDone.remindAt, now.addingTimeInterval(600))
        XCTAssertEqual(ListeningReminderFilter.allCases.map(\.title), ["Open", "Due", "Upcoming", "Done"])
    }

    func testErrorMessages() {
        XCTAssertEqual(ListeningReminderError.trackMissing.message, "That track is no longer in the library")
        XCTAssertEqual(ListeningReminderError.reminderMissing.message, "That reminder no longer exists")
        XCTAssertEqual(ListeningReminderError.timeNotInFuture.message, "Choose a reminder time in the future")
        XCTAssertTrue(ListeningReminderError.noteTooLong.message.contains("300"))
        XCTAssertEqual(ListeningReminderError.alreadyCompleted.message, "That reminder is already done")
        XCTAssertEqual(ListeningReminderError.notCompleted.message, "That reminder is not done yet")
    }

    func testRemindersRoundTripThroughFileStore() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        let store = FileLibraryStore(fileURL: url)
        let a = UUID()
        let b = UUID()
        let reminders = [
            ListeningReminder(trackID: a, remindAt: Date(timeIntervalSince1970: 500), note: "Note", createdAt: Date(timeIntervalSince1970: 10)),
            ListeningReminder(trackID: b, remindAt: Date(timeIntervalSince1970: 600), createdAt: Date(timeIntervalSince1970: 20), completedAt: Date(timeIntervalSince1970: 700))
        ]
        store.saveListeningReminders(reminders)
        let reloaded = FileLibraryStore(fileURL: url)
        XCTAssertEqual(reloaded.loadListeningReminders(), reminders)
        reloaded.saveCustomTrackNames([])
        XCTAssertEqual(reloaded.loadListeningReminders(), reminders)

        let memory = InMemoryLibraryStore(listeningReminders: reminders)
        XCTAssertEqual(memory.loadListeningReminders(), reminders)
        memory.saveListeningReminders([reminders[1]])
        XCTAssertEqual(memory.loadListeningReminders(), [reminders[1]])
    }

    func testOlderAndCorruptReminderDataLoadsSafely() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        let a = UUID()
        try JSONEncoder().encode([StoredTrack]()).write(to: url)
        XCTAssertTrue(FileLibraryStore(fileURL: url).loadListeningReminders().isEmpty)

        let snapshot = LibrarySnapshot(tracks: [], customTrackNames: [])
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as? [String: Any])
        object.removeValue(forKey: "listeningReminders")
        try JSONSerialization.data(withJSONObject: object).write(to: url)
        XCTAssertTrue(FileLibraryStore(fileURL: url).loadListeningReminders().isEmpty)

        let kept = UUID()
        let corrupt: [String: Any] = [
            "version": 1,
            "tracks": [],
            "listeningReminders": [
                ["id": kept.uuidString, "trackID": a.uuidString, "remindAt": 100],
                ["id": "bad", "trackID": a.uuidString, "remindAt": 100],
                "text",
                ["id": UUID().uuidString, "trackID": a.uuidString, "remindAt": 200],
                ["id": UUID().uuidString, "remindAt": 5],
                ["trackID": UUID().uuidString, "remindAt": 5]
            ]
        ]
        try JSONSerialization.data(withJSONObject: corrupt).write(to: url)
        let loaded = FileLibraryStore(fileURL: url).loadListeningReminders()
        XCTAssertEqual(loaded.map(\.id), [kept])
        XCTAssertEqual(loaded.first?.createdAt, Date(timeIntervalSinceReferenceDate: 100))
        XCTAssertEqual(loaded.first?.note, "")

        let wrongType: [String: Any] = ["version": 1, "tracks": [], "listeningReminders": 7]
        try JSONSerialization.data(withJSONObject: wrongType).write(to: url)
        XCTAssertTrue(FileLibraryStore(fileURL: url).loadListeningReminders().isEmpty)
    }
}
