import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class AudioFamilyTreeTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: AudioFamilyTreeModel!

    private var storeURL: URL { directory.appendingPathComponent("audio-family-tree.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("audio-family-tree-\(UUID().uuidString)", isDirectory: true)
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
        model = AudioFamilyTreeModel()
        model.attach(StudyFileStore<AudioProjectState<AudioFamilyTreeProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func project() throws -> AudioFamilyTreeProject {
        try XCTUnwrap(model.state.selected)
    }

    func testRelationshipsGenerationsAndConnections() throws {
        var value = try AudioFamilyTreeProject(name: "Family", track: tracks[0])
        let grandfather = FamilyTreePerson(name: " Henry ", start: 0, end: 10,
                                           birthYear: 1900, deathYear: 1970)
        let grandmother = FamilyTreePerson(name: "Rose", start: 10, end: 20,
                                           birthYear: 1905, deathYear: 1980,
                                           partnerIDs: [grandfather.id])
        let father = FamilyTreePerson(name: "James", start: 30, end: 40,
                                      birthYear: 1930, deathYear: 2000,
                                      parentIDs: [grandfather.id, grandmother.id])
        let aunt = FamilyTreePerson(name: "Mary", start: 40, end: 50,
                                    birthYear: 1933, deathYear: 2010,
                                    parentIDs: [grandfather.id, grandmother.id])
        let child = FamilyTreePerson(name: "Anna", start: 60, end: 70,
                                     birthYear: 1960, deathYear: 2020, parentIDs: [father.id])
        let stranger = FamilyTreePerson(name: "Peter", start: 80, end: 90, deathYear: 1990)
        for person in [grandfather, grandmother, father, aunt, child, stranger] {
            try value.save(person)
        }

        XCTAssertEqual(value.person(grandfather.id)?.name, "Henry")
        XCTAssertEqual(value.person(grandfather.id)?.partnerIDs, [grandmother.id])
        XCTAssertEqual(value.generations[grandfather.id], 1)
        XCTAssertEqual(value.generations[father.id], 2)
        XCTAssertEqual(value.generations[child.id], 3)
        XCTAssertEqual(value.siblings(of: father.id).map { $0.id }, [aunt.id])
        XCTAssertEqual(value.ancestors(of: child.id), Set([father.id, grandfather.id, grandmother.id]))
        XCTAssertEqual(value.descendants(of: grandfather.id), Set([father.id, aunt.id, child.id]))
        XCTAssertEqual(try value.connection(from: child.id, to: aunt.id).map { $0.id },
                       [child.id, father.id, grandfather.id, aunt.id])
        XCTAssertThrowsError(try value.connection(from: child.id, to: stranger.id))

        try value.configure(mode: .ancestors, focusID: child.id, generation: 1)
        XCTAssertEqual(value.visiblePeople.map { $0.id },
                       [grandfather.id, grandmother.id, father.id, child.id])
        try value.configure(mode: .generation, focusID: child.id, generation: 2)
        XCTAssertEqual(value.visiblePeople.map { $0.id }, [father.id, aunt.id])
        try value.configure(mode: .immediate, focusID: child.id, generation: 1)
        XCTAssertEqual(value.visiblePeople.map { $0.id }, [father.id, child.id])

        var changed = try XCTUnwrap(value.person(grandmother.id))
        changed.partnerIDs = []
        try value.save(changed)
        XCTAssertEqual(value.person(grandfather.id)?.partnerIDs, [])
    }

    func testInvalidRelationshipsDeletionAndMerging() throws {
        var value = try AudioFamilyTreeProject(name: "Family", track: tracks[0])
        var parent = FamilyTreePerson(name: "Henry", start: 0, end: 10, birthYear: 1900, deathYear: 1970)
        let child = FamilyTreePerson(name: "James", start: 20, end: 30, birthYear: 1930,
                                     deathYear: 2000, parentIDs: [parent.id])
        let duplicate = FamilyTreePerson(name: "H. Smith", start: 40, end: 50,
                                         birthplace: "York", notes: "Carpenter")
        let secondChild = FamilyTreePerson(name: "Mary", start: 60, end: 70,
                                           parentIDs: [duplicate.id])
        for person in [parent, child, duplicate, secondChild] { try value.save(person) }
        let before = value

        parent.parentIDs = [child.id]
        parent.birthYear = nil
        parent.deathYear = nil
        XCTAssertThrowsError(try value.save(parent))
        XCTAssertThrowsError(try value.save(FamilyTreePerson(name: "Unknown", start: 80, end: 85,
                                                            parentIDs: [UUID()])))
        XCTAssertThrowsError(try value.save(FamilyTreePerson(name: "Early", start: 80, end: 85,
                                                            birthYear: 1890, parentIDs: [parent.id])))
        XCTAssertThrowsError(try value.save(FamilyTreePerson(name: "Reversed", start: 80, end: 85,
                                                            birthYear: 1950, deathYear: 1940)))
        XCTAssertThrowsError(try value.merge(child.id, into: parent.id))
        XCTAssertThrowsError(try value.configure(mode: .ancestors, focusID: nil, generation: 1))
        XCTAssertEqual(value, before)

        try value.configure(mode: .all, focusID: duplicate.id, generation: 1)
        try value.merge(duplicate.id, into: parent.id)
        XCTAssertNil(value.person(duplicate.id))
        XCTAssertEqual(value.person(parent.id)?.birthplace, "York")
        XCTAssertEqual(value.person(parent.id)?.notes, "Carpenter")
        XCTAssertEqual(value.person(secondChild.id)?.parentIDs, [parent.id])
        XCTAssertEqual(value.focusID, parent.id)

        try value.remove(parent.id)
        XCTAssertEqual(value.person(child.id)?.parentIDs, [])
        XCTAssertEqual(value.person(secondChild.id)?.parentIDs, [])
        XCTAssertEqual(value.focusID, child.id)
        XCTAssertThrowsError(try AudioFamilyTreeProject(name: "Empty", track: tracks[2]))
    }

    func testLivingPeopleProtectionPlaybackAndPersistence() throws {
        let id = try XCTUnwrap(model.add(try AudioFamilyTreeProject(name: "Family", track: tracks[0])))
        XCTAssertFalse(model.play(id))
        let ancestor = FamilyTreePerson(name: "Henry", start: 5, end: 25, deathYear: 1970)
        let living = FamilyTreePerson(name: "Secret Relative", start: 10, end: 20,
                                      birthYear: 1980, birthplace: "Seoul", notes: "Private note")
        XCTAssertTrue(model.edit(id) {
            try $0.save(ancestor)
            try $0.save(living)
        })
        XCTAssertEqual(try project().playbackSegments.map { $0.start }, [5, 20])
        XCTAssertEqual(try project().playbackSegments.map { $0.end }, [10, 25])
        XCTAssertFalse(model.edit(id) { try $0.select(living.id) })

        let hiddenCSV = String(decoding: try project().csvData(), as: UTF8.self)
        XCTAssertFalse(hiddenCSV.contains("Secret Relative"))
        XCTAssertFalse(hiddenCSV.contains("Seoul"))
        XCTAssertFalse(hiddenCSV.contains("Private note"))
        XCTAssertTrue(hiddenCSV.contains("Living person"))

        XCTAssertTrue(model.edit(id) { try $0.setProtectLiving(false) })
        XCTAssertEqual(try project().playbackSegments.map { $0.start }, [5])
        XCTAssertTrue(model.edit(id, undo: false) { try $0.select(living.id) })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
        model.stop()
        XCTAssertTrue(String(decoding: try project().csvData(), as: UTF8.self).contains("Secret Relative"))

        let reloaded = AudioFamilyTreeModel()
        reloaded.attach(StudyFileStore<AudioProjectState<AudioFamilyTreeProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)
    }

    func testTransferReplacementAndRecovery() throws {
        let id = try XCTUnwrap(model.add(try AudioFamilyTreeProject(name: "Family", track: tracks[0])))
        let early = FamilyTreePerson(name: "Smith, Henry", start: 5, end: 10, deathYear: 1970)
        let late = FamilyTreePerson(name: "James", start: 50, end: 60,
                                    deathYear: 2000, parentIDs: [early.id])
        XCTAssertTrue(model.edit(id) {
            try $0.save(early)
            try $0.save(late)
        })
        let data = try project().documentData()
        let csv = String(decoding: try project().csvData(), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"Smith, Henry\""))

        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: false) })
        XCTAssertEqual(try project().people.count, 4)
        XCTAssertEqual(Set(try project().people.map { $0.id }).count, 4)
        let imported = try project().people
        XCTAssertEqual(imported[3].parentIDs, [imported[1].id])

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        var document = try JSONDecoder().decode(FamilyTreeDocument.self, from: data)
        document.version = 2
        let unsupported = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        document.version = 1
        var missing = document
        missing.people[1].parentIDs = [UUID()]
        let missingData = try JSONEncoder().encode(missing)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(missingData, replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: false) })
        XCTAssertEqual(model.state, before)

        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().people.count, 2)
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(try project().people.map { $0.name }, ["Smith, Henry"])
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: true) })

        try FileManager.default.removeItem(at: tracks[1].url)
        XCTAssertFalse(model.play(id))

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.setProtectLiving(false) })
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.audioFamilyTrees.add(
            try AudioFamilyTreeProject(name: "Attached", track: tracks[0])
        ))
        let saved = try StudyFileStore<AudioProjectState<AudioFamilyTreeProject>>(
            fileURL: directory.appendingPathComponent("chapters-audio-family-tree.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
    }
}
