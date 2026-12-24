import XCTest
@testable import AudioPlayerCore

final class BookmarkNoteTests: XCTestCase {
    private struct LegacyBookmarkRecord: Encodable {
        let id: UUID
        let trackID: UUID
        let title: String
        let time: TimeInterval
    }

    func testNoteCollapsesWhitespaceAndNewlinesIntoSingleLine() {
        let bookmark = Bookmark(trackID: UUID(), time: 42, note: "  Great \n\t point\r\nabout  sleep  ")
        XCTAssertEqual(bookmark.note, "Great point about sleep")
    }

    func testBlankOrMissingNoteBecomesNil() {
        XCTAssertNil(Bookmark(trackID: UUID(), time: 10).note)
        XCTAssertNil(Bookmark(trackID: UUID(), time: 10, note: "   \n\t ").note)
        XCTAssertNil(Bookmark(trackID: UUID(), time: 10, note: "").note)
    }

    func testBookmarksDifferingOnlyByNoteAreNotEqual() {
        let id = UUID()
        let trackID = UUID()
        let plain = Bookmark(id: id, trackID: trackID, title: "Quote", time: 30)
        let annotated = Bookmark(id: id, trackID: trackID, title: "Quote", time: 30, note: "Remember this")
        XCTAssertNotEqual(plain, annotated)
        XCTAssertEqual(annotated, Bookmark(id: id, trackID: trackID, title: "Quote", time: 30, note: " Remember  this "))
    }

    func testCodableRoundTripKeepsNote() throws {
        let bookmark = Bookmark(trackID: UUID(), title: "Guest story", time: 125, note: "Ask about the sequel")
        let data = try JSONEncoder().encode(bookmark)
        let decoded = try JSONDecoder().decode(Bookmark.self, from: data)
        XCTAssertEqual(decoded, bookmark)
        XCTAssertEqual(decoded.note, "Ask about the sequel")
    }

    func testDecodingLegacyBookmarkWithoutNoteKeyLeavesNoteNil() throws {
        let legacy = LegacyBookmarkRecord(id: UUID(), trackID: UUID(), title: "Old bookmark", time: 75)
        let data = try JSONEncoder().encode(legacy)
        let decoded = try JSONDecoder().decode(Bookmark.self, from: data)
        XCTAssertEqual(decoded.id, legacy.id)
        XCTAssertEqual(decoded.trackID, legacy.trackID)
        XCTAssertEqual(decoded.title, "Old bookmark")
        XCTAssertEqual(decoded.time, 75)
        XCTAssertNil(decoded.note)
    }

    func testDecodingAppliesTitleTimeAndNoteNormalization() throws {
        let id = UUID()
        let trackID = UUID()
        let json = """
        {"id": "\(id.uuidString)", "trackID": "\(trackID.uuidString)", "title": "   ", "time": -5, "note": "  two\\nlines "}
        """
        let decoded = try JSONDecoder().decode(Bookmark.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.time, 0)
        XCTAssertEqual(decoded.title, "Bookmark 0:00")
        XCTAssertEqual(decoded.note, "two lines")
    }

    func testEncodingOmitsNilNote() throws {
        let data = try JSONEncoder().encode(Bookmark(trackID: UUID(), title: "Plain", time: 5))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(object["note"])
    }

    func testAddBookmarkStoresNormalizedNote() throws {
        var store = BookmarkStore()
        let trackID = UUID()
        let bookmark = try XCTUnwrap(store.addBookmark(trackID: trackID, at: 60, title: "Clip", note: "  key\nidea "))
        XCTAssertEqual(bookmark.note, "key idea")
        XCTAssertEqual(store.bookmark(id: bookmark.id)?.note, "key idea")
    }

    func testUpdateNoteSetsAndClearsNoteWhileKeepingTitleAndTime() throws {
        var store = BookmarkStore()
        let trackID = UUID()
        let bookmark = try XCTUnwrap(store.addBookmark(trackID: trackID, at: 90, title: "Interview"))

        let annotated = try XCTUnwrap(store.updateNote(id: bookmark.id, note: " Mentions  the book "))
        XCTAssertEqual(annotated.note, "Mentions the book")
        XCTAssertEqual(annotated.title, "Interview")
        XCTAssertEqual(annotated.time, 90)
        XCTAssertEqual(annotated.id, bookmark.id)

        let cleared = try XCTUnwrap(store.updateNote(id: bookmark.id, note: "  "))
        XCTAssertNil(cleared.note)
        XCTAssertNil(store.bookmark(id: bookmark.id)?.note)
    }

    func testUpdateNoteUnknownIDReturnsNilWithoutChangingStore() throws {
        var store = BookmarkStore()
        let bookmark = try XCTUnwrap(store.addBookmark(trackID: UUID(), at: 15, title: "Clip", note: "kept"))
        XCTAssertNil(store.updateNote(id: UUID(), note: "other"))
        XCTAssertEqual(store.bookmarks, [bookmark])
    }

    func testRenamePreservesExistingNote() throws {
        var store = BookmarkStore()
        let bookmark = try XCTUnwrap(store.addBookmark(trackID: UUID(), at: 200, title: "Old", note: "Do not lose me"))
        let renamed = try XCTUnwrap(store.rename(id: bookmark.id, title: "New"))
        XCTAssertEqual(renamed.title, "New")
        XCTAssertEqual(renamed.note, "Do not lose me")
        XCTAssertEqual(store.bookmark(id: bookmark.id)?.note, "Do not lose me")
    }
}
