import XCTest
@testable import AudioPlayerCore

@MainActor
final class LibraryFileHealthTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() async throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    private func createFile(_ name: String, data: Data) throws -> URL {
        let url = tempDir.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    func testScanClassifiesHealthyMissingEmptyAndUnsupportedFiles() throws {
        let healthyURL = try createFile("ep1.wav", data: Data(repeating: 1, count: 2048))
        let emptyURL = try createFile("empty.mp3", data: Data())
        let unsupportedURL = try createFile("notes.txt", data: Data("hello".utf8))
        let missingURL = tempDir.appendingPathComponent("gone.m4a")

        let tracks = [
            AudioTrack(url: healthyURL, title: "Healthy Ep", album: "Show A", duration: 600, kind: .podcast),
            AudioTrack(url: emptyURL, title: "Empty Ep", album: "Show A", duration: 600, kind: .podcast),
            AudioTrack(url: unsupportedURL, title: "Text File", album: "Show B", duration: 60, kind: .podcast),
            AudioTrack(url: missingURL, title: "Missing Ep", album: "Show B", duration: 300, kind: .podcast)
        ]

        let report = LibraryFileHealthInspector.scan(tracks: tracks)
        XCTAssertEqual(report.healthyCount, 1)
        XCTAssertEqual(report.issueCount, 3)
        XCTAssertEqual(report.totalBytes, 2048)
        XCTAssertEqual(report.countsByIssueKind[.missing], 1)
        XCTAssertEqual(report.countsByIssueKind[.emptyFile], 1)
        XCTAssertEqual(report.countsByIssueKind[.unsupportedFormat], 1)

        let missingOnly = LibraryFileHealthInspector.matching(report.entries, filter: .missing, search: "")
        XCTAssertEqual(missingOnly.map(\.title), ["Missing Ep"])

        let searched = LibraryFileHealthInspector.matching(report.entries, filter: .allIssues, search: "empty")
        XCTAssertEqual(searched.map(\.title), ["Empty Ep"])
    }

    func testValidateRelinkPreservesTrackIdentityAndRejectsInvalidReplacements() throws {
        let missingURL = tempDir.appendingPathComponent("moved.mp3")
        let existingURL = try createFile("already.mp3", data: Data(repeating: 2, count: 512))
        let replacementURL = try createFile("recovered.mp3", data: Data(repeating: 3, count: 1024))
        let emptyURL = try createFile("zero.mp3", data: Data())
        let badExtURL = try createFile("readme.pdf", data: Data(repeating: 4, count: 100))

        let brokenTrack = AudioTrack(url: missingURL, title: "Episode 9", artist: "Host", album: "Daily", duration: 900, kind: .podcast)
        let otherTrack = AudioTrack(url: existingURL, title: "Episode 10", album: "Daily", duration: 900, kind: .podcast)
        let tracks = [brokenTrack, otherTrack]

        XCTAssertEqual(
            LibraryFileHealthInspector.validateRelink(trackID: UUID(), replacementURL: replacementURL, in: tracks),
            .failure(.trackNotFound)
        )
        XCTAssertEqual(
            LibraryFileHealthInspector.validateRelink(trackID: brokenTrack.id, replacementURL: tempDir.appendingPathComponent("nope.mp3"), in: tracks),
            .failure(.replacementMissing)
        )
        XCTAssertEqual(
            LibraryFileHealthInspector.validateRelink(trackID: brokenTrack.id, replacementURL: tempDir, in: tracks),
            .failure(.replacementIsDirectory)
        )
        XCTAssertEqual(
            LibraryFileHealthInspector.validateRelink(trackID: brokenTrack.id, replacementURL: emptyURL, in: tracks),
            .failure(.replacementEmpty)
        )
        XCTAssertEqual(
            LibraryFileHealthInspector.validateRelink(trackID: brokenTrack.id, replacementURL: badExtURL, in: tracks),
            .failure(.replacementUnsupportedFormat("pdf"))
        )
        XCTAssertEqual(
            LibraryFileHealthInspector.validateRelink(trackID: brokenTrack.id, replacementURL: existingURL, in: tracks),
            .failure(.replacementAlreadyInLibrary)
        )

        let success = LibraryFileHealthInspector.validateRelink(trackID: brokenTrack.id, replacementURL: replacementURL, in: tracks)
        guard case .success(let relinked) = success else {
            XCTFail("Expected relink to succeed")
            return
        }
        XCTAssertEqual(relinked.id, brokenTrack.id)
        XCTAssertEqual(relinked.title, brokenTrack.title)
        XCTAssertEqual(relinked.album, brokenTrack.album)
        XCTAssertEqual(relinked.duration, brokenTrack.duration)
        XCTAssertEqual(LibraryFileHealthInspector.normalizedPath(relinked.url), LibraryFileHealthInspector.normalizedPath(replacementURL))
    }

    func testSettingsDecodeSkipsInvalidUUIDsAndFileStorePersists() throws {
        let validID = UUID()
        let json = """
        {"ignoredTrackIDs": ["\(validID.uuidString)", "not-a-uuid", 99, "\(validID.uuidString)"]}
        """
        let decoded = try JSONDecoder().decode(LibraryFileHealthSettings.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.ignoredTrackIDs, [validID])

        let fileURL = tempDir.appendingPathComponent("library.json")
        try Data("{\"version\": 1, \"tracks\": []}".utf8).write(to: fileURL)

        let store = FileLibraryStore(fileURL: fileURL)
        XCTAssertEqual(store.loadFileHealthSettings(), .empty)
        store.saveFileHealthSettings(decoded)

        let reloaded = FileLibraryStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.loadFileHealthSettings(), decoded)
    }
}
