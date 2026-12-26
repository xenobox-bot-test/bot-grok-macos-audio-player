import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class MiniPlayerUpNextEditStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        duration = 600
        currentTime = 0
    }

    func play() -> Bool {
        isPlaying = true
        return true
    }

    func pause() { isPlaying = false }

    func stop() {
        isPlaying = false
        currentTime = 0
    }
}

@MainActor
final class PlayerViewModelMiniPlayerUpNextEditTests: XCTestCase {
    private var tracks: [AudioTrack] = []
    private var model: PlayerViewModel!

    override func setUp() async throws {
        tracks = (0..<6).map { index in
            AudioTrack(url: URL(fileURLWithPath: "/lib/episode\(index).mp3"), title: "Episode \(index)", album: "Daily Show", duration: 600, kind: .podcast)
        }
        model = makeModel(currentIndex: 0)
        model.setMiniPlayerShowsUpNext(true)
        model.setMiniPlayerUpNextLimit(6)
    }

    private func makeModel(currentIndex: Int?) -> PlayerViewModel {
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: currentIndex.map { tracks[$0].id }),
            engine: MiniPlayerUpNextEditStubEngine()
        )
        return PlayerViewModel(library: tracks, controller: controller)
    }

    private func upNextTitles() -> [String] {
        model.upNextTracks.map(\.title)
    }

    func testPlayNextMovesAShownTrackToTheTopOfUpNext() {
        XCTAssertTrue(model.editMiniPlayerUpNext(trackID: tracks[3].id, .playNext))
        XCTAssertEqual(upNextTitles(), ["Episode 3", "Episode 1", "Episode 2", "Episode 4", "Episode 5"])
        XCTAssertEqual(model.currentTrack?.id, tracks[0].id)
        XCTAssertEqual(model.miniPlayerUpNextEditStatusText, "Episode 3 plays next")
        XCTAssertTrue(model.canUndoMiniPlayerUpNextEdit)
    }

    func testMoveUpAndMoveDownReorderOnlyTheChosenTrack() {
        XCTAssertTrue(model.editMiniPlayerUpNext(trackID: tracks[3].id, .moveUp))
        XCTAssertEqual(upNextTitles(), ["Episode 1", "Episode 3", "Episode 2", "Episode 4", "Episode 5"])
        XCTAssertEqual(model.miniPlayerUpNextEditStatusText, "Moved Episode 3 up in Up Next")
        XCTAssertTrue(model.editMiniPlayerUpNext(trackID: tracks[3].id, .moveDown))
        XCTAssertEqual(upNextTitles(), ["Episode 1", "Episode 2", "Episode 3", "Episode 4", "Episode 5"])
        XCTAssertEqual(model.miniPlayerUpNextEditStatusText, "Moved Episode 3 down in Up Next")
    }

    func testRemoveTakesTheTrackOutOfUpNextAndKeepsItInTheLibrary() {
        XCTAssertTrue(model.editMiniPlayerUpNext(trackID: tracks[2].id, .remove))
        XCTAssertEqual(upNextTitles(), ["Episode 1", "Episode 3", "Episode 4", "Episode 5"])
        XCTAssertTrue(model.library.contains { $0.id == tracks[2].id })
        XCTAssertEqual(model.currentTrack?.id, tracks[0].id)
        XCTAssertEqual(model.miniPlayerUpNextEditStatusText, "Removed Episode 2 from Up Next")
    }

    func testUndoRestoresTheOrderBeforeTheLastMiniPlayerChange() {
        XCTAssertTrue(model.editMiniPlayerUpNext(trackID: tracks[4].id, .playNext))
        XCTAssertTrue(model.undoMiniPlayerUpNextEdit())
        XCTAssertEqual(upNextTitles(), ["Episode 1", "Episode 2", "Episode 3", "Episode 4", "Episode 5"])
        XCTAssertNil(model.miniPlayerUpNextEditStatusText)
        XCTAssertFalse(model.canUndoMiniPlayerUpNextEdit)
        XCTAssertFalse(model.undoMiniPlayerUpNextEdit())
    }

    func testUndoPutsARemovedTrackBackAndDropsItsRemovedTracksRecord() {
        let recordsBefore = model.removedTracksLog.records.count
        XCTAssertTrue(model.editMiniPlayerUpNext(trackID: tracks[2].id, .remove))
        XCTAssertTrue(model.undoMiniPlayerUpNextEdit())
        XCTAssertEqual(upNextTitles(), ["Episode 1", "Episode 2", "Episode 3", "Episode 4", "Episode 5"])
        XCTAssertEqual(model.removedTracksLog.records.count, recordsBefore)
    }

    func testUndoExpiresWhenTheQueueChangesAfterwards() {
        XCTAssertTrue(model.editMiniPlayerUpNext(trackID: tracks[3].id, .moveUp))
        XCTAssertTrue(model.moveInUpNext(trackID: tracks[5].id, .top))
        XCTAssertFalse(model.canUndoMiniPlayerUpNextEdit)
        XCTAssertNil(model.miniPlayerUpNextEditStatusText)
        XCTAssertFalse(model.undoMiniPlayerUpNextEdit())
    }

    func testEdgesOfUpNextCannotMovePastTheEnds() {
        XCTAssertFalse(model.canEditMiniPlayerUpNext(trackID: tracks[1].id, .playNext))
        XCTAssertFalse(model.canEditMiniPlayerUpNext(trackID: tracks[1].id, .moveUp))
        XCTAssertFalse(model.editMiniPlayerUpNext(trackID: tracks[1].id, .moveUp))
        let last = model.miniPlayerUpNextTracks.last!
        XCTAssertFalse(model.canEditMiniPlayerUpNext(trackID: last.id, .moveDown))
        XCTAssertTrue(model.canEditMiniPlayerUpNext(trackID: tracks[1].id, .remove))
    }

    func testTracksBeyondTheMiniPlayerUpNextLimitCannotBeEditedThere() {
        model.setMiniPlayerUpNextLimit(3)
        let hidden = tracks[5].id
        XCTAssertFalse(model.miniPlayerUpNextTracks.contains { $0.id == hidden })
        XCTAssertFalse(model.canEditMiniPlayerUpNext(trackID: hidden, .playNext))
        XCTAssertFalse(model.editMiniPlayerUpNext(trackID: hidden, .remove))
        XCTAssertFalse(model.editMiniPlayerUpNext(trackID: tracks[0].id, .remove))
        XCTAssertEqual(upNextTitles().count, 5)
    }

    func testHiddenUpNextListDisablesMiniPlayerEdits() {
        model.setMiniPlayerShowsUpNext(false)
        XCTAssertFalse(model.canEditMiniPlayerUpNext(trackID: tracks[3].id, .playNext))
        XCTAssertFalse(model.editMiniPlayerUpNext(trackID: tracks[3].id, .playNext))
    }

    func testPositionTextFollowsTheUpNextOrderAfterAChange() {
        XCTAssertEqual(model.miniPlayerUpNextPositionText(for: tracks[3].id), "3")
        XCTAssertTrue(model.editMiniPlayerUpNext(trackID: tracks[3].id, .playNext))
        XCTAssertEqual(model.miniPlayerUpNextPositionText(for: tracks[3].id), "1")
        XCTAssertEqual(model.miniPlayerUpNextPositionText(for: tracks[1].id), "2")
        XCTAssertNil(model.miniPlayerUpNextPositionText(for: tracks[0].id))
    }

    func testDismissHidesTheStatusAndTheUndo() {
        XCTAssertTrue(model.editMiniPlayerUpNext(trackID: tracks[3].id, .moveDown))
        model.dismissMiniPlayerUpNextEditStatus()
        XCTAssertNil(model.miniPlayerUpNextEditStatusText)
        XCTAssertFalse(model.canUndoMiniPlayerUpNextEdit)
        XCTAssertEqual(upNextTitles(), ["Episode 1", "Episode 2", "Episode 4", "Episode 3", "Episode 5"])
    }

    func testShuffleKeepsTheCurrentTrackAndMovesTheChosenUpcomingTrackToTheTop() {
        model.toggleShuffle()
        XCTAssertTrue(model.isShuffleEnabled)
        let before = upNextTitles()
        let chosen = before[2]
        XCTAssertTrue(model.editMiniPlayerUpNext(trackID: tracks.first { $0.title == chosen }!.id, .playNext))
        XCTAssertEqual(upNextTitles().first, chosen)
        XCTAssertEqual(Set(upNextTitles()), Set(before))
        XCTAssertEqual(model.currentTrack?.id, tracks[0].id)
        XCTAssertTrue(model.undoMiniPlayerUpNextEdit())
        XCTAssertEqual(upNextTitles(), before)
    }

    func testUndoOfARemovalKeepsALibraryRemovalRecordedAfterwards() {
        XCTAssertTrue(model.editMiniPlayerUpNext(trackID: tracks[2].id, .remove))
        XCTAssertTrue(model.removeFromLibrary(trackID: tracks[4].id))
        XCTAssertTrue(model.canUndoMiniPlayerUpNextEdit)
        XCTAssertTrue(model.undoMiniPlayerUpNextEdit())
        XCTAssertEqual(upNextTitles(), ["Episode 1", "Episode 2", "Episode 3", "Episode 4", "Episode 5"])
        XCTAssertEqual(model.removedTracksLog.records.map(\.trackID), [tracks[4].id])
        XCTAssertEqual(model.removedTracksLog.records.map(\.source), [.library])
    }

    func testUndoOfAMoveKeepsALibraryRemovalRecordedAfterwards() {
        XCTAssertTrue(model.editMiniPlayerUpNext(trackID: tracks[3].id, .moveUp))
        XCTAssertTrue(model.removeFromLibrary(trackID: tracks[5].id))
        XCTAssertTrue(model.undoMiniPlayerUpNextEdit())
        XCTAssertEqual(upNextTitles(), ["Episode 1", "Episode 2", "Episode 3", "Episode 4", "Episode 5"])
        XCTAssertEqual(model.removedTracksLog.records.map(\.trackID), [tracks[5].id])
    }

    func testUndoOfARemovalKeepsEarlierRecordsWhenTheHistoryWasClearedAfterwards() {
        XCTAssertTrue(model.removeFromLibrary(trackID: tracks[5].id))
        XCTAssertTrue(model.editMiniPlayerUpNext(trackID: tracks[2].id, .remove))
        XCTAssertEqual(model.removedTracksLog.records.count, 2)
        XCTAssertEqual(model.clearRemovedTracks(), 2)
        XCTAssertTrue(model.undoMiniPlayerUpNextEdit())
        XCTAssertEqual(upNextTitles(), ["Episode 1", "Episode 2", "Episode 3", "Episode 4", "Episode 5"])
        XCTAssertTrue(model.removedTracksLog.records.isEmpty)
    }

    func testUndoOfARemovalDropsOnlyItsOwnRecordWhenAnotherRemovalFollowed() {
        XCTAssertTrue(model.removeFromLibrary(trackID: tracks[5].id))
        XCTAssertTrue(model.editMiniPlayerUpNext(trackID: tracks[2].id, .remove))
        XCTAssertTrue(model.removeFromLibrary(trackID: tracks[4].id))
        XCTAssertTrue(model.undoMiniPlayerUpNextEdit())
        XCTAssertEqual(upNextTitles(), ["Episode 1", "Episode 2", "Episode 3", "Episode 4", "Episode 5"])
        XCTAssertEqual(Set(model.removedTracksLog.records.map(\.trackID)), Set([tracks[4].id, tracks[5].id]))
    }
}
