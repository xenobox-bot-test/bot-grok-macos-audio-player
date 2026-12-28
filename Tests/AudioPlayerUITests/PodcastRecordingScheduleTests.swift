import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastRecordingScheduleTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var tracks: [AudioTrack] = []
    private var model: PodcastRecordingScheduleModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-recording-schedule.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-recording-schedule-\(UUID().uuidString)", isDirectory: true)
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
        model = PodcastRecordingScheduleModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastRecordingScheduleProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func project() throws -> PodcastRecordingScheduleProject {
        try XCTUnwrap(model.state.selected)
    }

    private func time(_ hours: Double) -> Date {
        Date(timeIntervalSince1970: 1_800_000_000 + hours * 3600)
    }

    private func sample() throws -> PodcastRecordingScheduleProject {
        var value = try PodcastRecordingScheduleProject(name: "Recording", track: tracks[0])
        try value.saveParticipant(PodcastRecordingParticipant(
            name: "Mina", required: true, timeZoneID: "UTC",
            availability: [PodcastAvailabilityWindow(start: time(0), end: time(6))]
        ))
        try value.saveParticipant(PodcastRecordingParticipant(
            name: "Leo", required: true, timeZoneID: "Asia/Seoul",
            availability: [PodcastAvailabilityWindow(start: time(1), end: time(5))]
        ))
        try value.saveParticipant(PodcastRecordingParticipant(
            name: "Ari", required: false, timeZoneID: "America/New_York",
            availability: [PodcastAvailabilityWindow(start: time(3), end: time(5))]
        ))
        try value.saveSession(PodcastRecordingSession(
            title: "Interview", start: time(1), end: time(2), location: "Studio A, room 2",
            audioStart: 10, audioEnd: 30
        ))
        try value.saveSession(PodcastRecordingSession(
            title: "Closing", start: time(4), end: time(5),
            audioStart: 50, audioEnd: 60
        ))
        return value
    }

    func testCommonWindowsAndSuggestedSlots() throws {
        var value = try sample()
        let common = value.commonWindows()
        XCTAssertEqual(common.count, 1)
        XCTAssertEqual(common[0].start, time(2.25))
        XCTAssertEqual(common[0].end, time(3.75))

        let slots = try value.suggestSlots(minutes: 30)
        XCTAssertEqual(slots.count, 2)
        XCTAssertEqual(slots[0].start, time(2.25))
        XCTAssertEqual(slots[0].end, time(2.75))
        XCTAssertEqual(slots[1].start, time(3))
        XCTAssertEqual(slots[0].attendees.count, 2)
        XCTAssertEqual(slots[1].attendees.count, 3)

        let ranked = try value.suggestSlots(minutes: 30, preferAttendance: true)
        XCTAssertEqual(ranked.first?.start, time(3))
        let later = try value.suggestSlots(minutes: 30, after: time(3.25))
        XCTAssertEqual(later.map { $0.start }, [time(3.25)])
        XCTAssertTrue(try value.suggestSlots(minutes: 120).isEmpty)
        XCTAssertThrowsError(try value.suggestSlots(minutes: 0))
        XCTAssertThrowsError(try value.suggestSlots(minutes: 721))

        try value.setBuffer(0)
        XCTAssertEqual(value.commonWindows()[0].start, time(2))
        XCTAssertEqual(value.commonWindows()[0].end, time(4))
        XCTAssertNotEqual(value.participants[0].localTime(time(0)), value.participants[1].localTime(time(0)))
    }

    func testSessionConflictsCancellationAndPlayback() throws {
        var value = try sample()
        let before = value
        XCTAssertThrowsError(try value.saveSession(PodcastRecordingSession(
            title: "Too close", start: time(2), end: time(2.5)
        )))
        XCTAssertThrowsError(try value.saveSession(PodcastRecordingSession(
            title: "Unavailable", start: time(5), end: time(5.5)
        )))
        XCTAssertEqual(value, before)

        let first = value.sessions[0].id
        try value.selectSession(value.sessions[1].id)
        XCTAssertEqual(value.position, 50)
        try value.setSessionStatus(first, to: .cancelled)
        XCTAssertEqual(value.playbackSegments.map { $0.start }, [50])
        XCTAssertThrowsError(try value.selectSession(first))

        let replacement = PodcastRecordingSession(title: "Replacement", start: time(1), end: time(2))
        try value.saveSession(replacement)
        XCTAssertThrowsError(try value.setSessionStatus(first, to: .scheduled))
        try value.removeSession(replacement.id)
        try value.setSessionStatus(first, to: .scheduled)

        var edited = try XCTUnwrap(value.sessions.first(where: { $0.id == first }))
        edited.title = "  Main interview  "
        try value.saveSession(edited)
        XCTAssertEqual(value.sessions.first(where: { $0.id == first })?.title, "Main interview")
        try value.setSessionStatus(first, to: .completed)
        XCTAssertThrowsError(try value.saveSession(edited))
        XCTAssertThrowsError(try value.setSessionStatus(first, to: .cancelled))
        XCTAssertThrowsError(try value.removeSession(UUID()))
    }

    func testParticipantsAndRepeatedAvailability() throws {
        var value = try PodcastRecordingScheduleProject(name: "Recording", track: tracks[0])
        XCTAssertTrue(try value.suggestSlots(minutes: 30).isEmpty)
        XCTAssertThrowsError(try value.preparePlayback())
        XCTAssertThrowsError(try value.saveSession(PodcastRecordingSession(title: "Solo", start: time(0), end: time(1))))

        let person = PodcastRecordingParticipant(name: " Mina ", required: false, timeZoneID: "UTC")
        try value.saveParticipant(person)
        XCTAssertEqual(value.participants[0].name, "Mina")
        try value.addAvailability(person.id, start: time(0), end: time(2), repeatWeeks: 2)
        XCTAssertEqual(value.participants[0].availability.count, 3)
        XCTAssertEqual(value.participants[0].availability[2].start, time(336))
        try value.addAvailability(person.id, start: time(1), end: time(3))
        XCTAssertEqual(value.participants[0].mergedAvailability.count, 3)
        XCTAssertEqual(value.participants[0].mergedAvailability[0].end, time(3))

        try value.saveSession(PodcastRecordingSession(title: "First", start: time(0), end: time(1)))
        let before = value
        XCTAssertThrowsError(try value.saveParticipant(PodcastRecordingParticipant(name: "MINA")))
        XCTAssertThrowsError(try value.saveParticipant(PodcastRecordingParticipant(name: "Leo", timeZoneID: "Mars/Base")))
        XCTAssertThrowsError(try value.addAvailability(person.id, start: time(5), end: time(4)))
        XCTAssertThrowsError(try value.addAvailability(person.id, start: time(5), end: time(6), repeatWeeks: 13))
        XCTAssertThrowsError(try value.addAvailability(UUID(), start: time(5), end: time(6)))
        XCTAssertThrowsError(try value.setBuffer(121))
        XCTAssertThrowsError(try value.removeParticipant(person.id))
        XCTAssertEqual(value, before)

        var required = value.participants[0]
        required.required = true
        try value.saveParticipant(required)
        let firstWindow = value.participants[0].availability[0].id
        XCTAssertThrowsError(try value.removeAvailability(firstWindow, from: person.id))
        let lastWindow = value.participants[0].availability.last!.id
        try value.removeAvailability(lastWindow, from: person.id)
        XCTAssertEqual(value.participants[0].availability.count, 3)

        try value.removeSession(value.sessions[0].id)
        try value.removeParticipant(person.id)
        XCTAssertTrue(value.participants.isEmpty)
        XCTAssertThrowsError(try value.removeParticipant(person.id))
    }

    func testTransferCalendarAndAudioReplacement() throws {
        var value = try sample()
        let calendar = String(decoding: value.calendarData(), as: UTF8.self)
        XCTAssertTrue(calendar.hasPrefix("BEGIN:VCALENDAR\r\n"))
        XCTAssertTrue(calendar.contains("SUMMARY:Interview"))
        XCTAssertTrue(calendar.contains("LOCATION:Studio A\\, room 2"))
        XCTAssertTrue(String(decoding: value.csvData(), as: UTF8.self).contains("\"Interview\""))

        try value.setSessionStatus(value.sessions[1].id, to: .cancelled)
        XCTAssertFalse(String(decoding: value.calendarData(), as: UTF8.self).contains("SUMMARY:Closing"))

        let data = try value.documentData()
        var target = try PodcastRecordingScheduleProject(name: "Target", track: tracks[0])
        try target.importDocument(data, replacing: false)
        XCTAssertEqual(target.participants.map { $0.name }, ["Mina", "Leo", "Ari"])
        XCTAssertTrue(Set(target.participants.map { $0.id }).isDisjoint(with: Set(value.participants.map { $0.id })))
        let imported = target
        XCTAssertThrowsError(try target.importDocument(data, replacing: false))
        XCTAssertEqual(target, imported)

        var broken = try ListenerEntryValidation.decode(PodcastRecordingScheduleDocument.self, from: data)
        broken.participants = []
        let brokenData = try ListenerEntryValidation.encode(broken)
        XCTAssertThrowsError(try target.importDocument(brokenData, replacing: true))
        XCTAssertEqual(target, imported)
        try target.importDocument(data, replacing: true)
        XCTAssertEqual(target.sessions.count, 2)

        try value.replaceAudio(with: tracks[1], removeOutOfRange: true)
        XCTAssertEqual(value.sessions.map { $0.title }, ["Interview"])
        XCTAssertEqual(value.participants.count, 3)
    }

    func testPersistenceUndoAndCorruptedStoreRecovery() throws {
        let initial = try sample()
        let id = try XCTUnwrap(model.add(try PodcastRecordingScheduleProject(name: "Saved", track: tracks[0])))
        XCTAssertFalse(model.play(id))
        let data = try initial.documentData()
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        let savedState = model.state
        XCTAssertTrue(model.edit(id) { try $0.setBuffer(0) })
        XCTAssertNotEqual(model.state, savedState)
        model.undo()
        XCTAssertEqual(model.state, savedState)

        let reloaded = PodcastRecordingScheduleModel()
        reloaded.attach(StudyFileStore<AudioProjectState<PodcastRecordingScheduleProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)
        let encoded = try JSONEncoder().encode(try project())
        XCTAssertEqual(try JSONDecoder().decode(PodcastRecordingScheduleProject.self, from: encoded), try project())

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data(), replacing: true) })
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["version"] = 2
        let unsupported = try JSONSerialization.data(withJSONObject: object)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        object["version"] = 1
        object["format"] = "another-format"
        let wrongFormat = try JSONSerialization.data(withJSONObject: object)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(wrongFormat, replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: false) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[2], removeOutOfRange: true) })
        XCTAssertEqual(model.state, before)

        XCTAssertTrue(model.play(id))
        model.stop()

        var damaged = try project()
        damaged.id = UUID()
        damaged.sessions[0].audioEnd = 1000
        let readableObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(try project()))
        let damagedObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(damaged))
        let mixed = try JSONSerialization.data(withJSONObject: [
            "projects": [readableObject, damagedObject],
            "selectedID": damaged.id.uuidString
        ] as [String: Any])
        try mixed.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.setBuffer(0) })
        XCTAssertEqual(try Data(contentsOf: storeURL), mixed)
        XCTAssertTrue(model.salvageUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertEqual(model.state.projects.map { $0.id }, [id])

        try Data("[]".utf8).write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertTrue(model.state.projects.isEmpty)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.podcastRecordingSchedules.add(initial))
        let saved = try StudyFileStore<AudioProjectState<PodcastRecordingScheduleProject>>(
            fileURL: directory.appendingPathComponent("chapters-podcast-recording-schedule.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
        XCTAssertEqual(saved?.projects.first, initial)
        XCTAssertThrowsError(try PodcastRecordingScheduleProject(name: "Empty", track: tracks[2]))
        XCTAssertThrowsError(try PodcastRecordingScheduleProject(name: " ", track: tracks[0]))
    }
}
