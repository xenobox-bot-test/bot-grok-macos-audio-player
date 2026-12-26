import XCTest
@testable import AudioPlayerCore

final class LyricsTests: XCTestCase {
    func testParsesSyncedLinesAndSortsThemByTime() {
        let parsed = LRCParser.parse("[00:12.50]Second line\n[00:01.00]First line\n[01:02.345]Third line")
        XCTAssertEqual(parsed.lines.map(\.text), ["First line", "Second line", "Third line"])
        XCTAssertEqual(parsed.lines[0].time ?? -1, 1, accuracy: 0.0001)
        XCTAssertEqual(parsed.lines[1].time ?? -1, 12.5, accuracy: 0.0001)
        XCTAssertEqual(parsed.lines[2].time ?? -1, 62.345, accuracy: 0.0001)
        XCTAssertEqual(parsed.lines.map(\.id), [0, 1, 2])
    }

    func testExpandsRepeatedTimestampsOnOneLine() {
        let parsed = LRCParser.parse("[00:10.00][00:40.00]Chorus\n[00:20.00]Verse")
        XCTAssertEqual(parsed.lines.map(\.text), ["Chorus", "Verse", "Chorus"])
        XCTAssertEqual(parsed.lines.compactMap(\.time), [10, 20, 40])
    }

    func testReadsMetadataOffsetTitleAndArtist() {
        let parsed = LRCParser.parse("[ti:Song]\n[ar:Singer]\n[al:Album]\n[offset:+500]\n[00:05.00]Hello")
        XCTAssertEqual(parsed.title, "Song")
        XCTAssertEqual(parsed.artist, "Singer")
        XCTAssertEqual(parsed.fileOffset, 0.5, accuracy: 0.0001)
        XCTAssertEqual(parsed.lines.map(\.text), ["Hello"])
        XCTAssertEqual(LRCParser.parse("[offset:-1200]\n[00:05]Hello").fileOffset, -1.2, accuracy: 0.0001)
    }

    func testSupportsColonFractionsHourStampsAndMissingFractions() {
        XCTAssertEqual(LRCParser.timestamp("01:02:50") ?? -1, 62.5, accuracy: 0.0001)
        XCTAssertEqual(LRCParser.timestamp("01:02:03.5") ?? -1, 3723.5, accuracy: 0.0001)
        XCTAssertEqual(LRCParser.timestamp("00:03") ?? -1, 3, accuracy: 0.0001)
        XCTAssertEqual(LRCParser.timestamp("00:03.4") ?? -1, 3.4, accuracy: 0.0001)
        XCTAssertNil(LRCParser.timestamp("00:75"))
        XCTAssertNil(LRCParser.timestamp("ti"))
    }

    func testStripsEnhancedWordTimestampsButKeepsOtherAngleBrackets() {
        let parsed = LRCParser.parse("[00:12.00]<00:12.00>Hello <00:12.50>world <love>")
        XCTAssertEqual(parsed.lines.map(\.text), ["Hello world <love>"])
    }

    func testPlainTextLyricsBecomeUntimedLines() {
        let parsed = LRCParser.parse("First verse\r\n\r\nSecond verse\r\n")
        XCTAssertEqual(parsed.lines.map(\.text), ["First verse", "Second verse"])
        XCTAssertTrue(parsed.lines.allSatisfy { $0.time == nil })
        let document = LyricsSidecar.document(from: "First verse", source: .embedded)
        XCTAssertEqual(document.status, .loaded)
        XCTAssertFalse(document.isSynchronized)
        XCTAssertEqual(document.source, .embedded)
    }

    func testSidecarCandidatesPreferStemLRCThenLyricsExtension() {
        let audio = URL(fileURLWithPath: "/music/Song.mp3")
        let names = ["song.lyrics", "Song.LRC", "Song.mp3.lrc", "Other.lrc", "Song.txt"]
        XCTAssertEqual(LyricsSidecar.candidates(for: audio, fileNames: names), ["Song.LRC", "song.lyrics", "Song.mp3.lrc"])
    }

    func testSidecarLoaderReadsLRCNextToAudioAndReportsUnreadableMissingFiles() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let audio = folder.appendingPathComponent("Track.m4a")
        try Data().write(to: audio)
        XCTAssertNil(LyricsSidecar.load(beside: audio))
        try "[00:01.00]Line".write(to: folder.appendingPathComponent("track.lrc"), atomically: true, encoding: .utf8)
        let loaded = LyricsSidecar.load(beside: audio)
        XCTAssertEqual(loaded?.status, .loaded)
        XCTAssertEqual(loaded?.source, .sidecar(fileName: "track.lrc"))
        XCTAssertEqual(loaded?.lines.map(\.text), ["Line"])
        try "".write(to: folder.appendingPathComponent("track.lrc"), atomically: true, encoding: .utf8)
        XCTAssertEqual(LyricsSidecar.load(beside: audio)?.status, .empty)
    }

    func testLoaderPrefersSidecarOverEmbeddedLyrics() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let audio = folder.appendingPathComponent("Track.mp3")
        try Data().write(to: audio)
        let reader = StubLyricsReader(text: "Embedded words")
        let embeddedOnly = await LyricsLoader.load(for: audio, reader: reader)
        XCTAssertEqual(embeddedOnly.source, .embedded)
        XCTAssertEqual(embeddedOnly.lines.map(\.text), ["Embedded words"])
        try "[00:02.00]Sidecar words".write(to: folder.appendingPathComponent("Track.lrc"), atomically: true, encoding: .utf8)
        let withSidecar = await LyricsLoader.load(for: audio, reader: reader)
        XCTAssertEqual(withSidecar.source, .sidecar(fileName: "Track.lrc"))
        XCTAssertEqual(withSidecar.lines.map(\.text), ["Sidecar words"])
        let missing = await LyricsLoader.load(for: audio, reader: StubLyricsReader(text: nil))
        XCTAssertEqual(missing.source, .sidecar(fileName: "Track.lrc"))
    }

    func testRecognizesEmbeddedLyricsMetadataIdentifiers() {
        XCTAssertTrue(FileLyricsReader.isLyricsItem(identifier: "id3/USLT", key: nil))
        XCTAssertTrue(FileLyricsReader.isLyricsItem(identifier: "itsk/%A9lyr", key: nil))
        XCTAssertTrue(FileLyricsReader.isLyricsItem(identifier: nil, key: "USLT"))
        XCTAssertFalse(FileLyricsReader.isLyricsItem(identifier: "id3/TIT2", key: "TIT2"))
        XCTAssertFalse(FileLyricsReader.isLyricsItem(identifier: nil, key: nil))
    }

    func testActiveLineFollowsLyricTime() {
        let lines = LRCParser.parse("[00:05.00]A\n[00:10.00]B\n[00:20.00]C").lines
        XCTAssertNil(LyricsTimeline.activeLineIndex(in: lines, at: 4.9))
        XCTAssertEqual(LyricsTimeline.activeLineIndex(in: lines, at: 5), 0)
        XCTAssertEqual(LyricsTimeline.activeLineIndex(in: lines, at: 19.99), 1)
        XCTAssertEqual(LyricsTimeline.activeLineIndex(in: lines, at: 200), 2)
    }

    func testOffsetsShiftLyricTimeAndSeekTargets() {
        XCTAssertEqual(LyricsTimeline.lyricTime(playbackTime: 10, fileOffset: 0.5, userOffset: 1), 11.5, accuracy: 0.0001)
        let line = LyricLine(id: 0, time: 30, text: "A")
        XCTAssertEqual(LyricsTimeline.playbackTime(for: line, fileOffset: 0.5, userOffset: 1) ?? -1, 28.5, accuracy: 0.0001)
        XCTAssertEqual(LyricsTimeline.playbackTime(for: line, fileOffset: 0, userOffset: -40) ?? -1, 70, accuracy: 0.0001)
        XCTAssertNil(LyricsTimeline.playbackTime(for: LyricLine(id: 1, time: nil, text: "B"), fileOffset: 0, userOffset: 0))
        XCTAssertEqual(LyricsTimeline.playbackTime(for: LyricLine(id: 2, time: 0.2, text: "C"), fileOffset: 1, userOffset: 0) ?? -1, 0, accuracy: 0.0001)
    }

    func testUserOffsetIsSteppedAndLimited() {
        XCTAssertEqual(LyricsTimeline.clampedOffset(0.3), 0.5, accuracy: 0.0001)
        XCTAssertEqual(LyricsTimeline.clampedOffset(25), 10, accuracy: 0.0001)
        XCTAssertEqual(LyricsTimeline.clampedOffset(-25), -10, accuracy: 0.0001)
        XCTAssertEqual(LyricsTimeline.clampedOffset(.nan), 0, accuracy: 0.0001)
        XCTAssertEqual(LyricsTimeline.offsetText(0), "In sync")
        XCTAssertEqual(LyricsTimeline.offsetText(1.5), "1.5 s earlier")
        XCTAssertEqual(LyricsTimeline.offsetText(-0.5), "0.5 s later")
    }

    func testNextAndPreviousLineNavigation() {
        let lines = LRCParser.parse("[00:05.00]A\n[00:10.00]B\n[00:20.00]C").lines
        XCTAssertEqual(LyricsTimeline.nextLineTime(in: lines, after: 0), 5)
        XCTAssertEqual(LyricsTimeline.nextLineTime(in: lines, after: 10), 20)
        XCTAssertNil(LyricsTimeline.nextLineTime(in: lines, after: 20))
        XCTAssertEqual(LyricsTimeline.previousLineTime(in: lines, before: 12), 5)
        XCTAssertEqual(LyricsTimeline.previousLineTime(in: lines, before: 13), 10)
        XCTAssertEqual(LyricsTimeline.previousLineTime(in: lines, before: 6), 5)
        XCTAssertNil(LyricsTimeline.previousLineTime(in: lines, before: 1))
    }

    func testSearchMatchesLinesIgnoringCaseAndDiacritics() {
        let lines = LRCParser.parse("[00:01.00]Café lights\n[00:02.00]Night drive").lines
        XCTAssertEqual(LyricsTimeline.matchingLines(in: lines, query: "cafe").map(\.text), ["Café lights"])
        XCTAssertEqual(LyricsTimeline.matchingLines(in: lines, query: "  ").count, 2)
        XCTAssertTrue(LyricsTimeline.matchingLines(in: lines, query: "zzz").isEmpty)
    }

    func testPreferencesRoundTripAndTolerateBrokenValues() throws {
        let preferences = LyricsPreferences(isPanelPresented: true, followsPlayback: false, offsetsByTrackPath: ["/a.mp3": 1.5])
        let data = try JSONEncoder().encode(preferences)
        XCTAssertEqual(try JSONDecoder().decode(LyricsPreferences.self, from: data), preferences)
        let broken = Data("{\"isPanelPresented\": \"yes\", \"offsetsByTrackPath\": {\"/a.mp3\": 99, \"/b.mp3\": 0}}".utf8)
        let decoded = try JSONDecoder().decode(LyricsPreferences.self, from: broken)
        XCTAssertFalse(decoded.isPanelPresented)
        XCTAssertTrue(decoded.followsPlayback)
        XCTAssertEqual(decoded.offsetsByTrackPath, ["/a.mp3": 10])
    }

    func testFilePreferencesStoreSavesAndLoads() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("lyrics-preferences.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = FileLyricsPreferencesStore(fileURL: url)
        XCTAssertEqual(store.loadLyricsPreferences(), LyricsPreferences())
        let saved = LyricsPreferences(isPanelPresented: true, followsPlayback: true, offsetsByTrackPath: ["/x.m4a": -2])
        store.saveLyricsPreferences(saved)
        XCTAssertEqual(store.loadLyricsPreferences(), saved)
    }

    func testTimestampTextFormatsMinutesAndHours() {
        XCTAssertEqual(LyricsTimeline.timestampText(65.9), "1:05")
        XCTAssertEqual(LyricsTimeline.timestampText(3723), "1:02:03")
    }
}

struct StubLyricsReader: LyricsReading {
    let text: String?

    func embeddedLyrics(at audioURL: URL) async -> String? {
        text
    }
}
