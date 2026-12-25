import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelPinnedTrackTests: XCTestCase {
    private let alpha = AudioTrack(url: URL(fileURLWithPath: "/tmp/pin-alpha.mp3"), title: "Alpha", artist: "Show A", duration: 300, kind: .podcast)
    private let beta = AudioTrack(url: URL(fileURLWithPath: "/tmp/pin-beta.mp3"), title: "Beta", artist: "Show B", duration: 200, kind: .podcast)
    private let gamma = AudioTrack(url: URL(fileURLWithPath: "/tmp/pin-gamma.mp3"), title: "Gamma", artist: "Show A", duration: 100, kind: .podcast)

    private func makeModel(store: (any LibraryStore)? = nil, queue: [AudioTrack] = []) -> PlayerViewModel {
        let controller = PlaybackController(
            playlist: Playlist(tracks: queue),
            engine: StubAudioEngine()
        )
        return PlayerViewModel(library: [alpha, beta, gamma], controller: controller, libraryStore: store)
    }

    func testPinningMovesTrackToTheTopOfTheLibrary() {
        let model = makeModel()
        XCTAssertEqual(model.visibleTracks, [alpha, beta, gamma])

        XCTAssertTrue(model.togglePinned(trackID: gamma.id))

        XCTAssertTrue(model.isPinned(gamma.id))
        XCTAssertEqual(model.visibleTracks, [gamma, alpha, beta])
        XCTAssertEqual(model.pinToggleTitle(for: gamma.id), "Unpin from Top")
        XCTAssertEqual(model.pinToggleTitle(for: alpha.id), "Pin to Top")
    }

    func testNewestPinGoesAboveEarlierPins() {
        let model = makeModel()
        model.togglePinned(trackID: beta.id)
        model.togglePinned(trackID: gamma.id)

        XCTAssertEqual(model.pinnedTrackIDs, [gamma.id, beta.id])
        XCTAssertEqual(model.visibleTracks, [gamma, beta, alpha])
    }

    func testUnpinningReturnsTrackToItsSortedPlace() {
        let model = makeModel()
        model.setLibrarySortOrder(.shortestFirst)
        model.togglePinned(trackID: alpha.id)
        XCTAssertEqual(model.visibleTracks, [alpha, gamma, beta])

        XCTAssertTrue(model.togglePinned(trackID: alpha.id))

        XCTAssertFalse(model.isPinned(alpha.id))
        XCTAssertEqual(model.visibleTracks, [gamma, beta, alpha])
    }

    func testPinnedTracksStayOnTopWhenTheSortChanges() {
        let model = makeModel()
        model.togglePinned(trackID: beta.id)
        model.setLibrarySortOrder(.titleDescending)

        XCTAssertEqual(model.visibleTracks, [beta, gamma, alpha])
    }

    func testPinningAnUnknownTrackChangesNothing() {
        let model = makeModel()
        XCTAssertFalse(model.togglePinned(trackID: UUID()))
        XCTAssertEqual(model.pinnedTrackIDs, [])
        XCTAssertFalse(model.setPinned(false, trackID: alpha.id))
    }

    func testSearchHidesPinnedTracksThatDoNotMatchButKeepsMatchingPinsFirst() {
        let model = makeModel()
        model.togglePinned(trackID: gamma.id)
        model.togglePinned(trackID: beta.id)
        model.searchText = "mma"

        XCTAssertEqual(model.visibleTracks.first, gamma)
        XCTAssertFalse(model.visibleTracks.contains(beta))
    }

    func testPinnedSummaryAndUnpinAll() {
        let model = makeModel()
        XCTAssertFalse(model.showsPinnedTracksSummary)
        XCTAssertFalse(model.canUnpinAllTracks)

        model.togglePinned(trackID: beta.id)
        XCTAssertEqual(model.pinnedTracksSummaryText, "1 pinned track at the top")
        XCTAssertEqual(model.unpinAllTracksButtonTitle, "Unpin")

        model.togglePinned(trackID: alpha.id)
        XCTAssertTrue(model.showsPinnedTracksSummary)
        XCTAssertEqual(model.pinnedTracksSummaryText, "2 pinned tracks at the top")
        XCTAssertEqual(model.unpinAllTracksButtonTitle, "Unpin All")

        XCTAssertEqual(model.unpinAllTracks(), 2)
        XCTAssertEqual(model.visibleTracks, [alpha, beta, gamma])
        XCTAssertEqual(model.unpinAllTracks(), 0)
        XCTAssertFalse(model.showsPinnedTracksSummary)
    }

    func testUpNextKeepsItsOrderWhenATrackIsPinned() {
        let model = makeModel(queue: [alpha, beta, gamma])
        model.togglePinned(trackID: gamma.id)
        model.select(section: .queue)

        XCTAssertFalse(model.isPinningAvailable)
        XCTAssertEqual(model.visibleTracks, [alpha, beta, gamma])
        XCTAssertFalse(model.showsPinnedTracksSummary)
        XCTAssertTrue(model.isPinned(gamma.id))
    }

    func testGroupingByShowPutsPinnedTracksInTheirOwnTopSection() {
        let model = makeModel()
        model.setLibraryGroupingByShow(true)
        model.togglePinned(trackID: gamma.id)

        let groups = model.visibleShowGroups
        XCTAssertEqual(groups.first?.id, LibraryShowGrouping.pinnedGroupID)
        XCTAssertEqual(groups.first?.title, "Pinned")
        XCTAssertEqual(groups.first?.tracks, [gamma])
        XCTAssertEqual(groups.dropFirst().flatMap(\.tracks), [alpha, beta])
        XCTAssertFalse(groups.dropFirst().flatMap(\.tracks).contains(gamma))
    }

    func testRemovingAPinnedTrackFromTheLibraryDropsItsPin() {
        let model = makeModel()
        model.togglePinned(trackID: beta.id)
        model.togglePinned(trackID: gamma.id)

        XCTAssertTrue(model.removeFromLibrary(trackID: beta.id))

        XCTAssertEqual(model.pinnedTrackIDs, [gamma.id])
    }

    func testPinsSurviveRelaunchThroughTheLibraryStore() {
        let store = InMemoryLibraryStore()
        let model = makeModel(store: store)
        model.togglePinned(trackID: gamma.id)
        model.togglePinned(trackID: beta.id)

        let relaunched = makeModel(store: store)
        XCTAssertEqual(relaunched.pinnedTrackIDs, [beta.id, gamma.id])
        XCTAssertEqual(relaunched.visibleTracks, [beta, gamma, alpha])

        relaunched.unpinAllTracks()
        XCTAssertEqual(makeModel(store: store).pinnedTrackIDs, [])
    }
}
