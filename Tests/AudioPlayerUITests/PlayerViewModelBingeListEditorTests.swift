import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelBingeListEditorTests: XCTestCase {
    private var store: InMemoryLibraryStore!

    private func makeModel() -> (PlayerViewModel, [AudioTrack]) {
        let e3 = AudioTrack(url: URL(fileURLWithPath: "/p/daily-3.mp3"), title: "S1E03 Third", artist: "Host", album: "Daily", duration: 1200, kind: .podcast)
        let e1 = AudioTrack(url: URL(fileURLWithPath: "/p/daily-1.mp3"), title: "S1E01 First", artist: "Host", album: "Daily", duration: 1800, kind: .podcast)
        let e2 = AudioTrack(url: URL(fileURLWithPath: "/p/daily-2.mp3"), title: "S1E02 Second", artist: "Host", album: "Daily", duration: 1500, kind: .podcast)
        let e5 = AudioTrack(url: URL(fileURLWithPath: "/p/daily-5.mp3"), title: "S1E05 Fifth", artist: "Host", album: "Daily", duration: 900, kind: .podcast)
        let other = AudioTrack(url: URL(fileURLWithPath: "/p/other-1.mp3"), title: "Episode 1 Elsewhere", artist: "Guest", album: "Other Show", duration: 600, kind: .podcast)
        let tracks = [e3, e1, e2, e5, other]
        store = InMemoryLibraryStore(tracks: tracks)
        store.saveListeningStatuses([
            ListeningStatusRecord(trackID: e1.id, status: .played),
            ListeningStatusRecord(trackID: e2.id, status: .inProgress)
        ])
        let resumeStore = InMemoryResumePositionStore()
        resumeStore.save(position: 500, duration: 1500, for: e2.id)
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine(), resumeStore: resumeStore)
        controller.analyzesSilenceOnLoad = false
        let model = PlayerViewModel(library: tracks, controller: controller, libraryStore: store)
        return (model, tracks)
    }

    func testExcludeAndIncludeEpisodeUpdatesPlanQueueAndPersistence() {
        let (model, tracks) = makeModel()
        XCTAssertTrue(model.excludeBingeEpisode(trackID: tracks[0].id))
        XCTAssertEqual(model.bingePlan.episodes.map(\.title), ["S1E02 Second", "S1E05 Fifth"])
        XCTAssertEqual(model.bingeExcludedEpisodes.map(\.title), ["S1E03 Third"])
        XCTAssertTrue(model.isBingeEpisodeExcluded(trackID: tracks[0].id))
        XCTAssertEqual(model.bingeExcludedText, "1 excluded episode kept out of this binge")
        XCTAssertEqual(model.bingeBuilderStatusText, "Excluded S1E03 Third from the binge")
        XCTAssertEqual(model.bingeBuilderButtonTitle, "Binge (2)")

        XCTAssertFalse(model.excludeBingeEpisode(trackID: tracks[0].id))
        XCTAssertEqual(model.bingeBuilderErrorText, "That episode is not in the current binge")

        XCTAssertEqual(model.addBingeToUpNext(), 2)
        XCTAssertEqual(model.queue.map(\.title), ["S1E02 Second", "S1E05 Fifth"])

        let reloaded = PlayerViewModel(library: tracks, controller: PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine()), libraryStore: store)
        XCTAssertEqual(reloaded.bingeExcludedEpisodes.map(\.title), ["S1E03 Third"])

        XCTAssertTrue(model.includeBingeEpisode(trackID: tracks[0].id))
        XCTAssertEqual(model.bingePlan.episodes.map(\.title), ["S1E02 Second", "S1E03 Third", "S1E05 Fifth"])
        XCTAssertNil(model.bingeExcludedText)
        XCTAssertEqual(model.bingeBuilderStatusText, "Included S1E03 Third again")
        XCTAssertFalse(model.includeBingeEpisode(trackID: tracks[0].id))
        XCTAssertEqual(model.bingeBuilderErrorText, "That episode is not excluded from this binge")
        XCTAssertTrue(store.loadBingeBuilderPreferences().showEdits.isEmpty)
    }

    func testRestoreExcludedBringsBackEveryExcludedEpisodeOfTheShow() {
        let (model, tracks) = makeModel()
        XCTAssertEqual(model.restoreExcludedBingeEpisodes(), 0)
        XCTAssertEqual(model.bingeBuilderErrorText, "No excluded episodes to restore")
        XCTAssertTrue(model.excludeBingeEpisode(trackID: tracks[0].id))
        XCTAssertTrue(model.excludeBingeEpisode(trackID: tracks[3].id))
        XCTAssertEqual(model.bingeExcludedText, "2 excluded episodes kept out of this binge")
        XCTAssertEqual(model.restoreExcludedBingeEpisodes(), 2)
        XCTAssertEqual(model.bingeBuilderStatusText, "Restored 2 excluded episodes")
        XCTAssertEqual(model.bingePlan.episodes.count, 3)
    }

    func testExclusionsAreKeptPerShow() {
        let (model, tracks) = makeModel()
        XCTAssertTrue(model.excludeBingeEpisode(trackID: tracks[2].id))
        model.selectBingeShow(ShowIdentity.key(for: tracks[4]))
        XCTAssertTrue(model.bingeExcludedEpisodes.isEmpty)
        XCTAssertEqual(model.bingePlan.episodes.map(\.title), ["Episode 1 Elsewhere"])
        model.selectBingeShow(ShowIdentity.key(for: tracks[0]))
        XCTAssertEqual(model.bingeExcludedEpisodes.map(\.title), ["S1E02 Second"])
    }

    func testMoveUpAndDownReorderTheBingeAndQueueFollowsCustomOrder() {
        let (model, tracks) = makeModel()
        XCTAssertFalse(model.bingeUsesManualOrder)
        XCTAssertFalse(model.canMoveBingeEpisodeUp(trackID: tracks[2].id))
        XCTAssertFalse(model.canMoveBingeEpisodeDown(trackID: tracks[3].id))
        XCTAssertFalse(model.moveBingeEpisodeUp(trackID: tracks[2].id))
        XCTAssertEqual(model.bingeBuilderErrorText, "That episode is already first")
        XCTAssertFalse(model.moveBingeEpisodeDown(trackID: tracks[3].id))
        XCTAssertEqual(model.bingeBuilderErrorText, "That episode is already last")

        XCTAssertTrue(model.moveBingeEpisodeUp(trackID: tracks[3].id))
        XCTAssertEqual(model.bingePlan.episodes.map(\.title), ["S1E02 Second", "S1E05 Fifth", "S1E03 Third"])
        XCTAssertEqual(model.bingeBuilderStatusText, "Moved S1E05 Fifth to position 2")
        XCTAssertTrue(model.moveBingeEpisodeUp(trackID: tracks[3].id))
        XCTAssertEqual(model.bingePlan.episodes.map(\.title), ["S1E05 Fifth", "S1E02 Second", "S1E03 Third"])
        XCTAssertTrue(model.moveBingeEpisodeDown(trackID: tracks[3].id))
        XCTAssertEqual(model.bingePlan.episodes.map(\.title), ["S1E02 Second", "S1E05 Fifth", "S1E03 Third"])
        XCTAssertTrue(model.bingeUsesManualOrder)
        XCTAssertEqual(model.bingeOrderText, "Custom Order")
        XCTAssertFalse(model.moveBingeEpisodeUp(trackID: tracks[4].id))
        XCTAssertEqual(model.bingeBuilderErrorText, "That episode is not in the current binge")

        XCTAssertEqual(model.addBingeToUpNext(), 3)
        XCTAssertEqual(model.queue.map(\.title), ["S1E02 Second", "S1E05 Fifth", "S1E03 Third"])

        let reloaded = PlayerViewModel(library: tracks, controller: PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine()), libraryStore: store)
        XCTAssertEqual(reloaded.bingePlan.episodes.map(\.title), ["S1E02 Second", "S1E05 Fifth", "S1E03 Third"])

        XCTAssertTrue(model.resetBingeManualOrder())
        XCTAssertEqual(model.bingePlan.episodes.map(\.title), ["S1E02 Second", "S1E03 Third", "S1E05 Fifth"])
        XCTAssertEqual(model.bingeBuilderStatusText, "Restored Series Order")
        XCTAssertFalse(model.resetBingeManualOrder())
        XCTAssertEqual(model.bingeBuilderErrorText, "The binge already follows Series Order")
    }

    func testChoosingAnOrderClearsTheCustomOrder() {
        let (model, tracks) = makeModel()
        XCTAssertTrue(model.moveBingeEpisodeDown(trackID: tracks[2].id))
        XCTAssertTrue(model.bingeUsesManualOrder)
        model.setBingeOrder(.newestFirst)
        XCTAssertFalse(model.bingeUsesManualOrder)
        XCTAssertEqual(model.bingeOrderText, "Newest First")
        XCTAssertEqual(model.bingePlan.episodes.map(\.title), ["S1E05 Fifth", "S1E03 Third", "S1E02 Second"])
    }

    func testProgressTextReflectsPlayedEpisodesOfTheSelectedShow() {
        let (model, tracks) = makeModel()
        XCTAssertEqual(model.bingeProgress.episodeCount, 4)
        XCTAssertEqual(model.bingeProgress.playedCount, 1)
        XCTAssertEqual(model.bingeProgress.percent, 25)
        XCTAssertEqual(model.bingeProgressText, "1 of 4 episodes played (25%), 1 in progress, 52 min left in the show")
        XCTAssertEqual(model.bingeProgressFraction, 0.25, accuracy: 0.001)

        model.selectBingeShow(ShowIdentity.key(for: tracks[4]))
        XCTAssertEqual(model.bingeProgressText, "0 of 1 episode played (0%), 10 min left in the show")

        let empty = PlayerViewModel(library: [], controller: PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine()), libraryStore: InMemoryLibraryStore())
        XCTAssertNil(empty.bingeProgressText)
        XCTAssertFalse(empty.excludeBingeEpisode(trackID: UUID()))
        XCTAssertEqual(empty.bingeBuilderErrorText, "There is no show to edit")
    }

    func testBingeBuilderViewRendersEditorControlsAndExcludedSection() {
        let (model, tracks) = makeModel()
        XCTAssertTrue(model.excludeBingeEpisode(trackID: tracks[0].id))
        XCTAssertTrue(model.moveBingeEpisodeDown(trackID: tracks[2].id))
        model.presentBingeBuilder()
        let view = BingeBuilderView(model: model) {}
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 900, height: 640)
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.width, 0)
        XCTAssertEqual(model.bingeExcludedEpisodes.count, 1)
        XCTAssertTrue(model.bingeUsesManualOrder)
    }
}
