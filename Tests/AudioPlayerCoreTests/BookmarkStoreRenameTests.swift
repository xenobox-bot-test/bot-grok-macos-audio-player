import XCTest
@testable import AudioPlayerCore

final class BookmarkStoreRenameTests: XCTestCase {
    func testRenameUpdatesTitleAndPreservesTimeAndOrder() throws {
        let trackID = UUID()
        var store = BookmarkStore()
        let first = try XCTUnwrap(store.addBookmark(trackID: trackID, at: 30, title: "Intro"))
        let second = try XCTUnwrap(store.addBookmark(trackID: trackID, at: 120, title: "Guest"))

        let renamed = try XCTUnwrap(store.rename(id: first.id, title: "  Key takeaway  "))
        XCTAssertEqual(renamed.id, first.id)
        XCTAssertEqual(renamed.trackID, trackID)
        XCTAssertEqual(renamed.time, 30)
        XCTAssertEqual(renamed.title, "Key takeaway")
        XCTAssertEqual(store.bookmarks(for: trackID).map(\.id), [first.id, second.id])
        XCTAssertEqual(store.bookmark(id: first.id)?.title, "Key takeaway")
    }

    func testRenameWithBlankTitleFallsBackToTimestampTitle() throws {
        let trackID = UUID()
        var store = BookmarkStore()
        let bookmark = try XCTUnwrap(store.addBookmark(trackID: trackID, at: 3725, title: "Custom"))

        let renamed = try XCTUnwrap(store.rename(id: bookmark.id, title: "   \n  "))
        XCTAssertEqual(renamed.title, "Bookmark 1:02:05")
        XCTAssertEqual(store.bookmark(id: bookmark.id)?.title, "Bookmark 1:02:05")
    }

    func testRenameUnknownIDReturnsNilWithoutChangingStore() throws {
        let trackID = UUID()
        var store = BookmarkStore()
        let bookmark = try XCTUnwrap(store.addBookmark(trackID: trackID, at: 45, title: "Clip"))

        XCTAssertNil(store.rename(id: UUID(), title: "Other"))
        XCTAssertEqual(store.bookmarks, [bookmark])
    }

    func testRenameCollapsesMultilineAndTabbedTextIntoSingleLine() throws {
        let trackID = UUID()
        var store = BookmarkStore()
        let bookmark = try XCTUnwrap(store.addBookmark(trackID: trackID, at: 75, title: "Draft"))

        let renamed = try XCTUnwrap(store.rename(id: bookmark.id, title: "  First line\n\nSecond\tline\r\nThird  "))
        XCTAssertEqual(renamed.title, "First line Second line Third")
        XCTAssertEqual(store.bookmark(id: bookmark.id)?.title, "First line Second line Third")
    }
}
