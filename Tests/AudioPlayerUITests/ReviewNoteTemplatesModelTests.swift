import Foundation
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ReviewNoteTemplatesModelTests: XCTestCase {
    private var directory: URL!
    private var track: AudioTrack!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var library: ReviewNotesLibraryModel!
    private var model: ReviewNoteTemplatesModel!

    private var replay: ReviewReplayModel { player.reviewReplay }

    private func store() -> StudyFileStore<ReviewReplayState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("replay.json"))
    }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("review-templates-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        track = AudioTrack(url: directory.appendingPathComponent("pod.mp3"), title: "Deep Learning", duration: 1_200, kind: .podcast)
        player = PlayerViewModel(
            library: [track],
            controller: PlaybackController(playlist: Playlist(tracks: [track], currentTrackID: track.id), engine: StubAudioEngine())
        )
        player.currentDate = { Date(timeIntervalSince1970: 1_800_000_000) }
        engine = StubAudioEngine()
        replay.configureEngine(engine, automaticTimer: false)
        replay.attach(store())
        replay.open(player: player)

        XCTAssertTrue(replay.createPlaylist(title: "Review"))
        XCTAssertTrue(replay.addClip(trackID: track.id, title: "Attention", start: "0:30", end: "1:00", notes: ""))
        library = ReviewNotesLibraryModel(replay: replay)
        model = ReviewNoteTemplatesModel(replay: replay, library: library)
    }

    override func tearDown() async throws {
        replay.pause()
        model = nil
        library = nil
        try? FileManager.default.removeItem(at: directory)
    }

    func testCreateApplyPersistAndUndoTemplates() throws {
        XCTAssertEqual(model.installPresets(), 3)
        XCTAssertEqual(model.templates.count, 3)

        model.startNewTemplate()
        model.draftName = "Quote"
        model.draftTarget = .notesAndCue
        model.draftNotesBody = "Quote from {{episode}} at {{timestamp}}:"
        model.draftCueBody = "Who said {{title}}?"
        model.draftTagsInput = "quote, highlight"
        XCTAssertTrue(model.saveDraft())
        XCTAssertEqual(model.templates.count, 4)
        XCTAssertEqual(try store().load()?.savedNoteTemplates.count, 4)

        let preview = try XCTUnwrap(model.applyPreview)
        XCTAssertEqual(preview.changedCount, 1)

        XCTAssertTrue(model.applySelectedTemplate())
        let entry = try XCTUnwrap(replay.saved.notesLibraryEntries().first)
        XCTAssertEqual(entry.clip.notes, "Quote from Deep Learning at 0:30:")
        XCTAssertEqual(entry.cue, "Who said Attention?")
        XCTAssertEqual(entry.clip.clipTags, ["quote", "highlight"])
        XCTAssertEqual(try store().load(), replay.saved)

        XCTAssertTrue(replay.undo())
        let reverted = try XCTUnwrap(replay.saved.notesLibraryEntries().first)
        XCTAssertEqual(reverted.clip.notes, "")
        XCTAssertEqual(reverted.cue, "")

        let view = ReviewNoteTemplatesView(replay: replay, library: library, onClose: {})
        _ = view.body
    }

    func testSavingEditAfterTemplateCreationWasUndoneKeepsDraftWithoutRecreatingTemplate() throws {
        model.startNewTemplate()
        model.draftName = "Temporary"
        model.draftTarget = .notesOnly
        model.draftNotesBody = "Original"
        XCTAssertTrue(model.saveDraft())
        let template = try XCTUnwrap(model.templates.first)
        model.startEditing(template)
        model.draftNotesBody = "Unsaved edit"

        XCTAssertTrue(replay.undo())
        XCTAssertTrue(model.templates.isEmpty)
        XCTAssertFalse(model.saveDraft())
        XCTAssertNotNil(model.errorText)
        XCTAssertTrue(model.isEditing)
        XCTAssertEqual(model.draftNotesBody, "Unsaved edit")
        XCTAssertTrue(model.templates.isEmpty)

        XCTAssertTrue(replay.redo())
        XCTAssertTrue(model.saveDraft())
        XCTAssertEqual(model.templates.map(\.id), [template.id])
        XCTAssertEqual(try store().load()?.savedNoteTemplates.first?.notesBody, "Unsaved edit")
    }
}
