import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastVersionAlignmentTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var tracks: [AudioTrack] = []
    private var model: PodcastVersionAlignmentModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-version-alignment.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-version-alignment-\(UUID().uuidString)", isDirectory: true)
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
        model = PodcastVersionAlignmentModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastVersionAlignmentProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func project() throws -> PodcastVersionAlignmentProject {
        try XCTUnwrap(model.state.selected)
    }

    private func aligned() throws -> PodcastVersionAlignmentProject {
        var value = try PodcastVersionAlignmentProject(name: "Alignment", track: tracks[0])
        try value.configureRevised(title: "Edited episode", duration: 80)
        try value.saveCut(PodcastVersionCut(label: "Removed introduction", start: 20, end: 40))
        try value.addEndpointAnchors()
        return value
    }

    func testForwardAndReverseMappingAcrossRemovedSections() throws {
        var value = try aligned()
        XCTAssertEqual(try value.revisedTime(for: 0), 0, accuracy: 0.0001)
        XCTAssertEqual(try value.revisedTime(for: 10), 10, accuracy: 0.0001)
        XCTAssertEqual(try value.revisedTime(for: 40), 20, accuracy: 0.0001)
        XCTAssertEqual(try value.revisedTime(for: 70), 50, accuracy: 0.0001)
        XCTAssertEqual(try value.revisedTime(for: 100), 80, accuracy: 0.0001)
        XCTAssertThrowsError(try value.revisedTime(for: 20))
        XCTAssertThrowsError(try value.revisedTime(for: 30))
        for time in [0.0, 5.0, 19.0, 40.0, 55.0, 99.0, 100.0] {
            let mapped = try value.revisedTime(for: time)
            XCTAssertEqual(try value.originalTime(for: mapped), time, accuracy: 0.0001)
        }
        XCTAssertTrue(value.unusualIntervals().isEmpty)

        try value.configureRevised(title: "Longer episode", duration: 160)
        var last = value.anchors[1]
        last.revised = 160
        try value.saveAnchor(last)
        XCTAssertEqual(value.unusualIntervals().count, 1)
        XCTAssertEqual(try value.revisedTime(for: 50), 60, accuracy: 0.0001)
        XCTAssertEqual(try value.originalTime(for: 60), 50, accuracy: 0.0001)
    }

    func testMarkersBatchEditingAndRemoval() throws {
        var value = try aligned()
        try value.addMarkers(from: "1:10 | Later topic\n\n5 | Opening\n30 | Cut topic")
        XCTAssertEqual(value.markers.map { $0.title }, ["Opening", "Cut topic", "Later topic"])
        var marker = value.markers[0]
        marker.title = "  Welcome  "
        marker.position = 50
        try value.saveMarker(marker)
        XCTAssertEqual(value.markers.map { $0.title }, ["Cut topic", "Welcome", "Later topic"])

        let csv = String(decoding: value.csvData(), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"Welcome\",\"50.0\",\"30.0\",\"mapped\""))
        XCTAssertTrue(csv.contains("Removed introduction"))

        try value.select(marker.id)
        XCTAssertEqual(value.position, 50)
        try value.preparePlayback()
        XCTAssertEqual(try value.playbackCursor().segment.start, 50)

        try value.removeMarker(marker.id)
        try value.removeCut(value.cuts[0].id)
        try value.removeAnchor(value.anchors[0].id)
        XCTAssertEqual(value.markers.count, 2)
        XCTAssertTrue(value.cuts.isEmpty)
        XCTAssertEqual(value.anchors.count, 1)
        XCTAssertThrowsError(try value.revisedTime(for: 10))
        XCTAssertThrowsError(try value.removeMarker(marker.id))
    }

    func testInvalidChangesLeaveAlignmentUnchanged() throws {
        var value = try aligned()
        let before = value
        XCTAssertThrowsError(try value.saveAnchor(PodcastVersionAnchor(label: "Inside cut", original: 25, revised: 20)))
        XCTAssertThrowsError(try value.saveAnchor(PodcastVersionAnchor(label: "Backwards", original: 10, revised: 90)))
        XCTAssertThrowsError(try value.saveAnchor(PodcastVersionAnchor(label: "Duplicate", original: 0, revised: 5)))
        XCTAssertThrowsError(try value.saveCut(PodcastVersionCut(label: "Overlap", start: 30, end: 50)))
        XCTAssertThrowsError(try value.saveCut(PodcastVersionCut(label: "Covers anchor", start: 0, end: 5)))
        XCTAssertThrowsError(try value.saveMarker(PodcastVersionMarker(title: " ", position: 5)))
        XCTAssertThrowsError(try value.saveMarker(PodcastVersionMarker(title: "End", position: 100)))
        XCTAssertThrowsError(try value.addMarkers(from: "5 | Valid\ninvalid"))
        XCTAssertThrowsError(try value.addMarkers(from: ""))
        XCTAssertThrowsError(try value.shiftRevisedAnchors(by: -1))
        XCTAssertThrowsError(try value.shiftRevisedAnchors(by: .nan))
        XCTAssertThrowsError(try value.configureRevised(title: "Short", duration: 30))
        XCTAssertThrowsError(try value.addEndpointAnchors())
        XCTAssertThrowsError(try value.revisedTime(for: .infinity))
        XCTAssertThrowsError(try value.originalTime(for: -1))
        XCTAssertEqual(value, before)

        var shifted = value
        try shifted.configureRevised(title: "Extended", duration: 90)
        try shifted.shiftRevisedAnchors(by: 5)
        XCTAssertEqual(shifted.anchors.map { $0.revised }, [5.0, 85.0])
        XCTAssertEqual(try shifted.revisedTime(for: 0), 5, accuracy: 0.0001)
        XCTAssertThrowsError(try shifted.originalTime(for: 0))
        XCTAssertThrowsError(try PodcastVersionAlignmentProject(name: "Empty", track: tracks[2]))
        XCTAssertThrowsError(try PodcastVersionAlignmentProject(name: " ", track: tracks[0]))
    }

    func testDocumentTransferAndAudioReplacement() throws {
        var source = try aligned()
        try source.saveMarker(PodcastVersionMarker(title: "Topic", position: 50))
        let data = try source.documentData()
        let id = try XCTUnwrap(model.add(try PodcastVersionAlignmentProject(name: "Imported", track: tracks[0])))
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: false) })
        XCTAssertEqual(try project().revisedTitle, "Edited episode")
        XCTAssertEqual(try project().revisedDuration, 80)
        XCTAssertNotEqual(try project().anchors.first?.id, source.anchors.first?.id)
        XCTAssertEqual(try project().revisedTime(for: 50), 30)

        var additional = try PodcastVersionAlignmentProject(name: "Additional", track: tracks[0])
        try additional.configureRevised(title: "Edited episode", duration: 80)
        try additional.saveMarker(PodcastVersionMarker(title: "Earlier", position: 5))
        let extra = try additional.documentData()
        XCTAssertTrue(model.edit(id) { try $0.importDocument(extra, replacing: false) })
        XCTAssertEqual(try project().markers.map { $0.title }, ["Earlier", "Topic"])

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: false) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data(), replacing: true) })
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["version"] = 2
        let unsupported = try JSONSerialization.data(withJSONObject: object)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        object["version"] = 1
        object["revisedDuration"] = 10
        let invalid = try JSONSerialization.data(withJSONObject: object)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(invalid, replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: false) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[2], removeOutOfRange: true) })
        XCTAssertEqual(model.state, before)

        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(try project().anchors.map { $0.label }, ["Beginning"])
        XCTAssertTrue(try project().cuts.isEmpty)
        XCTAssertEqual(try project().markers.map { $0.title }, ["Earlier"])
        XCTAssertTrue(model.play(id))
        model.stop()
        try FileManager.default.removeItem(at: tracks[1].url)
        XCTAssertFalse(model.play(id))
    }

    func testPersistenceUndoAndCorruptedStoreRecovery() throws {
        let id = try XCTUnwrap(model.add(try PodcastVersionAlignmentProject(name: "Saved", track: tracks[0])))
        XCTAssertTrue(model.edit(id) { try $0.saveMarker(PodcastVersionMarker(title: "Early", position: 5)) })
        let savedState = model.state
        XCTAssertTrue(model.edit(id) { try $0.saveMarker(PodcastVersionMarker(title: "Late", position: 50)) })
        model.undo()
        XCTAssertEqual(model.state, savedState)

        let reloaded = PodcastVersionAlignmentModel()
        reloaded.attach(StudyFileStore<AudioProjectState<PodcastVersionAlignmentProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)
        let encoded = try JSONEncoder().encode(try project())
        XCTAssertEqual(try JSONDecoder().decode(PodcastVersionAlignmentProject.self, from: encoded), try project())

        var damaged = try project()
        damaged.id = UUID()
        damaged.markers[0].position = 1000
        let readableObject = try JSONSerialization.jsonObject(with: encoded)
        let damagedObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(damaged))
        let mixed = try JSONSerialization.data(withJSONObject: [
            "projects": [readableObject, damagedObject],
            "selectedID": damaged.id.uuidString
        ] as [String: Any])
        try mixed.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.saveMarker(PodcastVersionMarker(title: "Late", position: 50)) })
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
        var attachedProject = try PodcastVersionAlignmentProject(name: "Attached", track: tracks[0])
        try attachedProject.saveMarker(PodcastVersionMarker(title: "Early", position: 5))
        let attached = try XCTUnwrap(player.podcastVersionAlignments.add(attachedProject))
        let saved = try StudyFileStore<AudioProjectState<PodcastVersionAlignmentProject>>(
            fileURL: directory.appendingPathComponent("chapters-podcast-version-alignment.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
        XCTAssertEqual(saved?.projects.first, attachedProject)
    }
}
