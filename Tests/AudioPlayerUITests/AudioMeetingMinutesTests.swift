import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class AudioMeetingMinutesTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: AudioMeetingMinutesModel!

    private var storeURL: URL { directory.appendingPathComponent("audio-meeting.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("audio-meeting-\(UUID().uuidString)", isDirectory: true)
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
        model = AudioMeetingMinutesModel()
        model.attach(StudyFileStore<AudioProjectState<AudioMeetingProject>>(fileURL: storeURL))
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
        try XCTUnwrap(model.add(try AudioMeetingProject(name: "Meeting", track: tracks[0])))
    }

    private func project() throws -> AudioMeetingProject {
        try XCTUnwrap(model.state.selected)
    }

    private var meetingDate: Date { Date(timeIntervalSince1970: 1_700_000_000) }

    func testAttendeesDecisionsAndFollowUps() throws {
        let date = meetingDate
        let id = try XCTUnwrap(model.add(try AudioMeetingProject(name: "Weekly", track: tracks[0], meetingDate: date)))
        let item = MeetingAgendaItem(title: "Launch", start: 10, end: 30, presenter: "Mina",
                                     discussion: "Review the schedule", decision: "Ship on Friday", status: .discussed)
        let task = MeetingFollowUp(agendaID: item.id, title: "Send notes", owner: "Mina",
                                   dueDate: date.addingTimeInterval(86400))
        XCTAssertTrue(model.edit(id) {
            try $0.addAttendee(" Mina ")
            try $0.addAttendee("Jun")
            try $0.save(item)
            try $0.saveFollowUp(task)
        })
        let later = date.addingTimeInterval(2 * 86400)
        XCTAssertEqual(try project().workload(at: later).first?.overdue, 1)
        XCTAssertFalse(model.edit(id) { try $0.addAttendee("mina") })

        XCTAssertTrue(model.edit(id) { try $0.renameAttendee("Mina", to: "Mina Kim") })
        XCTAssertEqual(try project().agenda[0].presenter, "Mina Kim")
        XCTAssertEqual(try project().followUps[0].owner, "Mina Kim")

        var moved = 0
        XCTAssertTrue(model.edit(id) {
            moved = try $0.rescheduleOverdue(to: date.addingTimeInterval(5 * 86400), now: later)
        })
        XCTAssertEqual(moved, 1)
        XCTAssertEqual(try project().workload(at: later).first?.overdue, 0)

        XCTAssertTrue(model.edit(id) { try $0.removeAttendee("Mina Kim", reassignTo: "Jun") })
        XCTAssertEqual(try project().attendees, ["Jun"])
        XCTAssertEqual(try project().followUps[0].owner, "Jun")
        XCTAssertTrue(model.edit(id) { try $0.setFollowUp(task.id, done: true) })
        XCTAssertEqual(try project().workload(at: later).first?.done, 1)

        XCTAssertTrue(model.edit(id) { try $0.remove(item.id) })
        XCTAssertTrue(try project().agenda.isEmpty)
        XCTAssertTrue(try project().followUps.isEmpty)
        model.undo()
        XCTAssertEqual(try project().followUps.count, 1)
    }

    func testPlaybackFiltersAndMissingAudio() throws {
        let id = try create()
        let decided = MeetingAgendaItem(title: "Decided", start: 10, end: 20, decision: "Approved", status: .discussed)
        let deferred = MeetingAgendaItem(title: "Deferred", start: 40, end: 50, status: .deferred)
        let pending = MeetingAgendaItem(title: "Pending", start: 70, end: 80)
        let task = MeetingFollowUp(agendaID: decided.id, title: "Publish summary")
        XCTAssertTrue(model.edit(id) {
            try $0.save(pending)
            try $0.save(decided)
            try $0.save(deferred)
            try $0.saveFollowUp(task)
            try $0.setMode(.unresolved)
        })
        XCTAssertEqual(try project().playbackSegments.map(\.start), [40, 70])
        XCTAssertFalse(model.edit(id) { try $0.select(decided.id) })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 40, accuracy: 0.001)
        engine.currentTime = 50
        model.check()
        XCTAssertEqual(player.currentTime, 70, accuracy: 0.001)
        engine.currentTime = 80
        model.check()
        XCTAssertFalse(model.isActive)

        XCTAssertTrue(model.edit(id) { try $0.setMode(.openActions) })
        XCTAssertEqual(try project().playbackSegments.map(\.start), [10])
        XCTAssertTrue(model.edit(id) { try $0.setFollowUp(task.id, done: true) })
        XCTAssertFalse(model.play(id))
        XCTAssertTrue(model.edit(id) { try $0.setMode(.entireRecording) })
        try FileManager.default.removeItem(at: tracks[0].url)
        XCTAssertFalse(model.play(id))
    }

    func testInvalidInputAndReplacement() throws {
        let date = meetingDate
        let id = try XCTUnwrap(model.add(try AudioMeetingProject(name: "Meeting", track: tracks[0], meetingDate: date)))
        let early = MeetingAgendaItem(title: "Early", start: 0, end: 10)
        let late = MeetingAgendaItem(title: "Late", start: 50, end: 60)
        XCTAssertTrue(model.edit(id) {
            try $0.save(early)
            try $0.save(late)
            try $0.saveFollowUp(MeetingFollowUp(agendaID: late.id, title: "Later task"))
        })
        let before = model.state
        let invalid = [
            MeetingAgendaItem(title: "", start: 0, end: 5),
            MeetingAgendaItem(title: "Outside", start: 90, end: 110),
            MeetingAgendaItem(title: "Unknown", start: 0, end: 5, presenter: "Nobody"),
            MeetingAgendaItem(title: "Premature", start: 0, end: 5, decision: "Yes", status: .pending)
        ]
        for item in invalid {
            XCTAssertFalse(model.edit(id) { try $0.save(item) })
            XCTAssertEqual(model.state, before)
        }
        XCTAssertFalse(model.edit(id) { try $0.addAttendee("  ") })
        XCTAssertFalse(model.edit(id) {
            try $0.saveFollowUp(MeetingFollowUp(agendaID: UUID(), title: "Orphan"))
        })
        XCTAssertFalse(model.edit(id) {
            try $0.saveFollowUp(MeetingFollowUp(agendaID: early.id, title: "Too early",
                                                dueDate: date.addingTimeInterval(-1)))
        })
        XCTAssertFalse(model.edit(id) { try $0.removeFollowUp(UUID()) })
        let shorter = tracks[1]
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: shorter, removeOutOfRange: false) })
        XCTAssertEqual(model.state, before)
        XCTAssertThrowsError(try AudioMeetingProject(name: " ", track: tracks[0]))
        XCTAssertThrowsError(try AudioMeetingProject(name: "Empty", track: tracks[2]))
        XCTAssertThrowsError(try audioProjectTrack(player, nil))

        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: shorter, removeOutOfRange: true) })
        XCTAssertEqual(try project().agenda.map(\.id), [early.id])
        XCTAssertTrue(try project().followUps.isEmpty)
    }

    func testTransferPersistenceAndCorruptStorage() throws {
        let date = meetingDate
        let id = try XCTUnwrap(model.add(try AudioMeetingProject(name: "Meeting", track: tracks[0], meetingDate: date)))
        let item = MeetingAgendaItem(title: "Budget, review", start: 5, end: 15, presenter: "Mina",
                                     decision: "Keep budget", status: .discussed)
        XCTAssertTrue(model.edit(id) {
            try $0.addAttendee("Mina")
            try $0.save(item)
            try $0.saveFollowUp(MeetingFollowUp(agendaID: item.id, title: "Email team", owner: "Mina"))
        })
        let data = try project().documentData()
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: false) })
        let merged = try project()
        XCTAssertEqual(merged.attendees, ["Mina"])
        XCTAssertEqual(merged.agenda.count, 2)
        XCTAssertEqual(Set(merged.agenda.map(\.id)).count, 2)
        XCTAssertEqual(Set(merged.followUps.map(\.agendaID)), Set(merged.agenda.map(\.id)))

        XCTAssertTrue(String(decoding: merged.csvData(), as: UTF8.self).contains("\"Budget, review\""))
        let minutes = String(decoding: try merged.minutesData(), as: UTF8.self)
        XCTAssertTrue(minutes.contains("Decision: Keep budget"))
        XCTAssertTrue(minutes.contains("- [ ] Email team - Mina"))

        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().agenda.count, 1)

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data(), replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("damaged".utf8), replacing: true) })
        var document = try JSONDecoder().decode(AudioMeetingDocument.self, from: data)
        document.followUps[0].agendaID = UUID()
        let brokenReference = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(brokenReference, replacing: true) })
        document.version = 99
        let unsupported = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        XCTAssertEqual(model.state, before)

        let reloaded = AudioMeetingMinutesModel()
        reloaded.attach(StudyFileStore<AudioProjectState<AudioMeetingProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.addAttendee("Jun") })
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
    }
}
