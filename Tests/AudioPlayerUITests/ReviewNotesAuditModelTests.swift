import Foundation
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ReviewNotesAuditModelTests: XCTestCase {
    private var directory: URL!
    private var track: AudioTrack!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var library: ReviewNotesLibraryModel!
    private var model: ReviewNotesAuditModel!

    private var replay: ReviewReplayModel { player.reviewReplay }

    private func store() -> StudyFileStore<ReviewReplayState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("replay.json"))
    }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("review-audit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        track = AudioTrack(url: directory.appendingPathComponent("pod.mp3"), title: "Systems Design", duration: 1_200, kind: .podcast)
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
        XCTAssertTrue(replay.addClip(trackID: track.id, title: "Short Unrated", start: "0:10", end: "0:15", notes: ""))
        library = ReviewNotesLibraryModel(replay: replay)
        model = ReviewNotesAuditModel(replay: replay, library: library)
    }

    override func tearDown() async throws {
        replay.pause()
        model = nil
        library = nil
        try? FileManager.default.removeItem(at: directory)
    }

    func testAuditPreferencesRemediationsPersistenceAndUndo() throws {
        XCTAssertEqual(model.report.totalClips, 1)
        XCTAssertEqual(model.report.flaggedClips, 1)
        XCTAssertEqual(model.report.healthScore, 0)

        model.minimumClipSeconds = 10
        model.maximumClipSeconds = 240
        model.toggleKindEnabled(.neverPlayed)
        XCTAssertTrue(model.savePreferences())
        XCTAssertEqual(try store().load()?.effectiveAuditPreferences.minimumClipSeconds, 10)
        XCTAssertEqual(try store().load()?.effectiveAuditPreferences.disabledKinds, [.neverPlayed])

        model.defaultImpact = 4
        XCTAssertTrue(model.applyDefaultImpactToUnrated())
        XCTAssertEqual(replay.saved.playlists[0].clips[0].impact, 4)

        model.triageTagInput = "audit-todo"
        XCTAssertTrue(model.applyTriageTagToFiltered())
        XCTAssertEqual(replay.saved.playlists[0].clips[0].clipTags, ["audit-todo"])

        model.cleanupPlaylistTitle = "Cleanup Batch"
        XCTAssertTrue(model.createCleanupPlaylist())
        XCTAssertEqual(replay.saved.playlists.count, 2)
        XCTAssertEqual(try store().load(), replay.saved)

        XCTAssertTrue(replay.undo())
        XCTAssertEqual(replay.saved.playlists.count, 1)

        model.selectFindingsInLibrary()
        XCTAssertEqual(library.selection.count, 1)

        let view = ReviewNotesAuditView(replay: replay, library: library, onClose: {})
        _ = view.body
    }
}
