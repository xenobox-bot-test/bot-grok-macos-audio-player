import Foundation
import XCTest
@testable import AudioPlayerCore

final class ToolLauncherTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("tool-launcher-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testCatalogContainsEveryToolExactlyOnce() {
        XCTAssertEqual(ToolLauncher.entries.map { $0.tool }, ToolLauncherTool.allCases)
        XCTAssertEqual(Set(ToolLauncher.entries.map { $0.title }).count, ToolLauncher.entries.count)
        for tool in ToolLauncherTool.allCases {
            XCTAssertEqual(tool.entry.tool, tool)
            XCTAssertFalse(tool.entry.title.isEmpty)
            XCTAssertFalse(tool.entry.systemImage.isEmpty)
        }
        for category in ToolLauncherCategory.allCases {
            XCTAssertTrue(ToolLauncher.entries.contains { $0.category == category })
        }
    }

    func testSubstringSearchIgnoresCaseDiacriticsAndSurroundingWhitespace() {
        XCTAssertEqual(ToolLauncher.search(query: "  CÓOKBOOK \n").first?.tool, .podcastCookbook)
        XCTAssertEqual(ToolLauncher.search(query: "travel planner").first?.tool, .travelPlanner)
        XCTAssertTrue(ToolLauncher.search(query: "recipes").contains { $0.tool == .podcastCookbook })
        XCTAssertTrue(ToolLauncher.search(query: "podcast recipes").contains { $0.tool == .podcastCookbook })
        XCTAssertEqual(ToolLauncher.search(query: "   "), ToolLauncher.entries)
        XCTAssertTrue(ToolLauncher.search(query: "zzzzqqqq").isEmpty)
    }

    func testFuzzySearchAndRelevanceRanking() {
        XCTAssertTrue(ToolLauncher.search(query: "clpstchr").contains { $0.tool == .clipStitcher })
        XCTAssertEqual(ToolLauncher.search(query: "lyrics").first?.tool, .lyrics)
        var state = ToolLauncherState()
        state.togglePin(.speedTrainer)
        let results = ToolLauncher.search(query: "speed presets", state: state)
        XCTAssertEqual(results.first?.tool, .speedPresets)
        XCTAssertFalse(ToolLauncher.search(query: "rtsclp").contains { $0.tool == .clipStitcher })
    }

    func testCategoryAndPinnedFiltersCombineWithQuery() {
        for category in ToolLauncherCategory.allCases {
            let results = ToolLauncher.search(query: "", category: category)
            XCTAssertFalse(results.isEmpty)
            XCTAssertTrue(results.allSatisfy { $0.category == category })
        }
        var state = ToolLauncherState()
        state.togglePin(.podcastCookbook)
        state.togglePin(.travelPlanner)
        state.togglePin(.equalizer)
        XCTAssertEqual(
            ToolLauncher.search(query: "", category: .notebooks, pinnedOnly: true, state: state).map { $0.tool },
            [.podcastCookbook, .travelPlanner]
        )
        XCTAssertEqual(
            ToolLauncher.search(query: "trips", category: .notebooks, pinnedOnly: true, state: state).map { $0.tool },
            [.travelPlanner]
        )
        XCTAssertTrue(ToolLauncher.search(query: "trips", category: .audio, state: state).isEmpty)
        XCTAssertTrue(ToolLauncher.search(query: "", pinnedOnly: true).isEmpty)
    }

    func testPinningUnpinningAndBrowsingOrder() {
        var state = ToolLauncherState()
        state.recordLaunch(.journal)
        state.togglePin(.travelPlanner)
        state.togglePin(.equalizer)
        XCTAssertTrue(state.isPinned(.travelPlanner))
        XCTAssertEqual(Array(ToolLauncher.search(query: "", state: state).prefix(3)).map { $0.tool }, [.travelPlanner, .equalizer, .journal])
        state.togglePin(.travelPlanner)
        XCTAssertFalse(state.isPinned(.travelPlanner))
        XCTAssertEqual(state.pinnedTools, [.equalizer])
        XCTAssertEqual(Array(ToolLauncher.search(query: "", state: state).prefix(2)).map { $0.tool }, [.equalizer, .journal])
    }

    func testRecentLaunchesMoveToFrontDeduplicateAndRespectLimit() {
        var state = ToolLauncherState()
        state.recordLaunch(.journal)
        state.recordLaunch(.bookmarks)
        state.recordLaunch(.journal)
        XCTAssertEqual(state.recentTools, [.journal, .bookmarks])
        for tool in ToolLauncherTool.allCases.prefix(12) {
            state.recordLaunch(tool)
        }
        XCTAssertEqual(state.recent.count, ToolLauncherState.recentLimit)
        XCTAssertEqual(state.recentTools, Array(ToolLauncherTool.allCases.prefix(12).suffix(ToolLauncherState.recentLimit).reversed()))
        state.togglePin(.journal)
        state.clearRecent()
        XCTAssertTrue(state.recent.isEmpty)
        XCTAssertEqual(state.pinnedTools, [.journal])
    }

    func testJSONPersistenceRoundTrip() throws {
        let url = directory.appendingPathComponent("nested/tool-launcher.json")
        let store = StudyFileStore<ToolLauncherState>(fileURL: url)
        XCTAssertNil(try store.load())
        var state = ToolLauncherState()
        state.togglePin(.dictationReview)
        state.togglePin(.podcastCookbook)
        state.recordLaunch(.clipStitcher)
        state.recordLaunch(.dictationReview)
        try store.save(state)
        let restored = try XCTUnwrap(StudyFileStore<ToolLauncherState>(fileURL: url).load())
        XCTAssertEqual(restored, state)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: [String]])
        XCTAssertEqual(object["pinned"], ["dictationReview", "podcastCookbook"])
        XCTAssertEqual(object["recent"], ["clipStitcher", "dictationReview"])
    }

    func testInvalidSavedStateIsRejectedAndPreservedOnReplacement() throws {
        let url = directory.appendingPathComponent("tool-launcher.json")
        let store = StudyFileStore<ToolLauncherState>(fileURL: url)
        let invalid = Data(#"{"pinned":["journal","journal"],"recent":[]}"#.utf8)
        try invalid.write(to: url)
        XCTAssertThrowsError(try store.load()) { error in
            XCTAssertEqual(error as? ToolLauncherError, .invalidState)
        }
        try store.save(ToolLauncherState())
        XCTAssertEqual(try Data(contentsOf: store.backupURL), invalid)
        XCTAssertEqual(try store.load(), ToolLauncherState())
    }

    func testUnknownSavedToolsAreIgnored() throws {
        let data = Data(#"{"pinned":["retiredTool","journal"],"recent":["retiredTool","lyrics"]}"#.utf8)
        let state = try JSONDecoder().decode(ToolLauncherState.self, from: data)
        XCTAssertNoThrow(try state.validate())
        XCTAssertEqual(state.pinnedTools, [.journal])
        XCTAssertEqual(state.recentTools, [.lyrics])
    }
}
