import Foundation
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ReviewAutoTagRulesModelTests: XCTestCase {
    private var directory: URL!
    private var track: AudioTrack!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var library: ReviewNotesLibraryModel!
    private var model: ReviewAutoTagRulesModel!

    private var replay: ReviewReplayModel { player.reviewReplay }

    private func store() -> StudyFileStore<ReviewReplayState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("replay.json"))
    }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("review-autotag-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        track = AudioTrack(url: directory.appendingPathComponent("pod.mp3"), title: "System Architecture", duration: 1_200, kind: .podcast)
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
        XCTAssertTrue(replay.addClip(trackID: track.id, title: "Book Recommendation", start: "0:15", end: "0:55", notes: "Read this book chapter on scaling."))
        library = ReviewNotesLibraryModel(replay: replay)
        model = ReviewAutoTagRulesModel(replay: replay, library: library)
    }

    override func tearDown() async throws {
        replay.pause()
        model = nil
        library = nil
        try? FileManager.default.removeItem(at: directory)
    }

    func testCreateToggleApplyPersistAndUndoRules() throws {
        XCTAssertEqual(model.installPresets(), 3)
        XCTAssertEqual(model.rules.count, 3)

        model.startNewRule()
        model.draftName = "Scaling Notes"
        model.draftField = .clipNotes
        model.draftMatchMode = .containsAny
        model.draftKeywordsInput = "scaling, throughput"
        model.draftTagsInput = "performance"
        XCTAssertTrue(model.saveDraft())
        XCTAssertEqual(model.rules.count, 4)
        XCTAssertEqual(try store().load()?.savedAutoTagRules.count, 4)

        let preview = try XCTUnwrap(model.preview)
        XCTAssertEqual(preview.matches.count, 1)
        XCTAssertEqual(Set(preview.matches[0].tagsToAdd), Set(["reading", "reference", "performance"]))

        XCTAssertTrue(model.applyRules())
        let updatedTags = replay.saved.playlists[0].clips[0].clipTags
        XCTAssertTrue(updatedTags.contains("performance"))
        XCTAssertTrue(updatedTags.contains("reading"))
        XCTAssertEqual(try store().load(), replay.saved)

        XCTAssertTrue(replay.undo())
        XCTAssertTrue(replay.saved.playlists[0].clips[0].clipTags.isEmpty)

        let view = ReviewAutoTagRulesView(replay: replay, library: library, onClose: {})
        _ = view.body
    }

    func testEditingUndoneRulePreservesDraftAndDoesNotRestoreRule() throws {
        model.startNewRule()
        model.draftName = "Books"
        model.draftKeywordsInput = "book"
        model.draftTagsInput = "reading"
        XCTAssertTrue(model.saveDraft())
        let rule = try XCTUnwrap(model.rules.first)
        model.startEditing(rule)
        model.draftName = "Book Notes"
        XCTAssertTrue(replay.undo())

        XCTAssertFalse(model.saveDraft())
        XCTAssertNotNil(model.errorText)
        XCTAssertTrue(model.isEditing)
        XCTAssertEqual(model.draftName, "Book Notes")
        XCTAssertTrue(model.rules.isEmpty)

        XCTAssertTrue(replay.redo())
        XCTAssertTrue(model.saveDraft())
        XCTAssertNil(model.errorText)
        XCTAssertEqual(model.rules.map(\.id), [rule.id])
        XCTAssertEqual(try store().load()?.savedAutoTagRules.first?.name, "Book Notes")
    }
}
