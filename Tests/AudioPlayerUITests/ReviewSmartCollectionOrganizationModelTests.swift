import Foundation
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ReviewSmartCollectionOrganizationModelTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var library: ReviewNotesLibraryModel!
    private var currentTime = Date(timeIntervalSince1970: 1_800_000_000)

    private var replay: ReviewReplayModel { player.reviewReplay }

    private func store() -> StudyFileStore<ReviewReplayState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("replay.json"))
    }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("review-sc-org-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "Learning Habits", duration: 1_200, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("second.mp3"), title: "Science Weekly", duration: 900, kind: .podcast)
        player = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: StubAudioEngine())
        )
        player.currentDate = { [weak self] in self?.currentTime ?? Date(timeIntervalSince1970: 1_800_000_000) }
        engine = StubAudioEngine()
        replay.configureEngine(engine, automaticTimer: false)
        replay.attach(store())
        replay.open(player: player)

        XCTAssertTrue(replay.createPlaylist(title: "Morning Review"))
        XCTAssertTrue(replay.addClip(trackID: first.id, title: "Recall", start: "0:10", end: "0:30", notes: "Practice recall"))
        XCTAssertTrue(replay.addClip(trackID: second.id, title: "Stars", start: "1:00", end: "1:30", notes: "Look at the sky"))
        library = ReviewNotesLibraryModel(replay: replay)
    }

    override func tearDown() async throws {
        replay.pause()
        library = nil
        try? FileManager.default.removeItem(at: directory)
    }

    func testPinDuplicateUsageTrackingAndUndoPersistCleanly() throws {
        library.query.text = "recall"
        let firstID = try XCTUnwrap(library.saveSmartCollection(name: "Recall Notes"))
        library.query.text = "sky"
        let secondID = try XCTUnwrap(library.saveSmartCollection(name: "Sky Notes"))

        let undoBeforeOpen = replay.undoStack.count
        XCTAssertTrue(library.openSmartCollection(secondID))
        currentTime = currentTime.addingTimeInterval(60)
        XCTAssertTrue(library.openSmartCollection(secondID))
        XCTAssertEqual(replay.undoStack.count, undoBeforeOpen)
        XCTAssertEqual(replay.saved.smartCollection(secondID)?.openCount, 2)
        XCTAssertEqual(try store().load()?.smartCollection(secondID)?.openCount, 2)

        library.smartCollectionSortOrder = .mostUsed
        XCTAssertEqual(library.displayedSmartCollectionSummaries.map(\.id), [secondID, firstID])

        XCTAssertTrue(library.togglePinSmartCollection(firstID))
        XCTAssertTrue(library.hasPinnedSmartCollections)
        XCTAssertFalse(library.canManuallyReorderSmartCollections)
        XCTAssertEqual(library.displayedSmartCollectionSummaries.map(\.id), [firstID, secondID])
        XCTAssertEqual(library.smartCollectionUsageSummary(try XCTUnwrap(replay.saved.smartCollection(firstID))), "Pinned")
        XCTAssertEqual(library.smartCollectionUsageSummary(try XCTUnwrap(replay.saved.smartCollection(secondID))), "Opened 2 times")

        let copyID = try XCTUnwrap(library.duplicateSmartCollection(firstID))
        XCTAssertEqual(library.activeSmartCollectionID, copyID)
        XCTAssertEqual(replay.saved.smartCollection(copyID)?.name, "Recall Notes Copy")
        XCTAssertEqual(replay.saved.smartCollection(copyID)?.isPinned, false)

        XCTAssertTrue(replay.undo())
        XCTAssertNil(replay.saved.smartCollection(copyID))
        XCTAssertTrue(replay.undo())
        XCTAssertEqual(replay.saved.smartCollection(firstID)?.isPinned, false)
        XCTAssertEqual(try store().load(), replay.saved)
    }

    func testSearchFilterAndMissingCollectionErrors() throws {
        library.query.text = "recall"
        let recallID = try XCTUnwrap(library.saveSmartCollection(name: "Recall"))
        library.query.text = "sky"
        let skyID = try XCTUnwrap(library.saveSmartCollection(name: "Sky"))

        library.smartCollectionSearchText = "sky"
        XCTAssertEqual(library.displayedSmartCollectionSummaries.map(\.id), [skyID])
        XCTAssertFalse(library.canManuallyReorderSmartCollections)
        library.clearSmartCollectionSearch()
        XCTAssertEqual(library.displayedSmartCollectionSummaries.map(\.id), [recallID, skyID])
        XCTAssertTrue(library.canManuallyReorderSmartCollections)

        XCTAssertFalse(library.togglePinSmartCollection(UUID()))
        XCTAssertNotNil(library.errorText)
        XCTAssertNil(library.duplicateSmartCollection(UUID()))
        XCTAssertNotNil(library.errorText)

        let view = ReviewSmartCollectionOrganizationBar(library: library)
        _ = view.body
    }

    func testDuplicatingCollectionClearsPreviousFilterAndSelection() throws {
        library.query.text = "recall"
        let firstID = try XCTUnwrap(library.saveSmartCollection(name: "Recall"))
        XCTAssertTrue(library.openSmartCollection(firstID))
        let entry = try XCTUnwrap(replay.saved.notesLibraryEntries().first)
        library.showingNewOnlyForSmartCollection = true
        library.selection = [entry.location]
        library.selectionAnchor = entry.location

        XCTAssertNil(library.duplicateSmartCollection(UUID()))
        XCTAssertTrue(library.showingNewOnlyForSmartCollection)
        XCTAssertEqual(library.selection, [entry.location])

        let copyID = try XCTUnwrap(library.duplicateSmartCollection(firstID))
        XCTAssertEqual(library.activeSmartCollectionID, copyID)
        XCTAssertFalse(library.showingNewOnlyForSmartCollection)
        XCTAssertTrue(library.selection.isEmpty)
        XCTAssertNil(library.selectionAnchor)
        XCTAssertEqual(try store().load(), replay.saved)

        XCTAssertTrue(replay.undo())
        XCTAssertNil(replay.saved.smartCollection(copyID))
        XCTAssertTrue(replay.redo())
        XCTAssertNotNil(replay.saved.smartCollection(copyID))
    }
}
