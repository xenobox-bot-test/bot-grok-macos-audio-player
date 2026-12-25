import XCTest
@testable import AudioPlayerCore

final class EmbeddedChapterID3TextEncodingTests: XCTestCase {
    private struct Frame {
        let elementID: String
        let startMilliseconds: UInt32
        let encoding: UInt8
        let text: [UInt8]
    }

    private func bigEndian(_ value: UInt32) -> [UInt8] {
        [UInt8(value >> 24), UInt8((value >> 16) & 0xFF), UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)]
    }

    private func syncsafe(_ value: Int) -> [UInt8] {
        [UInt8((value >> 21) & 0x7F), UInt8((value >> 14) & 0x7F), UInt8((value >> 7) & 0x7F), UInt8(value & 0x7F)]
    }

    private func utf16LittleEndianWithBOM(_ text: String, terminator: Bool = true) -> [UInt8] {
        var bytes: [UInt8] = [0xFF, 0xFE]
        for unit in text.utf16 {
            bytes.append(UInt8(unit & 0xFF))
            bytes.append(UInt8(unit >> 8))
        }
        if terminator { bytes.append(contentsOf: [0x00, 0x00]) }
        return bytes
    }

    private func utf16BigEndian(_ text: String, terminator: Bool = true) -> [UInt8] {
        var bytes: [UInt8] = []
        for unit in text.utf16 {
            bytes.append(UInt8(unit >> 8))
            bytes.append(UInt8(unit & 0xFF))
        }
        if terminator { bytes.append(contentsOf: [0x00, 0x00]) }
        return bytes
    }

    private func tag(version: UInt8, frames: [Frame]) -> Data {
        var body: [UInt8] = []
        for frame in frames {
            var chap: [UInt8] = Array(frame.elementID.utf8) + [0]
            chap += bigEndian(frame.startMilliseconds)
            chap += bigEndian(frame.startMilliseconds + 1000)
            chap += [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]
            let title = [frame.encoding] + frame.text
            let titleSize = version == 4 ? syncsafe(title.count) : bigEndian(UInt32(title.count))
            chap += Array("TIT2".utf8) + titleSize + [0, 0] + title
            let chapSize = version == 4 ? syncsafe(chap.count) : bigEndian(UInt32(chap.count))
            body += Array("CHAP".utf8) + chapSize + [0, 0] + chap
        }
        let header: [UInt8] = Array("ID3".utf8) + [version, 0, 0] + syncsafe(body.count)
        return Data(header + body + [0xFF, 0xFB, 0x90, 0x00])
    }

    private func titles(version: UInt8, frames: [Frame]) -> [String] {
        let markers = EmbeddedChapterFileParser.markers(in: tag(version: version, frames: frames))
        return EmbeddedChapterReader.chapters(from: markers, trackID: UUID(), duration: 60).map(\.title)
    }

    func testID3v23UTF16LittleEndianChapterTitleDropsTheDoubleByteTerminator() {
        let frames = [
            Frame(elementID: "ch0", startMilliseconds: 0, encoding: 0, text: Array("Intro".utf8) + [0]),
            Frame(elementID: "ch1", startMilliseconds: 4000, encoding: 1, text: utf16LittleEndianWithBOM("한글 챕터")),
            Frame(elementID: "ch2", startMilliseconds: 9000, encoding: 1, text: utf16LittleEndianWithBOM("Café 回"))
        ]
        let result = titles(version: 3, frames: frames)
        XCTAssertEqual(result, ["Intro", "한글 챕터", "Café 回"])
        XCTAssertFalse(result.contains { $0.unicodeScalars.contains { $0.value == 0 } })
    }

    func testID3v23UTF16BigEndianChapterTitleDropsTheDoubleByteTerminator() {
        let frames = [
            Frame(elementID: "ch0", startMilliseconds: 0, encoding: 2, text: utf16BigEndian("Interview")),
            Frame(elementID: "ch1", startMilliseconds: 5000, encoding: 2, text: utf16BigEndian("日本語の章"))
        ]
        XCTAssertEqual(titles(version: 3, frames: frames), ["Interview", "日本語の章"])
    }

    func testID3v23UTF16BigEndianChapterTitleWithByteOrderMarkDropsMarkAndTerminator() {
        let frames = [
            Frame(elementID: "ch0", startMilliseconds: 0, encoding: 2, text: [0xFE, 0xFF] + utf16BigEndian("Épilogue"))
        ]
        XCTAssertEqual(titles(version: 3, frames: frames), ["Épilogue"])
    }

    func testUTF16ChapterTitleWithoutTerminatorKeepsEveryCharacter() {
        let frames = [
            Frame(elementID: "ch0", startMilliseconds: 0, encoding: 1, text: utf16LittleEndianWithBOM("마무리", terminator: false)),
            Frame(elementID: "ch1", startMilliseconds: 3000, encoding: 2, text: utf16BigEndian("Outro", terminator: false))
        ]
        XCTAssertEqual(titles(version: 3, frames: frames), ["마무리", "Outro"])
    }

    func testUTF16ChapterTitleWithOddTrailingByteStillDecodes() {
        let frames = [
            Frame(elementID: "ch0", startMilliseconds: 0, encoding: 1, text: utf16LittleEndianWithBOM("Bonus") + [0x41])
        ]
        XCTAssertEqual(titles(version: 3, frames: frames), ["Bonus"])
    }

    func testUTF16ChapterTitleMadeOnlyOfATerminatorBecomesANumberedTitle() {
        let frames = [
            Frame(elementID: "ch0", startMilliseconds: 0, encoding: 1, text: [0xFF, 0xFE, 0x00, 0x00]),
            Frame(elementID: "ch1", startMilliseconds: 3000, encoding: 1, text: utf16LittleEndianWithBOM("Next"))
        ]
        XCTAssertEqual(titles(version: 3, frames: frames), ["Chapter 1", "Next"])
    }

    func testUTF16ChapterTitleKeepsZeroLowByteCharactersBeforeTheTerminator() {
        let frames = [
            Frame(elementID: "ch0", startMilliseconds: 0, encoding: 1, text: utf16LittleEndianWithBOM("A\u{0100}B"))
        ]
        XCTAssertEqual(titles(version: 3, frames: frames), ["A\u{0100}B"])
    }

    func testLatin1AndUTF8ChapterTitlesStillStopAtTheirTerminator() {
        let frames = [
            Frame(elementID: "ch0", startMilliseconds: 0, encoding: 0, text: [0x43, 0x72, 0xE8, 0x6D, 0x65, 0, 0x58]),
            Frame(elementID: "ch1", startMilliseconds: 3000, encoding: 3, text: Array("끝".utf8) + [0, 0x58])
        ]
        XCTAssertEqual(titles(version: 3, frames: frames), ["Crème", "끝"])
        XCTAssertEqual(titles(version: 4, frames: frames), ["Crème", "끝"])
    }

    func testID3v24UTF8KoreanChapterTitlesStayUnchanged() {
        let frames = [
            Frame(elementID: "ch0", startMilliseconds: 0, encoding: 3, text: Array("한글 챕터".utf8) + [0]),
            Frame(elementID: "ch1", startMilliseconds: 3000, encoding: 3, text: Array("Closing".utf8) + [0])
        ]
        XCTAssertEqual(titles(version: 4, frames: frames), ["한글 챕터", "Closing"])
    }

    func testCleanedUTF16ChapterTitleMatchesAChapterSearchForItsLastWord() {
        let markers = EmbeddedChapterFileParser.markers(in: tag(version: 3, frames: [
            Frame(elementID: "ch0", startMilliseconds: 0, encoding: 1, text: utf16LittleEndianWithBOM("Part Two"))
        ]))
        let chapters = EmbeddedChapterReader.chapters(from: markers, trackID: UUID(), duration: 60)
        XCTAssertEqual(chapters.count, 1)
        XCTAssertTrue(chapters[0].title.hasSuffix("Two"))
        XCTAssertEqual(chapters[0].title.unicodeScalars.count, "Part Two".unicodeScalars.count)
    }
}
