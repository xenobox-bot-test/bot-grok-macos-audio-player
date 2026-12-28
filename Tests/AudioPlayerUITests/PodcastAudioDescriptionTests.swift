import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastAudioDescriptionTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var tracks: [AudioTrack] = []
    private var model: PodcastAudioDescriptionModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-audio-description.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-audio-description-\(UUID().uuidString)", isDirectory: true)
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
        model = PodcastAudioDescriptionModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastAudioDescriptionProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func project() throws -> PodcastAudioDescriptionProject {
        try XCTUnwrap(model.state.selected)
    }

    func testApprovalRecordingAndEditing() throws {
        var value = try PodcastAudioDescriptionProject(name: "Accessible", track: tracks[0])
        let first = PodcastDescriptionCue(title: " Studio ", narration: "Two hosts sit beside a window.",
                                          start: 10, end: 20, essential: true)
        let second = PodcastDescriptionCue(title: "Credits", narration: "Credits appear.",
                                           start: 40, end: 45, category: .onScreenText)
        try value.save(second)
        try value.save(first)
        XCTAssertEqual(value.cues.map { $0.id }, [first.id, second.id])
        XCTAssertEqual(value.cues[0].title, "Studio")
        XCTAssertEqual(value.cues[0].estimatedDuration(wordsPerMinute: 150), 2.4, accuracy: 0.0001)
        XCTAssertThrowsError(try value.markRecorded(first.id, narrator: "Mina"))
        try value.approve(first.id)
        XCTAssertThrowsError(try value.approve(first.id))
        XCTAssertThrowsError(try value.markRecorded(first.id, narrator: " "))
        try value.markRecorded(first.id, narrator: " Mina ")
        XCTAssertEqual(value.cues[0].narrator, "Mina")
        XCTAssertEqual(value.unfinishedEssentialCount, 0)
        XCTAssertFalse(value.isReadyForRelease)

        XCTAssertEqual(try value.approveAllFitting(), 1)
        try value.markRecorded(second.id, narrator: "Jun")
        XCTAssertTrue(value.isReadyForRelease)

        var edited = value.cues[0]
        edited.narration = "Three hosts sit beside a window."
        try value.save(edited)
        XCTAssertEqual(value.cues[0].status, .draft)
        XCTAssertEqual(value.cues[0].narrator, "")
        XCTAssertEqual(value.unfinishedEssentialCount, 1)

        try value.setFilter(.recorded)
        XCTAssertEqual(value.visibleCues.map { $0.id }, [second.id])
        XCTAssertThrowsError(try value.select(first.id))
        try value.setFilter(.essential)
        XCTAssertEqual(value.visibleCues.map { $0.id }, [first.id])
        try value.remove(first.id)
        XCTAssertThrowsError(try value.remove(first.id))
    }

    func testDialogueConflictsAndFittingIntoPauses() throws {
        var value = try PodcastAudioDescriptionProject(name: "Pauses", track: tracks[1])
        let speech = AudioDescriptionDialogue(title: "Introduction", start: 0, end: 10)
        try value.addDialogue(speech)
        XCTAssertThrowsError(try value.addDialogue(AudioDescriptionDialogue(title: "Overlap", start: 9, end: 12)))

        let cue = PodcastDescriptionCue(title: "Guest", narration: "The guest waves hello.", start: 2, end: 3)
        try value.save(cue)
        XCTAssertEqual(value.issues(for: value.cues[0]).count, 2)
        XCTAssertThrowsError(try value.approve(cue.id))
        try value.setFilter(.conflicts)
        XCTAssertEqual(value.visibleCues.count, 1)

        try value.fitIntoPause(cue.id)
        XCTAssertEqual(value.cues[0].start, 10, accuracy: 0.0001)
        XCTAssertEqual(value.cues[0].end, 11.6, accuracy: 0.0001)
        XCTAssertTrue(value.issues(for: value.cues[0]).isEmpty)
        try value.approve(cue.id)
        XCTAssertThrowsError(try value.fitIntoPause(cue.id))

        let before = value
        XCTAssertThrowsError(try value.addDialogue(AudioDescriptionDialogue(title: "Late speech", start: 11, end: 15)))
        XCTAssertThrowsError(try value.setSpeed(60))
        XCTAssertThrowsError(try value.setSpeed(301))
        XCTAssertEqual(value, before)

        let long = PodcastDescriptionCue(title: "Long", narration: String(repeating: "word ", count: 100),
                                         start: 20, end: 25)
        try value.save(long)
        let beforeFit = value
        XCTAssertThrowsError(try value.fitIntoPause(long.id))
        XCTAssertEqual(value, beforeFit)
        try value.removeDialogue(speech.id)
        XCTAssertThrowsError(try value.removeDialogue(speech.id))
        XCTAssertEqual(value.availablePauses.first?.start, 0)
    }

    func testValidationAndMergedImports() throws {
        var value = try PodcastAudioDescriptionProject(name: "Validation", track: tracks[0])
        let cue = PodcastDescriptionCue(title: "Opening, \"scene\"", narration: "A city street.", start: 5, end: 10)
        XCTAssertThrowsError(try value.save(PodcastDescriptionCue(title: "", narration: "Text", start: 0, end: 5)))
        XCTAssertThrowsError(try value.save(PodcastDescriptionCue(title: "Bad", narration: "Text", start: 5, end: 5)))
        XCTAssertThrowsError(try value.save(PodcastDescriptionCue(title: "Bad", narration: "Text", start: .nan, end: 5)))
        try value.save(cue)
        let csv = String(decoding: value.csvData(), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"Opening, \"\"scene\"\"\""))

        var other = try PodcastAudioDescriptionProject(name: "Other", track: tracks[0])
        try other.save(PodcastDescriptionCue(title: "Later", narration: "A train arrives.", start: 20, end: 25))
        try other.addDialogue(AudioDescriptionDialogue(title: "Talk", start: 30, end: 40))
        try value.importDocument(try other.documentData(), replacing: false)
        XCTAssertEqual(value.cues.map { $0.title }, ["Opening, \"scene\"", "Later"])
        XCTAssertEqual(value.dialogue.count, 1)

        try value.approve(cue.id)
        let before = value
        XCTAssertThrowsError(try value.importDocument(try value.documentData(), replacing: false))
        try other.setSpeed(200)
        XCTAssertThrowsError(try value.importDocument(try other.documentData(), replacing: false))
        XCTAssertEqual(value, before)
        try value.importDocument(try other.documentData(), replacing: true)
        XCTAssertEqual(value.wordsPerMinute, 200)
        XCTAssertEqual(value.cues.map { $0.title }, ["Later"])
    }

    func testDocumentTransferPlaybackAndReplacement() throws {
        let early = PodcastDescriptionCue(title: "Early", narration: "Hello there.", start: 5, end: 10)
        let late = PodcastDescriptionCue(title: "Late", narration: "Goodbye now.", start: 50, end: 60)
        let id = try XCTUnwrap(model.add(try PodcastAudioDescriptionProject(name: "Transfer", track: tracks[0])))
        XCTAssertFalse(model.play(id))
        XCTAssertTrue(model.edit(id) { try $0.save(late) })
        XCTAssertTrue(model.edit(id) { try $0.save(early) })
        let data = try project().documentData()
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().cues.count, 2)
        XCTAssertEqual(try project().cues.map { $0.start }, [5.0, 50.0])
        XCTAssertNotEqual(try project().cues.first?.id, early.id)

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data(), replacing: true) })
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["version"] = 2
        let unsupported = try JSONSerialization.data(withJSONObject: object)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: false) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[2], removeOutOfRange: true) })
        XCTAssertEqual(model.state, before)

        var value = try project()
        try value.preparePlayback()
        XCTAssertEqual(try value.playbackCursor().segment.start, 5)
        value.recordPlayback(10)
        XCTAssertEqual(try value.advancePlayback(), .continuePlaying)
        XCTAssertEqual(try value.playbackCursor().segment.start, 50)
        value.recordPlayback(60)
        _ = try value.advancePlayback()
        XCTAssertTrue(value.timeline.finished)
        try value.preparePlayback()
        XCTAssertEqual(value.position, 5)
        XCTAssertThrowsError(try value.seekPlayback(to: -1))
        XCTAssertThrowsError(try value.seekPlayback(to: .nan))

        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(try project().cues.count, 1)
        XCTAssertEqual(try project().audio.trackID, tracks[1].id)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertTrue(model.play(id))
        model.stop()
        try FileManager.default.removeItem(at: tracks[1].url)
        XCTAssertFalse(model.play(id))
        XCTAssertThrowsError(try PodcastAudioDescriptionProject(name: "Empty", track: tracks[2]))
        XCTAssertThrowsError(try PodcastAudioDescriptionProject(name: " ", track: tracks[0]))
    }

    func testPersistenceUndoAndCorruptedStoreRecovery() throws {
        let early = PodcastDescriptionCue(title: "Early", narration: "Hello there.", start: 5, end: 10)
        let late = PodcastDescriptionCue(title: "Late", narration: "Goodbye now.", start: 50, end: 60)
        let id = try XCTUnwrap(model.add(try PodcastAudioDescriptionProject(name: "Saved", track: tracks[0])))
        XCTAssertTrue(model.edit(id) { try $0.save(early) })
        let savedState = model.state
        XCTAssertTrue(model.edit(id) { try $0.save(late) })
        model.undo()
        XCTAssertEqual(model.state, savedState)

        let reloaded = PodcastAudioDescriptionModel()
        reloaded.attach(StudyFileStore<AudioProjectState<PodcastAudioDescriptionProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)
        let encoded = try JSONEncoder().encode(try project())
        XCTAssertEqual(try JSONDecoder().decode(PodcastAudioDescriptionProject.self, from: encoded), try project())

        var damaged = try project()
        damaged.id = UUID()
        damaged.cues[0].end = 1000
        let readableObject = try JSONSerialization.jsonObject(with: encoded)
        let damagedObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(damaged))
        let mixed = try JSONSerialization.data(withJSONObject: [
            "projects": [readableObject, damagedObject],
            "selectedID": damaged.id.uuidString
        ] as [String: Any])
        try mixed.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.save(late) })
        XCTAssertEqual(try Data(contentsOf: storeURL), mixed)
        XCTAssertTrue(model.salvageUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertEqual(model.state.projects.map { $0.id }, [id])

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertTrue(model.state.projects.isEmpty)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        var attachedProject = try PodcastAudioDescriptionProject(name: "Attached", track: tracks[0])
        try attachedProject.save(early)
        let attached = try XCTUnwrap(player.podcastAudioDescriptions.add(attachedProject))
        let saved = try StudyFileStore<AudioProjectState<PodcastAudioDescriptionProject>>(
            fileURL: directory.appendingPathComponent("chapters-podcast-audio-description.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
        XCTAssertEqual(saved?.projects.first, attachedProject)
    }
}
