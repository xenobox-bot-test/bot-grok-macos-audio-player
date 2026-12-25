import XCTest
@testable import AudioPlayerCore

final class UserPlaylistOrganizerTests: XCTestCase {
    func testDuplicateNameAddsCopyAndTheLowestFreeNumber() {
        XCTAssertEqual(UserPlaylistOrganizer.duplicateName(for: "Morning", existing: [UserPlaylist(name: "Morning")]), "Morning Copy")
        let existing = [UserPlaylist(name: "Morning"), UserPlaylist(name: "Morning Copy"), UserPlaylist(name: "morning copy 2")]
        XCTAssertEqual(UserPlaylistOrganizer.duplicateName(for: "Morning", existing: existing), "Morning Copy 3")
        XCTAssertEqual(UserPlaylistOrganizer.duplicateName(for: "   ", existing: []), "Playlist Copy")
    }

    func testMergingAppendsOnlyTracksMissingFromTheDestinationInSourceOrder() {
        let a = UUID(), b = UUID(), c = UUID(), d = UUID()
        let result = UserPlaylistOrganizer.merging(sourceTrackIDs: [c, a, d], into: [a, b])
        XCTAssertEqual(result.trackIDs, [a, b, c, d])
        XCTAssertEqual(result.addedCount, 2)
        XCTAssertEqual(result.alreadyPresentCount, 1)
    }

    func testMergingRepeatedSourceTracksAddsEachOnlyOnce() {
        let a = UUID(), b = UUID()
        let result = UserPlaylistOrganizer.merging(sourceTrackIDs: [b, b, a], into: [a])
        XCTAssertEqual(result.trackIDs, [a, b])
        XCTAssertEqual(result.addedCount, 1)
        XCTAssertEqual(result.alreadyPresentCount, 2)
    }

    func testMergingIntoAnEmptyPlaylistCopiesTheSourceOrder() {
        let a = UUID(), b = UUID()
        let result = UserPlaylistOrganizer.merging(sourceTrackIDs: [b, a], into: [])
        XCTAssertEqual(result.trackIDs, [b, a])
        XCTAssertEqual(result.addedCount, 2)
    }

    func testStatusTextsDescribeDuplicatesAndMerges() {
        XCTAssertEqual(UserPlaylistOrganizer.duplicateStatusText(sourceName: "Morning", copyName: "Morning Copy", trackCount: 1), "Duplicated Morning as Morning Copy with 1 track")
        XCTAssertEqual(UserPlaylistOrganizer.duplicateStatusText(sourceName: "Morning", copyName: "Morning Copy 2", trackCount: 3), "Duplicated Morning as Morning Copy 2 with 3 tracks")
        XCTAssertEqual(UserPlaylistOrganizer.mergeStatusText(sourceName: "A", destinationName: "B", addedCount: 2, alreadyPresentCount: 0), "Merged 2 tracks from A into B")
        XCTAssertEqual(UserPlaylistOrganizer.mergeStatusText(sourceName: "A", destinationName: "B", addedCount: 1, alreadyPresentCount: 1), "Merged 1 track from A into B, 1 already there")
        XCTAssertEqual(UserPlaylistOrganizer.mergeStatusText(sourceName: "A", destinationName: "B", addedCount: 0, alreadyPresentCount: 2), "Nothing merged, every track in A is already in B")
    }
}
