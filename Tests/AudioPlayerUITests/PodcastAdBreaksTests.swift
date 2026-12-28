import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastAdBreaksTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var tracks: [AudioTrack] = []
    private var model: PodcastAdBreaksModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-ad-breaks.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-ad-breaks-\(UUID().uuidString)", isDirectory: true)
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
        model = PodcastAdBreaksModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastAdBreaksProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func project() throws -> PodcastAdBreaksProject {
        try XCTUnwrap(model.state.selected)
    }

    func testPriorityFillingCompetitorSeparationAndLocking() throws {
        var value = try PodcastAdBreaksProject(name: "Ads", track: tracks[0])
        let first = PodcastAdBreak(title: "Opening", start: 10, end: 20)
        let second = PodcastAdBreak(title: "Closing", start: 40, end: 50)
        try value.save(second)
        try value.save(first)
        let low = PodcastAdSpot(title: "Tea", advertiser: "Leaf", category: "Drinks", duration: 4, priority: 1)
        let high = PodcastAdSpot(title: "Coffee", advertiser: "Bean", category: "Drinks", duration: 6, priority: 5)
        let book = PodcastAdSpot(title: "Novel", advertiser: "Pages", category: "Books", duration: 4, priority: 3)
        try value.saveSpot(low)
        try value.saveSpot(high)
        try value.saveSpot(book)

        XCTAssertEqual(try value.autoFill(), 3)
        XCTAssertEqual(value.breaks.map { $0.id }, [first.id, second.id])
        XCTAssertEqual(value.breaks[0].spotIDs, [high.id, book.id])
        XCTAssertEqual(value.breaks[1].spotIDs, [low.id])
        XCTAssertEqual(value.totalAdvertisingDuration, 14)
        XCTAssertEqual(value.remainingDuration(in: value.breaks[0]), 0)

        try value.moveSpot(book.id, by: -1)
        XCTAssertEqual(value.breaks[0].spotIDs, [book.id, high.id])
        XCTAssertThrowsError(try value.moveSpot(book.id, by: -1))
        try value.setLocked(first.id, locked: true)
        XCTAssertThrowsError(try value.unassign(book.id))
        XCTAssertThrowsError(try value.remove(first.id))
        XCTAssertThrowsError(try value.removeSpot(book.id))
        XCTAssertThrowsError(try value.assign(book.id, to: second.id))

        try value.setFilter(.locked)
        XCTAssertEqual(value.visibleBreaks.map { $0.id }, [first.id])
        XCTAssertThrowsError(try value.select(second.id))
        try value.setLocked(first.id, locked: false)
        try value.assign(book.id, to: second.id)
        XCTAssertEqual(value.breaks[1].spotIDs, [low.id, book.id])
        try value.remove(second.id)
        XCTAssertEqual(value.unassignedSpots.map { $0.id }, [low.id, book.id])
    }

    func testRulesAndValidationAreAtomic() throws {
        var value = try PodcastAdBreaksProject(name: "Rules", track: tracks[0])
        let first = PodcastAdBreak(title: "First", start: 10, end: 20)
        let second = PodcastAdBreak(title: "Second", start: 25, end: 35)
        try value.save(first)
        try value.save(second)
        let a = PodcastAdSpot(title: "A", advertiser: "Acme", category: "Shoes", duration: 3)
        let b = PodcastAdSpot(title: "B", advertiser: "Other", category: "shoes", duration: 3)
        let c = PodcastAdSpot(title: "C", advertiser: "ACME", category: "Hats", duration: 3)
        try value.saveSpot(a)
        try value.saveSpot(b)
        try value.saveSpot(c)
        try value.assign(a.id, to: first.id)
        XCTAssertThrowsError(try value.assign(b.id, to: first.id))
        try value.configure(minimumSeparation: 5, separateCompetitors: false)
        try value.assign(b.id, to: first.id)

        let before = value
        XCTAssertThrowsError(try value.assign(c.id, to: first.id))
        XCTAssertThrowsError(try value.configure(minimumSeparation: 6, separateCompetitors: false))
        XCTAssertThrowsError(try value.configure(minimumSeparation: 5, separateCompetitors: true))
        XCTAssertThrowsError(try value.configure(minimumSeparation: .nan, separateCompetitors: false))
        XCTAssertThrowsError(try value.save(PodcastAdBreak(title: "Overlap", start: 19, end: 22)))
        XCTAssertThrowsError(try value.setLocked(second.id, locked: true))
        var longer = a
        longer.duration = 20
        XCTAssertThrowsError(try value.saveSpot(longer))
        XCTAssertThrowsError(try value.saveSpot(PodcastAdSpot(title: "Bad", advertiser: "X", duration: 0)))
        XCTAssertThrowsError(try value.saveSpot(PodcastAdSpot(title: "Bad", advertiser: "X", priority: 6)))
        XCTAssertEqual(value, before)

        try value.removeSpot(a.id)
        XCTAssertEqual(value.breaks[0].spotIDs, [b.id])
        let csv = String(decoding: value.csvData(), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"Other\""))
        XCTAssertTrue(csv.contains("\"Second\""))
    }

    func testGenerationAndImportMapping() throws {
        var value = try PodcastAdBreaksProject(name: "Generate", track: tracks[0])
        XCTAssertEqual(try value.generateBreaks(count: 2, length: 10), 2)
        XCTAssertEqual(value.breaks.map { $0.start }, [20.0, 70.0])
        XCTAssertEqual(value.breaks.map { $0.end }, [30.0, 80.0])
        XCTAssertThrowsError(try value.generateBreaks(count: 2, length: 10))
        XCTAssertThrowsError(try value.generateBreaks(count: 0, length: 10))
        XCTAssertThrowsError(try value.generateBreaks(count: 20, length: 10))

        let spot = PodcastAdSpot(title: "Spot", advertiser: "Acme", duration: 3)
        try value.saveSpot(spot)
        try value.assign(spot.id, to: value.breaks[0].id)
        let firstID = value.breaks[0].id
        try value.setLocked(firstID, locked: true)
        let data = try value.documentData()
        XCTAssertThrowsError(try value.importDocument(data, replacing: true))
        var replacement = value
        let later = PodcastAdSpot(title: "Later", advertiser: "Other", duration: 2)
        try replacement.saveSpot(later)
        try replacement.assign(later.id, to: replacement.breaks[1].id)
        try replacement.setLocked(replacement.breaks[1].id, locked: true)
        XCTAssertThrowsError(try replacement.replaceAudio(with: tracks[1], removeOutOfRange: true))

        var target = try PodcastAdBreaksProject(name: "Imported", track: tracks[0])
        try target.importDocument(data, replacing: false)
        let importedSpot = try XCTUnwrap(target.spots.first)
        XCTAssertNotEqual(importedSpot.id, spot.id)
        XCTAssertEqual(target.breaks[0].spotIDs, [importedSpot.id])
        XCTAssertTrue(target.breaks[0].locked)

        var other = try PodcastAdBreaksProject(name: "Other", track: tracks[0])
        try other.configure(minimumSeparation: 2, separateCompetitors: false)
        try other.save(PodcastAdBreak(title: "Other", start: 40, end: 45))
        let before = target
        XCTAssertThrowsError(try target.importDocument(try other.documentData(), replacing: false))
        XCTAssertEqual(target, before)
    }

    func testDocumentTransferPlaybackAndReplacement() throws {
        let early = PodcastAdBreak(title: "Early", start: 5, end: 10)
        let late = PodcastAdBreak(title: "Late", start: 50, end: 60)
        let id = try XCTUnwrap(model.add(try PodcastAdBreaksProject(name: "Transfer", track: tracks[0])))
        XCTAssertFalse(model.play(id))
        XCTAssertTrue(model.edit(id) { try $0.save(late) })
        XCTAssertTrue(model.edit(id) { try $0.save(early) })
        let data = try project().documentData()
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().breaks.count, 2)
        XCTAssertEqual(try project().breaks.map { $0.start }, [5.0, 50.0])
        XCTAssertNotEqual(try project().breaks.first?.id, early.id)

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
        XCTAssertEqual(try project().breaks.count, 1)
        XCTAssertEqual(try project().audio.trackID, tracks[1].id)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertTrue(model.play(id))
        model.stop()
        try FileManager.default.removeItem(at: tracks[1].url)
        XCTAssertFalse(model.play(id))
        XCTAssertThrowsError(try PodcastAdBreaksProject(name: "Empty", track: tracks[2]))
        XCTAssertThrowsError(try PodcastAdBreaksProject(name: " ", track: tracks[0]))
    }

    func testPersistenceUndoAndCorruptedStoreRecovery() throws {
        let early = PodcastAdBreak(title: "Early", start: 5, end: 10)
        let late = PodcastAdBreak(title: "Late", start: 50, end: 60)
        let id = try XCTUnwrap(model.add(try PodcastAdBreaksProject(name: "Saved", track: tracks[0])))
        XCTAssertTrue(model.edit(id) { try $0.save(early) })
        let savedState = model.state
        XCTAssertTrue(model.edit(id) { try $0.save(late) })
        model.undo()
        XCTAssertEqual(model.state, savedState)

        let reloaded = PodcastAdBreaksModel()
        reloaded.attach(StudyFileStore<AudioProjectState<PodcastAdBreaksProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)
        let encoded = try JSONEncoder().encode(try project())
        XCTAssertEqual(try JSONDecoder().decode(PodcastAdBreaksProject.self, from: encoded), try project())

        var damaged = try project()
        damaged.id = UUID()
        damaged.breaks[0].end = 1000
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
        var attachedProject = try PodcastAdBreaksProject(name: "Attached", track: tracks[0])
        try attachedProject.save(early)
        let attached = try XCTUnwrap(player.podcastAdBreaks.add(attachedProject))
        let saved = try StudyFileStore<AudioProjectState<PodcastAdBreaksProject>>(
            fileURL: directory.appendingPathComponent("chapters-podcast-ad-breaks.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
        XCTAssertEqual(saved?.projects.first, attachedProject)
    }
}
