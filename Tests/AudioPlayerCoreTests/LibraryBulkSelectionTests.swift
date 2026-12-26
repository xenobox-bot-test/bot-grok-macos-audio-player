import XCTest
@testable import AudioPlayerCore

final class LibraryBulkSelectionTests: XCTestCase {
    func testToggleAddsRemovesAndRejectsFullSelection() {
        var state = LibraryBulkSelectionState(selectedTrackIDs: [])
        let first = UUID()
        state = try! LibraryBulkSelectionEngine.toggling(first, in: state).get()
        XCTAssertEqual(state.selectedTrackIDs, [first])
        state = try! LibraryBulkSelectionEngine.toggling(first, in: state).get()
        XCTAssertTrue(state.selectedTrackIDs.isEmpty)

        let many = (0..<LibraryBulkSelectionState.maximumSelection).map { _ in UUID() }
        let full = LibraryBulkSelectionState(selectedTrackIDs: many + [UUID()])
        XCTAssertEqual(full.selectedCount, LibraryBulkSelectionState.maximumSelection)
        switch LibraryBulkSelectionEngine.toggling(UUID(), in: full) {
        case .success:
            XCTFail("Expected selectionFull")
        case .failure(let error):
            XCTAssertEqual(error, .selectionFull)
        }
        let removable = try! LibraryBulkSelectionEngine.toggling(many[0], in: full).get()
        XCTAssertEqual(removable.selectedCount, LibraryBulkSelectionState.maximumSelection - 1)
    }

    func testSelectingDeduplicatesOrdersByVisibleListAndKeepsPresentTracks() {
        let a = UUID()
        let b = UUID()
        let c = UUID()
        let missing = UUID()
        var state = LibraryBulkSelectionState(selectedTrackIDs: [c, a, c])
        XCTAssertEqual(state.selectedTrackIDs, [c, a])
        state = LibraryBulkSelectionEngine.selecting([a, b], in: state)
        XCTAssertEqual(state.selectedTrackIDs, [c, a, b])
        XCTAssertEqual(LibraryBulkSelectionEngine.orderedSelection(state, visibleOrder: [a, b, c]), [a, b, c])
        XCTAssertEqual(LibraryBulkSelectionEngine.orderedSelection(state, visibleOrder: [b]), [b, c, a])

        state.undoRecord = LibraryBulkUndoRecord(action: .hide, snapshots: [
            LibraryBulkTrackSnapshot(trackID: missing, listeningStatus: .unplayed, wasFavorite: false, wasHidden: false, wasInListenLater: false, wasInQueue: false, changed: true),
            LibraryBulkTrackSnapshot(trackID: a, listeningStatus: .played, wasFavorite: true, wasHidden: false, wasInListenLater: false, wasInQueue: true, changed: true)
        ])
        state.selectedTrackIDs.append(missing)
        let kept = LibraryBulkSelectionEngine.keeping(trackIDs: [a, b, c], in: state)
        XCTAssertEqual(kept.selectedTrackIDs, [c, a, b])
        XCTAssertEqual(kept.undoRecord?.changedTrackIDs, [a])

        let emptied = LibraryBulkSelectionEngine.keeping(trackIDs: [b], in: kept)
        XCTAssertNil(emptied.undoRecord)
    }

    func testSummaryAndResultText() {
        XCTAssertEqual(LibraryBulkSelectionEngine.selectionSummary(selected: 0, totalSeconds: 0), "No tracks selected")
        XCTAssertEqual(LibraryBulkSelectionEngine.selectionSummary(selected: 1, totalSeconds: 30), "1 track selected, under 1 min")
        XCTAssertEqual(LibraryBulkSelectionEngine.selectionSummary(selected: 3, totalSeconds: 3900), "3 tracks selected, 1 hr 5 min")
        XCTAssertEqual(LibraryBulkSelectionEngine.selectionSummary(selected: 2, totalSeconds: .infinity), "2 tracks selected, under 1 min")
        XCTAssertEqual(LibraryBulkSelectionEngine.resultText(action: .markPlayed, changed: 2, skipped: 1), "Marked played 2 tracks, skipped 1")
        XCTAssertEqual(LibraryBulkSelectionEngine.resultText(action: .hide, changed: 1, skipped: 0), "Hid 1 track")

        var state = LibraryBulkSelectionState()
        for index in 0..<25 {
            state = LibraryBulkSelectionEngine.recordingRecentAction("Action \(index)", in: state)
        }
        XCTAssertEqual(state.recentActions.count, LibraryBulkSelectionState.maximumRecentActions)
        XCTAssertEqual(state.recentActions.first, "Action 5")
    }

    func testDecodingToleratesMissingFieldsAndUnknownUndoIsDropped() throws {
        let id = UUID()
        let json = "{\"selectedTrackIDs\": [\"\(id.uuidString)\", \"\(id.uuidString)\"], \"undoRecord\": {\"action\": \"notAnAction\"}}"
        let decoded = try JSONDecoder().decode(LibraryBulkSelectionState.self, from: Data(json.utf8))
        XCTAssertFalse(decoded.isSelecting)
        XCTAssertEqual(decoded.selectedTrackIDs, [id])
        XCTAssertNil(decoded.undoRecord)
    }

    func testFileStoreRoundTripsAndBacksUpCorruptJSON() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("library-bulk-selection.json")
        let store = FileLibraryBulkSelectionStore(fileURL: fileURL)
        XCTAssertEqual(store.loadLibraryBulkSelectionWithRecovery().state, .standard)

        let a = UUID()
        let saved = LibraryBulkSelectionState(
            isSelecting: true,
            selectedTrackIDs: [a],
            undoRecord: LibraryBulkUndoRecord(
                action: .addFavorite,
                performedAt: Date(timeIntervalSince1970: 4000),
                snapshots: [LibraryBulkTrackSnapshot(trackID: a, listeningStatus: .inProgress, wasFavorite: false, wasHidden: false, wasInListenLater: true, wasInQueue: false, changed: true)]
            ),
            recentActions: ["Added to favorites 1 track"]
        )
        store.saveLibraryBulkSelection(saved)
        let loaded = store.loadLibraryBulkSelectionWithRecovery()
        XCTAssertNil(loaded.recoveryWarning)
        XCTAssertEqual(loaded.state, saved)

        try Data("{not json".utf8).write(to: fileURL)
        let recovered = store.loadLibraryBulkSelectionWithRecovery()
        XCTAssertEqual(recovered.state, .standard)
        XCTAssertNotNil(recovered.recoveryWarning)
        XCTAssertTrue(FileManager.default.fileExists(atPath: CorruptStoreBackup.backupURL(for: fileURL).path))
    }
}
