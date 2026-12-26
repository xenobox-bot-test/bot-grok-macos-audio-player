import XCTest
@testable import AudioPlayerCore

final class MiniPlayerUpNextEditTests: XCTestCase {
    func testEditsMapToUpNextMovesExceptRemove() {
        XCTAssertEqual(MiniPlayerUpNextEdit.playNext.upNextMove, .top)
        XCTAssertEqual(MiniPlayerUpNextEdit.moveUp.upNextMove, .up)
        XCTAssertEqual(MiniPlayerUpNextEdit.moveDown.upNextMove, .down)
        XCTAssertNil(MiniPlayerUpNextEdit.remove.upNextMove)
    }

    func testEveryEditHasItsOwnSymbolAndActionTitle() {
        XCTAssertEqual(Set(MiniPlayerUpNextEdit.allCases.map(\.symbolName)).count, MiniPlayerUpNextEdit.allCases.count)
        XCTAssertEqual(MiniPlayerUpNextEdit.allCases.map(\.actionTitle), ["Play Next", "Move Up in Up Next", "Move Down in Up Next", "Remove from Up Next"])
    }

    func testStatusTextNamesTheTrackAndTheChange() {
        XCTAssertEqual(MiniPlayerUpNextEdit.playNext.statusText(trackTitle: "Episode 4"), "Episode 4 plays next")
        XCTAssertEqual(MiniPlayerUpNextEdit.moveUp.statusText(trackTitle: "Episode 4"), "Moved Episode 4 up in Up Next")
        XCTAssertEqual(MiniPlayerUpNextEdit.moveDown.statusText(trackTitle: "Episode 4"), "Moved Episode 4 down in Up Next")
        XCTAssertEqual(MiniPlayerUpNextEdit.remove.statusText(trackTitle: "Episode 4"), "Removed Episode 4 from Up Next")
    }
}
