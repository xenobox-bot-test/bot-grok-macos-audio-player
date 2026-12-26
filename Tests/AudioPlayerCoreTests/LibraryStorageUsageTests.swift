import XCTest
@testable import AudioPlayerCore

final class LibraryStorageUsageTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    private func createFile(_ name: String, bytes: Int) throws -> URL {
        let url = tempDir.appendingPathComponent(name)
        try Data(repeating: 3, count: bytes).write(to: url)
        return url
    }

    func testScanComputesTotalsStatusBreakdownProtectionAndShowShares() throws {
        let playedURL = try createFile("played.mp3", bytes: 4_000)
        let pinnedPlayedURL = try createFile("pinned.mp3", bytes: 2_000)
        let bookmarkedPlayedURL = try createFile("bookmarked.mp3", bytes: 1_500)
        let playingPlayedURL = try createFile("playing.mp3", bytes: 500)
        let inProgressURL = try createFile("progress.mp3", bytes: 1_000)
        let missingUnplayedURL = tempDir.appendingPathComponent("missing.mp3")

        let playedID = UUID()
        let pinnedID = UUID()
        let bookmarkedID = UUID()
        let playingID = UUID()
        let progressID = UUID()
        let missingID = UUID()

        let inputs = [
            LibraryStorageTrackInput(trackID: playedID, title: "Ep 1", showKey: "alpha", showName: "Alpha", url: playedURL, duration: 600, status: .played),
            LibraryStorageTrackInput(trackID: pinnedID, title: "Ep 2", showKey: "alpha", showName: "Alpha", url: pinnedPlayedURL, duration: 600, status: .played, isPinned: true),
            LibraryStorageTrackInput(trackID: bookmarkedID, title: "Ep 3", showKey: "beta", showName: "Beta", url: bookmarkedPlayedURL, duration: 600, status: .played, bookmarkCount: 2),
            LibraryStorageTrackInput(trackID: playingID, title: "Ep 4", showKey: "beta", showName: "Beta", url: playingPlayedURL, duration: 600, status: .played, isCurrentlyPlaying: true),
            LibraryStorageTrackInput(trackID: progressID, title: "Ep 5", showKey: "beta", showName: "Beta", url: inProgressURL, duration: 600, status: .inProgress),
            LibraryStorageTrackInput(trackID: missingID, title: "Ep 6", showKey: "gamma", showName: "Gamma", url: missingUnplayedURL, duration: 600, status: .unplayed)
        ]

        let report = LibraryStorageAnalyzer.scan(inputs: inputs, preferences: .standard)

        XCTAssertEqual(report.totalTracks, 6)
        XCTAssertEqual(report.availableFileCount, 5)
        XCTAssertEqual(report.missingFileCount, 1)
        XCTAssertEqual(report.totalBytes, 9_000)
        XCTAssertEqual(report.playedBytes, 8_000)
        XCTAssertEqual(report.inProgressBytes, 1_000)
        XCTAssertEqual(report.unplayedBytes, 0)
        XCTAssertEqual(report.reclaimableBytes, 4_000)
        XCTAssertEqual(report.reclaimableTrackIDs, [playedID])
        XCTAssertEqual(report.shows.map(\.showKey), ["alpha", "beta", "gamma"])
        XCTAssertEqual(report.shows[0].totalBytes, 6_000)
        XCTAssertEqual(report.shows[0].reclaimableTrackIDs, [playedID])
        XCTAssertEqual(report.shows[0].shareOfTotal, 6_000.0 / 9_000.0, accuracy: 0.0001)

        let relaxed = LibraryStoragePreferences(keepPinnedEpisodes: false, keepBookmarkedEpisodes: false)
        let relaxedReport = LibraryStorageAnalyzer.scan(inputs: inputs, preferences: relaxed)
        XCTAssertEqual(relaxedReport.reclaimableBytes, 7_500)
        XCTAssertEqual(Set(relaxedReport.reclaimableTrackIDs), Set([playedID, pinnedID, bookmarkedID]))
        XCTAssertFalse(relaxedReport.reclaimableTrackIDs.contains(playingID))
    }

    func testFilteringSortingFormattingAndMarkdownExport() throws {
        let bigURL = try createFile("big.mp3", bytes: 12 * 1_048_576)
        let smallURL = try createFile("small.mp3", bytes: 2_048)

        let inputs = [
            LibraryStorageTrackInput(trackID: UUID(), title: "Big Talk", showKey: "z-show", showName: "Zeta Show", url: bigURL, duration: 3600, status: .played),
            LibraryStorageTrackInput(trackID: UUID(), title: "Mini Update", showKey: "a-show", showName: "Alpha Show", url: smallURL, duration: 120, status: .unplayed)
        ]

        let prefs = LibraryStoragePreferences(budgetPreset: .mb500, largeEpisodeThresholdMB: 10, sortOrder: .nameAscending)
        let report = LibraryStorageAnalyzer.scan(inputs: inputs, preferences: prefs)

        XCTAssertEqual(report.largeEpisodeCount, 1)
        XCTAssertFalse(report.isOverBudget)
        XCTAssertEqual(LibraryStorageAnalyzer.filteredShows(in: report, searchText: "", sortOrder: .nameAscending).map(\.showName), ["Alpha Show", "Zeta Show"])
        XCTAssertEqual(LibraryStorageAnalyzer.filteredShows(in: report, searchText: "zeta", sortOrder: .sizeDescending).map(\.showName), ["Zeta Show"])
        XCTAssertEqual(LibraryStorageAnalyzer.filteredLargestTracks(in: report, searchText: "", largeOnly: true).map(\.title), ["Big Talk"])
        XCTAssertEqual(LibraryStorageAnalyzer.filteredReclaimableTracks(in: report, searchText: "big").map(\.title), ["Big Talk"])

        XCTAssertEqual(LibraryStorageAnalyzer.formatBytes(0), "0 B")
        XCTAssertEqual(LibraryStorageAnalyzer.formatBytes(512), "512 B")
        XCTAssertEqual(LibraryStorageAnalyzer.formatBytes(1_536), "1.5 KB")
        XCTAssertEqual(LibraryStorageAnalyzer.formatBytes(12 * 1_048_576), "12.0 MB")
        XCTAssertEqual(LibraryStorageAnalyzer.formatBytes(2 * 1_073_741_824), "2.00 GB")

        let markdown = LibraryStorageAnalyzer.exportMarkdown(report: report)
        XCTAssertTrue(markdown.contains("# Library Storage Report"))
        XCTAssertTrue(markdown.contains("Zeta Show"))
        XCTAssertTrue(markdown.contains("12.0 MB"))
    }

    @MainActor
    func testPreferencesClampingBackwardCompatibilityAndFileStorePersistence() throws {
        let clamped = LibraryStoragePreferences(largeEpisodeThresholdMB: 1)
        XCTAssertEqual(clamped.largeEpisodeThresholdMB, LibraryStorageAnalyzer.minimumLargeEpisodeThresholdMB)

        let legacyJSON = Data("{\"budgetPreset\":\"unknown\",\"largeEpisodeThresholdMB\":99999}".utf8)
        let decoded = try JSONDecoder().decode(LibraryStoragePreferences.self, from: legacyJSON)
        XCTAssertEqual(decoded.budgetPreset, .unlimited)
        XCTAssertEqual(decoded.largeEpisodeThresholdMB, LibraryStorageAnalyzer.maximumLargeEpisodeThresholdMB)
        XCTAssertTrue(decoded.keepPinnedEpisodes)
        XCTAssertTrue(decoded.keepBookmarkedEpisodes)
        XCTAssertEqual(decoded.sortOrder, .sizeDescending)

        let storeURL = tempDir.appendingPathComponent("library.json")
        let store = FileLibraryStore(fileURL: storeURL)
        let custom = LibraryStoragePreferences(
            budgetPreset: .gb2,
            largeEpisodeThresholdMB: 120,
            keepPinnedEpisodes: false,
            keepBookmarkedEpisodes: true,
            sortOrder: .episodeCountDescending
        )
        store.saveStorageUsagePreferences(custom)

        let reloaded = FileLibraryStore(fileURL: storeURL)
        XCTAssertEqual(reloaded.loadStorageUsagePreferences(), custom)
    }
}
