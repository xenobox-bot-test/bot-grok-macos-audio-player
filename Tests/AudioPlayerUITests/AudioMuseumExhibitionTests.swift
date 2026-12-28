import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class AudioMuseumExhibitionTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: AudioMuseumModel!

    private var storeURL: URL { directory.appendingPathComponent("audio-museum.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("audio-museum-\(UUID().uuidString)", isDirectory: true)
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
        model = AudioMuseumModel()
        model.attach(StudyFileStore<AudioProjectState<AudioMuseumProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func project() throws -> AudioMuseumProject {
        try XCTUnwrap(model.state.selected)
    }

    func testGalleriesAccessibilityAndAutomaticPlanning() throws {
        var value = try AudioMuseumProject(name: "Exhibition", track: tracks[0])
        let main = try XCTUnwrap(value.galleries.first)
        let upstairs = MuseumGallery(name: " Upstairs ", floor: 2, stepFree: false)
        try value.saveGallery(upstairs)
        XCTAssertEqual(value.galleries.last?.name, "Upstairs")

        let painting = MuseumExhibit(title: "Harbor", start: 2, end: 12, viewingSeconds: 10, priority: 5)
        let sculpture = MuseumExhibit(title: "Sculpture", start: 20, end: 30,
                                      galleryID: upstairs.id, viewingSeconds: 10, priority: 5)
        let sound = MuseumExhibit(title: "Sound room", start: 40, end: 50,
                                  viewingSeconds: 10, priority: 4, loud: true)
        let adult = MuseumExhibit(title: "Archive", start: 60, end: 70,
                                  viewingSeconds: 10, priority: 4, minimumAge: 16)
        let vase = MuseumExhibit(title: "Vase", start: 80, end: 90, viewingSeconds: 10, priority: 1)
        for exhibit in [vase, adult, sound, sculpture, painting] { try value.save(exhibit) }

        try value.setVisitor(MuseumVisitor(age: 10, stepFreeOnly: true, avoidLoud: true,
                                           budgetMinutes: 1, walkingSeconds: 15))
        try value.planTour()
        XCTAssertEqual(value.tour, [painting.id, vase.id])
        XCTAssertEqual(value.tourDuration, 40, accuracy: 0.001)
        XCTAssertThrowsError(try value.setIncluded(true, for: sculpture.id))
        XCTAssertThrowsError(try value.setIncluded(true, for: sound.id))
        XCTAssertThrowsError(try value.setIncluded(true, for: adult.id))
        XCTAssertThrowsError(try value.setVisited(true, for: adult.id))

        try value.setVisitor(MuseumVisitor(age: 18, budgetMinutes: 1, walkingSeconds: 15))
        try value.planTour()
        XCTAssertEqual(value.tour, [painting.id, sculpture.id])
        XCTAssertEqual(value.tourDuration, 55, accuracy: 0.001)

        try value.setIncluded(true, for: vase.id)
        XCTAssertTrue(value.overBudget)
        var closed = try XCTUnwrap(value.gallery(upstairs.id))
        closed.isOpen = false
        try value.saveGallery(closed)
        XCTAssertEqual(Set(value.tour), Set([painting.id, vase.id]))
        XCTAssertFalse(value.overBudget)

        XCTAssertThrowsError(try value.removeGallery(upstairs.id))
        XCTAssertThrowsError(try value.saveGallery(MuseumGallery(name: "main gallery")))
        try value.removeGallery(upstairs.id, movingTo: main.id)
        XCTAssertEqual(value.exhibits.first(where: { $0.id == sculpture.id })?.galleryID, main.id)
        XCTAssertEqual(value.galleries.count, 1)
    }

    func testVisitsValidationAndAtomicFailures() throws {
        var value = try AudioMuseumProject(name: "Exhibition", track: tracks[0])
        XCTAssertThrowsError(try value.planTour())
        let first = MuseumExhibit(title: "First", start: 2, end: 12, viewingSeconds: 0, priority: 5)
        let second = MuseumExhibit(title: "Second", start: 20, end: 30, viewingSeconds: 0, priority: 2)
        try value.save(first)
        try value.save(second)
        try value.planTour()
        try value.setVisited(true, for: first.id)
        try value.setMode(.unvisited)
        XCTAssertEqual(value.playbackExhibits.map { $0.id }, [second.id])

        try value.planTour()
        XCTAssertEqual(value.tour, [second.id])
        try value.setVisited(true, for: second.id)
        let before = value
        XCTAssertThrowsError(try value.planTour())
        XCTAssertThrowsError(try value.save(MuseumExhibit(title: "Lost", start: 40, end: 45,
                                                         galleryID: UUID())))
        XCTAssertThrowsError(try value.save(MuseumExhibit(title: "Invalid", start: 40, end: 45,
                                                        priority: 6)))
        XCTAssertThrowsError(try value.setVisitor(MuseumVisitor(budgetMinutes: 0)))
        XCTAssertThrowsError(try value.saveGallery(MuseumGallery(name: "Sky", floor: 21)))
        XCTAssertEqual(value, before)

        try value.remove(first.id)
        XCTAssertEqual(value.visited, [second.id])
        try value.resetVisits()
        XCTAssertTrue(value.visited.isEmpty)
        try value.clearTour()
        XCTAssertTrue(value.tour.isEmpty)

        let gallery = try XCTUnwrap(value.galleries.first)
        try value.remove(second.id)
        try value.removeGallery(gallery.id)
        XCTAssertThrowsError(try value.save(first))
        XCTAssertThrowsError(try AudioMuseumProject(name: "Empty", track: tracks[2]))
    }

    func testTourPlaybackAndPersistence() throws {
        let id = try XCTUnwrap(model.add(try AudioMuseumProject(name: "Exhibition", track: tracks[0])))
        XCTAssertFalse(model.play(id))
        let first = MuseumExhibit(title: "First", start: 5, end: 15)
        let second = MuseumExhibit(title: "Second", start: 40, end: 50, loud: true)
        XCTAssertTrue(model.edit(id) {
            try $0.save(first)
            try $0.save(second)
            try $0.setIncluded(true, for: second.id)
        })
        XCTAssertFalse(model.edit(id) { try $0.select(first.id) })
        XCTAssertTrue(model.edit(id, undo: false) { try $0.select(second.id) })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 40, accuracy: 0.001)
        model.stop()

        XCTAssertTrue(model.edit(id) { try $0.setVisited(true, for: second.id) })
        let reloaded = AudioMuseumModel()
        reloaded.attach(StudyFileStore<AudioProjectState<AudioMuseumProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)

        XCTAssertTrue(model.edit(id) { try $0.setVisitor(MuseumVisitor(avoidLoud: true)) })
        XCTAssertTrue(try project().tour.isEmpty)
        XCTAssertFalse(model.play(id))
        XCTAssertTrue(model.edit(id) { try $0.setMode(.eligible) })
        XCTAssertEqual(try project().playbackSegments.map { $0.start }, [5])
        XCTAssertTrue(model.edit(id) { try $0.setMode(.all) })
        XCTAssertEqual(try project().playbackSegments.map { $0.start }, [5, 40])
    }

    func testTransferReplacementAndRecovery() throws {
        let id = try XCTUnwrap(model.add(try AudioMuseumProject(name: "Exhibition", track: tracks[0])))
        let early = MuseumExhibit(title: "Harbor, at dawn", start: 5, end: 10)
        let late = MuseumExhibit(title: "Night", start: 50, end: 60)
        XCTAssertTrue(model.edit(id) {
            try $0.save(early)
            try $0.save(late)
            try $0.setIncluded(true, for: early.id)
            try $0.setVisited(true, for: late.id)
        })
        let data = try project().documentData()
        let csv = String(decoding: try project().csvData(), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"Harbor, at dawn\""))
        XCTAssertTrue(csv.contains("\"Main Gallery\""))

        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: false) })
        XCTAssertEqual(try project().galleries.count, 1)
        XCTAssertEqual(try project().exhibits.count, 4)
        XCTAssertEqual(Set(try project().exhibits.map { $0.id }).count, 4)
        XCTAssertEqual(try project().tour.count, 2)
        XCTAssertEqual(try project().visited.count, 2)

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        var document = try JSONDecoder().decode(MuseumDocument.self, from: data)
        document.version = 2
        let unsupported = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        document.version = 1
        var conflict = document
        conflict.galleries[0].floor = 3
        let conflictData = try JSONEncoder().encode(conflict)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(conflictData, replacing: false) })
        var brokenReference = document
        brokenReference.exhibits[0].galleryID = UUID()
        let brokenReferenceData = try JSONEncoder().encode(brokenReference)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(brokenReferenceData, replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: false) })
        XCTAssertEqual(model.state, before)

        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(try project().exhibits.count, 2)
        XCTAssertTrue(try project().visited.isEmpty)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: true) })

        document.exhibits = [early]
        document.exhibits[0].galleryID = document.galleries[0].id
        document.tour = [early.id]
        document.visited = []
        let replacement = try JSONEncoder().encode(document)
        XCTAssertTrue(model.edit(id) { try $0.importDocument(replacement, replacing: true) })
        XCTAssertEqual(try project().exhibits.count, 1)

        try FileManager.default.removeItem(at: tracks[1].url)
        XCTAssertFalse(model.play(id))

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.clearTour() })
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.audioMuseumExhibitions.add(
            try AudioMuseumProject(name: "Attached", track: tracks[0])
        ))
        let saved = try StudyFileStore<AudioProjectState<AudioMuseumProject>>(
            fileURL: directory.appendingPathComponent("chapters-audio-museum.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
    }
}
