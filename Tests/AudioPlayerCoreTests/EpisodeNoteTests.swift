import XCTest
@testable import AudioPlayerCore

@MainActor
final class EpisodeNoteTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("episode-notes-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeTrack(_ name: String) -> AudioTrack {
        AudioTrack(url: directory.appendingPathComponent("\(name).m4a"), title: name, album: "Daily Show", duration: 600, kind: .podcast)
    }

    func testNormalizedTextUnifiesLineEndingsAndTrimsOuterWhitespace() {
        XCTAssertEqual(EpisodeNote.normalizedText("  first\r\nsecond\r  "), "first\nsecond")
        XCTAssertEqual(EpisodeNote.normalizedText(" \n\t "), "")
        XCTAssertTrue(EpisodeNote(trackID: UUID(), text: "   ").isEmpty)
    }

    func testPreviewUsesFirstNonEmptyLine() {
        let note = EpisodeNote(trackID: UUID(), text: "\n  Key idea  \nsecond line")
        XCTAssertEqual(note.preview, "Key idea")
    }

    func testNoteSearchIgnoresCaseDiacriticsAndZeroWidthSpaces() {
        let note = EpisodeNote(trackID: UUID(), text: "Discussed Café pricing")
        XCTAssertTrue(note.matches(search: "cafe"))
        XCTAssertTrue(note.matches(search: "PRICING"))
        XCTAssertTrue(note.matches(search: "\u{200B}"))
        XCTAssertFalse(note.matches(search: "sponsor"))
    }

    func testTimestampStampFormatsMinutesAndHours() {
        XCTAssertEqual(EpisodeNoteTimestamp.stamp(for: 0), "[0:00]")
        XCTAssertEqual(EpisodeNoteTimestamp.stamp(for: 754.9), "[12:34]")
        XCTAssertEqual(EpisodeNoteTimestamp.stamp(for: 3723), "[1:02:03]")
        XCTAssertEqual(EpisodeNoteTimestamp.stamp(for: -5), "[0:00]")
        XCTAssertEqual(EpisodeNoteTimestamp.stamp(for: .nan), "[0:00]")
    }

    func testAppendingTimestampSeparatesItFromExistingText() {
        XCTAssertEqual(EpisodeNoteTimestamp.appending(65, to: ""), "[1:05] ")
        XCTAssertEqual(EpisodeNoteTimestamp.appending(65, to: "intro"), "intro [1:05] ")
        XCTAssertEqual(EpisodeNoteTimestamp.appending(65, to: "intro\n"), "intro\n[1:05] ")
    }

    func testTimestampsInTextFindsValidStampsOnceInOrder() {
        let text = "start [1:05] middle [1:02:03] again [1:05] bad [1:75] short [1:5] text [abc] [12]"
        XCTAssertEqual(EpisodeNoteTimestamp.timestamps(in: text), [65, 3723])
    }

    func testUnclosedBracketDoesNotHideLaterTimestamp() {
        XCTAssertEqual(EpisodeNoteTimestamp.timestamps(in: "[oops [2:00]"), [120])
    }

    func testLogSettingAddsUpdatesAndRemovesBlankNotes() {
        let track = UUID()
        let first = Date(timeIntervalSinceReferenceDate: 10)
        var notes = EpisodeNoteLog.setting("hello", for: track, at: first, in: [])
        XCTAssertEqual(notes.map(\.text), ["hello"])
        XCTAssertEqual(EpisodeNoteLog.setting(" hello ", for: track, at: Date(), in: notes), notes)
        notes = EpisodeNoteLog.setting("changed", for: track, at: Date(timeIntervalSinceReferenceDate: 20), in: notes)
        XCTAssertEqual(notes.count, 1)
        XCTAssertEqual(notes[0].text, "changed")
        XCTAssertEqual(notes[0].updatedAt, Date(timeIntervalSinceReferenceDate: 20))
        XCTAssertEqual(EpisodeNoteLog.setting("  ", for: track, at: Date(), in: notes), [])
    }

    func testLogNormalizationKeepsNewestDuplicateAndDropsEmptyNotes() {
        let track = UUID()
        let other = UUID()
        let notes = [
            EpisodeNote(trackID: track, text: "older", updatedAt: Date(timeIntervalSinceReferenceDate: 1)),
            EpisodeNote(trackID: other, text: "   ", updatedAt: Date(timeIntervalSinceReferenceDate: 2)),
            EpisodeNote(trackID: track, text: "newer", updatedAt: Date(timeIntervalSinceReferenceDate: 3))
        ]
        let normalized = EpisodeNoteLog.normalized(notes)
        XCTAssertEqual(normalized.map(\.trackID), [track])
        XCTAssertEqual(normalized.first?.text, "newer")
    }

    func testDroppingNotesRemovesNotesForMissingTracks() {
        let kept = UUID()
        let gone = UUID()
        let notes = [EpisodeNote(trackID: kept, text: "a"), EpisodeNote(trackID: gone, text: "b")]
        XCTAssertEqual(EpisodeNoteLog.droppingNotes(notIn: [kept], from: notes).map(\.trackID), [kept])
    }

    func testFileStoreRoundTripsEpisodeNotesWithoutLosingPlaylists() throws {
        let url = directory.appendingPathComponent("library.json")
        let store = FileLibraryStore(fileURL: url)
        let track = makeTrack("one")
        let playlist = UserPlaylist(name: "Commute", trackIDs: [track.id])
        store.saveLibrary([track])
        store.saveUserPlaylists([playlist])
        let note = EpisodeNote(trackID: track.id, text: "Remember [3:20] the guest", updatedAt: Date(timeIntervalSinceReferenceDate: 100))
        store.saveEpisodeNotes([note])

        let reopened = FileLibraryStore(fileURL: url)
        XCTAssertEqual(reopened.loadEpisodeNotes(), [note])
        XCTAssertEqual(reopened.loadUserPlaylists(), [playlist])
        XCTAssertEqual(reopened.loadLibrary().map(\.id), [track.id])

        reopened.saveLibrary([track, makeTrack("two")])
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadEpisodeNotes(), [note])
    }

    func testFileStoreSavedBeforeEpisodeNotesExistedLoadsNoNotes() throws {
        let url = directory.appendingPathComponent("library.json")
        let track = makeTrack("legacy")
        let store = FileLibraryStore(fileURL: url)
        store.saveLibrary([track])
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        json.removeValue(forKey: "episodeNotes")
        try JSONSerialization.data(withJSONObject: json).write(to: url)
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadEpisodeNotes(), [])
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadLibrary().map(\.id), [track.id])
    }

    func testUnreadableStoredNoteEntryIsSkippedWithoutLosingOtherNotes() throws {
        let url = directory.appendingPathComponent("library.json")
        let store = FileLibraryStore(fileURL: url)
        let first = makeTrack("first")
        let second = makeTrack("second")
        store.saveLibrary([first, second])
        store.saveEpisodeNotes([
            EpisodeNote(trackID: first.id, text: "first note", updatedAt: Date(timeIntervalSinceReferenceDate: 5)),
            EpisodeNote(trackID: second.id, text: "second note", updatedAt: Date(timeIntervalSinceReferenceDate: 6))
        ])
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var entries = try XCTUnwrap(json["episodeNotes"] as? [Any])
        entries.insert("broken", at: 1)
        entries.insert(["text": "missing track"], at: 0)
        entries.append(42)
        json["episodeNotes"] = entries
        try JSONSerialization.data(withJSONObject: json).write(to: url)

        let loaded = FileLibraryStore(fileURL: url).loadEpisodeNotes()
        XCTAssertEqual(loaded.map(\.text), ["first note", "second note"])
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadLibrary().count, 2)
    }

    func testEpisodeNotesStoredAsNonArrayAreIgnored() throws {
        let url = directory.appendingPathComponent("library.json")
        let store = FileLibraryStore(fileURL: url)
        let track = makeTrack("one")
        store.saveLibrary([track])
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        json["episodeNotes"] = "oops"
        try JSONSerialization.data(withJSONObject: json).write(to: url)
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadEpisodeNotes(), [])
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadLibrary().map(\.id), [track.id])
    }

    func testInMemoryStoreNormalizesSavedEpisodeNotes() {
        let track = UUID()
        let store = InMemoryLibraryStore()
        store.saveEpisodeNotes([EpisodeNote(trackID: track, text: "  kept  "), EpisodeNote(trackID: track, text: "")])
        XCTAssertEqual(store.loadEpisodeNotes().map(\.text), ["kept"])
    }
}
