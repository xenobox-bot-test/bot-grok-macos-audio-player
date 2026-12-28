import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastDataNotebookTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: PodcastDataNotebookModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-data.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-data-\(UUID().uuidString)", isDirectory: true)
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
        model = PodcastDataNotebookModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastDataProject>>(fileURL: storeURL))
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
        try XCTUnwrap(model.add(try PodcastDataProject(name: "Data", track: tracks[0])))
    }

    private func project() throws -> PodcastDataProject {
        try XCTUnwrap(model.state.selected)
    }

    func testConversionsAndSummaryDetectDifferences() throws {
        var value = try PodcastDataProject(name: "  Distances  ", track: tracks[0])
        XCTAssertEqual(value.name, "Distances")
        let first = PodcastDataPoint(topic: " Route ", start: 10, end: 20, value: 1, unit: .kilometers)
        let second = PodcastDataPoint(topic: "route", start: 30, end: 40, value: 1000, unit: .meters)
        let third = PodcastDataPoint(topic: "Route", start: 50, end: 60, value: 3, unit: .miles)
        let temperature = PodcastDataPoint(topic: "Weather", start: 70, end: 80, value: 32, unit: .fahrenheit)
        try value.save(third)
        try value.save(first)
        try value.save(second)
        try value.save(temperature)

        XCTAssertEqual(value.points.map(\.start), [10, 30, 50, 70])
        XCTAssertEqual(value.points[0].topic, "Route")
        let summary = try XCTUnwrap(value.summaries.first)
        XCTAssertEqual(value.summaries.count, 2)
        XCTAssertEqual(summary.count, 3)
        XCTAssertEqual(summary.minimum, 1000, accuracy: 0.001)
        XCTAssertEqual(summary.maximum, 4828.032, accuracy: 0.001)
        XCTAssertEqual(summary.median, 1000, accuracy: 0.001)
        XCTAssertEqual(summary.average, (1000 + 1000 + 4828.032) / 3, accuracy: 0.001)
        XCTAssertEqual(summary.outliers, Set([third.id]))
        XCTAssertEqual(value.points[3].baseValue, 0, accuracy: 0.001)

        try value.convert(first.id, to: .miles)
        XCTAssertEqual(value.points[0].value, 1000 / 1609.344, accuracy: 0.000001)
        XCTAssertEqual(try PodcastDataUnit.celsius.convert(-40, to: .fahrenheit), -40, accuracy: 0.000001)
        XCTAssertEqual(try PodcastDataUnit.hours.convert(2, to: .minutes), 120, accuracy: 0.000001)

        let before = value
        XCTAssertThrowsError(try value.convert(first.id, to: .kilograms))
        XCTAssertEqual(value, before)
    }

    func testInvalidValuesLeaveProjectUnchanged() throws {
        let id = try create()
        let point = PodcastDataPoint(topic: "People", start: 10, end: 20, value: 5)
        XCTAssertTrue(model.edit(id) { try $0.save(point) })
        let before = model.state

        var invalid: [PodcastDataPoint] = []
        var item = point
        item.topic = " "
        invalid.append(item)
        item = point
        item.start = -1
        invalid.append(item)
        item = point
        item.end = 101
        invalid.append(item)
        item = point
        item.end = 10.05
        invalid.append(item)
        item = point
        item.value = .nan
        invalid.append(item)
        item = point
        item.value = -2
        invalid.append(item)
        item = PodcastDataPoint(topic: "Cold", start: 0, end: 5, value: -300, unit: .celsius)
        invalid.append(item)
        item = point
        item.verified = true
        invalid.append(item)

        for candidate in invalid {
            XCTAssertFalse(model.edit(id) { try $0.save(candidate) })
            XCTAssertNotNil(model.errorText)
            XCTAssertEqual(model.state, before)
        }
        for text in ["", "  ", "abc", "nan", "inf"] {
            XCTAssertThrowsError(try PodcastDataPoint.parseValue(text))
        }
        XCTAssertEqual(try PodcastDataPoint.parseValue(" -2.5 "), -2.5)
        XCTAssertFalse(model.edit(id) { try $0.setVerified(point.id, true) })
        XCTAssertFalse(model.edit(id) { try $0.remove(UUID()) })
        XCTAssertFalse(model.edit(id) {
            try $0.configure(mode: .dataOnly, group: nil, verifiedOnly: false, contextSeconds: 31, tolerance: 25)
        })
        XCTAssertThrowsError(try PodcastDataProject(name: "", track: tracks[0]))
        XCTAssertThrowsError(try PodcastDataProject(name: "Empty", track: tracks[2]))
        XCTAssertThrowsError(try audioProjectTrack(player, nil))
    }

    func testFilteredPlaybackMergesContextAndAdvances() throws {
        let id = try create()
        let a = PodcastDataPoint(topic: "Route", start: 10, end: 20, value: 2, unit: .kilometers,
                                 source: "Map", verified: true)
        let b = PodcastDataPoint(topic: "Route", start: 22, end: 30, value: 2100, unit: .meters,
                                 source: "Guide", verified: true)
        let c = PodcastDataPoint(topic: "Route", start: 60, end: 70, value: 2, unit: .kilometers,
                                 source: "Map", verified: true)
        let d = PodcastDataPoint(topic: "People", start: 80, end: 90, value: 12)
        XCTAssertTrue(model.edit(id) {
            try $0.save(a)
            try $0.save(b)
            try $0.save(c)
            try $0.save(d)
            try $0.configure(mode: .dataOnly, group: a.groupKey, verifiedOnly: true,
                             contextSeconds: 2, tolerance: 25)
        })
        XCTAssertEqual(try project().playbackSegments.map(\.start), [8, 58])
        XCTAssertEqual(try project().playbackSegments.map(\.end), [32, 72])
        XCTAssertEqual(try project().playbackDuration, 38, accuracy: 0.001)

        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 8, accuracy: 0.001)
        engine.currentTime = 32
        model.check()
        XCTAssertTrue(model.isActive)
        XCTAssertEqual(player.currentTime, 58, accuracy: 0.001)
        XCTAssertTrue(model.seek(id, to: 40))
        XCTAssertEqual(player.currentTime, 58, accuracy: 0.001)
        XCTAssertFalse(model.seek(id, to: 95))
        XCTAssertFalse(model.edit(id) { try $0.select(d.id) })

        engine.currentTime = 72
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().timeline.finished)
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 8, accuracy: 0.001)
    }

    func testEmptyFilteredPlaybackAndRemovingSelectedGroup() throws {
        let id = try create()
        XCTAssertTrue(model.edit(id) {
            try $0.configure(mode: .dataOnly, group: nil, verifiedOnly: false, contextSeconds: 0, tolerance: 25)
        })
        XCTAssertFalse(model.play(id))
        let point = PodcastDataPoint(topic: "People", start: 10, end: 20, value: 5)
        XCTAssertTrue(model.edit(id) {
            try $0.save(point)
            try $0.configure(mode: .dataOnly, group: point.groupKey, verifiedOnly: false,
                             contextSeconds: 0, tolerance: 25)
        })
        XCTAssertTrue(model.edit(id) { try $0.remove(point.id) })
        XCTAssertNil(try project().playbackGroup)
        XCTAssertFalse(model.play(id))
    }

    func testImportExportReplacementAndPersistence() throws {
        let id = try create()
        let a = PodcastDataPoint(topic: "=Distance", start: 5, end: 15, value: 4, unit: .kilometers,
                                 source: "Survey, 2026", note: "Said \"about four\"")
        let b = PodcastDataPoint(topic: "Weight", start: 40, end: 50, value: 70, unit: .kilograms)
        XCTAssertTrue(model.edit(id) {
            try $0.save(a)
            try $0.save(b)
        })
        let data = try project().documentData()
        let csv = String(decoding: try project().csvData(), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"'=Distance\""))
        XCTAssertTrue(csv.contains("\"Survey, 2026\""))

        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().points.count, 2)
        XCTAssertNotEqual(try project().points[0].id, a.id)
        XCTAssertEqual(try project().points[0].note, a.note)

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("broken".utf8), replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data(), replacing: false) })
        var document = try JSONDecoder().decode(PodcastDataDocument.self, from: data)
        document.version = 2
        let unsupported = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        XCTAssertEqual(model.state, before)

        let shorter = tracks[1]
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: shorter, removeOutOfRange: false) })
        XCTAssertEqual(model.state, before)
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: shorter, removeOutOfRange: true) })
        XCTAssertEqual(try project().points.count, 1)
        XCTAssertEqual(try project().audio.trackID, shorter.id)

        let reloaded = PodcastDataNotebookModel()
        reloaded.attach(StudyFileStore<AudioProjectState<PodcastDataProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)

        model.undo()
        XCTAssertEqual(try project().points.count, 2)

        let broken = Data("{".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.play(id))
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertTrue(model.state.projects.isEmpty)
    }

    func testMissingAudioAndPlayerStorage() throws {
        let id = try create()
        try FileManager.default.removeItem(at: tracks[0].url)
        XCTAssertFalse(model.play(id))
        XCTAssertNotNil(model.errorText)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.podcastDataNotebooks.add(
            try PodcastDataProject(name: "Attached", track: tracks[1])
        ))
        let saved = try StudyFileStore<AudioProjectState<PodcastDataProject>>(
            fileURL: directory.appendingPathComponent("chapters-podcast-data.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
    }
}
