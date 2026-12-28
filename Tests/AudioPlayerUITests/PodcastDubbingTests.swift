import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastDubbingTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: PodcastDubbingModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-dubbing.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-dubbing-\(UUID().uuidString)", isDirectory: true)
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
        model = PodcastDubbingModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastDubbingProject>>(fileURL: storeURL))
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
        try XCTUnwrap(model.add(try PodcastDubbingProject(name: "Dub", track: tracks[0])))
    }

    private func project() throws -> PodcastDubbingProject {
        try XCTUnwrap(model.state.selected)
    }

    func testPlaybackPausesBetweenLinesAndFiltersCharacters() throws {
        let id = try create()
        let first = PodcastDubbingLine(character: "Host", start: 10, end: 15,
                                       original: "Welcome back", dubbed: "Welcome again")
        let second = PodcastDubbingLine(character: "Guest", start: 15, end: 20,
                                        original: "Thank you", dubbed: "Thanks")
        let third = PodcastDubbingLine(character: "Host", start: 30, end: 35,
                                       original: "Goodbye", dubbed: "See you")
        XCTAssertTrue(model.edit(id) {
            try $0.save(third)
            try $0.save(first)
            try $0.save(second)
        })
        XCTAssertEqual(try project().playbackSegments.count, 3)
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
        engine.currentTime = 15
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try project().position, 15, accuracy: 0.001)
        XCTAssertFalse(try project().timeline.finished)

        XCTAssertTrue(model.edit(id) {
            try $0.configure(mode: .script, character: "Host", maximumWordsPerMinute: 160,
                             tolerance: 1, pauseAfterLine: false)
        })
        XCTAssertEqual(try project().playbackSegments.map { $0.start }, [10, 30])
        XCTAssertFalse(model.edit(id) { try $0.select(second.id) })

        XCTAssertTrue(model.edit(id) {
            try $0.configure(mode: .script, character: nil, maximumWordsPerMinute: 160,
                             tolerance: 1, pauseAfterLine: false)
        })
        XCTAssertEqual(try project().playbackSegments.map { $0.start }, [10, 30])
        XCTAssertEqual(try project().playbackSegments.map { $0.end }, [20, 35])
    }

    func testTakesApprovalCastingAndEditing() throws {
        var value = try PodcastDubbingProject(name: "Dub", track: tracks[0])
        let first = PodcastDubbingLine(character: "Host", actor: "Mina", start: 10, end: 20,
                                       original: "Hello", dubbed: "Hello everyone welcome to the show today")
        let second = PodcastDubbingLine(character: "host", start: 30, end: 40, original: "Next")
        try value.save(first)
        try value.save(second)
        XCTAssertEqual(value.lines[1].actor, "Mina")
        XCTAssertEqual(value.lines[0].wordsPerMinute, 42, accuracy: 0.001)
        XCTAssertFalse(value.isTooFast(value.lines[0]))

        let good = PodcastDubbingTake(duration: 10.5, rating: 5, note: "  Clear  ")
        let long = PodcastDubbingTake(duration: 13, rating: 3)
        try value.addTake(good, to: first.id)
        try value.addTake(long, to: first.id)
        XCTAssertEqual(value.lines[0].takes[0].note, "Clear")
        XCTAssertThrowsError(try value.approve(long.id, for: first.id))
        XCTAssertThrowsError(try value.addTake(PodcastDubbingTake(duration: 10), to: second.id))

        try value.approve(good.id, for: first.id)
        XCTAssertEqual(value.approvedCount, 1)
        XCTAssertEqual(value.progress, 0.5, accuracy: 0.001)
        XCTAssertEqual(value.cast.first?.approvedCount, 1)

        try value.configure(mode: .unfinished, character: nil, maximumWordsPerMinute: 160,
                            tolerance: 1, pauseAfterLine: true)
        XCTAssertEqual(value.playbackSegments.map { $0.start }, [30])
        XCTAssertThrowsError(try value.select(first.id))

        try value.configure(mode: .unfinished, character: nil, maximumWordsPerMinute: 160,
                            tolerance: 0, pauseAfterLine: true)
        XCTAssertEqual(value.approvedCount, 0)

        try value.removeTake(long.id, from: first.id)
        XCTAssertEqual(value.lines[0].takes.map { $0.id }, [good.id])

        try value.castActor("Jun", as: "HOST")
        XCTAssertTrue(value.lines.allSatisfy { $0.actor == "Jun" && $0.takes.isEmpty })

        var edited = value.lines[1]
        edited.dubbed = String(repeating: "word ", count: 40)
        try value.save(edited)
        XCTAssertTrue(value.isTooFast(value.lines[1]))

        try value.setLanguage("Korean")
        XCTAssertEqual(value.language, "Korean")
        XCTAssertTrue(value.lines.allSatisfy { $0.dubbed.isEmpty && $0.takes.isEmpty })
    }

    func testInvalidLinesShiftingAndLimits() throws {
        var value = try PodcastDubbingProject(name: "Dub", track: tracks[0])
        let first = PodcastDubbingLine(character: "Host", actor: "Mina", start: 0, end: 10,
                                       original: "Hello", dubbed: "Hi")
        let second = PodcastDubbingLine(character: "Guest", start: 80, end: 100, original: "Bye")
        try value.save(first)
        try value.save(second)
        let before = value

        XCTAssertThrowsError(try value.save(PodcastDubbingLine(character: "Guest", start: 9, end: 12, original: "Overlap")))
        XCTAssertThrowsError(try value.save(PodcastDubbingLine(character: "", start: 20, end: 25, original: "Text")))
        XCTAssertThrowsError(try value.save(PodcastDubbingLine(character: "Host", actor: "Other", start: 20, end: 25, original: "Text")))
        XCTAssertThrowsError(try value.save(PodcastDubbingLine(character: "Guest", start: 20, end: .infinity, original: "Text")))
        XCTAssertThrowsError(try value.shiftLines(by: -1))
        XCTAssertThrowsError(try value.shiftLines(by: 1))
        XCTAssertThrowsError(try value.shiftLines(by: .nan))
        XCTAssertThrowsError(try value.addTake(PodcastDubbingTake(duration: 10, rating: 6), to: first.id))
        XCTAssertThrowsError(try value.addTake(PodcastDubbingTake(duration: 0), to: first.id))
        XCTAssertThrowsError(try value.configure(mode: .script, character: nil, maximumWordsPerMinute: 10,
                                                 tolerance: 1, pauseAfterLine: true))
        XCTAssertThrowsError(try value.setLanguage(" "))
        XCTAssertEqual(value, before)

        try value.remove(second.id)
        try value.shiftLines(by: 5)
        XCTAssertEqual(value.lines[0].start, 5)
        XCTAssertEqual(value.lines[0].end, 15)

        for _ in 0..<20 {
            try value.addTake(PodcastDubbingTake(duration: 10), to: first.id)
        }
        XCTAssertThrowsError(try value.addTake(PodcastDubbingTake(duration: 10), to: first.id))
        XCTAssertThrowsError(try PodcastDubbingProject(name: "Empty", track: tracks[2]))
    }

    func testTransferReplacementPersistenceAndRecovery() throws {
        let id = try create()
        XCTAssertFalse(model.play(id))
        let early = PodcastDubbingLine(character: "Host", start: 5, end: 10,
                                       original: "Hello, there", dubbed: "Hi")
        let late = PodcastDubbingLine(character: "Guest", start: 50, end: 60,
                                      original: "Later", dubbed: "See you later")
        let take = PodcastDubbingTake(duration: 5)
        XCTAssertTrue(model.edit(id) {
            try $0.save(early)
            try $0.save(late)
            try $0.addTake(take, to: early.id)
            try $0.approve(take.id, for: early.id)
        })

        let data = try project().documentData()
        XCTAssertTrue(String(decoding: try project().csvData(), as: UTF8.self).contains("\"Hello, there\""))

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: false) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        var document = try JSONDecoder().decode(PodcastDubbingDocument.self, from: data)
        document.version = 9
        let unsupported = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })

        document.version = 1
        document.language = "French"
        document.lines = [PodcastDubbingLine(character: "Host", start: 20, end: 25, original: "Bonjour")]
        let french = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(french, replacing: false) })

        let shorter = tracks[1]
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: shorter, removeOutOfRange: false) })
        XCTAssertEqual(model.state, before)

        let reloaded = PodcastDubbingModel()
        reloaded.attach(StudyFileStore<AudioProjectState<PodcastDubbingProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)

        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: shorter, removeOutOfRange: true) })
        XCTAssertEqual(try project().lines.count, 1)
        XCTAssertEqual(try project().approvedCount, 0)

        let shortened = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(model.state, shortened)
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: tracks[0], removeOutOfRange: false) })
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().lines.count, 2)
        XCTAssertTrue(try project().lines.allSatisfy { $0.takes.isEmpty })

        XCTAssertTrue(model.edit(id) { try $0.importDocument(french, replacing: true) })
        XCTAssertEqual(try project().language, "French")

        try FileManager.default.removeItem(at: tracks[0].url)
        XCTAssertFalse(model.play(id))

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.shiftLines(by: 1) })
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.podcastDubbingProjects.add(
            try PodcastDubbingProject(name: "Attached", track: tracks[0])
        ))
        let saved = try StudyFileStore<AudioProjectState<PodcastDubbingProject>>(
            fileURL: directory.appendingPathComponent("chapters-podcast-dubbing.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
    }
}
