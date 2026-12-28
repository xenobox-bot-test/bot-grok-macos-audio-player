import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastListenerMailbagTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var tracks: [AudioTrack] = []
    private var model: PodcastListenerMailbagModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-listener-mailbag.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-listener-mailbag-\(UUID().uuidString)", isDirectory: true)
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
        model = PodcastListenerMailbagModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastListenerMailbagProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func project() throws -> PodcastListenerMailbagProject {
        try XCTUnwrap(model.state.selected)
    }

    func testPermissionSelectionAnswersAndArchive() throws {
        var value = try PodcastListenerMailbagProject(name: "Mailbag", track: tracks[0])
        let first = ListenerLetter(sender: " Mina ", subject: "Morning routine",
                                   message: "How do you start your day?", topic: "Habits",
                                   start: 10, end: 20)
        let second = ListenerLetter(sender: "Jun", subject: "Books", message: "Any recommendations?",
                                    topic: "Reading", start: 30, end: 45,
                                    anonymous: true, permission: .allowed)
        try value.save(second)
        try value.save(first)
        XCTAssertEqual(value.letters.map { $0.id }, [first.id, second.id])
        XCTAssertEqual(value.letters[0].sender, "Mina")
        XCTAssertEqual(value.recommendedLetters.map { $0.id }, [second.id])
        XCTAssertThrowsError(try value.selectForEpisode(first.id, host: "Alex"))
        XCTAssertThrowsError(try value.answer(first.id, response: "Early"))

        try value.setPermission(first.id, .allowed)
        try value.selectForEpisode(first.id, host: " Alex ")
        try value.selectForEpisode(second.id, host: "Sam")
        XCTAssertEqual(value.selectedDuration, 25)
        XCTAssertEqual(value.letters[0].assignee, "Alex")
        XCTAssertThrowsError(try value.answer(first.id, response: " "))
        try value.answer(first.id, response: "With a walk")
        XCTAssertEqual(value.letters[0].status, .answered)

        try value.configure(mode: .answered, topic: "habits")
        XCTAssertEqual(value.visibleLetters.map { $0.id }, [first.id])

        try value.setPermission(first.id, .denied)
        XCTAssertEqual(value.letters[0].status, .received)
        XCTAssertEqual(value.letters[0].response, "With a walk")
        XCTAssertTrue(value.visibleLetters.isEmpty)

        try value.configure(mode: .all, topic: "")
        try value.archive(second.id)
        XCTAssertEqual(value.visibleLetters.map { $0.id }, [first.id])
        XCTAssertThrowsError(try value.save(second))
        XCTAssertThrowsError(try value.archive(second.id))
        try value.configure(mode: .archived, topic: "Reading")
        XCTAssertEqual(value.visibleLetters.map { $0.id }, [second.id])
        try value.reopen(second.id)
        XCTAssertEqual(value.letters[1].status, .received)
        try value.remove(second.id)
        XCTAssertEqual(value.topicFilter, "")
        XCTAssertThrowsError(try value.remove(second.id))
    }

    func testCombiningLettersAndPrivateExports() throws {
        var value = try PodcastListenerMailbagProject(name: "Mailbag", track: tracks[0])
        let target = ListenerLetter(sender: "Mina", subject: "Hello, \"hosts\"",
                                    message: "First question", topic: "General",
                                    start: 5, end: 10, permission: .allowed)
        let anonymous = ListenerLetter(sender: "Secret Name", subject: "Same question",
                                       message: "Second question", topic: "general",
                                       start: 15, end: 20, anonymous: true, permission: .allowed)
        let unknown = ListenerLetter(sender: "Unknown", subject: "Private letter",
                                     message: "Private content", start: 25, end: 30)
        let other = ListenerLetter(sender: "Lee", subject: "Other", message: "Other content",
                                   topic: "Music", start: 35, end: 40, permission: .allowed)
        try value.save(target)
        try value.save(anonymous)
        try value.save(unknown)
        try value.save(other)

        let before = value
        XCTAssertThrowsError(try value.combine(target.id, into: target.id))
        XCTAssertThrowsError(try value.combine(unknown.id, into: target.id))
        XCTAssertThrowsError(try value.combine(other.id, into: target.id))
        XCTAssertEqual(value, before)

        try value.combine(anonymous.id, into: target.id)
        let combined = try XCTUnwrap(value.letters.first)
        XCTAssertEqual(combined.supporters, 2)
        XCTAssertTrue(combined.anonymous)
        XCTAssertTrue(combined.message.contains("Second question"))
        XCTAssertFalse(combined.message.contains("Secret Name"))
        XCTAssertEqual(value.letters.count, 3)
        XCTAssertEqual(value.recommendedLetters.first?.id, target.id)

        let csv = String(decoding: value.csvData(), as: UTF8.self)
        XCTAssertTrue(csv.hasPrefix("sender,subject,message,topic"))
        XCTAssertTrue(csv.contains("\"Hello, \"\"hosts\"\"\""))
        XCTAssertTrue(csv.contains("Anonymous Listener"))
        XCTAssertFalse(csv.contains("Mina"))
        XCTAssertFalse(csv.contains("Private letter"))

        var edited = combined
        edited.permission = .unknown
        edited.supporters = 99
        try value.selectForEpisode(target.id, host: "Alex")
        try value.save(edited)
        XCTAssertEqual(value.letters[0].status, .received)
        XCTAssertEqual(value.letters[0].supporters, 2)

        try value.configure(mode: .permissionNeeded, topic: "")
        XCTAssertEqual(value.visibleLetters.map { $0.id }, [target.id, unknown.id])
    }

    func testBulkImportIsAtomicAndValidatesLines() throws {
        var value = try PodcastListenerMailbagProject(name: "Mailbag", track: tracks[1])
        let count = try value.importLines("Mina\tFirst\tHello\tMusic\n\nJun\tSecond\tHi there")
        XCTAssertEqual(count, 2)
        XCTAssertEqual(value.letters.map { $0.start }, [0, 5])
        XCTAssertEqual(value.letters.map { $0.end }, [5, 10])
        XCTAssertEqual(value.letters.map { $0.topic }, ["Music", "General"])
        XCTAssertTrue(value.letters.allSatisfy { $0.permission == .unknown })

        let before = value
        XCTAssertThrowsError(try value.importLines(""))
        XCTAssertThrowsError(try value.importLines("Lee\tValid\tMessage\nInvalid line")) { error in
            XCTAssertTrue(error.localizedDescription.contains("Line 2"))
        }
        XCTAssertThrowsError(try value.importLines("\tMissing sender\tMessage"))
        XCTAssertThrowsError(try value.importLines(
            Array(repeating: "Lee\tSubject\tMessage", count: 7).joined(separator: "\n")
        ))
        XCTAssertThrowsError(try value.save(ListenerLetter(sender: "A", subject: "", message: "B")))
        XCTAssertThrowsError(try value.save(ListenerLetter(sender: "A", subject: "B", message: "C",
                                                          start: 29, end: 31)))
        XCTAssertThrowsError(try value.configure(mode: .all, topic: "Unknown"))
        XCTAssertEqual(value, before)

        var document = try JSONDecoder().decode(ListenerMailbagDocument.self, from: value.documentData())
        document.letters[0].status = .selected
        document.letters[0].assignee = "Alex"
        let invalid = try JSONEncoder().encode(document)
        XCTAssertThrowsError(try value.importDocument(invalid, replacing: true))
        XCTAssertEqual(value, before)
    }

    func testTransferReplacementAndPlayback() throws {
        let id = try XCTUnwrap(model.add(try PodcastListenerMailbagProject(name: "Transfer", track: tracks[0])))
        XCTAssertTrue(model.edit(id) {
            try $0.save(ListenerLetter(sender: "Mina", subject: "Early", message: "Hello", start: 5, end: 10, permission: .allowed))
            try $0.save(ListenerLetter(sender: "Jun", subject: "Late", message: "Goodbye", start: 50, end: 60, permission: .allowed))
        })
        let data = try project().documentData()
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: false) })
        XCTAssertEqual(try project().letters.count, 4)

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

        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().letters.count, 2)
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(try project().letters.count, 1)
        XCTAssertEqual(try project().audio.trackID, tracks[1].id)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: true) })

        var value = try project()
        try value.preparePlayback()
        let first = try XCTUnwrap(value.playbackSegments.first)
        XCTAssertEqual(try value.playbackCursor().segment, first)
        value.recordPlayback(first.end)
        let advanced = try value.advancePlayback()
        if value.playbackSegments.count > 1 {
            XCTAssertEqual(advanced, .continuePlaying)
        } else {
            XCTAssertTrue(value.timeline.finished)
        }
        XCTAssertThrowsError(try value.seekPlayback(to: -1))
        XCTAssertThrowsError(try value.seekPlayback(to: .nan))

        XCTAssertTrue(model.play(id))
        model.stop()
        try FileManager.default.removeItem(at: tracks[1].url)
        XCTAssertFalse(model.play(id))
        XCTAssertThrowsError(try PodcastListenerMailbagProject(name: "Empty", track: tracks[2]))
    }

    func testPersistenceUndoAndCorruptedStoreRecovery() throws {
        let id = try XCTUnwrap(model.add(try PodcastListenerMailbagProject(name: "Saved", track: tracks[0])))
        XCTAssertTrue(model.edit(id) { try $0.save(ListenerLetter(sender: "Mina", subject: "Early", message: "Hello", start: 5, end: 10, permission: .allowed)) })
        let savedState = model.state
        XCTAssertTrue(model.edit(id) { try $0.save(ListenerLetter(sender: "Jun", subject: "Late", message: "Goodbye", start: 50, end: 60, permission: .allowed)) })
        model.undo()
        XCTAssertEqual(model.state, savedState)

        let reloaded = PodcastListenerMailbagModel()
        reloaded.attach(StudyFileStore<AudioProjectState<PodcastListenerMailbagProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.save(ListenerLetter(sender: "Jun", subject: "Late", message: "Goodbye", start: 50, end: 60, permission: .allowed)) })
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertTrue(model.state.projects.isEmpty)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.podcastListenerMailbags.add(
            try PodcastListenerMailbagProject(name: "Attached", track: tracks[0])
        ))
        let saved = try StudyFileStore<AudioProjectState<PodcastListenerMailbagProject>>(
            fileURL: directory.appendingPathComponent("chapters-podcast-listener-mailbag.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)

        let missing = PodcastListenerMailbagModel()
        missing.attach(StudyFileStore<AudioProjectState<PodcastListenerMailbagProject>>(
            fileURL: directory.appendingPathComponent("missing.json")
        ))
        XCTAssertFalse(missing.loadFailed)
        XCTAssertTrue(missing.state.projects.isEmpty)
    }

    func testSalvageKeepsReadableProjects() throws {
        let id = try XCTUnwrap(model.add(try PodcastListenerMailbagProject(name: "Readable", track: tracks[0])))
        XCTAssertTrue(model.edit(id) { try $0.save(ListenerLetter(sender: "Mina", subject: "Early", message: "Hello", start: 5, end: 10, permission: .allowed)) })
        var damaged = try project()
        damaged.id = UUID()
        damaged.letters[0].supporters = 0
        let readableData = try JSONEncoder().encode(try project())
        let damagedData = try JSONEncoder().encode(damaged)
        let readableObject = try JSONSerialization.jsonObject(with: readableData)
        let damagedObject = try JSONSerialization.jsonObject(with: damagedData)
        let mixed = try JSONSerialization.data(withJSONObject: [
            "projects": [readableObject, damagedObject],
            "selectedID": damaged.id.uuidString
        ] as [String: Any])
        try mixed.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertTrue(model.salvageUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertEqual(model.state.projects.map { $0.id }, [id])
        XCTAssertEqual(model.state.selectedID, id)
    }
}
