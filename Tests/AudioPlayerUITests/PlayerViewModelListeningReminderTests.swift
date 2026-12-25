import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelListeningReminderTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var store: InMemoryLibraryStore!
    private var model: PlayerViewModel!
    private var episodeOne: AudioTrack!
    private var episodeTwo: AudioTrack!
    private var song: AudioTrack!
    private var clock = Date(timeIntervalSince1970: 1_000_000)

    override func setUp() async throws {
        engine = StubAudioEngine()
        episodeOne = AudioTrack(url: URL(fileURLWithPath: "/lib/one.mp3"), title: "Episode One", album: "Daily Build", duration: 300, kind: .podcast)
        episodeTwo = AudioTrack(url: URL(fileURLWithPath: "/lib/two.mp3"), title: "Episode Two", album: "Daily Build", duration: 300, kind: .podcast)
        song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song", artist: "Band", duration: 200, kind: .music)
        store = InMemoryLibraryStore(tracks: [episodeOne!, episodeTwo!, song!])
        model = makeModel()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        model.statisticsCalendar = calendar
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: engine)
        controller.analyzesSilenceOnLoad = false
        let model = PlayerViewModel(library: [episodeOne, episodeTwo, song], controller: controller, libraryStore: store)
        model.currentDate = { [unowned self] in self.clock }
        return model
    }

    func testSettingAReminderValidatesAndUpdatesTheOpenReminder() {
        XCTAssertNil(model.setListeningReminder(for: UUID(), at: clock.addingTimeInterval(60), note: ""))
        XCTAssertEqual(model.listeningReminderErrorText, "That track is no longer in the library")
        XCTAssertNil(model.setListeningReminder(for: song.id, at: clock, note: ""))
        XCTAssertEqual(model.listeningReminderErrorText, "Choose a reminder time in the future")
        XCTAssertNil(model.setListeningReminder(for: song.id, at: clock.addingTimeInterval(60), note: String(repeating: "n", count: 301)))
        XCTAssertEqual(model.listeningReminderErrorText, "Reminder notes can be up to 300 characters")
        XCTAssertTrue(model.listeningReminders.isEmpty)

        let id = model.setListeningReminder(for: song.id, at: clock.addingTimeInterval(3600), note: "  After lunch ")
        XCTAssertNotNil(id)
        XCTAssertNil(model.listeningReminderErrorText)
        XCTAssertEqual(model.openListeningReminder(for: song.id)?.note, "After lunch")
        XCTAssertEqual(model.reminderMenuTitle(for: song.id), "Edit Reminder…")
        XCTAssertEqual(model.reminderMenuTitle(for: episodeOne.id), "Remind Me…")
        XCTAssertEqual(store.loadListeningReminders().map(\.id), [id!])
        XCTAssertEqual(model.listeningRemindersSidebarTitle, "Reminders (1)")

        let updated = model.setListeningReminder(for: song.id, preset: .inOneHour)
        XCTAssertEqual(updated, id)
        XCTAssertEqual(model.listeningReminders.count, 1)
        XCTAssertEqual(model.openListeningReminder(for: song.id)?.remindAt, clock.addingTimeInterval(3600))
        XCTAssertTrue(model.listeningReminderStatusText?.hasPrefix("Reminder updated for Song at") ?? false)
        XCTAssertEqual(model.reminderPresetDate(.inOneHour), clock.addingTimeInterval(3600))
    }

    func testDueRemindersAreCountedAndShownByFilter() {
        model.setListeningReminder(for: song.id, at: clock.addingTimeInterval(600), note: "Walk")
        model.setListeningReminder(for: episodeOne.id, at: clock.addingTimeInterval(7200), note: "")
        model.selectListeningReminders()
        XCTAssertTrue(model.isListeningRemindersSelected)
        XCTAssertEqual(model.dueListeningReminderCount, 0)
        XCTAssertNil(model.dueReminderBannerText)
        XCTAssertEqual(model.visibleListeningReminders.map(\.trackID), [song.id, episodeOne.id])
        XCTAssertEqual(model.listeningRemindersSummaryText, "2 shown, 2 open")

        clock = clock.addingTimeInterval(1200)
        XCTAssertEqual(model.dueListeningReminderCount, 1)
        XCTAssertEqual(model.dueReminderBannerText, "1 reminder is due")
        XCTAssertEqual(model.listeningRemindersSidebarTitle, "Reminders (1 due)")
        model.listeningReminderFilter = .due
        XCTAssertEqual(model.visibleListeningReminders.map(\.trackID), [song.id])
        XCTAssertEqual(model.reminderTimingText(model.visibleListeningReminders[0]).hasPrefix("Due"), true)
        model.listeningReminderFilter = .upcoming
        XCTAssertEqual(model.visibleListeningReminders.map(\.trackID), [episodeOne.id])
        model.listeningReminderFilter = .open
        model.listeningReminderSearchText = "walk"
        XCTAssertEqual(model.visibleListeningReminders.map(\.trackID), [song.id])
        model.listeningReminderSearchText = "zzz"
        XCTAssertEqual(model.listeningRemindersEmptyText, "No reminders match the search")
        model.listeningReminderSearchText = ""
        XCTAssertEqual(model.listeningRemindersSummaryText, "2 shown, 2 open, 1 due")
    }

    func testSnoozeDoneReopenAndDelete() {
        let songReminder = model.setListeningReminder(for: song.id, at: clock.addingTimeInterval(600), note: "")!
        let episodeReminder = model.setListeningReminder(for: episodeOne.id, at: clock.addingTimeInterval(900), note: "")!
        XCTAssertTrue(model.snoozeListeningReminder(id: songReminder, .oneHour))
        XCTAssertEqual(model.listeningReminder(id: songReminder)?.remindAt, clock.addingTimeInterval(4200))
        XCTAssertTrue(model.listeningReminderStatusText?.hasPrefix("Snoozed Song until") ?? false)
        XCTAssertFalse(model.snoozeListeningReminder(id: UUID(), .oneDay))
        XCTAssertEqual(model.listeningReminderErrorText, "That reminder no longer exists")

        XCTAssertTrue(model.updateListeningReminder(id: episodeReminder, at: clock.addingTimeInterval(5000), note: "Later"))
        XCTAssertEqual(model.listeningReminder(id: episodeReminder)?.note, "Later")
        XCTAssertFalse(model.updateListeningReminder(id: episodeReminder, at: clock, note: ""))
        XCTAssertEqual(model.listeningReminderErrorText, "Choose a reminder time in the future")

        XCTAssertTrue(model.completeListeningReminder(id: songReminder))
        XCTAssertEqual(model.listeningReminder(id: songReminder)?.completedAt, clock)
        XCTAssertFalse(model.completeListeningReminder(id: songReminder))
        XCTAssertEqual(model.listeningReminderErrorText, "That reminder is already done")
        XCTAssertFalse(model.updateListeningReminder(id: songReminder, at: clock.addingTimeInterval(10), note: ""))
        XCTAssertNil(model.openListeningReminder(for: song.id))
        XCTAssertEqual(model.completedListeningReminderCount, 1)

        XCTAssertTrue(model.reopenListeningReminder(id: songReminder))
        XCTAssertNil(model.listeningReminder(id: songReminder)?.completedAt)
        XCTAssertFalse(model.reopenListeningReminder(id: songReminder))
        XCTAssertEqual(model.listeningReminderErrorText, "That reminder is not done yet")

        XCTAssertTrue(model.completeListeningReminder(id: songReminder))
        model.setListeningReminder(for: song.id, at: clock.addingTimeInterval(60), note: "")
        XCTAssertFalse(model.reopenListeningReminder(id: songReminder))
        XCTAssertEqual(model.listeningReminderErrorText, "That track already has an open reminder")
        XCTAssertFalse(model.snoozeListeningReminder(id: songReminder, .oneDay))

        XCTAssertTrue(model.deleteListeningReminder(id: episodeReminder))
        XCTAssertNil(model.listeningReminder(id: episodeReminder))
        XCTAssertFalse(model.deleteListeningReminder(id: episodeReminder))
        XCTAssertTrue(model.deleteListeningReminder(for: song.id))
        XCTAssertFalse(model.deleteListeningReminder(for: song.id))
        XCTAssertEqual(model.clearCompletedListeningReminders(), 1)
        XCTAssertEqual(model.listeningReminderStatusText, "Cleared 1 done reminder")
        XCTAssertEqual(model.clearCompletedListeningReminders(), 0)
        XCTAssertTrue(store.loadListeningReminders().isEmpty)
        XCTAssertEqual(model.listeningRemindersEmptyText, "No reminders. Use Remind Me in a track menu to be reminded about a track")
        model.clearListeningReminderStatus()
        XCTAssertNil(model.listeningReminderStatusText)
        XCTAssertNil(model.listeningReminderErrorText)
    }

    func testPlayingReminderTracks() {
        XCTAssertFalse(model.playFirstDueReminder())
        XCTAssertEqual(model.listeningReminderStatusText, "No reminders are due")
        let id = model.setListeningReminder(for: episodeTwo.id, at: clock.addingTimeInterval(60), note: "")!
        clock = clock.addingTimeInterval(120)
        XCTAssertTrue(model.playFirstDueReminder())
        XCTAssertEqual(model.currentTrack?.id, episodeTwo.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertTrue(model.playReminderTrack(id: id))
        XCTAssertFalse(model.playReminderTrack(id: UUID()))
        XCTAssertEqual(model.reminderTrackTitle(model.listeningReminder(id: id)!), "Episode Two")
        model.saveCustomTrackName(for: episodeTwo.id, title: "Renamed Two", artist: "")
        XCTAssertEqual(model.reminderTrackTitle(model.listeningReminder(id: id)!), "Renamed Two")
    }

    func testReminderSelectionIsClearedByOtherSidebarSelections() {
        model.selectListeningReminders()
        model.selectRenamedTracks()
        XCTAssertFalse(model.isListeningRemindersSelected)
        model.selectListeningReminders()
        model.selectListenLater()
        XCTAssertFalse(model.isListeningRemindersSelected)
        model.selectListeningReminders()
        model.selectHiddenTracks()
        XCTAssertFalse(model.isListeningRemindersSelected)
        model.selectListeningReminders()
        model.selectAudioClipLibrary()
        XCTAssertFalse(model.isListeningRemindersSelected)
        model.selectListeningReminders()
        XCTAssertTrue(model.selectPodcastInbox())
        XCTAssertFalse(model.isListeningRemindersSelected)
        model.selectListeningReminders()
        model.select(section: .allTracks)
        XCTAssertFalse(model.isListeningRemindersSelected)
        model.selectRenamedTracks()
        model.selectListeningReminders()
        XCTAssertFalse(model.isRenamedTracksSelected)
    }

    func testRemindersReloadAndDropWhenTrackLeavesTheLibrary() {
        model.setListeningReminder(for: song.id, at: clock.addingTimeInterval(60), note: "")
        model.setListeningReminder(for: episodeOne.id, at: clock.addingTimeInterval(60), note: "")
        let reloaded = makeModel()
        XCTAssertEqual(reloaded.listeningReminders.count, 2)

        XCTAssertTrue(model.removeFromLibrary(trackID: song.id))
        XCTAssertEqual(model.listeningReminders.map(\.trackID), [episodeOne.id])
        XCTAssertEqual(store.loadListeningReminders().map(\.trackID), [episodeOne.id])
    }
}
