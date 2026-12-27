import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class AudioCourseTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: AudioCourseModel!

    private var storeURL: URL { directory.appendingPathComponent("courses.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("audio-courses-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        tracks = (0..<3).map { index in
            AudioTrack(url: directory.appendingPathComponent("\(index).mp3"),
                       title: "Episode \(index + 1)", duration: 10)
        }
        for track in tracks { try Data([1, 2, 3]).write(to: track.url) }
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: tracks,
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: engine)
        )
        player.chapterPlaylists.automaticMonitoring = false
        model = AudioCourseModel()
        model.attach(StudyFileStore<AudioCourseState>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func create(sequential: Bool = true) throws -> UUID {
        let id = try XCTUnwrap(model.create(name: "Foundations"))
        XCTAssertTrue(model.addLessons(tracks.map(\.id), to: id, sequential: sequential))
        return id
    }

    private func course() throws -> AudioCourse {
        try XCTUnwrap(model.state.selected)
    }

    private func question() -> AudioCourseQuestion {
        AudioCourseQuestion(prompt: "What is two plus two?", choices: ["Three", "Four"],
                            correctIndex: 1, explanation: "Add the two numbers")
    }

    private func listenToEnd(_ lessonID: UUID, in id: UUID) {
        XCTAssertTrue(model.play(lessonID, in: id, restart: true))
        for second in 1...10 {
            engine.currentTime = Double(second)
            model.check()
        }
    }

    func testPrerequisitesCyclesAndOptionalLessons() throws {
        let id = try create()
        var value = try course()
        let ids = value.lessons.map(\.id)
        XCTAssertEqual(value.status(of: ids[0]), .available)
        XCTAssertEqual(value.status(of: ids[1]), .locked)
        XCTAssertFalse(model.play(ids[1], in: id))

        var first = value.lessons[0]
        first.prerequisites = [ids[2]]
        XCTAssertThrowsError(try value.saveLesson(first))
        first.prerequisites = [first.id]
        XCTAssertThrowsError(try first.validate())

        value = try course()
        for i in value.lessons.indices {
            value.lessons[i].requiredListeningPercent = 0
        }
        try value.finishListening(ids[0])
        XCTAssertEqual(value.status(of: ids[1]), .available)
        value.lessons[1].optional = true
        value.lessons[2].optional = true
        XCTAssertTrue(value.isFinished)
        XCTAssertNoThrow(try value.validate())

        try value.removeLesson(ids[0])
        XCTAssertEqual(value.lessons.count, 2)
        XCTAssertTrue(value.lessons[0].prerequisites.isEmpty)
        XCTAssertNoThrow(try value.validate())
    }

    func testListeningCoverageDoesNotCountSeekingOrRepeats() throws {
        let id = try create()
        let lesson = try course().lessons[0]
        XCTAssertTrue(model.play(lesson.id, in: id))
        engine.currentTime = 1
        model.check()
        XCTAssertTrue(model.seek(lesson.id, in: id, to: 8))
        engine.currentTime = 9
        model.check()
        engine.currentTime = 10
        model.check()
        XCTAssertFalse(model.isActive)
        var value = try course()
        XCTAssertEqual(value.progress(for: lesson.id)?.listenedDuration ?? -1, 3, accuracy: 0.001)
        XCTAssertFalse(value.progress(for: lesson.id)?.completed ?? true)
        XCTAssertFalse(model.finishListening(lesson.id, in: id))

        try value.updatePlayback(lesson.id, from: 0, to: 1)
        XCTAssertEqual(value.progress(for: lesson.id)?.listenedDuration ?? -1, 3, accuracy: 0.001)
        try value.updatePlayback(lesson.id, from: 1, to: 8)
        XCTAssertEqual(value.progress(for: lesson.id)?.listenedDuration ?? -1, 10, accuracy: 0.001)
        XCTAssertEqual(value.progress(for: lesson.id)?.listened.count, 1)
        XCTAssertFalse(model.seek(lesson.id, in: id, to: 10))
        XCTAssertFalse(model.seek(lesson.id, in: id, to: .nan))

        listenToEnd(lesson.id, in: id)
        value = try course()
        XCTAssertEqual(value.status(of: lesson.id), .completed)
        XCTAssertEqual(value.nextLesson?.id, value.lessons[1].id)
    }

    func testQuizScoringResetAndEditing() throws {
        let id = try create()
        var lesson = try course().lessons[0]
        lesson.questions = [question()]
        XCTAssertTrue(model.saveLesson(lesson, in: id))
        XCTAssertFalse(model.submit(lesson.id, in: id, answers: [1]))
        listenToEnd(lesson.id, in: id)
        XCTAssertEqual(try course().status(of: lesson.id), .awaitingQuiz)
        XCTAssertFalse(model.submit(lesson.id, in: id, answers: []))
        XCTAssertFalse(model.submit(lesson.id, in: id, answers: [-1]))
        XCTAssertTrue(model.submit(lesson.id, in: id, answers: [0]))
        XCTAssertEqual(try course().status(of: lesson.id), .awaitingQuiz)
        XCTAssertTrue(model.submit(lesson.id, in: id, answers: [1]))
        XCTAssertEqual(try course().status(of: lesson.id), .completed)

        let second = try course().lessons[1]
        listenToEnd(second.id, in: id)
        XCTAssertEqual(try course().status(of: second.id), .completed)

        XCTAssertTrue(model.edit(id) { $0.progress[0].notes = "Keep this note" })
        lesson.title = "Renamed"
        XCTAssertTrue(model.saveLesson(lesson, in: id))
        XCTAssertEqual(try course().status(of: lesson.id), .completed)

        lesson.passingPercent = 100
        XCTAssertTrue(model.saveLesson(lesson, in: id))
        XCTAssertEqual(try course().status(of: lesson.id), .available)
        XCTAssertEqual(try course().status(of: second.id), .locked)
        XCTAssertEqual(try course().progress(for: lesson.id)?.notes, "Keep this note")

        var invalid = question()
        invalid.choices = ["Same", " same "]
        XCTAssertThrowsError(try invalid.validate())
        invalid.choices = ["Only one"]
        XCTAssertThrowsError(try invalid.validate())
    }

    func testQuizHistoryLimitPreservesCompletion() throws {
        _ = try create(sequential: false)
        var value = try course()
        var lesson = value.lessons[0]
        lesson.requiredListeningPercent = 0
        lesson.questions = [question()]
        try value.saveLesson(lesson)
        try value.submit(lesson.id, answers: [1])
        for _ in 0..<60 {
            try value.submit(lesson.id, answers: [0])
        }
        XCTAssertEqual(value.progress(for: lesson.id)?.attempts.count, 50)
        XCTAssertEqual(value.status(of: lesson.id), .completed)
        XCTAssertNoThrow(try value.validate())
    }

    func testPersistenceMissingAudioAndMutualExclusion() throws {
        let id = try create()
        let lesson = try course().lessons[0]
        XCTAssertTrue(model.play(lesson.id, in: id))
        engine.currentTime = 2
        model.check()
        model.stop()

        let restored = AudioCourseModel()
        restored.attach(StudyFileStore<AudioCourseState>(fileURL: storeURL))
        restored.connect(player: player)
        XCTAssertEqual(restored.state, model.state)
        XCTAssertFalse(restored.isActive)

        try FileManager.default.removeItem(at: tracks[0].url)
        XCTAssertNotNil(model.unavailableReason(lesson))
        XCTAssertFalse(model.play(lesson.id, in: id))
        try Data([1, 2, 3]).write(to: tracks[0].url)
        XCTAssertTrue(model.play(lesson.id, in: id))
        XCTAssertEqual(player.currentTime, 2, accuracy: 0.001)

        let books = player.chapterPlaylists.audiobooks
        books.connect(player: player)
        let book = try XCTUnwrap(books.create(name: "Book", trackIDs: [tracks[1].id]))
        XCTAssertTrue(books.play(book))
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(model.play(lesson.id, in: id))
        XCTAssertFalse(books.isActive)
        XCTAssertTrue(player.playFromLibrary(trackID: tracks[2].id))
        XCTAssertFalse(model.isActive)
    }

    func testImportExportAndRecovery() throws {
        let id = try create()
        let lesson = try course().lessons[0]
        listenToEnd(lesson.id, in: id)
        let output = directory.appendingPathComponent("course.json")
        XCTAssertTrue(model.export(id, to: output, template: true))
        XCTAssertFalse(model.export(id, to: storeURL, template: false))
        let imported = try XCTUnwrap(model.importCourse(from: output))
        XCTAssertNotEqual(imported, id)
        XCTAssertEqual(try course().completedCount, 0)
        XCTAssertEqual(try course().lessons.count, 3)

        let invalid = directory.appendingPathComponent("invalid.json")
        try Data("invalid".utf8).write(to: invalid)
        XCTAssertNil(model.importCourse(from: invalid))
        XCTAssertEqual(model.state.courses.count, 2)

        XCTAssertTrue(model.delete(imported))
        model.undo()
        XCTAssertEqual(model.state.courses.count, 2)

        let corrupt = Data("broken".utf8)
        try corrupt.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertNil(model.create(name: "Blocked"))
        XCTAssertEqual(try Data(contentsOf: storeURL), corrupt)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathExtension("corrupt")), corrupt)

        let blocker = directory.appendingPathComponent("blocker")
        try Data([1]).write(to: blocker)
        let failing = AudioCourseModel()
        failing.attach(StudyFileStore<AudioCourseState>(fileURL: blocker.appendingPathComponent("data.json")))
        XCTAssertNil(failing.create(name: "Cannot Save"))
        XCTAssertTrue(failing.state.courses.isEmpty)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = player.chapterPlaylists.audioCourses
        attached.connect(player: player)
        let attachedID = try XCTUnwrap(attached.create(name: "Attached"))
        let saved = try StudyFileStore<AudioCourseState>(
            fileURL: directory.appendingPathComponent("chapters-audio-courses.json")
        ).load()
        XCTAssertEqual(saved?.courses.first?.id, attachedID)
    }

    func testInvalidCreationAndReordering() throws {
        XCTAssertNil(model.create(name: " "))
        let id = try create()
        XCTAssertFalse(model.addLessons([], to: id))
        XCTAssertFalse(model.addLessons([UUID()], to: id))
        var value = try course()
        let first = value.lessons[0].id
        try value.moveLesson(first, by: 1)
        XCTAssertEqual(value.lessons[1].id, first)
        XCTAssertThrowsError(try value.moveLesson(value.lessons[0].id, by: -1))
        value.progress.removeLast()
        XCTAssertThrowsError(try value.validate())
    }
}
