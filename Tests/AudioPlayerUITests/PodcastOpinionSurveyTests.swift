import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastOpinionSurveyTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: PodcastOpinionSurveyModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-opinion-survey.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-opinion-survey-\(UUID().uuidString)", isDirectory: true)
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
        model = PodcastOpinionSurveyModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastOpinionSurveyProject>>(fileURL: storeURL))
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
        try XCTUnwrap(model.add(try PodcastOpinionSurveyProject(name: "Survey", track: tracks[0])))
    }

    private func project() throws -> PodcastOpinionSurveyProject {
        try XCTUnwrap(model.state.selected)
    }

    func testResponsesChangesAndPlayback() throws {
        let id = try create()
        let first = SurveyQuestion(prompt: "Was the proposal convincing?", start: 10, end: 30)
        let second = SurveyQuestion(prompt: "Should the city adopt it?", start: 50, end: 70)
        var alex = UUID()
        var sam = UUID()
        XCTAssertTrue(model.edit(id) {
            try $0.save(first)
            try $0.save(second)
            alex = try $0.addParticipant("Alex")
            sam = try $0.addParticipant("Sam")
        })
        let a = alex
        let b = sam
        XCTAssertTrue(model.edit(id) {
            try $0.answer(question: first.id, participant: a, phase: .before, option: first.options[0].id)
            try $0.answer(question: first.id, participant: a, phase: .after, option: first.options[1].id, comment: " New evidence ")
            try $0.answer(question: first.id, participant: b, phase: .before, option: first.options[0].id)
            try $0.answer(question: first.id, participant: b, phase: .after, option: first.options[0].id)
        })
        let result = try project().result(for: first.id)
        XCTAssertEqual(result.paired, 2)
        XCTAssertEqual(result.changed, 1)
        XCTAssertTrue(result.isDisagreement)
        XCTAssertEqual(result.beforeCounts[first.options[0].id], 2)
        XCTAssertEqual(result.fraction(first.options[1].id, phase: .after), 0.5, accuracy: 0.001)
        XCTAssertEqual(try project().completionFraction, 0.5, accuracy: 0.001)
        XCTAssertEqual(try project().response(question: first.id, participant: a, phase: .after)?.comment, "New evidence")

        XCTAssertTrue(model.edit(id) { try $0.setMode(.changedOpinions) })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
        engine.currentTime = 30
        model.check()
        XCTAssertFalse(model.isActive)

        XCTAssertTrue(model.edit(id) { try $0.setMode(.unanswered) })
        XCTAssertEqual(try project().playbackSegments.map(\.start), [50])
        XCTAssertFalse(model.edit(id) { try $0.selectQuestion(first.id) })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 50, accuracy: 0.001)

        XCTAssertTrue(model.edit(id) {
            try $0.removeResponse(question: first.id, participant: a, phase: .before)
        })
        XCTAssertEqual(try project().completedResponses(for: a), 0)
        XCTAssertFalse(try project().result(for: first.id).isDisagreement)
        model.undo()
        XCTAssertEqual(try project().completedResponses(for: a), 2)
    }

    func testClosingParticipantsAndClearingResponses() throws {
        let id = try create()
        XCTAssertFalse(model.edit(id) { try $0.setClosed(true) })
        let question = SurveyQuestion(prompt: "What next?", start: 0, end: 20)
        var participant = UUID()
        XCTAssertTrue(model.edit(id) {
            try $0.save(question)
            participant = try $0.addParticipant("Alex")
        })
        let person = participant
        XCTAssertTrue(model.edit(id) {
            try $0.answer(question: question.id, participant: person, phase: .before, option: question.options[0].id)
            try $0.answer(question: question.id, participant: person, phase: .before, option: question.options[1].id)
        })
        XCTAssertEqual(try project().responses.count, 1)
        var edited = question
        edited.prompt = "What should happen next?"
        let changed = edited
        XCTAssertFalse(model.edit(id) { try $0.save(changed) })

        XCTAssertTrue(model.edit(id) { try $0.setClosed(true) })
        XCTAssertFalse(model.edit(id) { try $0.addParticipant("Sam") })
        XCTAssertFalse(model.edit(id) { try $0.removeQuestion(question.id) })
        let data = try project().documentData()
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertTrue(model.edit(id) { try $0.setClosed(false) })
        XCTAssertTrue(model.edit(id) {
            try $0.clearResponses(for: question.id)
            try $0.save(changed)
            try $0.renameParticipant(person, to: "Alexandra")
        })
        XCTAssertEqual(try project().questions[0].prompt, changed.prompt)
        XCTAssertEqual(try project().selectedParticipant?.name, "Alexandra")

        XCTAssertTrue(model.edit(id) {
            try $0.answer(question: question.id, participant: person, phase: .before, option: question.options[0].id)
            try $0.removeParticipant(person)
        })
        XCTAssertNil(try project().selectedParticipantID)
        XCTAssertTrue(try project().responses.isEmpty)
    }

    func testInvalidInputAndReplacement() throws {
        let id = try create()
        let question = SurveyQuestion(prompt: "Early question", start: 0, end: 20)
        let late = SurveyQuestion(prompt: "Late question", start: 40, end: 80)
        var participant = UUID()
        XCTAssertTrue(model.edit(id) {
            try $0.save(question)
            try $0.save(late)
            participant = try $0.addParticipant("Alex")
        })
        let person = participant
        XCTAssertTrue(model.edit(id) {
            try $0.answer(question: late.id, participant: person, phase: .before, option: late.options[0].id)
        })
        let before = model.state
        let invalid = [
            SurveyQuestion(prompt: " ", start: 0, end: 5),
            SurveyQuestion(prompt: "Outside", start: 90, end: 101),
            SurveyQuestion(prompt: "Infinite", start: 0, end: .infinity),
            SurveyQuestion(prompt: "One option", start: 0, end: 5, options: [SurveyOption(title: "Only")]),
            SurveyQuestion(prompt: "Duplicates", start: 0, end: 5,
                           options: [SurveyOption(title: "Yes"), SurveyOption(title: "yes")]),
            SurveyQuestion(prompt: "Empty option", start: 0, end: 5,
                           options: [SurveyOption(title: "Yes"), SurveyOption(title: " ")])
        ]
        for value in invalid {
            XCTAssertFalse(model.edit(id) { try $0.save(value) })
            XCTAssertEqual(model.state, before)
        }
        XCTAssertFalse(model.edit(id) { try $0.addParticipant("alex") })
        XCTAssertFalse(model.edit(id) { try $0.addParticipant("") })
        XCTAssertFalse(model.edit(id) {
            try $0.answer(question: question.id, participant: nil, phase: .before, option: question.options[0].id)
        })
        XCTAssertFalse(model.edit(id) {
            try $0.answer(question: question.id, participant: person, phase: .after, option: question.options[0].id)
        })
        XCTAssertFalse(model.edit(id) {
            try $0.answer(question: question.id, participant: person, phase: .before, option: late.options[0].id)
        })
        let shorter = tracks[1]
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: shorter, removeOutOfRange: false) })
        XCTAssertEqual(model.state, before)
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: shorter, removeOutOfRange: true) })
        XCTAssertEqual(try project().questions.map(\.id), [question.id])
        XCTAssertTrue(try project().responses.isEmpty)

        XCTAssertThrowsError(try PodcastOpinionSurveyProject(name: "", track: tracks[0]))
        XCTAssertThrowsError(try PodcastOpinionSurveyProject(name: "Empty", track: tracks[2]))
        XCTAssertThrowsError(try audioProjectTrack(player, nil))
        try FileManager.default.removeItem(at: shorter.url)
        XCTAssertFalse(model.play(id))
    }

    func testTransferPersistenceAndCorruptStorage() throws {
        let id = try create()
        let question = SurveyQuestion(prompt: "Agree, or disagree?", start: 10, end: 30)
        var participant = UUID()
        XCTAssertTrue(model.edit(id) {
            try $0.save(question)
            participant = try $0.addParticipant("Private Participant")
        })
        let person = participant
        XCTAssertTrue(model.edit(id) {
            try $0.answer(question: question.id, participant: person, phase: .before, option: question.options[0].id)
        })
        let data = try project().documentData()
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: false) })
        XCTAssertEqual(try project().questions.count, 2)
        XCTAssertEqual(try project().participants.count, 1)
        XCTAssertEqual(try project().responses.count, 2)
        XCTAssertEqual(Set(try project().questions.map(\.id)).count, 2)

        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().questions.count, 1)
        XCTAssertEqual(try project().responses.count, 1)
        XCTAssertNotEqual(try project().questions[0].id, question.id)
        XCTAssertTrue(String(decoding: try project().csvData(), as: UTF8.self).contains("\"Agree, or disagree?\""))
        let report = String(decoding: try project().reportData(), as: UTF8.self)
        XCTAssertTrue(report.contains("Agree, or disagree?"))
        XCTAssertFalse(report.contains("Private Participant"))

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("damaged".utf8), replacing: true) })
        var document = try JSONDecoder().decode(PodcastSurveyDocument.self, from: data)
        document.responses[0].optionID = UUID()
        let orphaned = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(orphaned, replacing: true) })
        document.version = 2
        let unsupported = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        XCTAssertEqual(model.state, before)

        let reloaded = PodcastOpinionSurveyModel()
        reloaded.attach(StudyFileStore<AudioProjectState<PodcastOpinionSurveyProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.play(id))
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
    }
}
