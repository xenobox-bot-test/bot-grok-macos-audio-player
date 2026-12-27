import AppKit
import Foundation
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ReviewReminderModelTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var player: PlayerViewModel!
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)

    private var replay: ReviewReplayModel { player.reviewReplay }
    private var reminders: ReviewReminderModel { replay.reminders }

    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("review-reminders-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "Learning Habits", duration: 1_200, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("second.mp3"), title: "Science Weekly", duration: 900, kind: .podcast)
        player = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: StubAudioEngine())
        )
        clock = Date(timeIntervalSince1970: 1_800_000_000)
        player.currentDate = { [weak self] in self?.clock ?? Date(timeIntervalSince1970: 0) }
        replay.attach(store())
        replay.open(player: player)
        reminders.calendar = {
            var value = Calendar(identifier: .gregorian)
            value.timeZone = TimeZone(secondsFromGMT: 0)!
            return value
        }
    }

    override func tearDown() async throws {
        replay.pause()
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> StudyFileStore<ReviewReplayState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("replay.json"))
    }

    private var reminderURL: URL {
        directory.appendingPathComponent("replay.json").appendingPathExtension("reminders")
    }

    private func makeClips() throws -> [ReviewReplayClip] {
        XCTAssertTrue(replay.createPlaylist(title: "Morning Review"))
        XCTAssertTrue(replay.addClip(trackID: first.id, title: "One", start: "0:10", end: "0:30", notes: "Practice recall"))
        XCTAssertTrue(replay.addClip(trackID: second.id, title: "Two", start: "1:00", end: "1:30"))
        return try XCTUnwrap(replay.playlist).clips
    }

    @discardableResult
    private func enable(_ change: (inout ReviewReminderPreferences) -> Void = { _ in }) -> Bool {
        var preferences = reminders.state.preferences
        preferences.enabled = true
        preferences.hour = 9
        preferences.minute = 0
        change(&preferences)
        return reminders.save(preferences)
    }

    private func advance(_ seconds: TimeInterval) {
        clock = clock.addingTimeInterval(seconds)
        reminders.refresh()
    }

    func testScheduledBannerPersistsAcrossReloadWithoutChangingReviewProgress() throws {
        _ = try makeClips()
        let original = replay.saved
        let undoCount = replay.undoStack.count
        XCTAssertTrue(enable())
        XCTAssertFalse(reminders.isBannerVisible)
        XCTAssertEqual(reminders.nextReminder(), clock.addingTimeInterval(3_600))

        advance(3_600)
        XCTAssertTrue(reminders.isBannerVisible)
        XCTAssertEqual(reminders.summary().items.count, 2)
        XCTAssertEqual(replay.saved, original)
        XCTAssertEqual(replay.undoStack.count, undoCount)

        let delivered = reminders.state
        replay.attach(store())
        XCTAssertEqual(reminders.state, delivered)
        reminders.refresh()
        XCTAssertTrue(reminders.isBannerVisible)
        XCTAssertEqual(reminders.state.history.count, 1)

        XCTAssertTrue(reminders.dismiss())
        replay.attach(store())
        advance(60)
        XCTAssertFalse(reminders.isBannerVisible)
        XCTAssertEqual(reminders.state.history.first?.action, .dismissed)

        advance(86_400)
        XCTAssertTrue(reminders.isBannerVisible)
    }

    func testSnoozeQuietDaysAndPauseControlBanner() throws {
        _ = try makeClips()
        XCTAssertTrue(enable {
            $0.quietWeekdays = [7, 1]
            $0.snoozeMinutes = 10
        })
        advance(3_600)
        XCTAssertTrue(reminders.snooze())
        XCTAssertFalse(reminders.isBannerVisible)
        replay.attach(store())
        XCTAssertEqual(reminders.state.snoozedUntil, clock.addingTimeInterval(600))

        advance(599)
        XCTAssertFalse(reminders.isBannerVisible)
        advance(1)
        XCTAssertTrue(reminders.isBannerVisible)

        XCTAssertTrue(reminders.snoozeUntilTomorrow())
        advance(86_400)
        XCTAssertFalse(reminders.isBannerVisible)
        XCTAssertEqual(calendar.component(.weekday, from: clock), 7)

        advance(86_400)
        XCTAssertFalse(reminders.isBannerVisible)
        advance(86_400)
        XCTAssertTrue(reminders.isBannerVisible)
        XCTAssertEqual(calendar.component(.weekday, from: clock), 2)

        XCTAssertTrue(reminders.pause(days: 3))
        XCTAssertFalse(reminders.isBannerVisible)
        advance(86_400)
        XCTAssertFalse(reminders.isBannerVisible)
        XCTAssertTrue(reminders.resume())
        XCTAssertTrue(reminders.isBannerVisible)
    }

    func testOpeningReminderSelectsPlaylistAndCompletingReviewsClearsBanner() throws {
        let clips = try makeClips()
        let morning = try XCTUnwrap(replay.playlist).id
        XCTAssertTrue(replay.createPlaylist(title: "Evening Review"))
        XCTAssertTrue(replay.addClip(trackID: second.id, title: "Three", start: "2:00", end: "2:20"))

        XCTAssertTrue(enable { $0.playlistID = morning })
        advance(3_600)
        XCTAssertTrue(reminders.isBannerVisible)
        XCTAssertEqual(reminders.summary().items.count, 2)

        XCTAssertTrue(reminders.openReview())
        XCTAssertEqual(replay.saved.selectedID, morning)
        XCTAssertFalse(reminders.isBannerVisible)
        XCTAssertEqual(reminders.state.history.first?.action, .opened)

        XCTAssertTrue(reminders.rearmToday())
        XCTAssertTrue(reminders.isBannerVisible)
        for clip in clips {
            XCTAssertTrue(replay.rateRecall(ReviewRecallKey(clip), rating: .good))
        }
        XCTAssertFalse(reminders.isBannerVisible)
        reminders.refresh()
        XCTAssertNil(reminders.state.active)
        XCTAssertEqual(reminders.state.history.first?.action, .completed)
    }

    func testUnsavedClipEditsPreventOpeningReviewWithoutDismissingReminder() throws {
        let clips = try makeClips()
        XCTAssertTrue(enable())
        advance(3_600)
        XCTAssertTrue(replay.beginEditing(clips[0].id))
        XCTAssertFalse(reminders.openReview())
        XCTAssertTrue(reminders.isBannerVisible)
        XCTAssertNotNil(reminders.errorText)
        replay.cancelDraft()
        XCTAssertTrue(reminders.openReview())
        XCTAssertNil(reminders.errorText)
    }

    func testInvalidSettingsAndPreviewDoNotChangeSavedState() throws {
        _ = try makeClips()
        var preview = ReviewReminderPreferences()
        preview.enabled = true
        let days = reminders.forecast(preferences: preview)
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(days.first?.status, "Scheduled")
        XCTAssertFalse(reminders.state.preferences.enabled)
        XCTAssertFalse(FileManager.default.fileExists(atPath: reminderURL.path))

        preview.quietWeekdays = Set(1...7)
        XCTAssertFalse(reminders.save(preview))
        XCTAssertNotNil(reminders.errorText)
        XCTAssertFalse(reminders.state.preferences.enabled)
        XCTAssertTrue(reminders.forecast(preferences: preview).isEmpty)
    }

    func testFailedSaveKeepsPreviousReminderState() throws {
        _ = try makeClips()
        XCTAssertTrue(enable())
        let before = reminders.state
        try FileManager.default.removeItem(at: reminderURL)
        try FileManager.default.createDirectory(at: reminderURL, withIntermediateDirectories: true)

        advance(3_600)
        XCTAssertEqual(reminders.state, before)
        XCTAssertFalse(reminders.isBannerVisible)
        XCTAssertNotNil(reminders.errorText)

        try FileManager.default.removeItem(at: reminderURL)
        reminders.refresh()
        XCTAssertTrue(reminders.isBannerVisible)
        XCTAssertNil(reminders.errorText)
    }

    func testCorruptReminderFileCanBeResetWithoutLosingReviews() throws {
        _ = try makeClips()
        XCTAssertTrue(enable())
        let reviews = replay.saved
        try Data("broken".utf8).write(to: reminderURL)
        replay.attach(store())

        XCTAssertTrue(reminders.loadFailed)
        XCTAssertFalse(enable())
        advance(3_600)
        XCTAssertFalse(reminders.isBannerVisible)
        XCTAssertTrue(reminders.reset())
        XCTAssertFalse(reminders.loadFailed)
        XCTAssertFalse(reminders.state.preferences.enabled)
        XCTAssertEqual(replay.saved, reviews)
        XCTAssertEqual(try Data(contentsOf: reminderURL.appendingPathExtension("corrupt")), Data("broken".utf8))
    }

    func testReminderStorageIsProtectedFromExports() throws {
        _ = try makeClips()
        XCTAssertTrue(reminders.protectedStorageURLs.contains(reminderURL.standardizedFileURL.resolvingSymlinksInPath()))
        XCTAssertTrue(replay.protectedStorageURLs.isSuperset(of: reminders.protectedStorageURLs))
    }

    func testBannerAndSettingsRender() throws {
        _ = try makeClips()
        XCTAssertTrue(enable())
        advance(3_600)
        let banner = NSHostingView(rootView: ReviewReminderBanner(replay: replay, onStart: {}, onSettings: {}))
        banner.frame = NSRect(x: 0, y: 0, width: 1_000, height: 160)
        banner.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(banner.fittingSize.height, 0)

        let settings = NSHostingView(rootView: ReviewReminderSettingsView(replay: replay, onClose: {}, onStart: {}))
        settings.frame = NSRect(x: 0, y: 0, width: 850, height: 700)
        settings.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(settings.fittingSize.width, 0)

        let review = NSHostingView(rootView: ReviewReplayView(model: player, startsInReminders: true, onClose: {}))
        review.frame = NSRect(x: 0, y: 0, width: 1_080, height: 740)
        review.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(review.fittingSize.width, 0)
    }

    func testDuplicatedPlaylistReminderMatchesOpenedReviewAfterReload() throws {
        _ = try makeClips()
        let original = try XCTUnwrap(replay.playlist).id
        XCTAssertTrue(replay.setSpeed(0.5))
        XCTAssertTrue(replay.duplicatePlaylist())
        let copy = try XCTUnwrap(replay.playlist).id
        XCTAssertNotEqual(copy, original)
        XCTAssertTrue(replay.setSpeed(2))
        XCTAssertTrue(replay.rename("Quick Review"))
        let copyClips = try XCTUnwrap(replay.playlist).clips
        XCTAssertTrue(replay.select(original))

        XCTAssertTrue(enable {
            $0.playlistID = copy
            $0.listeningMinutes = 5
        })
        advance(3_600)
        XCTAssertTrue(reminders.isBannerVisible)
        replay.attach(store())
        reminders.refresh()

        let before = reminders.summary()
        XCTAssertEqual(before.items.map { $0.playlistID }, [copy, copy])
        XCTAssertEqual(before.items.map { $0.playlistTitle }, ["Quick Review", "Quick Review"])
        XCTAssertEqual(before.items.map { $0.clip.id }, copyClips.map { $0.id })
        XCTAssertEqual(before.listeningTime, 25)
        XCTAssertEqual(replay.saved.selectedID, original)

        XCTAssertTrue(reminders.openReview())
        XCTAssertEqual(replay.saved.selectedID, copy)
        XCTAssertEqual(replay.recallItems(), before.items)
    }
}
