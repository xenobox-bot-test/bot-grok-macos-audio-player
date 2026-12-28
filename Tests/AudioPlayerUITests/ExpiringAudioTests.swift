import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ExpiringAudioTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: ExpiringAudioModel!

    private var storeURL: URL { directory.appendingPathComponent("expiring-audio.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("expiring-audio-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        tracks = [100.0, 30.0, 0.0].enumerated().map { index, duration in
            AudioTrack(url: directory.appendingPathComponent("\(index).mp3"),
                       title: "Episode \(index + 1)", duration: duration, kind: .podcast)
        }
        for track in tracks { try Data([1, 2, 3]).write(to: track.url) }
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: tracks,
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: engine)
        )
        player.chapterPlaylists.automaticMonitoring = false
        model = ExpiringAudioModel()
        model.attach(StudyFileStore<AudioProjectState<ExpiringAudioProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func create() throws -> UUID {
        try XCTUnwrap(model.add(try ExpiringAudioProject(name: "Test episode", track: tracks[0])))
    }

    private func project() throws -> ExpiringAudioProject {
        try XCTUnwrap(model.state.selected)
    }

    func testCorruptStorageRecoveryAndPlayerPersistence() throws {
        let id = try create()
        let broken = Data("broken".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.play(id))
        XCTAssertFalse(model.edit(id) { $0.name = "Blocked" })
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertTrue(model.state.projects.isEmpty)
        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathExtension("corrupt")), broken)

        XCTAssertThrowsError(try ExpiringAudioProject(name: "  ", track: tracks[0]))
        XCTAssertThrowsError(try ExpiringAudioProject(name: "Empty audio", track: tracks[2]))
        XCTAssertFalse(model.edit(UUID()) { $0.name = "Missing" })

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.expiringAudio.add(
            try ExpiringAudioProject(name: "Attached", track: tracks[1])
        ))
        let saved = try StudyFileStore<AudioProjectState<ExpiringAudioProject>>(
            fileURL: directory.appendingPathComponent("chapters-expiring-audio.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
    }

    func testExpiredSectionsAreSkippedAndPlaybackResumes() throws {
        let id = try create()
        let past = Date().addingTimeInterval(-86_400)
        let future = Date().addingTimeInterval(86_400 * 10)
        let opening = ExpiringAudioSection(title: "Opening news", start: 0, end: 10, expiresAt: past)
        let middle = ExpiringAudioSection(title: "  Promotion  ", category: .promotion, start: 30, end: 40, expiresAt: past)
        let adjacent = ExpiringAudioSection(title: "Event", category: .event, start: 40, end: 50, expiresAt: past)
        let current = ExpiringAudioSection(title: "Current news", start: 60, end: 70, expiresAt: future)
        XCTAssertTrue(model.edit(id) {
            try $0.save(current)
            try $0.save(adjacent)
            try $0.save(middle)
            try $0.save(opening)
        })
        XCTAssertEqual(try project().sections.map(\.start), [0, 30, 40, 60])
        XCTAssertEqual(try project().sections[1].title, "Promotion")
        XCTAssertEqual(try project().playbackSegments.map(\.start), [10, 50])
        XCTAssertEqual(try project().playbackDuration, 70, accuracy: 0.001)

        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
        engine.currentTime = 30
        model.check()
        XCTAssertTrue(model.isActive)
        XCTAssertEqual(player.currentTime, 50, accuracy: 0.001)
        XCTAssertTrue(model.seek(id, to: 35))
        XCTAssertEqual(player.currentTime, 50, accuracy: 0.001)
        engine.currentTime = 65
        model.stop()

        let restored = ExpiringAudioModel()
        restored.attach(StudyFileStore<AudioProjectState<ExpiringAudioProject>>(fileURL: storeURL))
        XCTAssertEqual(restored.state, model.state)
        XCTAssertEqual(restored.state.selected?.position ?? -1, 65, accuracy: 0.001)

        XCTAssertTrue(model.play(id))
        engine.currentTime = 100
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().finished)
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
    }

    func testExpirationBoundariesExtensionsAndModes() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var value = try ExpiringAudioProject(name: "News", track: tracks[0], now: now)
        let section = ExpiringAudioSection(title: "Announcement", start: 0, end: 100, expiresAt: now.addingTimeInterval(60))
        try value.save(section)
        XCTAssertFalse(section.isExpired(at: now.addingTimeInterval(59)))
        XCTAssertTrue(section.isExpired(at: now.addingTimeInterval(60)))
        XCTAssertEqual(value.upcomingSections(at: now).map(\.id), [section.id])

        try value.setMode(.expiredOnly, now: now)
        XCTAssertThrowsError(try value.preparePlayback(now: now))

        let later = now.addingTimeInterval(120)
        XCTAssertTrue(value.needsExpirationRefresh(at: later))
        try value.preparePlayback(now: later)
        XCTAssertEqual(try value.playbackCursor().segment.end, 100)

        try value.setMode(.skipExpired, now: later)
        XCTAssertThrowsError(try value.preparePlayback(now: later))
        try value.extend(section.id, days: 2, now: later)
        XCTAssertEqual(value.sections[0].expiresAt, later.addingTimeInterval(2 * 86_400))
        try value.preparePlayback(now: later)
        XCTAssertEqual(value.playbackDuration, 100)

        XCTAssertThrowsError(try value.extend(section.id, days: 0, now: later))
        XCTAssertThrowsError(try value.extend(section.id, days: 366, now: later))
        XCTAssertThrowsError(try value.extend(UUID(), days: 1, now: later))

        var kept = value.sections[0]
        kept.expiresAt = now
        kept.keepListening = true
        try value.save(kept)
        try value.refresh(now: later)
        XCTAssertEqual(value.playbackDuration, 100)
        try value.setMode(.expiredOnly, now: later)
        XCTAssertEqual(value.playbackDuration, 100)
    }

    func testInvalidEditsTransferAndReplacement() throws {
        let id = try create()
        let past = Date().addingTimeInterval(-100)
        let first = ExpiringAudioSection(title: "First", start: 10, end: 20, expiresAt: past, note: "Check source")
        let second = ExpiringAudioSection(title: "Ending", start: 80, end: 100, expiresAt: past)
        XCTAssertTrue(model.edit(id) {
            try $0.save(first)
            try $0.save(second)
        })
        let before = try project()
        let invalid = [
            ExpiringAudioSection(title: " ", start: 30, end: 40, expiresAt: past),
            ExpiringAudioSection(title: "Overlap", start: 15, end: 25, expiresAt: past),
            ExpiringAudioSection(title: "Outside", start: 90, end: 101, expiresAt: past),
            ExpiringAudioSection(title: "Short", start: 30, end: 30.05, expiresAt: past),
            ExpiringAudioSection(title: "Invalid", start: .nan, end: 40, expiresAt: past),
            ExpiringAudioSection(title: "Long note", start: 30, end: 40, expiresAt: past,
                                 note: String(repeating: "a", count: 1001))
        ]
        for section in invalid {
            XCTAssertFalse(model.edit(id) { try $0.save(section) })
        }
        for time in [-1.0, 100, Double.nan, Double.infinity, 85] {
            XCTAssertFalse(model.seek(id, to: time))
        }
        XCTAssertEqual(try project(), before)

        let data = try before.documentData()
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().sections.map(\.title), ["First", "Ending"])
        XCTAssertNotEqual(try project().sections[0].id, first.id)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: false) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("{}".utf8), replacing: true) })

        var unsupported = try JSONDecoder().decode(ExpiringAudioDocument.self, from: data)
        unsupported.version = 2
        let unsupportedData = try JSONEncoder().encode(unsupported)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupportedData, replacing: true) })
        XCTAssertTrue(String(decoding: try project().csvData(), as: UTF8.self).contains("Check source"))

        let short = tracks[1]
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: short, removeOutOfRange: false) })
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: short, removeOutOfRange: true) })
        XCTAssertEqual(try project().sections.map(\.title), ["First"])

        try FileManager.default.removeItem(at: short.url)
        XCTAssertFalse(model.play(id))
        XCTAssertNotNil(model.errorText)

        let remaining = try XCTUnwrap(try project().sections.first)
        XCTAssertTrue(model.edit(id) { try $0.remove(remaining.id) })
        XCTAssertTrue(try project().sections.isEmpty)
        model.undo()
        XCTAssertEqual(try project().sections.map(\.id), [remaining.id])
    }
}
