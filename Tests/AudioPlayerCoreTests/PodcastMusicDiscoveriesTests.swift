import Foundation
import XCTest
@testable import AudioPlayerCore

final class PodcastMusicDiscoveriesTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    private func episode(_ title: String = "Morning Show") -> AudioTrack {
        AudioTrack(url: URL(fileURLWithPath: "/tmp/" + title + ".mp3"), title: title, album: "Daily", duration: 1_200, kind: .podcast)
    }

    private func song() -> AudioTrack {
        AudioTrack(url: URL(fileURLWithPath: "/tmp/blue-sky.mp3"), title: "Blue Sky", artist: "The Rivers", duration: 180, kind: .music)
    }

    func testCaptureIdentificationAndDuplicateDetection() throws {
        var state = PodcastMusicState()
        let track = episode()
        let id = try state.capture(PodcastGlossarySource(track: track, timestamp: 30), notes: "  Piano intro  ", now: date)
        XCTAssertEqual(state.discoveries[0].status, .unidentified)
        XCTAssertEqual(state.discoveries[0].notes, "Piano intro")
        XCTAssertEqual(state.discoveries[0].displayTitle, "Unknown Music")
        XCTAssertThrowsError(try state.capture(PodcastGlossarySource(track: track, timestamp: 31), notes: "", now: date))
        XCTAssertThrowsError(try state.setStatus(.identified, for: id, now: date))

        var identified = state.discoveries[0]
        identified.title = " Blue Sky "
        identified.artist = "The Rivers"
        identified.status = .identified
        try state.save(identified, now: date)
        XCTAssertEqual(state.discoveries[0].title, "Blue Sky")

        let duplicate = PodcastMusicDiscovery(title: "BLUE SKY", artist: "the rivers", status: .identified, occurrences: identified.occurrences)
        XCTAssertThrowsError(try state.save(duplicate, now: date))
        XCTAssertEqual(state.discoveries.count, 1)
    }

    func testOccurrencesAndRemoval() throws {
        var state = PodcastMusicState()
        let first = episode()
        let second = episode("Evening Show")
        let initial = try PodcastGlossarySource(track: first, timestamp: 10)
        let id = try state.capture(initial, notes: "", now: date)
        let next = try PodcastGlossarySource(track: second, timestamp: 20)
        try state.addOccurrence(next, to: id, now: date)
        XCTAssertThrowsError(try state.addOccurrence(PodcastGlossarySource(track: second, timestamp: 21), to: id, now: date))
        XCTAssertEqual(state.discoveries[0].occurrences.count, 2)
        try state.removeOccurrence(initial.id, from: id, now: date)
        XCTAssertEqual(state.discoveries[0].occurrences.map(\.id), [next.id])
        XCTAssertThrowsError(try state.removeOccurrence(next.id, from: id, now: date))
        try state.remove(id)
        XCTAssertTrue(state.discoveries.isEmpty)
        XCTAssertThrowsError(try state.remove(id))
    }

    func testMergePreservesMetadataAndReferences() throws {
        var state = PodcastMusicState()
        let first = episode()
        let local = song()
        let shared = try PodcastGlossarySource(track: first, timestamp: 10)
        let unknown = PodcastMusicDiscovery(notes: "Heard at opening", favorite: true, occurrences: [shared], createdAt: date)
        let known = PodcastMusicDiscovery(
            title: "Blue Sky", artist: "The Rivers", genre: "Indie", collection: "Morning",
            status: .identified, localTrackID: local.id,
            occurrences: [shared, try PodcastGlossarySource(track: first, timestamp: 100)],
            createdAt: date
        )
        try state.save(unknown, now: date)
        try state.save(known, now: date)
        XCTAssertThrowsError(try state.merge(unknown.id, into: unknown.id, now: date))
        try state.merge(known.id, into: unknown.id, now: date)
        let merged = try XCTUnwrap(state.discoveries.first)
        XCTAssertEqual(state.discoveries.count, 1)
        XCTAssertEqual(merged.title, "Blue Sky")
        XCTAssertEqual(merged.status, .identified)
        XCTAssertEqual(merged.localTrackID, local.id)
        XCTAssertTrue(merged.favorite)
        XCTAssertEqual(merged.occurrences.count, 2)
        XCTAssertNoThrow(try state.validate())
    }

    func testFilteringAndSorting() throws {
        var state = PodcastMusicState()
        let first = episode()
        let second = episode("Evening Show")
        let a = PodcastMusicDiscovery(title: "Blue Sky", artist: "The Rivers", genre: "Indie", collection: "Morning", status: .identified, favorite: true, occurrences: [try PodcastGlossarySource(track: first, timestamp: 0)])
        let b = PodcastMusicDiscovery(title: "Amber", artist: "Zed", genre: "Jazz", collection: "Evening", status: .identified, occurrences: [try PodcastGlossarySource(track: second, timestamp: 0)])
        let c = PodcastMusicDiscovery(notes: "Whistling", occurrences: [try PodcastGlossarySource(track: first, timestamp: 50)])
        try state.save(a, now: date)
        try state.save(b, now: date.addingTimeInterval(1))
        try state.save(c, now: date.addingTimeInterval(2))

        var filter = PodcastMusicFilter()
        XCTAssertEqual(state.filtered(filter).map(\.id), [c.id, b.id, a.id])
        filter.sort = .title
        XCTAssertEqual(state.filtered(filter).map(\.id), [b.id, a.id, c.id])
        filter.query = "rivers morning"
        XCTAssertEqual(state.filtered(filter).map(\.id), [a.id])
        filter = PodcastMusicFilter()
        filter.status = .unidentified
        XCTAssertEqual(state.filtered(filter).map(\.id), [c.id])
        filter = PodcastMusicFilter()
        filter.genre = "jazz"
        filter.collection = "evening"
        XCTAssertEqual(state.filtered(filter).map(\.id), [b.id])
        filter = PodcastMusicFilter()
        filter.favoritesOnly = true
        filter.currentEpisode = first.id
        XCTAssertEqual(state.filtered(filter).map(\.id), [a.id])
        XCTAssertEqual(state.genres, ["Indie", "Jazz"])
        XCTAssertEqual(state.collections, ["Evening", "Morning"])
    }

    func testLocalMatchingAndExports() throws {
        let local = song()
        let podcast = episode()
        let linked = PodcastMusicDiscovery(title: "Blue Sky", artist: "The Rivers", notes: "=note, \"quoted\"", status: .identified, localTrackID: local.id, occurrences: [try PodcastGlossarySource(track: podcast, timestamp: 65)])
        let unlinked = PodcastMusicDiscovery(occurrences: [try PodcastGlossarySource(track: podcast, timestamp: 100)])
        XCTAssertEqual(PodcastMusicState.localMatches(for: linked, tracks: [podcast, local]).map(\.id), [local.id])
        XCTAssertTrue(PodcastMusicState.localMatches(for: unlinked, tracks: [local]).isEmpty)

        let playlist = PodcastMusicState.playlist([linked, unlinked, linked], tracks: [podcast, local])
        XCTAssertEqual(playlist.included, 1)
        XCTAssertEqual(playlist.skipped, 1)
        XCTAssertTrue(playlist.content.hasPrefix("#EXTM3U\n#EXTINF:180,The Rivers - Blue Sky\n"))
        XCTAssertTrue(playlist.content.contains("/tmp/blue-sky.mp3"))

        let csv = PodcastMusicState.csv([linked])
        XCTAssertTrue(csv.contains("\"'=note, \"\"quoted\"\"\""))
        let markdown = PodcastMusicState.markdown([linked, unlinked])
        XCTAssertTrue(markdown.contains("## Blue Sky — The Rivers"))
        XCTAssertTrue(markdown.contains("Morning Show at 1:05"))
        XCTAssertTrue(markdown.contains("Unknown Music"))
    }

    func testPersistenceAndInvalidData() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = StudyFileStore<PodcastMusicState>(fileURL: directory.appendingPathComponent("music.json"))
        var state = PodcastMusicState()
        _ = try state.capture(PodcastGlossarySource(track: episode(), timestamp: 0), notes: "", now: date)
        try store.save(state)
        XCTAssertEqual(try store.load(), state)
        var invalid = state
        invalid.discoveries[0].occurrences = []
        XCTAssertThrowsError(try store.save(invalid))
        XCTAssertEqual(try store.load(), state)
        invalid = state
        invalid.version = 3
        XCTAssertThrowsError(try invalid.validate())
        invalid = state
        invalid.discoveries.append(state.discoveries[0])
        XCTAssertThrowsError(try invalid.validate())
    }
}
