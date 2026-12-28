import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastStudioEquipmentTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var tracks: [AudioTrack] = []
    private var model: PodcastStudioEquipmentModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-studio-equipment.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-studio-equipment-\(UUID().uuidString)", isDirectory: true)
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
        model = PodcastStudioEquipmentModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastStudioEquipmentProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func project() throws -> PodcastStudioEquipmentProject {
        try XCTUnwrap(model.state.selected)
    }

    func testCapacityCheckoutAndReturn() throws {
        var value = try PodcastStudioEquipmentProject(name: "Studio", track: tracks[0])
        let mic = StudioEquipmentItem(name: " Microphone ", quantity: 2)
        try value.saveEquipment(mic)
        XCTAssertEqual(value.equipment[0].name, "Microphone")
        let first = StudioEquipmentReservation(title: "Opening", borrower: "Mina", equipmentID: mic.id,
                                               quantity: 2, start: 10, end: 20)
        let adjacent = StudioEquipmentReservation(title: "Middle", borrower: "Jun", equipmentID: mic.id,
                                                  quantity: 2, start: 20, end: 30)
        let spanning = StudioEquipmentReservation(title: "Spanning", borrower: "Lee", equipmentID: mic.id,
                                                  quantity: 1, start: 15, end: 25)
        try value.save(adjacent)
        try value.save(first)
        try value.save(spanning)
        XCTAssertEqual(value.reservations.map { $0.id }, [first.id, spanning.id, adjacent.id])
        try value.confirm(first.id)
        try value.confirm(adjacent.id)
        XCTAssertEqual(value.peakUsage(equipmentID: mic.id, start: 0, end: 100), 2)
        XCTAssertThrowsError(try value.confirm(spanning.id))
        XCTAssertThrowsError(try value.checkOut(spanning.id))
        try value.checkOut(first.id)
        XCTAssertThrowsError(try value.checkOut(adjacent.id))
        XCTAssertThrowsError(try value.remove(first.id))
        XCTAssertThrowsError(try value.cancel(first.id))
        XCTAssertThrowsError(try value.removeEquipment(mic.id))
        try value.returnEquipment(first.id, note: " Good condition ")
        XCTAssertEqual(value.reservations[0].status, .returned)
        XCTAssertEqual(value.reservations[0].returnNote, "Good condition")
        try value.checkOut(adjacent.id)
        try value.cancel(spanning.id)
        XCTAssertEqual(value.playbackSegments.map { $0.start }, [10])
        XCTAssertEqual(value.playbackSegments.map { $0.end }, [30])
        XCTAssertThrowsError(try value.select(spanning.id))
        try value.reopen(spanning.id)
        try value.setFilter(.checkedOut)
        XCTAssertEqual(value.visibleReservations.map { $0.id }, [adjacent.id])
    }

    func testMaintenanceAndAlternativeEquipment() throws {
        var value = try PodcastStudioEquipmentProject(name: "Maintenance", track: tracks[0])
        let mic = StudioEquipmentItem(name: "Main microphone", kind: .microphone)
        let backup = StudioEquipmentItem(name: "Backup microphone", kind: .microphone)
        let camera = StudioEquipmentItem(name: "Camera", kind: .camera)
        try value.saveEquipment(mic)
        try value.saveEquipment(backup)
        try value.saveEquipment(camera)
        let booking = StudioEquipmentReservation(title: "Interview", borrower: "Mina", equipmentID: mic.id,
                                                 start: 5, end: 15)
        try value.save(booking)
        try value.confirm(booking.id)
        XCTAssertEqual(value.alternatives(for: value.reservations[0]).map { $0.id }, [backup.id])

        let before = value
        XCTAssertThrowsError(try value.setMaintenance(mic.id, enabled: true, reason: " "))
        var smaller = mic
        smaller.quantity = 0
        XCTAssertThrowsError(try value.saveEquipment(smaller))
        XCTAssertThrowsError(try value.saveEquipment(StudioEquipmentItem(name: "main MICROPHONE")))
        XCTAssertEqual(value, before)

        try value.setMaintenance(mic.id, enabled: true, reason: "Broken cable")
        XCTAssertEqual(value.reservations[0].status, .requested)
        XCTAssertThrowsError(try value.confirm(booking.id))
        try value.reassign(booking.id, to: backup.id)
        XCTAssertEqual(value.reservations[0].equipmentID, backup.id)
        XCTAssertEqual(value.reservations[0].status, .reserved)
        try value.checkOut(booking.id)
        XCTAssertThrowsError(try value.setMaintenance(backup.id, enabled: true, reason: "Noise"))
        XCTAssertFalse(try XCTUnwrap(value.item(backup.id)).maintenance)
        try value.setMaintenance(mic.id, enabled: false)
        XCTAssertFalse(try XCTUnwrap(value.item(mic.id)).maintenance)
        try value.removeEquipment(camera.id)
        XCTAssertEqual(value.equipment.map { $0.id }, [mic.id, backup.id])

        let csv = String(decoding: value.csvData(), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"Backup microphone\""))
        XCTAssertTrue(csv.contains("\"Checked Out\""))
    }

    func testImportRemapsAndMergesInventory() throws {
        var source = try PodcastStudioEquipmentProject(name: "Source", track: tracks[0])
        let mic = StudioEquipmentItem(name: "Microphone", quantity: 2)
        try source.saveEquipment(mic)
        let booking = StudioEquipmentReservation(title: "Opening", borrower: "Mina", equipmentID: mic.id,
                                                 start: 5, end: 10)
        try source.save(booking)
        try source.confirm(booking.id)
        let data = try source.documentData()

        var target = try PodcastStudioEquipmentProject(name: "Target", track: tracks[0])
        try target.importDocument(data, replacing: false)
        let importedEquipment = try XCTUnwrap(target.equipment.first)
        XCTAssertNotEqual(importedEquipment.id, mic.id)
        XCTAssertEqual(target.reservations[0].equipmentID, importedEquipment.id)
        try target.importDocument(data, replacing: false)
        XCTAssertEqual(target.equipment.count, 1)
        XCTAssertEqual(target.reservations.count, 2)

        let before = target
        XCTAssertThrowsError(try target.importDocument(data, replacing: false))
        XCTAssertEqual(target, before)

        let firstID = target.reservations[0].id
        try target.checkOut(firstID)
        XCTAssertThrowsError(try target.importDocument(data, replacing: true))
        try target.returnEquipment(firstID)
        try target.importDocument(data, replacing: true)
        XCTAssertEqual(target.reservations.count, 1)

        XCTAssertThrowsError(try target.save(StudioEquipmentReservation(
            title: "Unknown", borrower: "Jun", equipmentID: UUID(), start: 20, end: 25)))
        XCTAssertThrowsError(try target.save(StudioEquipmentReservation(
            title: "Invalid", borrower: "", equipmentID: nil, start: 20, end: 25)))
        let unassigned = StudioEquipmentReservation(title: "Unassigned", borrower: "Jun", start: 20, end: 25)
        try target.save(unassigned)
        XCTAssertThrowsError(try target.confirm(unassigned.id))
    }

    func testDocumentTransferPlaybackAndReplacement() throws {
        let early = StudioEquipmentReservation(title: "Early", borrower: "Mina", start: 5, end: 10)
        let late = StudioEquipmentReservation(title: "Late", borrower: "Jun", start: 50, end: 60)
        let id = try XCTUnwrap(model.add(try PodcastStudioEquipmentProject(name: "Transfer", track: tracks[0])))
        XCTAssertFalse(model.play(id))
        XCTAssertTrue(model.edit(id) { try $0.save(late) })
        XCTAssertTrue(model.edit(id) { try $0.save(early) })
        let data = try project().documentData()
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().reservations.count, 2)
        XCTAssertEqual(try project().reservations.map { $0.start }, [5.0, 50.0])
        XCTAssertNotEqual(try project().reservations.first?.id, early.id)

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
        XCTAssertEqual(try project().reservations.count, 1)
        XCTAssertEqual(try project().audio.trackID, tracks[1].id)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertTrue(model.play(id))
        model.stop()
        try FileManager.default.removeItem(at: tracks[1].url)
        XCTAssertFalse(model.play(id))
        XCTAssertThrowsError(try PodcastStudioEquipmentProject(name: "Empty", track: tracks[2]))
        XCTAssertThrowsError(try PodcastStudioEquipmentProject(name: " ", track: tracks[0]))
    }

    func testPersistenceUndoAndCorruptedStoreRecovery() throws {
        let early = StudioEquipmentReservation(title: "Early", borrower: "Mina", start: 5, end: 10)
        let late = StudioEquipmentReservation(title: "Late", borrower: "Jun", start: 50, end: 60)
        let id = try XCTUnwrap(model.add(try PodcastStudioEquipmentProject(name: "Saved", track: tracks[0])))
        XCTAssertTrue(model.edit(id) { try $0.save(early) })
        let savedState = model.state
        XCTAssertTrue(model.edit(id) { try $0.save(late) })
        model.undo()
        XCTAssertEqual(model.state, savedState)

        let reloaded = PodcastStudioEquipmentModel()
        reloaded.attach(StudyFileStore<AudioProjectState<PodcastStudioEquipmentProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)
        let encoded = try JSONEncoder().encode(try project())
        XCTAssertEqual(try JSONDecoder().decode(PodcastStudioEquipmentProject.self, from: encoded), try project())

        var damaged = try project()
        damaged.id = UUID()
        damaged.reservations[0].end = 1000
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
        var attachedProject = try PodcastStudioEquipmentProject(name: "Attached", track: tracks[0])
        try attachedProject.save(early)
        let attached = try XCTUnwrap(player.podcastStudioEquipment.add(attachedProject))
        let saved = try StudyFileStore<AudioProjectState<PodcastStudioEquipmentProject>>(
            fileURL: directory.appendingPathComponent("chapters-podcast-studio-equipment.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
        XCTAssertEqual(saved?.projects.first, attachedProject)
    }
}
