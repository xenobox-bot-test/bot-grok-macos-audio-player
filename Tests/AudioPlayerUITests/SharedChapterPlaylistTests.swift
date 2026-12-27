import XCTest
import SwiftUI
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class SharedChapterPlaylistTests: XCTestCase {
    private var directory: URL!
    private var sender: PlayerViewModel!
    private var recipient: PlayerViewModel!
    private var ocean: AudioTrack!
    private var sleep: AudioTrack!
    private var localOcean: AudioTrack!
    private var localSleep: AudioTrack!
    private var playlistID: UUID!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("shared-chapter-playlists-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        ocean = AudioTrack(url: directory.appendingPathComponent("sender/ocean.mp3"), title: "Ocean Stories", artist: "Mina", album: "Nature", duration: 300, kind: .podcast)
        sleep = AudioTrack(url: directory.appendingPathComponent("sender/sleep.mp3"), title: "Sleep Science", artist: "Jon", duration: 300, kind: .podcast)
        localOcean = AudioTrack(url: directory.appendingPathComponent("recipient/renamed.m4a"), title: "Ocean Stories", artist: "Mina", album: "Nature", duration: 300, kind: .podcast)
        localSleep = AudioTrack(url: directory.appendingPathComponent("recipient/sleep.mp3"), title: "My Sleep Episode", artist: "Jon", duration: 300, kind: .podcast)

        let senderChapters = [
            Chapter(trackID: ocean.id, title: "Intro", startTime: 0),
            Chapter(trackID: ocean.id, title: "Whales", startTime: 40),
            Chapter(trackID: ocean.id, title: "Closing", startTime: 200),
            Chapter(trackID: sleep.id, title: "Dreams", startTime: 30)
        ]
        sender = PlayerViewModel(
            library: [ocean, sleep],
            controller: PlaybackController(playlist: Playlist(tracks: [ocean, sleep], currentTrackID: ocean.id), engine: StubAudioEngine()),
            chapters: senderChapters
        )
        recipient = makeRecipient(
            tracks: [localOcean, localSleep],
            chapters: [
                Chapter(trackID: localOcean.id, title: "Intro", startTime: 0),
                Chapter(trackID: localOcean.id, title: "Whales", startTime: 50),
                Chapter(trackID: localOcean.id, title: "Closing", startTime: 210),
                Chapter(trackID: localSleep.id, title: "Dreams", startTime: 30)
            ]
        )
        sender.chapterPlaylists.automaticMonitoring = false
        recipient.chapterPlaylists.automaticMonitoring = false
        recipient.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("recipient-playlists.json")
        ))
        let candidates = sender.chapterPlaylists.candidates(player: sender)
        let whales = try XCTUnwrap(candidates.first { $0.chapter.title == "Whales" })
        let dreams = try XCTUnwrap(candidates.first { $0.chapter.title == "Dreams" })
        playlistID = try XCTUnwrap(sender.chapterPlaylists.create(name: "Commute", candidates: [whales, dreams]))
    }

    override func tearDown() async throws {
        sender.chapterPlaylists.stop()
        recipient.chapterPlaylists.stop()
        sender = nil
        recipient = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeRecipient(tracks: [AudioTrack], chapters: [Chapter]) -> PlayerViewModel {
        let model = PlayerViewModel(
            library: tracks,
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: StubAudioEngine()),
            chapters: chapters
        )
        model.chapterPlaylists.automaticMonitoring = false
        return model
    }

    private func shared(_ options: ChapterPlaylistShareOptions = ChapterPlaylistShareOptions()) throws -> SharedChapterPlaylist {
        try sender.chapterPlaylists.makeSharedPlaylist(playlistID: playlistID, options: options, player: sender)
    }

    private func importer(for player: PlayerViewModel? = nil, text: String? = nil) throws -> ChapterPlaylistImportModel {
        let target = player ?? recipient!
        let model = ChapterPlaylistImportModel(player: target, playlists: target.chapterPlaylists)
        model.inputText = try text ?? shared().encodedText()
        XCTAssertTrue(model.preview(), model.errorText ?? "")
        return model
    }

    func testFileRoundTripPreservesTrimSpeedAndOrderWithoutPrivatePaths() throws {
        let entry = try XCTUnwrap(sender.chapterPlaylists.saved.selected?.entries.first)
        XCTAssertTrue(sender.chapterPlaylists.updateEntry(entry.id, title: "Favorite Whales", start: 60, end: 120, rate: 1.5))
        var options = ChapterPlaylistShareOptions()
        options.message = "Listen to these on your way home"
        let original = try shared(options)
        let url = directory.appendingPathComponent("shared.txt")
        try original.write(to: url)
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertFalse(text.contains(directory.path))
        XCTAssertFalse(text.contains(ocean.id.uuidString))
        XCTAssertFalse(text.contains(entry.id.uuidString))
        XCTAssertNil(original.checkpoint)
        XCTAssertEqual(try SharedChapterPlaylist.read(from: url), original)

        let model = ChapterPlaylistImportModel(player: recipient, playlists: recipient.chapterPlaylists)
        XCTAssertTrue(model.open(url))
        XCTAssertEqual(model.matches[0]?.trackID, localOcean.id)
        XCTAssertEqual(model.matches[1]?.trackID, localSleep.id)
        let id = try XCTUnwrap(model.save(play: true))
        let imported = try XCTUnwrap(recipient.chapterPlaylists.saved.playlists.first { $0.id == id })
        XCTAssertEqual(imported.entries.map { $0.title }, ["Favorite Whales", "Dreams"])
        XCTAssertEqual(imported.entries[0].startTime, 70)
        XCTAssertEqual(imported.entries[0].endTime, 130)
        XCTAssertEqual(imported.entries[0].playbackRate, 1.5)
        XCTAssertNotEqual(imported.entries[0].id, entry.id)
        XCTAssertEqual(recipient.currentTrack?.id, localOcean.id)
        XCTAssertEqual(recipient.currentTime, 70)

        let restored = ChapterPlaylistModel()
        restored.attach(StudyFileStore<ChapterPlaylistState>(fileURL: directory.appendingPathComponent("recipient-playlists.json")))
        XCTAssertEqual(restored.saved.playlists.first?.entries, imported.entries)
    }

    func testSharingSelectionAndOptionalListeningPosition() throws {
        let entries = try XCTUnwrap(sender.chapterPlaylists.saved.selected?.entries)
        XCTAssertTrue(sender.chapterPlaylists.start(player: sender))
        XCTAssertTrue(sender.chapterPlaylists.seek(to: 90))
        var options = ChapterPlaylistShareOptions()
        options.includePlaybackRates = false
        XCTAssertTrue(sender.chapterPlaylists.updateEntry(entries[0].id, title: entries[0].title, start: 40, end: 200, rate: 2))
        let privateShare = try shared(options)
        XCTAssertNil(privateShare.checkpoint)
        XCTAssertNil(privateShare.chapters[0].playbackRate)

        options.includeListeningPosition = true
        let withPosition = try shared(options)
        XCTAssertEqual(withPosition.checkpoint, SharedChapterCheckpoint(chapter: 0, position: 90))
        let model = try importer(text: withPosition.encodedText())
        let id = try XCTUnwrap(model.save())
        let imported = try XCTUnwrap(recipient.chapterPlaylists.saved.playlists.first { $0.id == id })
        XCTAssertEqual(imported.checkpoint?.position, 100)

        options.excludedEntryIDs = [entries[0].id]
        let subset = try shared(options)
        XCTAssertEqual(subset.chapters.map { $0.title }, ["Dreams"])
        XCTAssertEqual(subset.episodes.map { $0.title }, ["Sleep Science"])
        XCTAssertEqual(subset.checkpoint, SharedChapterCheckpoint(chapter: 0, position: 30))

        options.excludedEntryIDs = Set(entries.map { $0.id })
        XCTAssertThrowsError(try shared(options))
    }

    func testNormalizedTitlesAndCustomRecipientNamesMatch() throws {
        let renamed = AudioTrack(url: directory.appendingPathComponent("other.mp3"), title: "Unrelated", duration: 300)
        let player = makeRecipient(
            tracks: [renamed],
            chapters: [Chapter(trackID: renamed.id, title: "Whales", startTime: 40)]
        )
        XCTAssertTrue(player.saveCustomTrackName(for: renamed.id, title: "ÓCEAN—Stories", artist: "Mina"))
        let model = try importer(for: player)
        XCTAssertEqual(model.matches[0]?.trackID, renamed.id)
        XCTAssertEqual(model.matches[0]?.kind, .automatic)
    }

    func testAmbiguousEpisodesRequireManualChoice() throws {
        let duplicate = AudioTrack(url: directory.appendingPathComponent("duplicate.mp3"), title: "Ocean Stories", artist: "Mina", album: "Nature", duration: 300)
        let player = makeRecipient(
            tracks: [localOcean, duplicate, localSleep],
            chapters: [
                Chapter(trackID: localOcean.id, title: "Whales", startTime: 40),
                Chapter(trackID: duplicate.id, title: "Whales", startTime: 40),
                Chapter(trackID: localSleep.id, title: "Dreams", startTime: 30)
            ]
        )
        let model = try importer(for: player)
        XCTAssertEqual(model.matches[0]?.kind, .ambiguous)
        XCTAssertNil(model.matches[0]?.trackID)
        XCTAssertFalse(model.canImport)
        XCTAssertNil(model.save())
        XCTAssertTrue(player.chapterPlaylists.saved.playlists.isEmpty)

        model.chooseEpisode(duplicate.id, for: 0)
        model.refreshLibrary()
        XCTAssertEqual(model.matches[0]?.trackID, duplicate.id)
        XCTAssertEqual(model.matches[0]?.kind, .manual)
        XCTAssertTrue(model.canImport)
        XCTAssertNotNil(model.save())
        XCTAssertEqual(player.chapterPlaylists.saved.selected?.entries.first?.trackID, duplicate.id)
    }

    func testDifferentArtistIsSuggestedButNotAutomaticallySelected() throws {
        let other = AudioTrack(url: directory.appendingPathComponent("different.mp3"), title: "Ocean Stories", artist: "Someone Else", duration: 300)
        let player = makeRecipient(tracks: [other], chapters: [])
        let model = try importer(for: player)
        XCTAssertNil(model.matches[0]?.trackID)
        XCTAssertEqual(model.matches[0]?.suggestions, [other.id])
    }

    func testMissingEpisodeCanBeSkippedRestoredOrFoundAfterAddingAudio() throws {
        let player = makeRecipient(
            tracks: [localOcean],
            chapters: [Chapter(trackID: localOcean.id, title: "Whales", startTime: 40)]
        )
        let model = try importer(for: player)
        XCTAssertEqual(model.matches[1]?.kind, .missing)
        XCTAssertEqual(model.plan?.unresolvedCount, 1)
        model.skipUnresolved()
        XCTAssertEqual(model.plan?.skippedCount, 1)
        XCTAssertTrue(model.canImport)
        model.restoreSkipped()
        XCTAssertEqual(model.plan?.unresolvedCount, 1)

        player.addToLibrary(localSleep)
        model.refreshLibrary()
        XCTAssertEqual(model.matches[1]?.trackID, localSleep.id)
        XCTAssertEqual(model.plan?.entries.count, 2)
        XCTAssertTrue(model.canImport)
        let id = try XCTUnwrap(model.save(), model.errorText ?? "")
        let entries = try XCTUnwrap(player.chapterPlaylists.saved.playlists.first { $0.id == id }?.entries)
        XCTAssertEqual(entries[1].startTime, 30)
        XCTAssertEqual(entries[1].endTime, 300)
    }

    func testManualChapterChoiceAndTimeAdjustment() throws {
        let player = makeRecipient(
            tracks: [localOcean, localSleep],
            chapters: [
                Chapter(trackID: localOcean.id, title: "Deep Sea", startTime: 20),
                Chapter(trackID: localOcean.id, title: "End", startTime: 220),
                Chapter(trackID: localSleep.id, title: "Dreams", startTime: 30)
            ]
        )
        let model = try importer(for: player)
        XCTAssertEqual(model.plan?.resolutions[0].entry, nil)
        let deepSea = try XCTUnwrap(player.chapterPlaylists.candidates(for: localOcean.id, player: player).first)
        model.setTiming(.chosenChapter(deepSea.chapter.id), chapter: 0)
        XCTAssertEqual(model.plan?.resolutions[0].entry?.startTime, 20)
        XCTAssertEqual(model.plan?.resolutions[0].entry?.endTime, 220)

        model.setTiming(.alignWithChapter, chapter: 0)
        model.setOffsetText("15", for: 0)
        XCTAssertEqual(model.plan?.resolutions[0].entry?.startTime, 55)
        XCTAssertEqual(model.plan?.resolutions[0].entry?.endTime, 215)

        model.setOffsetText("invalid", for: 0)
        XCTAssertFalse(model.canImport)
        XCTAssertNil(model.save())

        model.setOffsetText("200", for: 0)
        XCTAssertNil(model.plan?.resolutions[0].entry)
        model.setOffsetText("-50", for: 0)
        XCTAssertNil(model.plan?.resolutions[0].entry)
        model.setOffsetText("0", for: 0)
        model.chooseEpisode(nil, for: 0)
        XCTAssertEqual(model.plan?.skippedCount, 1)
        XCTAssertEqual(model.plan?.entries.map { $0.title }, ["Dreams"])
    }

    func testAppendSkipsDuplicatesAndUndoRestoresPreviousPlaylist() throws {
        let first = try importer()
        let id = try XCTUnwrap(first.save())
        let second = try importer()
        XCTAssertEqual(second.name, "Commute 2")
        second.destination = .existingPlaylist(id)
        XCTAssertNil(second.save())
        XCTAssertEqual(recipient.chapterPlaylists.saved.selected?.entries.count, 2)

        second.skipDuplicates = false
        second.setSkipped(true, chapter: 1)
        XCTAssertEqual(second.save(), id)
        XCTAssertEqual(recipient.chapterPlaylists.saved.selected?.entries.map { $0.title }, ["Whales", "Dreams", "Whales"])
        recipient.chapterPlaylists.undo()
        XCTAssertEqual(recipient.chapterPlaylists.saved.selected?.entries.map { $0.title }, ["Whales", "Dreams"])
    }

    func testLibraryChangeBeforeSavingRequiresAnotherReview() throws {
        let model = try importer()
        model.chooseEpisode(localOcean.id, for: 0)
        XCTAssertTrue(recipient.removeFromLibrary(trackID: localOcean.id))
        XCTAssertNil(model.save())
        XCTAssertTrue(recipient.chapterPlaylists.saved.playlists.isEmpty)
        XCTAssertNotNil(model.errorText)
        model.skipUnresolved()
        XCTAssertNotNil(model.save())
        XCTAssertEqual(recipient.chapterPlaylists.saved.selected?.entries.map { $0.title }, ["Dreams"])
    }

    func testDeletedDestinationDoesNotCreateOrOverwritePlaylist() throws {
        let existing = try XCTUnwrap(recipient.chapterPlaylists.create(name: "Existing"))
        let model = try importer()
        model.destination = .existingPlaylist(existing)
        recipient.chapterPlaylists.deleteSelected()
        XCTAssertFalse(model.canImport)
        XCTAssertNil(model.save())
        XCTAssertTrue(recipient.chapterPlaylists.saved.playlists.isEmpty)
    }

    func testInvalidAndUnsupportedSharedContentIsRejected() throws {
        XCTAssertThrowsError(try SharedChapterPlaylist.decode(""))
        XCTAssertThrowsError(try SharedChapterPlaylist.decode("Just a list of chapters"))
        XCTAssertThrowsError(try SharedChapterPlaylist.decode("{broken"))
        let original = try shared()
        let text = try original.encodedText()
        XCTAssertThrowsError(try SharedChapterPlaylist.decode(text + "\n" + text))
        XCTAssertThrowsError(try SharedChapterPlaylist.decode(String(repeating: "a", count: SharedChapterPlaylist.maximumBytes + 1)))

        var changed = original
        changed.version = 2
        XCTAssertThrowsError(try SharedChapterPlaylist.decode(String(decoding: JSONEncoder().encode(changed), as: UTF8.self)))
        changed = original
        changed.chapters[0].episode = 99
        XCTAssertThrowsError(try changed.validate())
        changed = original
        changed.chapters[0].endTime = 1
        XCTAssertThrowsError(try changed.validate())
        changed = original
        changed.chapters[0].playbackRate = 4
        XCTAssertThrowsError(try changed.validate())

        let raw = String(decoding: try JSONEncoder().encode(original), as: UTF8.self)
        XCTAssertEqual(try SharedChapterPlaylist.decode(raw), original)
        let wrapped = "Here is the playlist:\n" + text.replacingOccurrences(of: "\n", with: "\r\n") + "\nEnjoy"
        XCTAssertEqual(try SharedChapterPlaylist.decode(wrapped), original)
    }

    func testEditingInputClearsPreviewAndUnreadableStoreIsPreserved() throws {
        let model = try importer()
        model.inputText = "Changed"
        XCTAssertNil(model.shared)
        XCTAssertFalse(model.canImport)

        let url = directory.appendingPathComponent("broken.json")
        let corrupt = Data("broken".utf8)
        try corrupt.write(to: url)
        recipient.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(fileURL: url))
        let blocked = try importer()
        XCTAssertFalse(blocked.canImport)
        XCTAssertNil(blocked.save())
        XCTAssertEqual(try Data(contentsOf: url), corrupt)
    }

    func testSharingAndImportViewsBuild() throws {
        let model = try importer()
        _ = ChapterPlaylistSharingButton(player: sender, playlists: sender.chapterPlaylists).body
        _ = ChapterPlaylistShareView(player: sender, playlists: sender.chapterPlaylists, playlistID: playlistID).body
        _ = ChapterPlaylistImportView(player: recipient, playlists: recipient.chapterPlaylists, importer: model).body
        XCTAssertTrue(model.canImport)
    }
}
