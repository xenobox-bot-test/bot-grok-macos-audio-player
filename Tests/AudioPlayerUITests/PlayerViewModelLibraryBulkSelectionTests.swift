import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class BulkSelectionStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1
    var volume: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        duration = 600
        currentTime = 0
    }

    func play() -> Bool {
        isPlaying = true
        return true
    }

    func pause() {
        isPlaying = false
    }

    func stop() {
        isPlaying = false
        currentTime = 0
    }
}

@MainActor
final class PlayerViewModelLibraryBulkSelectionTests: XCTestCase {
    private var store: InMemoryLibraryBulkSelectionStore!
    private var tracks: [AudioTrack]!

    override func setUp() async throws {
        store = InMemoryLibraryBulkSelectionStore()
        tracks = [
            AudioTrack(url: URL(fileURLWithPath: "/lib/ep1.mp3"), title: "Episode 1", album: "Daily Tech", duration: 600, kind: .podcast),
            AudioTrack(url: URL(fileURLWithPath: "/lib/ep2.mp3"), title: "Episode 2", album: "Daily Tech", duration: 1200, kind: .podcast),
            AudioTrack(url: URL(fileURLWithPath: "/lib/ep3.mp3"), title: "Episode 3", album: "Daily Tech", duration: 900, kind: .podcast)
        ]
    }

    private func makeModel(state: LibraryBulkSelectionState = .standard, warning: String? = nil) -> PlayerViewModel {
        store = InMemoryLibraryBulkSelectionStore(state: state, simulatedRecoveryWarning: warning)
        let controller = PlaybackController(playlist: Playlist(), engine: BulkSelectionStubEngine())
        return PlayerViewModel(library: tracks, controller: controller, libraryBulkSelectionStore: store)
    }

    func testSelectionModeTogglesTracksSelectsVisibleAndPersists() {
        let model = makeModel()
        XCTAssertFalse(model.isLibraryBulkSelecting)
        model.setLibraryBulkSelecting(true)
        XCTAssertTrue(model.isLibraryBulkSelecting)

        XCTAssertTrue(model.toggleLibraryBulkSelection(trackID: tracks[1].id))
        XCTAssertTrue(model.isLibraryBulkSelected(tracks[1].id))
        XCTAssertEqual(model.libraryBulkButtonTitle, "Bulk Select (1)")
        XCTAssertTrue(model.toggleLibraryBulkSelection(trackID: tracks[1].id))
        XCTAssertFalse(model.isLibraryBulkSelected(tracks[1].id))

        XCTAssertFalse(model.toggleLibraryBulkSelection(trackID: UUID()))
        XCTAssertEqual(model.libraryBulkSelectionErrorText, LibraryBulkSelectionError.trackNotSelectable.message)

        XCTAssertEqual(model.selectAllVisibleTracksForBulkSelection(), 3)
        XCTAssertEqual(model.libraryBulkSelectedTrackIDs, tracks.map(\.id))
        XCTAssertEqual(model.libraryBulkSelectionSummaryText, "3 tracks selected, 45 min")
        XCTAssertGreaterThanOrEqual(store.saveCount, 3)

        model.setLibraryBulkSelecting(false)
        XCTAssertTrue(model.libraryBulkSelection.selectedTrackIDs.isEmpty)
    }

    func testBulkMarkPlayedAndUndoRestoresPreviousStatuses() {
        let model = makeModel()
        XCTAssertEqual(model.performLibraryBulkAction(.markPlayed), 0)
        XCTAssertEqual(model.libraryBulkSelectionErrorText, LibraryBulkSelectionError.nothingSelected.message)

        model.toggleLibraryBulkSelection(trackID: tracks[0].id)
        model.toggleLibraryBulkSelection(trackID: tracks[2].id)
        XCTAssertTrue(model.markPlayed(trackID: tracks[2].id))

        XCTAssertEqual(model.performLibraryBulkAction(.markPlayed), 1)
        XCTAssertEqual(model.libraryBulkSelectionStatusText, "Marked played 1 track, skipped 1")
        XCTAssertEqual(model.listeningStatus(for: tracks[0].id), .played)
        XCTAssertTrue(model.canUndoLibraryBulkAction)
        XCTAssertEqual(model.libraryBulkUndoTitle, "Undo Mark Played")

        XCTAssertEqual(model.performLibraryBulkAction(.markPlayed), 0)
        XCTAssertEqual(model.libraryBulkSelectionErrorText, LibraryBulkSelectionError.noTracksChanged(.markPlayed).message)
        XCTAssertTrue(model.canUndoLibraryBulkAction)

        XCTAssertEqual(model.undoLibraryBulkAction(), 1)
        XCTAssertEqual(model.listeningStatus(for: tracks[0].id), .unplayed)
        XCTAssertEqual(model.listeningStatus(for: tracks[2].id), .played)
        XCTAssertFalse(model.canUndoLibraryBulkAction)
        XCTAssertEqual(model.undoLibraryBulkAction(), 0)
        XCTAssertEqual(model.libraryBulkSelectionErrorText, LibraryBulkSelectionError.nothingToUndo.message)
    }

    func testBulkQueuePlayNextFavoritesAndHideWithUndo() {
        let model = makeModel()
        model.selectAllVisibleTracksForBulkSelection()

        XCTAssertEqual(model.performLibraryBulkAction(.addToQueue), 3)
        XCTAssertEqual(model.queue.map(\.id), tracks.map(\.id))
        XCTAssertEqual(model.undoLibraryBulkAction(), 3)
        XCTAssertTrue(model.queue.isEmpty)

        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        model.clearLibraryBulkSelection()
        model.toggleLibraryBulkSelection(trackID: tracks[1].id)
        model.toggleLibraryBulkSelection(trackID: tracks[2].id)
        XCTAssertEqual(model.performLibraryBulkAction(.playNext), 2)
        XCTAssertEqual(Array(model.queue.prefix(3)).map(\.id), [tracks[0].id, tracks[1].id, tracks[2].id])

        XCTAssertEqual(model.performLibraryBulkAction(.addFavorite), 2)
        XCTAssertTrue(model.isFavorite(tracks[1].id))
        XCTAssertEqual(model.undoLibraryBulkAction(), 2)
        XCTAssertFalse(model.isFavorite(tracks[1].id))

        XCTAssertEqual(model.performLibraryBulkAction(.addToListenLater), 2)
        XCTAssertTrue(model.isInListenLater(tracks[2].id))
        XCTAssertEqual(model.undoLibraryBulkAction(), 2)
        XCTAssertFalse(model.isInListenLater(tracks[2].id))

        XCTAssertEqual(model.performLibraryBulkAction(.hide), 2)
        XCTAssertTrue(model.isTrackHidden(tracks[1].id))
        XCTAssertEqual(model.libraryBulkSelectedTrackIDs.count, 2)
        XCTAssertEqual(model.undoLibraryBulkAction(), 2)
        XCTAssertFalse(model.isTrackHidden(tracks[1].id))
        XCTAssertEqual(model.libraryBulkRecentActionsNewestFirst.first, "Undid Hide for 2 tracks")
    }

    func testStoredSelectionDropsMissingTracksAndShowsRecoveryWarning() {
        let missing = UUID()
        let model = makeModel(
            state: LibraryBulkSelectionState(isSelecting: true, selectedTrackIDs: [tracks[0].id, missing]),
            warning: "Bulk selection file was corrupted and reset."
        )
        XCTAssertEqual(model.libraryBulkSelectionRecoveryWarningText, "Bulk selection file was corrupted and reset.")
        model.refresh()
        XCTAssertEqual(model.libraryBulkSelection.selectedTrackIDs, [tracks[0].id])
        model.dismissLibraryBulkSelectionRecoveryWarning()
        XCTAssertNil(model.libraryBulkSelectionRecoveryWarningText)
        model.presentLibraryBulkSelection()
        XCTAssertTrue(model.isLibraryBulkSelectionPresented)
        model.closeLibraryBulkSelection()
        XCTAssertFalse(model.isLibraryBulkSelectionPresented)
    }

    func testLibraryBulkSelectionViewBuilds() {
        let model = makeModel(state: LibraryBulkSelectionState(isSelecting: true))
        let view = LibraryBulkSelectionView(model: model, onClose: {})
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 640, height: 620)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, 640)
    }
}
