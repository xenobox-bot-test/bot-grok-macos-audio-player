import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelBingeBuilderTests: XCTestCase {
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

    func testBingePlanOrdersShowInSeriesOrderAndSkipsPlayedEpisodes() {
        let (model, tracks) = makeModel()
        model.presentBingeBuilder()
        XCTAssertTrue(model.isBingeBuilderPresented)

        let plan = model.bingePlan
        XCTAssertEqual(plan.selectedShowName, "Daily")
        XCTAssertEqual(plan.episodes.map(\.title), ["S1E02 Second", "S1E03 Third", "S1E05 Fifth"])
        XCTAssertEqual(plan.episodes.map(\.numberLabel), ["S1 E2", "S1 E3", "S1 E5"])
        XCTAssertEqual(plan.totalRemainingSeconds, 1000 + 1200 + 900, accuracy: 0.01)
        XCTAssertEqual(model.bingeBuilderButtonTitle, "Binge (3)")
        XCTAssertEqual(model.bingeGapText, "Missing episodes Season 1: 4")
        XCTAssertEqual(model.bingeRemainingText(for: plan.episodes[0]), "17 min left")
        XCTAssertEqual(tracks.count, 5)

        model.closeBingeBuilder()
        XCTAssertFalse(model.isBingeBuilderPresented)
    }

    func testShowScopeOrderAndLimitChoicesPersist() {
        let (model, tracks) = makeModel()
        let otherKey = ShowIdentity.key(for: tracks[4])!
        model.selectBingeShow(otherKey)
        XCTAssertEqual(model.bingePlan.selectedShowName, "Other Show")
        XCTAssertEqual(model.bingePlan.episodes.map(\.title), ["Episode 1 Elsewhere"])

        model.selectBingeShow(ShowIdentity.key(for: tracks[0]))
        model.setBingeScope(.allEpisodes)
        model.setBingeOrder(.newestFirst)
        XCTAssertTrue(model.setBingeEpisodeLimit(2))
        XCTAssertEqual(model.bingePlan.episodes.map(\.title), ["S1E05 Fifth", "S1E03 Third"])
        XCTAssertEqual(model.bingePlan.matchingCountBeforeLimit, 4)

        XCTAssertFalse(model.applyBingeEpisodeLimitText("many"))
        XCTAssertEqual(model.bingeBuilderErrorText, "Enter a whole number of episodes")
        XCTAssertFalse(model.setBingeEpisodeLimit(5000))
        XCTAssertTrue(model.applyBingeEpisodeLimitText("0"))

        XCTAssertEqual(
            store.loadBingeBuilderPreferences(),
            BingeBuilderPreferences(scope: .allEpisodes, order: .newestFirst, episodeLimit: 0, selectedShowKey: ShowIdentity.key(for: tracks[0]))
        )
        let reloaded = PlayerViewModel(library: tracks, controller: PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine()), libraryStore: store)
        XCTAssertEqual(reloaded.bingeBuilderPreferences.order, .newestFirst)
        XCTAssertEqual(reloaded.bingeBuilderPreferences.scope, .allEpisodes)
    }

    func testStartFromDropsEarlierEpisodesAndRejectsForeignEpisode() {
        let (model, tracks) = makeModel()
        model.setBingeScope(.allEpisodes)
        model.setBingeStartFrom(trackID: tracks[0].id)
        XCTAssertEqual(model.bingePlan.episodes.map(\.title), ["S1E03 Third", "S1E05 Fifth"])
        XCTAssertEqual(model.bingeBuilderStatusText, "Starting from S1E03 Third")

        model.setBingeStartFrom(trackID: tracks[4].id)
        XCTAssertEqual(model.bingeBuilderErrorText, "That episode is not part of the selected show")
        XCTAssertEqual(model.bingePlan.startFromTrackID, tracks[0].id)

        model.setBingeStartFrom(trackID: nil)
        XCTAssertNil(model.bingePlan.startFromTrackID)
        XCTAssertEqual(model.bingePlan.episodes.count, 4)
    }

    func testAddReplaceAndPlayBingeBuildQueueInBingeOrder() {
        let (model, tracks) = makeModel()
        XCTAssertEqual(model.addBingeToUpNext(), 3)
        XCTAssertEqual(model.queue.map(\.title), ["S1E02 Second", "S1E03 Third", "S1E05 Fifth"])
        XCTAssertEqual(model.addBingeToUpNext(), 0)
        XCTAssertEqual(model.bingeBuilderStatusText, "Added 0 episodes to Up Next, 3 already in the queue")

        model.enqueueFromLibrary(trackID: tracks[4].id)
        XCTAssertEqual(model.replaceUpNextWithBinge(), 3)
        XCTAssertFalse(model.queue.contains(where: { $0.id == tracks[4].id }))
        XCTAssertEqual(Set(model.queue.map(\.id)), Set([tracks[2].id, tracks[0].id, tracks[3].id]))

        model.setBingeOrder(.newestFirst)
        XCTAssertTrue(model.playBinge())
        XCTAssertEqual(model.currentTrack?.id, tracks[3].id)
        let upcoming = model.queue.drop(while: { $0.id != tracks[3].id }).dropFirst().map(\.title)
        XCTAssertEqual(Array(upcoming.prefix(2)), ["S1E03 Third", "S1E02 Second"])
        XCTAssertEqual(model.bingeBuilderStatusText, "Playing S1E05 Fifth with 2 more in binge order")

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("binge-test-\(UUID().uuidString)"))
        XCTAssertTrue(model.copyBingePlan(to: pasteboard))
        XCTAssertTrue(pasteboard.string(forType: .string)?.hasPrefix("Binge: Daily (Newest First)") ?? false)
    }

    func testEmptyLibraryShowsNoShowsAndRefusesQueueActions() {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        let model = PlayerViewModel(library: [], controller: controller, libraryStore: InMemoryLibraryStore())
        XCTAssertEqual(model.bingeSummaryText, "No shows in the library")
        XCTAssertEqual(model.bingeBuilderButtonTitle, "Binge")
        XCTAssertFalse(model.canQueueBinge)
        XCTAssertEqual(model.addBingeToUpNext(), 0)
        XCTAssertFalse(model.playBinge())
        XCTAssertEqual(model.bingeBuilderErrorText, "There are no binge episodes to play")
        XCTAssertFalse(model.copyBingePlan(to: NSPasteboard(name: NSPasteboard.Name("binge-empty-\(UUID().uuidString)"))))
    }

    func testBingeBuilderViewAndRootToolbarRender() {
        let (model, _) = makeModel()
        model.presentBingeBuilder()
        let view = BingeBuilderView(model: model) {}
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 800, height: 560)
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.width, 0)

        let root = NSHostingView(rootView: AudioPlayerRootView(model: model))
        root.frame = NSRect(x: 0, y: 0, width: 1100, height: 700)
        root.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(root.fittingSize.height, 0)
    }
}
