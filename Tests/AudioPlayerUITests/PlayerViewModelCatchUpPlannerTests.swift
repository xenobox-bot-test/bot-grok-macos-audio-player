import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelCatchUpPlannerTests: XCTestCase {
    private var store: InMemoryLibraryStore!
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }()

    private func makeModel() -> (PlayerViewModel, [AudioTrack], InMemoryResumePositionStore) {
        let track1 = AudioTrack(
            url: URL(fileURLWithPath: "/podcasts/swift-1.mp3"),
            title: "Concurrency Deep Dive",
            artist: "Host",
            album: "Swift Daily",
            duration: 3600,
            kind: .podcast
        )
        let track2 = AudioTrack(
            url: URL(fileURLWithPath: "/podcasts/swift-2.mp3"),
            title: "Macros in Practice",
            artist: "Host",
            album: "Swift Daily",
            duration: 1800,
            kind: .podcast
        )
        let track3 = AudioTrack(
            url: URL(fileURLWithPath: "/podcasts/design-1.mp3"),
            title: "Design Systems",
            artist: "Designer",
            album: "Design Cast",
            duration: 2700,
            kind: .podcast
        )
        let trackPlayed = AudioTrack(
            url: URL(fileURLWithPath: "/podcasts/design-0.mp3"),
            title: "Old Episode",
            artist: "Designer",
            album: "Design Cast",
            duration: 1800,
            kind: .podcast
        )
        store = InMemoryLibraryStore(tracks: [track1, track2, track3, trackPlayed])
        store.saveListeningStatuses([
            ListeningStatusRecord(trackID: track1.id, status: .inProgress),
            ListeningStatusRecord(trackID: trackPlayed.id, status: .played)
        ])
        if let swiftKey = ShowIdentity.key(for: track1) {
            store.saveShowPlaybackSpeeds([
                ShowPlaybackSpeed(showKey: swiftKey, showName: "Swift Daily", rate: 1.5)
            ])
        }
        let resumeStore = InMemoryResumePositionStore()
        resumeStore.save(position: 1800, duration: 3600, for: track1.id)

        let controller = PlaybackController(
            playlist: Playlist(tracks: []),
            engine: StubAudioEngine(),
            resumeStore: resumeStore
        )
        controller.analyzesSilenceOnLoad = false
        let model = PlayerViewModel(
            library: [track1, track2, track3, trackPlayed],
            controller: controller,
            libraryStore: store
        )
        model.statisticsCalendar = calendar
        let today = ListeningStatisticsLog.date(forDayKey: "2026-12-26", calendar: calendar)!
        model.currentDate = { today }
        return (model, [track1, track2, track3, trackPlayed], resumeStore)
    }

    func testPresentingPlannerSummarizesBacklogWithResumeAndShowSpeeds() {
        let (model, _, _) = makeModel()
        model.presentCatchUpPlanner()
        XCTAssertTrue(model.isCatchUpPlannerPresented)

        let plan = model.catchUpPlan
        XCTAssertEqual(plan.episodes.count, 3)
        XCTAssertEqual(plan.inProgressCount, 1)
        XCTAssertEqual(plan.unplayedCount, 2)
        XCTAssertEqual(plan.totalRawRemainingSeconds, 6300, accuracy: 0.01)
        XCTAssertEqual(plan.totalEffectiveRemainingSeconds, 5100, accuracy: 0.01)
        XCTAssertEqual(plan.estimatedDays, 2)
        XCTAssertEqual(model.catchUpPlannerButtonTitle, "Catch-Up (2 days)")
        XCTAssertNotNil(model.catchUpTimeSavedBySpeedText)
        XCTAssertEqual(model.catchUpProjectedFinishText, "Projected finish: Dec 27, 2026")
    }

    func testPreferencesPersistAndDailyGoalSyncWorks() {
        let (model, _, _) = makeModel()
        XCTAssertFalse(model.useDailyGoalForCatchUp())
        XCTAssertEqual(model.catchUpPlannerErrorText, CatchUpPlannerError.noDailyGoalSet.message)

        _ = model.setDailyListeningGoal(minutes: 60)
        XCTAssertTrue(model.canUseDailyGoalForCatchUp)
        XCTAssertTrue(model.useDailyGoalForCatchUp())
        XCTAssertEqual(model.catchUpPlannerPreferences.dailyMinutes, 60)

        model.setCatchUpScope(.inProgressOnly)
        model.setCatchUpPriority(.longestFirst)
        model.setCatchUpUsePlaybackSpeeds(false)

        XCTAssertEqual(
            store.loadCatchUpPlannerPreferences(),
            CatchUpPlannerPreferences(dailyMinutes: 60, scope: .inProgressOnly, priority: .longestFirst, usePlaybackSpeeds: false)
        )
        XCTAssertEqual(model.catchUpPlan.episodes.count, 1)

        XCTAssertFalse(model.applyCatchUpDailyMinutesText("999"))
        XCTAssertEqual(model.catchUpPlannerErrorText, CatchUpPlannerError.invalidDailyMinutes.message)
        XCTAssertTrue(model.applyCatchUpDailyMinutesText("30"))
        XCTAssertEqual(model.catchUpPlannerPreferences.dailyMinutes, 30)
    }

    func testShowSelectionQueuingPlayingAndCopyWork() {
        let (model, tracks, _) = makeModel()
        let swiftKey = ShowIdentity.key(for: tracks[0])!
        model.selectCatchUpShow(swiftKey)
        XCTAssertEqual(model.catchUpSelectedShowName, "Swift Daily")
        XCTAssertEqual(model.catchUpPlan.episodes.count, 2)

        let queued = model.queueTodayCatchUpPlan()
        XCTAssertEqual(queued, 2)
        XCTAssertEqual(model.queue.map(\.id), [tracks[0].id, tracks[1].id])

        XCTAssertTrue(model.playFirstCatchUpEpisode())
        XCTAssertEqual(model.currentTrack?.id, tracks[0].id)

        let pasteboard = NSPasteboard.withUniqueName()
        XCTAssertTrue(model.copyCatchUpPlan(to: pasteboard))
        let copied = pasteboard.string(forType: .string) ?? ""
        XCTAssertTrue(copied.contains("Catch-Up Plan: Swift Daily"))
        XCTAssertTrue(copied.contains("Concurrency Deep Dive"))
    }

    func testCatchUpPlannerViewBuildsEmptyAndPopulated() {
        let (populated, _, _) = makeModel()
        let populatedHost = NSHostingView(rootView: CatchUpPlannerView(model: populated) {})
        populatedHost.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
        populatedHost.layoutSubtreeIfNeeded()
        XCTAssertEqual(populatedHost.frame.width, 800)

        let emptyModel = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        let emptyHost = NSHostingView(rootView: CatchUpPlannerView(model: emptyModel) {})
        emptyHost.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
        emptyHost.layoutSubtreeIfNeeded()
        XCTAssertEqual(emptyHost.frame.width, 800)
    }
}
