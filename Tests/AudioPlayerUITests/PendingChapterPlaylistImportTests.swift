import XCTest
import SwiftUI
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PendingChapterPlaylistImportTests: XCTestCase {
    private var directory: URL!
    private var sender: PlayerViewModel!
    private var recipient: PlayerViewModel!
    private var ocean: AudioTrack!
    private var sleep: AudioTrack!
    private var forest: AudioTrack!
    private var shared: SharedChapterPlaylist!

    private var storeURL: URL {
        directory.appendingPathComponent("playlists.json")
    }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("pending-chapter-imports-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let sourceOcean = AudioTrack(url: directory.appendingPathComponent("sender/ocean.mp3"), title: "Ocean Stories", artist: "Mina", duration: 300, kind: .podcast)
        let sourceSleep = AudioTrack(url: directory.appendingPathComponent("sender/sleep.mp3"), title: "Sleep Science", artist: "Jon", duration: 300, kind: .podcast)
        let sourceForest = AudioTrack(url: directory.appendingPathComponent("sender/forest.mp3"), title: "Forest Walks", artist: "Ana", duration: 300, kind: .podcast)
        ocean = AudioTrack(url: directory.appendingPathComponent("recipient/ocean.mp3"), title: "Ocean Stories", artist: "Mina", duration: 300, kind: .podcast)
        sleep = AudioTrack(url: directory.appendingPathComponent("recipient/sleep.mp3"), title: "Sleep Science", artist: "Jon", duration: 300, kind: .podcast)
        forest = AudioTrack(url: directory.appendingPathComponent("recipient/forest.mp3"), title: "Forest Walks", artist: "Ana", duration: 300, kind: .podcast)

        sender = makePlayer(
            tracks: [sourceOcean, sourceSleep, sourceForest],
            chapters: [
                Chapter(trackID: sourceOcean.id, title: "Whales", startTime: 40),
                Chapter(trackID: sourceSleep.id, title: "Dreams", startTime: 30),
                Chapter(trackID: sourceSleep.id, title: "Waking", startTime: 150),
                Chapter(trackID: sourceForest.id, title: "Trees", startTime: 20)
            ]
        )
        recipient = makePlayer(
            tracks: [ocean],
            chapters: [Chapter(trackID: ocean.id, title: "Whales", startTime: 40)]
        )
        recipient.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(fileURL: storeURL))

        let candidates = sender.chapterPlaylists.candidates(player: sender)
        let ordered = try ["Dreams", "Whales", "Waking", "Trees"].map { title in
            try XCTUnwrap(candidates.first { $0.chapter.title == title })
        }
        let id = try XCTUnwrap(sender.chapterPlaylists.create(name: "Evening", candidates: ordered))
        shared = try sender.chapterPlaylists.makeSharedPlaylist(
            playlistID: id, options: ChapterPlaylistShareOptions(), player: sender
        )
        shared.chapters[0].playbackRate = 1.5
        shared.chapters[0].startTime = 50
        shared.chapters[0].endTime = 100
        shared.chapters[2].endTime = 280
    }

    override func tearDown() async throws {
        sender.chapterPlaylists.stop()
        recipient.chapterPlaylists.stop()
        sender = nil
        recipient = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func makePlayer(tracks: [AudioTrack], chapters: [Chapter]) -> PlayerViewModel {
        let player = PlayerViewModel(
            library: tracks,
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: StubAudioEngine()),
            chapters: chapters
        )
        player.chapterPlaylists.automaticMonitoring = false
        return player
    }

    private func importer() throws -> ChapterPlaylistImportModel {
        let model = ChapterPlaylistImportModel(player: recipient, playlists: recipient.chapterPlaylists)
        model.inputText = try shared.encodedText()
        XCTAssertTrue(model.preview(), model.errorText ?? "")
        return model
    }

    @discardableResult
    private func savePartial() throws -> UUID {
        let model = try importer()
        model.deferUnresolved()
        return try XCTUnwrap(model.save(), model.errorText ?? "")
    }

    private func review() throws -> PendingChapterPlaylistImportModel {
        let pending = try XCTUnwrap(recipient.chapterPlaylists.pendingChapterImports.first)
        return PendingChapterPlaylistImportModel(
            pendingID: pending.id, player: recipient, playlists: recipient.chapterPlaylists
        )
    }

    private func playlist(_ id: UUID) throws -> ChapterPlaylist {
        try XCTUnwrap(recipient.chapterPlaylists.saved.playlists.first { $0.id == id })
    }

    func testPendingChaptersSurviveRestartAndReturnToOriginalOrder() throws {
        let id = try savePartial()
        XCTAssertEqual(try playlist(id).entries.map { $0.title }, ["Whales"])
        XCTAssertEqual(recipient.chapterPlaylists.pendingChapterImports.first?.pendingChapters, [0, 2, 3])

        let restarted = makePlayer(tracks: [ocean], chapters: [])
        restarted.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(fileURL: storeURL))
        recipient = restarted
        XCTAssertEqual(recipient.chapterPlaylists.pendingChapterImports.first?.playlistID, id)

        let model = try review()
        XCTAssertFalse(model.canImport)
        XCTAssertNil(model.save())
        XCTAssertEqual(recipient.chapterPlaylists.readyPendingChapterCount(player: recipient), 0)

        recipient.addToLibrary(sleep)
        XCTAssertEqual(recipient.chapterPlaylists.readyPendingChapterCount(player: recipient), 2)
        model.refreshLibrary()
        XCTAssertTrue(model.canImport)
        XCTAssertEqual(model.save(), id, model.errorText ?? "")

        let partial = try playlist(id)
        XCTAssertEqual(partial.entries.map { $0.title }, ["Dreams", "Whales", "Waking"])
        XCTAssertEqual(partial.entries[0].startTime, 50)
        XCTAssertEqual(partial.entries[0].endTime, 100)
        XCTAssertEqual(partial.entries[0].playbackRate, 1.5)
        XCTAssertEqual(recipient.chapterPlaylists.pendingChapterImports.first?.pendingChapters, [3])
        XCTAssertNil(model.save())

        recipient.addToLibrary(forest)
        model.refreshLibrary()
        XCTAssertEqual(model.save(play: true), id, model.errorText ?? "")
        XCTAssertEqual(try playlist(id).entries.map { $0.title }, ["Dreams", "Whales", "Waking", "Trees"])
        XCTAssertTrue(recipient.chapterPlaylists.pendingChapterImports.isEmpty)
        XCTAssertEqual(recipient.currentTrack?.id, forest.id)

        let restored = ChapterPlaylistModel()
        restored.attach(StudyFileStore<ChapterPlaylistState>(fileURL: storeURL))
        XCTAssertEqual(restored.saved, recipient.chapterPlaylists.saved)
    }

    func testEntirelyMissingPlaylistCanBeSavedForLater() throws {
        XCTAssertTrue(recipient.removeFromLibrary(trackID: ocean.id))
        let model = try importer()
        XCTAssertFalse(model.canImport)
        model.deferUnresolved()
        XCTAssertTrue(model.canImport)
        let id = try XCTUnwrap(model.save(play: true), model.errorText ?? "")
        XCTAssertTrue(try playlist(id).entries.isEmpty)
        XCTAssertFalse(recipient.chapterPlaylists.isActive)
        XCTAssertEqual(recipient.chapterPlaylists.pendingChapterImports.first?.pendingChapters, [0, 1, 2, 3])

        recipient.addToLibrary(forest)
        recipient.addToLibrary(ocean)
        let pending = try review()
        XCTAssertEqual(pending.save(), id, pending.errorText ?? "")
        XCTAssertEqual(try playlist(id).entries.map { $0.title }, ["Whales", "Trees"])
        XCTAssertEqual(recipient.chapterPlaylists.pendingChapterImports.first?.pendingChapters, [0, 2])
    }

    func testOnlyChosenChaptersAreDeferredAndPermanentSkipsStaySkipped() throws {
        let model = try importer()
        model.skipUnresolved()
        model.setDeferred(true, chapter: 3)
        model.setDeferred(true, chapter: 0)
        model.setDeferred(false, chapter: 0)
        model.setSkipped(true, chapter: 0)
        XCTAssertEqual(model.deferredChapters, [3])
        XCTAssertNotNil(model.save(), model.errorText ?? "")
        XCTAssertEqual(recipient.chapterPlaylists.pendingChapterImports.first?.pendingChapters, [3])

        let other = try importer()
        other.skipUnresolved()
        XCTAssertNotNil(other.save())
        XCTAssertEqual(recipient.chapterPlaylists.pendingChapterImports.count, 1)
    }

    func testSkippedEpisodeCanBeDeferredAndRestoredBeforeImport() throws {
        let model = try importer()
        model.chooseEpisode(nil, for: shared.chapters[0].episode)
        model.deferSkipped()
        XCTAssertEqual(model.deferredChapters, [0, 2])
        model.deferEpisode(shared.chapters[3].episode)
        XCTAssertEqual(model.deferredChapters, [0, 2, 3])
        model.restoreSkipped()
        XCTAssertTrue(model.deferredChapters.isEmpty)
        XCTAssertEqual(model.plan?.unresolvedCount, 3)
    }

    func testAmbiguousNewEpisodesRequireManualChoiceAndTimeAdjustment() throws {
        let id = try savePartial()
        let duplicate = AudioTrack(
            url: directory.appendingPathComponent("duplicate/sleep.mp3"),
            title: "Sleep Science", artist: "Jon", duration: 300, kind: .podcast
        )
        recipient.addToLibrary(sleep)
        recipient.addToLibrary(duplicate)
        let model = try review()
        let episode = shared.chapters[0].episode
        XCTAssertEqual(model.matches[episode]?.kind, .ambiguous)
        XCTAssertFalse(model.canImport)

        model.chooseEpisode(duplicate.id, for: episode)
        model.setOffsetText("bad", for: episode)
        XCTAssertFalse(model.canImport)
        XCTAssertNil(model.save())
        model.setOffsetText("10", for: episode)
        model.setKeptForLater(true, chapter: 2)
        model.placement = .end
        XCTAssertEqual(model.save(), id, model.errorText ?? "")

        let entries = try playlist(id).entries
        XCTAssertEqual(entries.map { $0.title }, ["Whales", "Dreams"])
        XCTAssertEqual(entries[1].trackID, duplicate.id)
        XCTAssertEqual(entries[1].startTime, 60)
        XCTAssertEqual(entries[1].endTime, 110)

        let reopened = try review()
        XCTAssertEqual(reopened.matches[episode]?.trackID, duplicate.id)
        XCTAssertEqual(reopened.matches[episode]?.offset, 10)
        XCTAssertEqual(reopened.plan?.entries.map { $0.title }, ["Waking"])
        XCTAssertEqual(reopened.plan?.entries.first?.startTime, 160)
    }

    func testEarlierManualEpisodeIsReusedForDeferredChapter() throws {
        let renamed = AudioTrack(
            url: directory.appendingPathComponent("renamed.mp3"),
            title: "Unrelated Recording", duration: 300, kind: .podcast
        )
        recipient.addToLibrary(renamed)
        let model = try importer()
        let episode = shared.chapters[0].episode
        model.chooseEpisode(renamed.id, for: episode)
        model.setOffsetText("5", for: episode)
        model.setDeferred(true, chapter: 2)
        model.deferUnresolved()
        let id = try XCTUnwrap(model.save(), model.errorText ?? "")

        let pending = try review()
        XCTAssertEqual(pending.matches[episode]?.trackID, renamed.id)
        XCTAssertEqual(pending.plan?.entries.first?.startTime, 155)
        pending.useAutomaticMatch(for: episode)
        pending.refreshLibrary()
        XCTAssertNil(pending.matches[episode]?.trackID)
        pending.chooseEpisode(renamed.id, for: episode)
        XCTAssertEqual(pending.save(), id, pending.errorText ?? "")
    }

    func testLibraryChangeBeforeCompletionRequiresReview() throws {
        let id = try savePartial()
        recipient.addToLibrary(sleep)
        let model = try review()
        XCTAssertTrue(model.canImport)
        XCTAssertTrue(recipient.removeFromLibrary(trackID: sleep.id))
        XCTAssertNil(model.save())
        XCTAssertNotNil(model.errorText)
        XCTAssertEqual(try playlist(id).entries.map { $0.title }, ["Whales"])
        XCTAssertEqual(recipient.chapterPlaylists.pendingChapterImports.first?.pendingChapters, [0, 2, 3])
    }

    func testDeletedDestinationCanBeReplacedWithoutLosingPendingChapters() throws {
        let id = try savePartial()
        recipient.addToLibrary(forest)
        let model = try review()
        recipient.chapterPlaylists.select(id)
        recipient.chapterPlaylists.deleteSelected()
        XCTAssertFalse(model.canImport)
        XCTAssertNil(model.save())
        XCTAssertEqual(recipient.chapterPlaylists.pendingChapterImports.count, 1)

        model.move(to: .newPlaylist)
        let replacement = try XCTUnwrap(model.destination)
        XCTAssertNotEqual(replacement.id, id)
        XCTAssertEqual(model.save(), replacement.id, model.errorText ?? "")
        XCTAssertEqual(try playlist(replacement.id).entries.map { $0.title }, ["Trees"])

        let existing = try XCTUnwrap(recipient.chapterPlaylists.create(name: "Existing"))
        model.move(to: .existingPlaylist(existing))
        recipient.addToLibrary(sleep)
        model.refreshLibrary()
        XCTAssertEqual(model.save(), existing, model.errorText ?? "")
        XCTAssertEqual(try playlist(existing).entries.map { $0.title }, ["Dreams", "Waking"])
        XCTAssertTrue(recipient.chapterPlaylists.pendingChapterImports.isEmpty)
    }

    func testDuplicatesAreCompletedWithoutAddingAnotherEntry() throws {
        let id = try savePartial()
        recipient.addToLibrary(forest)
        let manual = ChapterPlaylistEntry(
            trackID: forest.id, chapterID: UUID(), title: "Already here",
            episodeTitle: forest.title, startTime: 20, endTime: 300
        )
        var state = recipient.chapterPlaylists.saved
        let index = try XCTUnwrap(state.playlists.firstIndex { $0.id == id })
        state.playlists[index].entries.append(manual)
        XCTAssertTrue(recipient.chapterPlaylists.commit(state))

        let model = try review()
        XCTAssertEqual(model.save(), id, model.errorText ?? "")
        XCTAssertEqual(try playlist(id).entries.map { $0.title }, ["Whales", "Already here"])
        XCTAssertEqual(recipient.chapterPlaylists.pendingChapterImports.first?.pendingChapters, [0, 2])
        XCTAssertTrue(model.statusText?.contains("already in the playlist") == true)
    }

    func testExistingPlaylistWithOnlyDuplicatesStillSavesPendingChapters() throws {
        let first = try savePartial()
        let second = try importer()
        second.destination = .existingPlaylist(first)
        second.deferUnresolved()
        XCTAssertNil(second.save())
        XCTAssertEqual(recipient.chapterPlaylists.pendingChapterImports.count, 1)

        let pending = try review()
        XCTAssertTrue(pending.discard())
        XCTAssertEqual(second.save(), first, second.errorText ?? "")
        XCTAssertEqual(try playlist(first).entries.count, 1)
        XCTAssertEqual(recipient.chapterPlaylists.pendingChapterImports.first?.pendingChapters, [0, 2, 3])
    }

    func testUndoRestoresPendingChaptersAfterCompletionAndDiscard() throws {
        let id = try savePartial()
        recipient.addToLibrary(forest)
        let model = try review()
        XCTAssertTrue(model.discard(2))
        XCTAssertEqual(recipient.chapterPlaylists.pendingChapterImports.first?.pendingChapters, [0, 3])
        recipient.chapterPlaylists.undo()
        model.refreshLibrary()
        XCTAssertEqual(recipient.chapterPlaylists.pendingChapterImports.first?.pendingChapters, [0, 2, 3])

        XCTAssertEqual(model.save(), id)
        recipient.chapterPlaylists.undo()
        XCTAssertEqual(try playlist(id).entries.map { $0.title }, ["Whales"])
        XCTAssertEqual(recipient.chapterPlaylists.pendingChapterImports.first?.pendingChapters, [0, 2, 3])

        recipient.chapterPlaylists.undo()
        XCTAssertTrue(recipient.chapterPlaylists.saved.playlists.isEmpty)
        XCTAssertTrue(recipient.chapterPlaylists.pendingChapterImports.isEmpty)
    }

    func testSenderPositionIsRestoredOnlyIfRecipientHasNotListened() throws {
        shared.checkpoint = SharedChapterCheckpoint(chapter: 0, position: 75)
        let first = try savePartial()
        XCTAssertEqual(try playlist(first).checkpoint?.entryID, try playlist(first).entries.first?.id)

        let secondModel = try importer()
        secondModel.deferUnresolved()
        let second = try XCTUnwrap(secondModel.save())
        var state = recipient.chapterPlaylists.saved
        let index = try XCTUnwrap(state.playlists.firstIndex { $0.id == second })
        let entry = state.playlists[index].entries[0]
        state.playlists[index].checkpoint = ChapterPlaylistCheckpoint(entryID: entry.id, position: 90)
        XCTAssertTrue(recipient.chapterPlaylists.commit(state))

        recipient.addToLibrary(sleep)
        for pending in recipient.chapterPlaylists.pendingChapterImports {
            let model = PendingChapterPlaylistImportModel(
                pendingID: pending.id, player: recipient, playlists: recipient.chapterPlaylists
            )
            XCTAssertNotNil(model.save(), model.errorText ?? "")
        }
        let restored = try playlist(first)
        XCTAssertEqual(restored.checkpoint?.entryID, restored.entries.first?.id)
        XCTAssertEqual(restored.entries.first?.title, "Dreams")
        XCTAssertEqual(restored.checkpoint?.position, 75)
        XCTAssertEqual(try playlist(second).checkpoint?.position, 90)
    }

    func testAddingAudioFilesFromPendingViewImportsValidFilesAndReportsDamagedOnes() async throws {
        let id = try savePartial()
        let audio = directory.appendingPathComponent("Forest Walks.wav")
        try silentWAV(seconds: 40).write(to: audio)
        let damaged = directory.appendingPathComponent("Damaged.wav")
        try Data("not audio".utf8).write(to: damaged)

        var changed = try XCTUnwrap(shared)
        changed.chapters[3].endTime = 35
        changed.chapters[3].chapterEnd = 35
        var state = recipient.chapterPlaylists.saved
        state.pendingImports?[0].shared = changed
        XCTAssertTrue(recipient.chapterPlaylists.commit(state))

        let model = try review()
        await model.addAudio(from: [audio, damaged])
        XCTAssertFalse(model.isImportingAudio)
        XCTAssertTrue(model.errorText?.contains("Damaged.wav") == true)
        XCTAssertEqual(model.plan?.entries.map { $0.title }, ["Trees"])
        XCTAssertEqual(model.save(), id, model.errorText ?? "")
        XCTAssertEqual(try playlist(id).entries.map { $0.title }, ["Whales", "Trees"])
    }

    func testLegacyPlaylistsLoadAndInvalidPendingDataIsRejected() throws {
        let id = try savePartial()
        let data = try Data(contentsOf: storeURL)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "pendingImports")
        let legacy = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(ChapterPlaylistState.self, from: legacy)
        XCTAssertEqual(decoded.playlists.first?.id, id)
        XCTAssertNil(decoded.pendingImports)

        var invalid = recipient.chapterPlaylists.saved
        invalid.pendingImports?[0].pendingChapters = [99]
        XCTAssertThrowsError(try invalid.validate())
        let before = recipient.chapterPlaylists.saved
        XCTAssertFalse(recipient.chapterPlaylists.commit(invalid))
        XCTAssertEqual(recipient.chapterPlaylists.saved, before)
    }

    func testPendingImportViewsAndMissingEpisodeListBuild() throws {
        try savePartial()
        let pending = try XCTUnwrap(recipient.chapterPlaylists.pendingChapterImports.first)
        XCTAssertTrue(pending.missingEpisodeList.contains("Sleep Science"))
        XCTAssertTrue(pending.missingEpisodeList.contains("Forest Walks"))
        XCTAssertFalse(pending.missingEpisodeList.contains("Ocean Stories"))
        XCTAssertFalse(pending.missingEpisodeList.contains(directory.path))
        _ = PendingChapterPlaylistBanner(player: recipient, playlists: recipient.chapterPlaylists).body
        _ = PendingChapterPlaylistImportsView(player: recipient, playlists: recipient.chapterPlaylists).body
    }

    private func silentWAV(seconds: Int) -> Data {
        let sampleRate: UInt32 = 8_000
        let size = sampleRate * 2 * UInt32(seconds)
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36) + size)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(sampleRate)
        append(sampleRate * 2)
        append(UInt16(2))
        append(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        append(size)
        data.append(Data(count: Int(size)))
        return data
    }
}
