import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class OralHistoryArchiveTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: OralHistoryArchiveModel!

    private var storeURL: URL { directory.appendingPathComponent("oral-history.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("oral-history-\(UUID().uuidString)", isDirectory: true)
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
        model = OralHistoryArchiveModel()
        model.attach(StudyFileStore<AudioProjectState<OralHistoryProject>>(fileURL: storeURL))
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
        try XCTUnwrap(model.add(try OralHistoryProject(name: "Archive", track: tracks[0])))
    }

    private func project() throws -> OralHistoryProject {
        try XCTUnwrap(model.state.selected)
    }

    func testChronologyConsentAndOverlappingRestrictedAudio() throws {
        let id = try create()
        let later = OralHistoryTestimony(title: "Opening the shop", narrator: "Anna", year: 1980,
                                         start: 10, end: 30, consent: .publicNamed)
        let earlier = OralHistoryTestimony(title: "Childhood", narrator: "Ben", year: 1950,
                                           start: 40, end: 50, consent: .publicNamed, embargoYear: 2030)
        let restricted = OralHistoryTestimony(title: "Family matter", narrator: "Anna", year: 1970,
                                              start: 18, end: 22, consent: .privateOnly)
        XCTAssertTrue(model.edit(id) {
            try $0.save(earlier)
            try $0.save(later)
            try $0.save(restricted)
            try $0.configure(mode: .shared, releaseYear: 2029, narrator: nil)
        })
        XCTAssertEqual(try project().testimonies.map { $0.start }, [10, 18, 40])
        XCTAssertEqual(try project().chronology.map { $0.year }, [1950, 1970, 1980])
        XCTAssertEqual(try project().playbackSegments.map { $0.start }, [10, 22])
        XCTAssertEqual(try project().playbackSegments.map { $0.end }, [18, 30])
        XCTAssertEqual(try project().sharedDuration, 16, accuracy: 0.001)
        XCTAssertFalse(model.edit(id) { try $0.select(earlier.id) })

        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
        engine.currentTime = 18
        model.check()
        XCTAssertEqual(player.currentTime, 22, accuracy: 0.001)

        XCTAssertTrue(model.edit(id) {
            try $0.configure(mode: .shared, releaseYear: 2030, narrator: nil)
        })
        XCTAssertEqual(try project().playbackSegments.map { $0.start }, [10, 22, 40])

        XCTAssertTrue(model.edit(id) { try $0.withdrawConsent(for: "anna") })
        XCTAssertEqual(try project().playbackSegments.map { $0.start }, [40])
        XCTAssertTrue(model.edit(id) { try $0.withdrawConsent(for: "Ben") })
        XCTAssertFalse(model.play(id))
    }

    func testNarratorFilteringRenamingSplittingAndRemoval() throws {
        var value = try OralHistoryProject(name: "Archive", track: tracks[0])
        let a = OralHistoryTestimony(title: "  Arrival  ", narrator: " Anna ", year: 1960,
                                     start: 10, end: 30, consent: .publicNamed, embargoYear: 2020)
        let b = OralHistoryTestimony(title: "Departure", narrator: "Ben", year: 1990, start: 40, end: 50)
        try value.save(a)
        try value.save(b)
        XCTAssertEqual(value.testimonies[0].title, "Arrival")
        XCTAssertEqual(value.narrators.map { $0.name }, ["Anna", "Ben"])

        try value.configure(mode: .privateReview, releaseYear: 2026, narrator: "Anna")
        XCTAssertEqual(value.chronology.map { $0.id }, [a.id])
        XCTAssertThrowsError(try value.select(b.id))

        try value.split(a.id, at: 20)
        XCTAssertEqual(value.testimonies.count, 3)
        XCTAssertEqual(value.testimonies[0].end, 20)
        XCTAssertEqual(value.testimonies[1].start, 20)
        XCTAssertEqual(value.testimonies[1].consent, .publicNamed)
        XCTAssertNotEqual(value.testimonies[1].id, a.id)

        try value.renameNarrator("Anna", to: "Anne")
        XCTAssertEqual(value.narratorFilter, "Anne")
        XCTAssertTrue(value.testimonies.prefix(2).allSatisfy { $0.consent == .pending && $0.embargoYear == nil })

        for testimony in value.testimonies where testimony.narrator == "Anne" {
            try value.remove(testimony.id)
        }
        XCTAssertNil(value.narratorFilter)
        XCTAssertEqual(value.testimonies.map { $0.id }, [b.id])
    }

    func testInvalidTestimoniesLeaveArchiveUnchanged() throws {
        var value = try OralHistoryProject(name: "Archive", track: tracks[0])
        let original = OralHistoryTestimony(title: "Memory", narrator: "Anna", start: 10, end: 20)
        try value.save(original)
        let before = value

        var candidates: [OralHistoryTestimony] = []
        var item = original
        item.title = " "
        candidates.append(item)
        item = original
        item.narrator = ""
        candidates.append(item)
        item = original
        item.year = 0
        candidates.append(item)
        item = original
        item.end = 101
        candidates.append(item)
        item = original
        item.start = .nan
        candidates.append(item)
        item = original
        item.embargoYear = 2030
        candidates.append(item)
        item = original
        item.consent = .publicNamed
        item.embargoYear = 10000
        candidates.append(item)

        for candidate in candidates {
            XCTAssertThrowsError(try value.save(candidate))
            XCTAssertEqual(value, before)
        }
        XCTAssertThrowsError(try value.split(original.id, at: 10))
        XCTAssertThrowsError(try value.configure(mode: .shared, releaseYear: 0, narrator: nil))
        XCTAssertThrowsError(try value.configure(mode: .shared, releaseYear: 2026, narrator: "Unknown"))
        XCTAssertThrowsError(try value.renameNarrator("Anna", to: " "))
        XCTAssertThrowsError(try value.remove(UUID()))
        XCTAssertEqual(value, before)
        XCTAssertThrowsError(try OralHistoryProject(name: "Empty", track: tracks[2]))
    }

    func testSharedExportsImportAndPersistence() throws {
        let id = try create()
        let anonymous = OralHistoryTestimony(
            title: "Anna remembers", narrator: "Anna", year: 1975, location: "Harbor, North",
            start: 5, end: 20, summary: "anna worked at the docks",
            privateNote: "Secret contact", consent: .publicAnonymous
        )
        let restricted = OralHistoryTestimony(title: "Hidden", narrator: "Ben", start: 15, end: 20,
                                              consent: .withdrawn)
        let late = OralHistoryTestimony(title: "Later", narrator: "Ben", start: 50, end: 60,
                                        consent: .publicNamed)
        XCTAssertTrue(model.edit(id) {
            try $0.save(anonymous)
            try $0.save(restricted)
            try $0.save(late)
        })

        let data = try project().documentData()
        let document = try JSONDecoder().decode(OralHistoryDocument.self, from: data)
        XCTAssertEqual(document.testimonies.count, 2)
        let shared = try XCTUnwrap(document.testimonies.first)
        XCTAssertEqual(shared.narrator, "Anonymous narrator")
        XCTAssertEqual(shared.title, "Anonymous narrator remembers")
        XCTAssertEqual(shared.summary, "Anonymous narrator worked at the docks")
        XCTAssertEqual(shared.end, 15)
        XCTAssertEqual(shared.privateNote, "")
        let csv = String(decoding: try project().csvData(), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"Harbor, North\""))
        XCTAssertFalse(csv.contains("Secret contact"))
        XCTAssertFalse(csv.contains("Hidden"))

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        var unsupported = document
        unsupported.version = 3
        let badVersion = try JSONEncoder().encode(unsupported)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(badVersion, replacing: true) })
        let shorter = tracks[1]
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: shorter, removeOutOfRange: false) })
        XCTAssertEqual(model.state, before)

        let reloaded = OralHistoryArchiveModel()
        reloaded.attach(StudyFileStore<AudioProjectState<OralHistoryProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)

        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: shorter, removeOutOfRange: true) })
        XCTAssertEqual(try project().testimonies.count, 2)
        XCTAssertTrue(try project().testimonies.allSatisfy { $0.consent == .pending })

        let shortened = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(model.state, shortened)
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: tracks[0], removeOutOfRange: false) })
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().testimonies.count, 2)
        XCTAssertTrue(try project().testimonies.allSatisfy { $0.consent == .pending })

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.remove(anonymous.id) })
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.oralHistoryArchives.add(
            try OralHistoryProject(name: "Attached", track: tracks[0])
        ))
        let saved = try StudyFileStore<AudioProjectState<OralHistoryProject>>(
            fileURL: directory.appendingPathComponent("chapters-oral-history.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
    }
}
