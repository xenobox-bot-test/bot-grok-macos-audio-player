import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastLiveShowTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var tracks: [AudioTrack] = []
    private var model: PodcastLiveShowModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-live-show.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-live-show-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        tracks = [100.0, 30.0, 0.0].enumerated().map { index, duration in
            AudioTrack(url: directory.appendingPathComponent("\(index).mp3"),
                       title: "Episode \(index + 1)", duration: duration, kind: .podcast)
        }
        for track in tracks { try Data([1, 2, 3]).write(to: track.url) }
        player = PlayerViewModel(
            library: tracks,
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil),
                                           engine: StubAudioEngine())
        )
        player.chapterPlaylists.automaticMonitoring = false
        model = PodcastLiveShowModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastLiveShowProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func project() throws -> PodcastLiveShowProject {
        try XCTUnwrap(model.state.selected)
    }

    func testCueLifecycleDependenciesAndSchedule() throws {
        var value = try PodcastLiveShowProject(name: "Live", track: tracks[0])
        let opening = LiveShowCue(title: " Opening ", start: 10, end: 20, owner: "Mina", liveDuration: 60)
        let music = LiveShowCue(title: "Music", start: 30, end: 40, department: .sound,
                                owner: "Jun", liveDuration: 90, prerequisiteIDs: [opening.id])
        let extra = LiveShowCue(title: "Audience question", start: 50, end: 60, department: .audience,
                                owner: "Mina", liveDuration: 30, essential: false)
        try value.save(extra)
        try value.save(opening)
        try value.save(music)
        XCTAssertEqual(value.cues.map { $0.id }, [opening.id, music.id, extra.id])
        XCTAssertEqual(value.cue(opening.id)?.title, "Opening")
        XCTAssertEqual(value.schedule.map { $0.offset }, [0, 60, 150])
        XCTAssertEqual(value.totalDuration, 180)

        try value.markReady(music.id)
        XCTAssertThrowsError(try value.goLive(music.id))
        try value.markReady(opening.id)
        try value.goLive(opening.id)
        XCTAssertEqual(value.nextCue?.id, opening.id)
        try value.complete(opening.id, actualDuration: 75)
        XCTAssertEqual(value.timingDrift, 15)
        try value.goLive(music.id)
        XCTAssertThrowsError(try value.resetCue(opening.id))
        XCTAssertThrowsError(try value.remove(music.id))
        try value.complete(music.id, actualDuration: 90)
        try value.skip(extra.id, reason: "No time")
        XCTAssertEqual(value.totalDuration, 165)
        XCTAssertEqual(value.playbackSegments.map { $0.start }, [10, 30])

        try value.configure(mode: .department, department: .sound)
        XCTAssertEqual(value.visibleCues.map { $0.id }, [music.id])
        XCTAssertThrowsError(try value.select(opening.id))
        try value.configure(mode: .completed, department: .host)
        XCTAssertEqual(value.visibleCues.count, 2)

        var changed = try XCTUnwrap(value.cue(music.id))
        changed.notes = "Fade out slowly"
        try value.save(changed)
        XCTAssertEqual(value.cue(music.id)?.status, .completed)
        changed.owner = "Sora"
        try value.save(changed)
        XCTAssertEqual(value.cue(music.id)?.status, .planned)
        XCTAssertNil(value.cue(music.id)?.actualDuration)

        try value.resetShow()
        XCTAssertTrue(value.cues.allSatisfy { $0.status == .planned })
    }

    func testValidationTimeLimitAndCrewConflicts() throws {
        var value = try PodcastLiveShowProject(name: "Live", track: tracks[0])
        let short = LiveShowCue(title: "Short", start: 0.2, end: 0.3, owner: "Mina")
        try value.save(short)
        let first = LiveShowCue(title: "Main", start: 10, end: 30, owner: "Mina", liveDuration: 50)
        let optional = LiveShowCue(title: "Optional", start: 20, end: 40, owner: "mina",
                                   liveDuration: 40, essential: false)
        try value.save(first)
        try value.save(optional)
        XCTAssertEqual(value.conflicts(for: first).map { $0.id }, [optional.id])

        let before = value
        XCTAssertThrowsError(try value.save(LiveShowCue(title: "", start: 1, end: 2)))
        XCTAssertThrowsError(try value.save(LiveShowCue(title: "Too short", start: 1, end: 1.05)))
        XCTAssertThrowsError(try value.save(LiveShowCue(title: "Outside", start: 99, end: 101)))
        XCTAssertThrowsError(try value.save(LiveShowCue(title: "Invalid", start: .nan, end: 5)))
        XCTAssertThrowsError(try value.save(LiveShowCue(title: "Missing", start: 50, end: 60,
                                                       prerequisiteIDs: [UUID()])))
        XCTAssertThrowsError(try value.save(LiveShowCue(title: "Backward", start: 5, end: 8,
                                                       prerequisiteIDs: [first.id])))
        XCTAssertThrowsError(try value.skip(first.id, reason: "No"))
        XCTAssertThrowsError(try value.skip(optional.id, reason: " "))
        XCTAssertThrowsError(try value.configureEvent(venue: "Hall", timeLimit: 10))
        XCTAssertEqual(value, before)

        try value.configureEvent(venue: " Main Hall ", timeLimit: 60)
        XCTAssertEqual(value.venue, "Main Hall")
        try value.fitOptionalCues()
        XCTAssertEqual(value.cue(optional.id)?.status, .skipped)
        XCTAssertEqual(value.overrun, 0)
        XCTAssertTrue(value.conflicts(for: first).isEmpty)

        var longer = first
        longer.liveDuration = 120
        try value.save(longer)
        let beforeFit = value
        XCTAssertThrowsError(try value.fitOptionalCues())
        XCTAssertEqual(value, beforeFit)
        XCTAssertThrowsError(try PodcastLiveShowProject(name: "Empty", track: tracks[2]))
    }

    func testPlaybackCursorAdvanceAndSeek() throws {
        let id = try XCTUnwrap(model.add(try PodcastLiveShowProject(name: "Live", track: tracks[0])))
        XCTAssertFalse(model.play(id))
        let late = LiveShowCue(title: "Late", start: 50, end: 60, owner: "Mina")
        let early = LiveShowCue(title: "Early", start: 10, end: 20, owner: "Jun")
        let overlap = LiveShowCue(title: "Overlap", start: 18, end: 25, owner: "Sora")
        XCTAssertTrue(model.edit(id) { try $0.save(late) })
        XCTAssertEqual(try project().position, 50)
        XCTAssertTrue(model.edit(id) {
            try $0.save(early)
            try $0.save(overlap)
        })
        var value = try project()
        XCTAssertEqual(value.position, 10)
        XCTAssertEqual(value.playbackSegments.map { $0.start }, [10, 50])
        XCTAssertEqual(value.playbackSegments.map { $0.end }, [25, 60])

        try value.preparePlayback()
        XCTAssertEqual(try value.playbackCursor().position, 10)
        value.recordPlayback(25)
        XCTAssertEqual(try value.advancePlayback(), .continuePlaying)
        XCTAssertEqual(try value.playbackCursor().segment.start, 50)
        value.recordPlayback(60)
        XCTAssertEqual(try value.advancePlayback(), .stop("Finished listening to the live show cues"))
        XCTAssertTrue(value.timeline.finished)
        try value.preparePlayback()
        XCTAssertEqual(value.position, 10)

        try value.seekPlayback(to: 30)
        XCTAssertEqual(value.position, 50)
        XCTAssertThrowsError(try value.seekPlayback(to: 70))
        XCTAssertThrowsError(try value.seekPlayback(to: 100))
        try value.seekPlayback(to: 15)
        try value.save(LiveShowCue(title: "Middle", start: 35, end: 40))
        XCTAssertEqual(value.position, 15)

        XCTAssertTrue(model.edit(id, undo: false) { try $0.select(late.id) })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 50, accuracy: 0.001)
        model.stop()
    }

    func testTransferAndAudioReplacement() throws {
        let id = try XCTUnwrap(model.add(try PodcastLiveShowProject(name: "Live", track: tracks[0])))
        let early = LiveShowCue(title: "Hello, \"Seoul\"", start: 5, end: 10, owner: "Mina")
        let late = LiveShowCue(title: "Closing", start: 50, end: 60, owner: "Jun",
                               prerequisiteIDs: [early.id])
        XCTAssertTrue(model.edit(id) {
            try $0.save(early)
            try $0.save(late)
            try $0.configureEvent(venue: "Hall", timeLimit: 1800)
        })
        let data = try project().documentData()
        let csv = String(decoding: try project().csvData(), as: UTF8.self)
        XCTAssertTrue(csv.hasPrefix("title,start_seconds,end_seconds,department"))
        XCTAssertTrue(csv.contains("\"Hello, \"\"Seoul\"\"\""))

        var document = try JSONDecoder().decode(LiveShowDocument.self, from: data)
        document.cues.reverse()
        let reversed = try JSONEncoder().encode(document)
        XCTAssertTrue(model.edit(id) { try $0.importDocument(reversed, replacing: false) })
        let imported = try project().cues
        XCTAssertEqual(imported.map { $0.start }, [5, 5, 50, 50])
        XCTAssertEqual(Set(imported.map { $0.id }).count, 4)
        guard imported.count == 4 else { return XCTFail("Expected four cues after importing") }
        XCTAssertEqual(imported[3].prerequisiteIDs, [imported[1].id])

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        document.version = 2
        let unsupported = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        document.version = 1
        document.cues[0].prerequisiteIDs = [UUID()]
        let missing = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(missing, replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: false) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[2], removeOutOfRange: true) })
        XCTAssertEqual(model.state, before)

        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().cues.count, 2)
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(try project().cues.map { $0.title }, ["Hello, \"Seoul\""])
        XCTAssertEqual(try project().audio.trackID, tracks[1].id)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: true) })
        try FileManager.default.removeItem(at: tracks[1].url)
        XCTAssertFalse(model.play(id))
    }

    func testPersistenceAndCorruptedStoreRecovery() throws {
        let id = try XCTUnwrap(model.add(try PodcastLiveShowProject(name: "Live", track: tracks[0])))
        let cue = LiveShowCue(title: "Opening", start: 10, end: 30, owner: "Mina")
        XCTAssertTrue(model.edit(id) {
            try $0.save(cue)
            try $0.markReady(cue.id)
        })
        let reloaded = PodcastLiveShowModel()
        reloaded.attach(StudyFileStore<AudioProjectState<PodcastLiveShowProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.resetShow() })
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertTrue(model.state.projects.isEmpty)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.podcastLiveShows.add(
            try PodcastLiveShowProject(name: "Attached", track: tracks[0])
        ))
        let saved = try StudyFileStore<AudioProjectState<PodcastLiveShowProject>>(
            fileURL: directory.appendingPathComponent("chapters-podcast-live-show.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
    }
}
