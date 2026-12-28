import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastLectureOutlineTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: PodcastLectureOutlineModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-lecture-outline.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-lecture-outline-\(UUID().uuidString)", isDirectory: true)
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
        model = PodcastLectureOutlineModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastLectureOutlineProject>>(fileURL: storeURL))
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
        try XCTUnwrap(model.add(try PodcastLectureOutlineProject(name: "Lecture", track: tracks[0])))
    }

    private func project() throws -> PodcastLectureOutlineProject {
        try XCTUnwrap(model.state.selected)
    }

    func testHierarchyCollapseSplitAndDelete() throws {
        let id = try create()
        let root = LectureOutlineNode(title: "Introduction", start: 0, end: 60)
        let first = LectureOutlineNode(parentID: root.id, title: "Background", start: 0, end: 20)
        let second = LectureOutlineNode(parentID: root.id, title: "Method", start: 30, end: 50)
        XCTAssertTrue(model.edit(id) {
            try $0.save(root)
            try $0.save(first)
            try $0.save(second)
        })
        XCTAssertEqual(try project().rows.map(\.number), ["1", "1.1", "1.2"])
        XCTAssertEqual(try project().uncoveredRanges, [ListenerTimeRange(60, 100)])

        XCTAssertTrue(model.edit(id) { try $0.setCollapsed(root.id, collapsed: true) })
        XCTAssertEqual(try project().visibleRows.map(\.id), [root.id])
        XCTAssertFalse(model.edit(id) { try $0.split(root.id, at: 40, secondTitle: "Crossing") })
        XCTAssertTrue(model.edit(id) { try $0.split(root.id, at: 25, secondTitle: "Details") })
        let split = try project()
        let details = try XCTUnwrap(split.nodes.first(where: { $0.title == "Details" }))
        XCTAssertEqual(details.start, 25)
        XCTAssertEqual(details.end, 60)
        XCTAssertEqual(split.nodes.first(where: { $0.id == second.id })?.parentID, details.id)
        XCTAssertEqual(split.nodes.first(where: { $0.id == first.id })?.parentID, root.id)

        XCTAssertTrue(model.edit(id) { try $0.promote(second.id) })
        XCTAssertNil(try project().nodes.first(where: { $0.id == second.id })?.parentID)
        XCTAssertTrue(model.edit(id) { try $0.indent(second.id) })
        XCTAssertEqual(try project().nodes.first(where: { $0.id == second.id })?.parentID, details.id)

        XCTAssertTrue(model.edit(id) {
            try $0.focus(details.id)
            try $0.remove(details.id, keepChildren: true)
        })
        XCTAssertNil(try project().focusedID)
        XCTAssertEqual(try project().mode, .entireEpisode)
        XCTAssertNil(try project().nodes.first(where: { $0.id == second.id })?.parentID)

        XCTAssertTrue(model.edit(id) { try $0.remove(root.id) })
        XCTAssertEqual(try project().nodes.map(\.id), [second.id])
        model.undo()
        XCTAssertEqual(try project().nodes.count, 3)
    }

    func testFocusedAndReviewPlayback() throws {
        let id = try create()
        XCTAssertTrue(model.edit(id) { try $0.divideEpisode(into: 4) })
        let nodes = try project().nodes
        XCTAssertEqual(nodes.map(\.start), [0, 25, 50, 75])
        XCTAssertEqual(nodes.map(\.end), [25, 50, 75, 100])
        XCTAssertFalse(model.edit(id) { try $0.divideEpisode(into: 2) })

        XCTAssertTrue(model.edit(id) { try $0.setMode(.needsReview) })
        XCTAssertFalse(model.play(id))
        XCTAssertTrue(model.edit(id) {
            try $0.markBranch(nodes[1].id, as: .needsReview)
            try $0.markBranch(nodes[3].id, as: .needsReview)
        })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 25, accuracy: 0.001)
        engine.currentTime = 50
        model.check()
        XCTAssertEqual(player.currentTime, 75, accuracy: 0.001)
        engine.currentTime = 100
        model.check()
        XCTAssertFalse(model.isActive)

        XCTAssertTrue(model.edit(id) { try $0.focus(nodes[2].id) })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 50, accuracy: 0.001)
        XCTAssertFalse(model.edit(id) { try $0.select(nodes[0].id) })
        XCTAssertTrue(model.edit(id) { try $0.markBranch(nodes[2].id, as: .understood) })
        XCTAssertEqual(try project().understoodFraction, 0.25, accuracy: 0.001)
        try FileManager.default.removeItem(at: tracks[0].url)
        XCTAssertFalse(model.play(id))
    }

    func testInvalidHierarchyAndReplacement() throws {
        let id = try create()
        let root = LectureOutlineNode(title: "Root", start: 0, end: 20)
        let child = LectureOutlineNode(parentID: root.id, title: "Child", start: 5, end: 10)
        let late = LectureOutlineNode(title: "Late", start: 40, end: 80)
        let lateChild = LectureOutlineNode(parentID: late.id, title: "Late child", start: 45, end: 50)
        XCTAssertTrue(model.edit(id) {
            try $0.save(root)
            try $0.save(child)
            try $0.save(late)
            try $0.save(lateChild)
        })
        let before = model.state
        var cycle = root
        cycle.parentID = child.id
        let invalid = [
            cycle,
            LectureOutlineNode(title: " ", start: 0, end: 5),
            LectureOutlineNode(title: "Outside", start: 90, end: 101),
            LectureOutlineNode(parentID: root.id, title: "Beyond parent", start: 10, end: 25),
            LectureOutlineNode(parentID: UUID(), title: "Orphan", start: 0, end: 5),
            LectureOutlineNode(title: "Infinite", start: 0, end: .infinity)
        ]
        for node in invalid {
            XCTAssertFalse(model.edit(id) { try $0.save(node) })
            XCTAssertEqual(model.state, before)
        }
        XCTAssertFalse(model.edit(id) { try $0.promote(root.id) })
        XCTAssertFalse(model.edit(id) { try $0.indent(root.id) })
        XCTAssertFalse(model.edit(id) { try $0.split(root.id, at: 10, secondTitle: "") })
        XCTAssertFalse(model.edit(id) { try $0.focus(UUID()) })
        let shorter = tracks[1]
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: shorter, removeOutOfRange: false) })
        XCTAssertEqual(model.state, before)
        XCTAssertThrowsError(try PodcastLectureOutlineProject(name: "", track: tracks[0]))
        XCTAssertThrowsError(try PodcastLectureOutlineProject(name: "Empty", track: tracks[2]))
        XCTAssertThrowsError(try audioProjectTrack(player, nil))

        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: shorter, removeOutOfRange: true) })
        XCTAssertEqual(try project().nodes.map(\.id), [root.id, child.id])
    }

    func testTransferPersistenceAndCorruptStorage() throws {
        let id = try create()
        let root = LectureOutlineNode(title: "Energy, motion", start: 0, end: 50, summary: "Overview")
        let child = LectureOutlineNode(parentID: root.id, title: "Kinetic energy", start: 10, end: 20)
        XCTAssertTrue(model.edit(id) {
            try $0.save(root)
            try $0.save(child)
        })
        let data = try project().documentData()
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: false) })
        let merged = try project()
        XCTAssertEqual(merged.nodes.count, 4)
        XCTAssertEqual(Set(merged.nodes.map(\.id)).count, 4)
        XCTAssertEqual(merged.children(of: nil).count, 2)
        for node in merged.nodes where node.parentID != nil {
            XCTAssertEqual(merged.path(to: node.id).first?.title, "Energy, motion")
        }
        XCTAssertTrue(String(decoding: merged.csvData(), as: UTF8.self).contains("\"Energy, motion\""))
        XCTAssertTrue(String(decoding: try merged.outlineData(), as: UTF8.self).contains("    - 1.1 Kinetic energy"))

        XCTAssertTrue(model.edit(id) {
            try $0.focus(root.id)
            try $0.importDocument(data, replacing: true)
        })
        XCTAssertEqual(try project().nodes.count, 2)
        XCTAssertEqual(try project().mode, .entireEpisode)

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("damaged".utf8), replacing: true) })
        var document = try JSONDecoder().decode(PodcastLectureDocument.self, from: data)
        document.nodes[0].parentID = child.id
        document.nodes[1].start = 0
        document.nodes[1].end = 50
        let cyclic = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(cyclic, replacing: true) })
        document.version = 3
        let unsupported = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        XCTAssertEqual(model.state, before)

        let reloaded = PodcastLectureOutlineModel()
        reloaded.attach(StudyFileStore<AudioProjectState<PodcastLectureOutlineProject>>(fileURL: storeURL))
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
