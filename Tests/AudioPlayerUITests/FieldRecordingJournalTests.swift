import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class FieldRecordingJournalTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: FieldRecordingModel!

    private var storeURL: URL { directory.appendingPathComponent("field-recording.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("field-recording-\(UUID().uuidString)", isDirectory: true)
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
        model = FieldRecordingModel()
        model.attach(StudyFileStore<AudioProjectState<FieldRecordingProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }


    private func project() throws -> FieldRecordingProject {
        try XCTUnwrap(model.state.selected)
    }

    func testIdentificationConsensusAndRenaming() throws {
        var value = try FieldRecordingProject(name: "Forest", track: tracks[0])
        let bird = FieldObservation(description: "  Repeated whistle  ", start: 10, end: 20, count: 2)
        let other = FieldObservation(description: "Low call", start: 30, end: 35, habitat: .wetland)
        try value.save(other)
        try value.save(bird)
        XCTAssertEqual(value.observations.map { $0.id }, [bird.id, other.id])
        XCTAssertEqual(value.observations[0].description, "Repeated whistle")

        try value.identify(bird.id, listener: "Mina", species: "Robin", confidence: 4)
        XCTAssertNil(value.species(for: value.observations[0]))
        try value.identify(bird.id, listener: "Jun", species: "robin", confidence: 2)
        XCTAssertNil(value.species(for: value.observations[0]))
        try value.identify(bird.id, listener: "JUN", species: "robin", confidence: 5)
        XCTAssertEqual(value.observations[0].identifications.count, 2)
        XCTAssertEqual(value.species(for: value.observations[0]), "Robin")
        XCTAssertEqual(value.summary.first?.animals, 2)
        XCTAssertEqual(value.summary.first?.duration, 10)

        try value.identify(other.id, listener: "Mina", species: "Robin", confidence: 3)
        try value.identify(other.id, listener: "Jun", species: "Robin", confidence: 3)
        XCTAssertEqual(value.summary.first?.observations, 2)

        try value.renameSpecies("ROBIN", to: "European Robin")
        XCTAssertEqual(value.summary.map { $0.species }, ["European Robin"])
        XCTAssertThrowsError(try value.renameSpecies("Owl", to: "Barn Owl"))

        try value.removeIdentification("mina", from: bird.id)
        XCTAssertNil(value.species(for: value.observations[0]))
        XCTAssertThrowsError(try value.removeIdentification("mina", from: bird.id))

        try value.configure(mode: .all, habitat: .forest, minimumVotes: 1)
        XCTAssertEqual(value.summary.count, 1)
        XCTAssertEqual(value.summary.first?.observations, 1)
    }

    func testSplitMergeAndEditing() throws {
        var value = try FieldRecordingProject(name: "Forest", track: tracks[0])
        let original = FieldObservation(description: "Calls", start: 10, end: 30,
                                        location: "North trail", count: 3, temperature: -2)
        try value.save(original)
        try value.identify(original.id, listener: "Mina", species: "Owl", confidence: 5)
        XCTAssertThrowsError(try value.split(original.id, at: 10))
        XCTAssertThrowsError(try value.split(original.id, at: 30))
        try value.split(original.id, at: 20)
        XCTAssertEqual(value.observations.count, 2)
        XCTAssertTrue(value.observations.allSatisfy { $0.identifications.isEmpty })
        let second = value.observations[1]
        XCTAssertEqual(second.start, 20)
        XCTAssertEqual(value.mergeCandidates(for: value.observations[0]).map { $0.id }, [second.id])

        var changed = second
        changed.sensitiveLocation = true
        changed.temperature = 3
        changed.count = 4
        changed.description = "Different calls"
        try value.save(changed)
        try value.merge(original.id, with: second.id)
        XCTAssertEqual(value.observations.count, 1)
        XCTAssertEqual(value.observations[0].start, 10)
        XCTAssertEqual(value.observations[0].end, 30)
        XCTAssertEqual(value.observations[0].count, 4)
        XCTAssertTrue(value.observations[0].sensitiveLocation)
        XCTAssertNil(value.observations[0].temperature)
        XCTAssertEqual(value.observations[0].description, "Calls\nDifferent calls")

        try value.identify(original.id, listener: "Jun", species: "Owl", confidence: 4)
        var weather = value.observations[0]
        weather.weather = .rain
        try value.save(weather)
        XCTAssertEqual(value.observations[0].identifications.count, 1)
        weather.description = "Wings"
        try value.save(weather)
        XCTAssertTrue(value.observations[0].identifications.isEmpty)

        let separate = FieldObservation(description: "Water", start: 50, end: 60, location: "North trail")
        try value.save(separate)
        XCTAssertThrowsError(try value.merge(original.id, with: separate.id))
        XCTAssertThrowsError(try value.merge(original.id, with: original.id))
    }

    func testFilteredPlaybackAndValidation() throws {
        let id = try XCTUnwrap(model.add(try FieldRecordingProject(name: "Forest", track: tracks[0])))
        XCTAssertFalse(model.play(id))
        let forest = FieldObservation(description: "Bird", start: 10, end: 20)
        let coast = FieldObservation(description: "Gull", start: 40, end: 50, habitat: .coast)
        XCTAssertTrue(model.edit(id) {
            try $0.save(forest)
            try $0.save(coast)
            try $0.identify(forest.id, listener: "Mina", species: "Robin", confidence: 5)
            try $0.configure(mode: .confirmed, habitat: nil, minimumVotes: 1)
        })
        XCTAssertEqual(try project().playbackSegments.map { $0.start }, [10])
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
        model.stop()
        XCTAssertFalse(model.edit(id) { try $0.select(coast.id) })

        XCTAssertTrue(model.edit(id) {
            try $0.configure(mode: .unidentified, habitat: .coast, minimumVotes: 1)
        })
        XCTAssertEqual(try project().visibleObservations.map { $0.id }, [coast.id])

        let before = model.state
        XCTAssertFalse(model.edit(id) {
            try $0.save(FieldObservation(description: "", start: 0, end: 5))
        })
        XCTAssertFalse(model.edit(id) {
            try $0.save(FieldObservation(description: "Bad", start: 0, end: 5, temperature: 61))
        })
        XCTAssertFalse(model.edit(id) {
            try $0.save(FieldObservation(description: "Bad", start: 0, end: 5, count: 0))
        })
        XCTAssertFalse(model.edit(id) {
            try $0.identify(forest.id, listener: "Jun", species: "Owl", confidence: 6)
        })
        XCTAssertFalse(model.edit(id) {
            try $0.configure(mode: .all, habitat: nil, minimumVotes: 0)
        })
        XCTAssertEqual(model.state, before)
    }

    func testTransferReplacementPersistenceAndRecovery() throws {
        let id = try XCTUnwrap(model.add(try FieldRecordingProject(name: "Forest", track: tracks[0])))
        let early = FieldObservation(description: "Owl, calling", start: 5, end: 10,
                                     location: "Hidden nest", sensitiveLocation: true)
        let late = FieldObservation(description: "Frogs", start: 50, end: 60, location: "Pond")
        XCTAssertTrue(model.edit(id) {
            try $0.save(early)
            try $0.save(late)
            try $0.identify(early.id, listener: "Mina", species: "Owl", confidence: 5)
            try $0.configure(mode: .all, habitat: nil, minimumVotes: 1)
        })
        let data = try project().documentData()
        let csv = String(decoding: try project().csvData(), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"Owl, calling\""))
        XCTAssertTrue(csv.contains("\"Hidden\""))
        XCTAssertFalse(csv.contains("Hidden nest"))
        XCTAssertTrue(csv.contains("\"Pond\""))

        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: false) })
        XCTAssertEqual(try project().observations.count, 4)
        XCTAssertEqual(Set(try project().observations.map { $0.id }).count, 4)
        XCTAssertEqual(try project().confirmedCount, 2)

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        var document = try JSONDecoder().decode(FieldRecordingDocument.self, from: data)
        document.version = 2
        let unsupported = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: false) })
        XCTAssertEqual(model.state, before)

        let reloaded = FieldRecordingModel()
        reloaded.attach(StudyFileStore<AudioProjectState<FieldRecordingProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)

        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(try project().observations.count, 2)
        XCTAssertEqual(try project().confirmedCount, 0)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: true) })

        document.version = 1
        document.observations = [early]
        document.minimumVotes = 3
        let replacement = try JSONEncoder().encode(document)
        XCTAssertTrue(model.edit(id) { try $0.importDocument(replacement, replacing: true) })
        XCTAssertEqual(try project().observations.count, 1)
        XCTAssertEqual(try project().minimumVotes, 3)

        try FileManager.default.removeItem(at: tracks[1].url)
        XCTAssertFalse(model.play(id))

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.remove(early.id) })
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.fieldRecordingJournals.add(
            try FieldRecordingProject(name: "Attached", track: tracks[0])
        ))
        let saved = try StudyFileStore<AudioProjectState<FieldRecordingProject>>(
            fileURL: directory.appendingPathComponent("chapters-field-recording.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
    }
}
