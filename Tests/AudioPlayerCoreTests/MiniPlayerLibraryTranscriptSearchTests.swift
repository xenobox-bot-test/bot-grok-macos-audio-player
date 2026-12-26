import XCTest
@testable import AudioPlayerCore

final class MiniPlayerLibraryTranscriptSearchTests: XCTestCase {
    private let first = MiniPlayerLibraryTranscriptSource(trackID: UUID(), url: URL(fileURLWithPath: "/audio/first.mp3"), title: "First")
    private let second = MiniPlayerLibraryTranscriptSource(trackID: UUID(), url: URL(fileURLWithPath: "/audio/second.mp3"), title: "Second")
    private let broken = MiniPlayerLibraryTranscriptSource(trackID: UUID(), url: URL(fileURLWithPath: "/audio/broken.mp3"), title: "Broken")
    private let missing = MiniPlayerLibraryTranscriptSource(trackID: UUID(), url: URL(fileURLWithPath: "/audio/missing.mp3"), title: "Missing")

    private func load(_ url: URL) -> TranscriptDocument {
        switch url {
        case first.url:
            return TranscriptDocument(sourceFileName: "first.vtt", cues: [
                TranscriptCue(id: 0, startTime: 0, endTime: 2, text: "Welcome"),
                TranscriptCue(id: 1, startTime: 2, endTime: 4, text: "Sleep improves\nmemory"),
                TranscriptCue(id: 2, startTime: 4, endTime: 6, text: "Memory also needs rest")
            ], status: .loaded)
        case second.url:
            return TranscriptDocument(sourceFileName: "second.vtt", cues: [
                TranscriptCue(id: 0, startTime: 10, endTime: 12, text: "A café helps memory and sleep")
            ], status: .loaded)
        case broken.url:
            return TranscriptDocument(sourceFileName: "broken.vtt", cues: [], status: .unreadable)
        default:
            return .missing
        }
    }

    func testAllWordsSearchReturnsContextAcrossEpisodes() throws {
        let result = try MiniPlayerLibraryTranscriptSearch.run(
            query: "sleep memory", mode: .allWords, sources: [first, second, broken, missing, first], load: load
        )
        XCTAssertEqual(result.totalMatches, 2)
        XCTAssertEqual(result.hits.map(\.trackID), [first.trackID, second.trackID])
        XCTAssertEqual(result.hits[0].previousText, "Welcome")
        XCTAssertEqual(result.hits[0].nextText, "Memory also needs rest")
        XCTAssertNil(result.hits[1].previousText)
        XCTAssertEqual(result.searchedEpisodes, 4)
        XCTAssertEqual(result.transcribedEpisodes, 2)
        XCTAssertEqual(result.unreadableEpisodes, ["Broken"])
    }

    func testExactPhraseAndDiacriticInsensitiveMatching() throws {
        let phrase = try MiniPlayerLibraryTranscriptSearch.run(
            query: "improves memory", mode: .exactPhrase, sources: [first, second], load: load
        )
        XCTAssertEqual(phrase.hits.map(\.cue.id), [1])
        XCTAssertEqual(phrase.hits.first?.trackID, first.trackID)
        let reversed = try MiniPlayerLibraryTranscriptSearch.run(
            query: "memory sleep", mode: .exactPhrase, sources: [first, second], load: load
        )
        XCTAssertTrue(reversed.hits.isEmpty)
        XCTAssertTrue(MiniPlayerLibraryTranscriptSearch.matches("A café", query: "CAFE", mode: .allWords))
        XCTAssertFalse(MiniPlayerLibraryTranscriptSearch.matches("Anything", query: "  ", mode: .allWords))
    }

    func testLimitKeepsTheTotalMatchCount() throws {
        let result = try MiniPlayerLibraryTranscriptSearch.run(
            query: "memory", mode: .allWords, sources: [first, second], limit: 1, load: load
        )
        XCTAssertEqual(result.hits.count, 1)
        XCTAssertEqual(result.totalMatches, 3)
        XCTAssertTrue(result.summary.contains("Showing the first 1 matches"))
    }

    func testInvalidSearchesAndCancellationThrow() {
        XCTAssertThrowsError(try MiniPlayerLibraryTranscriptSearch.run(query: " a ", mode: .allWords, sources: [first], load: load)) {
            XCTAssertEqual($0 as? MiniPlayerLibraryTranscriptError, .queryTooShort)
        }
        XCTAssertThrowsError(try MiniPlayerLibraryTranscriptSearch.validatedQuery(String(repeating: "a", count: 201))) {
            XCTAssertEqual($0 as? MiniPlayerLibraryTranscriptError, .queryTooLong)
        }
        XCTAssertThrowsError(try MiniPlayerLibraryTranscriptSearch.run(query: "sleep", mode: .allWords, sources: [], load: load)) {
            XCTAssertEqual($0 as? MiniPlayerLibraryTranscriptError, .noEpisodes)
        }
        XCTAssertThrowsError(try MiniPlayerLibraryTranscriptSearch.run(
            query: "sleep", mode: .allWords, sources: [first], load: load, isCancelled: { true }
        )) {
            XCTAssertTrue($0 is CancellationError)
        }
    }

    func testRecentSearchesAreDeduplicatedAndLimited() {
        var preferences = MiniPlayerLibraryTranscriptPreferences()
        for index in 0..<10 {
            preferences.remember("search \(index)")
        }
        XCTAssertEqual(preferences.recentSearches.count, 8)
        XCTAssertEqual(preferences.recentSearches.first, "search 9")
        preferences.remember("  SEARCH 5 ")
        XCTAssertEqual(preferences.recentSearches.first, "SEARCH 5")
        XCTAssertEqual(preferences.recentSearches.filter { $0.lowercased() == "search 5" }.count, 1)
        let before = preferences
        preferences.remember("   ")
        XCTAssertEqual(preferences, before)
    }

    func testCopyTextGroupsLinesByEpisode() throws {
        let result = try MiniPlayerLibraryTranscriptSearch.run(
            query: "memory", mode: .allWords, sources: [first, second], load: load
        )
        XCTAssertEqual(
            MiniPlayerLibraryTranscriptSearch.copyText(result.hits),
            "First\n[0:02] Sleep improves memory\n[0:04] Memory also needs rest\n\nSecond\n[0:10] A café helps memory and sleep"
        )
        XCTAssertEqual(MiniPlayerLibraryTranscriptSearch.copyText([]), "")
    }
}
