import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastInterviewPrepTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var tracks: [AudioTrack] = []
    private var model: PodcastInterviewPrepModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-interview-prep.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-interview-prep-\(UUID().uuidString)", isDirectory: true)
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
        model = PodcastInterviewPrepModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastInterviewPrepProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func project() throws -> PodcastInterviewPrepProject {
        try XCTUnwrap(model.state.selected)
    }

    func testQuestionsAnswersFollowUpsAndPlanning() throws {
        var value = try PodcastInterviewPrepProject(name: "Interview", track: tracks[0])
        try value.configureGuest(guest: " Mina ", background: "Designer", offLimits: ["Family"], timeBudget: 8)
        let late = InterviewQuestion(text: "What comes next?", start: 50, end: 60,
                                     topic: "Future", priority: .optional, estimatedMinutes: 6)
        let early = InterviewQuestion(text: " How did you start? ", start: 10, end: 20,
                                      topic: "Career", priority: .essential, estimatedMinutes: 5)
        try value.save(late)
        try value.save(early)
        let follow = try value.addFollowUp(to: early.id, text: "Who helped you?", start: 25, end: 30)
        XCTAssertEqual(value.guest, "Mina")
        XCTAssertEqual(value.questions.map { $0.id }, [early.id, follow, late.id])
        XCTAssertEqual(value.question(early.id)?.text, "How did you start?")
        XCTAssertEqual(value.question(follow)?.topic, "Career")
        XCTAssertEqual(value.remainingMinutes, 13)
        XCTAssertEqual(value.suggestedQuestions.map { $0.id }, [early.id, follow, late.id])
        XCTAssertEqual(value.fittingPlan.map { $0.id }, [early.id, follow])

        try value.recordAnswer(early.id, status: .partial, answer: "Started in college", rating: 3)
        try value.recordAnswer(follow, status: .answered, answer: "A professor", rating: 5)
        try value.recordAnswer(late.id, status: .declined, answer: "", rating: 0)
        XCTAssertEqual(value.remainingMinutes, 5)
        XCTAssertEqual(value.completion, 2.0 / 3.0, accuracy: 0.000001)
        XCTAssertThrowsError(try value.addFollowUp(to: late.id, text: "Why?", start: 65, end: 70))
        XCTAssertEqual(value.topicSummaries.first(where: { $0.topic == "Career" })?.answered, 1)

        var edited = try XCTUnwrap(value.question(early.id))
        edited.notes = "Ask for details"
        edited.status = .planned
        try value.save(edited)
        XCTAssertEqual(value.question(early.id)?.status, .partial)

        try value.configure(mode: .topic, topic: "career")
        XCTAssertEqual(value.visibleQuestions.count, 2)
        try value.configure(mode: .followUps)
        XCTAssertEqual(value.visibleQuestions.map { $0.id }, [follow])
        try value.configure(mode: .topic, topic: "Career")
        try value.remove(early.id)
        XCTAssertEqual(value.questions.map { $0.id }, [late.id])
        XCTAssertEqual(value.mode, .all)

        try value.reopen(late.id)
        XCTAssertEqual(value.question(late.id)?.status, .planned)
    }

    func testValidationAndOffRecordHandling() throws {
        var value = try PodcastInterviewPrepProject(name: "Interview", track: tracks[0])
        let first = InterviewQuestion(text: "Public question", start: 10, end: 30)
        let secret = InterviewQuestion(text: "Secret question", start: 15, end: 20)
        try value.save(first)
        try value.save(secret)
        try value.save(InterviewQuestion(text: "Short", start: 0.2, end: 0.3))
        let child = try value.addFollowUp(to: secret.id, text: "Secret follow-up", start: 35, end: 40)
        try value.setOffRecord(secret.id, true)
        XCTAssertEqual(value.question(child)?.offRecord, true)
        XCTAssertEqual(value.playbackSegments.map { $0.start }, [0.2, 10, 20])
        XCTAssertEqual(value.playbackSegments.map { $0.end }, [0.3, 15, 30])
        XCTAssertNil(value.playbackStart(for: secret.id))
        XCTAssertThrowsError(try value.select(secret.id))
        XCTAssertThrowsError(try value.setOffRecord(child, false))
        let csv = String(decoding: value.csvData(), as: UTF8.self)
        XCTAssertFalse(csv.contains("Secret"))

        let before = value
        XCTAssertThrowsError(try value.save(InterviewQuestion(text: "", start: 1, end: 2)))
        XCTAssertThrowsError(try value.save(InterviewQuestion(text: "Short", start: 1, end: 1.05)))
        XCTAssertThrowsError(try value.save(InterviewQuestion(text: "Outside", start: 99, end: 101)))
        XCTAssertThrowsError(try value.save(InterviewQuestion(text: "Missing", start: 50, end: 60,
                                                             parentID: UUID())))
        XCTAssertThrowsError(try value.save(InterviewQuestion(text: "Earlier", start: 5, end: 8,
                                                             parentID: first.id)))
        XCTAssertThrowsError(try value.save(InterviewQuestion(text: "Long", start: 50, end: 60,
                                                             estimatedMinutes: 0)))
        XCTAssertThrowsError(try value.recordAnswer(first.id, status: .answered, answer: "", rating: 3))
        XCTAssertThrowsError(try value.recordAnswer(first.id, status: .answered, answer: "Yes", rating: 6))
        XCTAssertThrowsError(try value.configureGuest(guest: "Mina", background: "",
                                                     offLimits: ["general"], timeBudget: 30))
        XCTAssertThrowsError(try value.configure(mode: .topic, topic: "Unknown"))
        XCTAssertEqual(value, before)

        try value.setOffRecord(secret.id, false)
        XCTAssertEqual(value.question(child)?.offRecord, false)
        XCTAssertThrowsError(try PodcastInterviewPrepProject(name: "Empty", track: tracks[2]))
    }

    func testPlaybackCursorAdvanceAndSeek() throws {
        let id = try XCTUnwrap(model.add(try PodcastInterviewPrepProject(name: "Interview", track: tracks[0])))
        XCTAssertFalse(model.play(id))
        let late = InterviewQuestion(text: "Late", start: 50, end: 60)
        let early = InterviewQuestion(text: "Early", start: 10, end: 20)
        let overlap = InterviewQuestion(text: "Overlap", start: 18, end: 25)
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
        XCTAssertEqual(try value.advancePlayback(), .stop("Finished listening to the interview questions"))
        XCTAssertTrue(value.timeline.finished)
        try value.preparePlayback()
        XCTAssertEqual(value.position, 10)

        try value.seekPlayback(to: 30)
        XCTAssertEqual(value.position, 50)
        XCTAssertThrowsError(try value.seekPlayback(to: 70))
        XCTAssertThrowsError(try value.seekPlayback(to: -1))
        try value.seekPlayback(to: 15)
        try value.save(InterviewQuestion(text: "Middle", start: 35, end: 40))
        XCTAssertEqual(value.position, 15)

        XCTAssertTrue(model.edit(id, undo: false) { try $0.select(late.id) })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 50, accuracy: 0.001)
        model.stop()
    }

    func testTransferAndAudioReplacement() throws {
        let id = try XCTUnwrap(model.add(try PodcastInterviewPrepProject(name: "Interview", track: tracks[0])))
        let early = InterviewQuestion(text: "Hello, \"Mina\"?", start: 5, end: 10)
        let late = InterviewQuestion(text: "Closing?", start: 50, end: 60, parentID: early.id)
        XCTAssertTrue(model.edit(id) {
            try $0.save(early)
            try $0.save(late)
            try $0.configureGuest(guest: "Mina", background: "", offLimits: ["Family"], timeBudget: 30)
        })
        let data = try project().documentData()
        let csv = String(decoding: try project().csvData(), as: UTF8.self)
        XCTAssertTrue(csv.hasPrefix("question,start_seconds,end_seconds,topic"))
        XCTAssertTrue(csv.contains("\"Hello, \"\"Mina\"\"?\""))

        var document = try JSONDecoder().decode(InterviewDocument.self, from: data)
        document.questions.reverse()
        let reversed = try JSONEncoder().encode(document)
        XCTAssertTrue(model.edit(id) { try $0.importDocument(reversed, replacing: false) })
        let imported = try project().questions
        XCTAssertEqual(imported.map { $0.start }, [5, 5, 50, 50])
        XCTAssertEqual(Set(imported.map { $0.id }).count, 4)
        XCTAssertEqual(imported[3].parentID, imported[1].id)

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        document.version = 2
        let unsupported = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        document.version = 1
        document.questions[0].parentID = UUID()
        let missing = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(missing, replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: false) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[2], removeOutOfRange: true) })
        XCTAssertEqual(model.state, before)

        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().questions.count, 2)
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(try project().questions.map { $0.text }, ["Hello, \"Mina\"?"])
        XCTAssertEqual(try project().audio.trackID, tracks[1].id)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: true) })
        try FileManager.default.removeItem(at: tracks[1].url)
        XCTAssertFalse(model.play(id))
    }

    func testPersistenceAndCorruptedStoreRecovery() throws {
        let id = try XCTUnwrap(model.add(try PodcastInterviewPrepProject(name: "Interview", track: tracks[0])))
        let question = InterviewQuestion(text: "Opening question", start: 10, end: 30)
        XCTAssertTrue(model.edit(id) {
            try $0.save(question)
            try $0.recordAnswer(question.id, status: .answered, answer: "An answer", rating: 4)
        })
        let reloaded = PodcastInterviewPrepModel()
        reloaded.attach(StudyFileStore<AudioProjectState<PodcastInterviewPrepProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.reopen(question.id) })
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertTrue(model.state.projects.isEmpty)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.podcastInterviewPreps.add(
            try PodcastInterviewPrepProject(name: "Attached", track: tracks[0])
        ))
        let saved = try StudyFileStore<AudioProjectState<PodcastInterviewPrepProject>>(
            fileURL: directory.appendingPathComponent("chapters-podcast-interview-prep.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
    }
}
