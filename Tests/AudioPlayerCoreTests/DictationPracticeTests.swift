import Foundation
import XCTest
@testable import AudioPlayerCore

final class DictationPracticeTests: XCTestCase {
    func testDefaultComparisonIgnoresCaseAndPunctuation() throws {
        let result = try DictationPractice.evaluate(
            expected: "Welcome back, to the show!",
            answer: "welcome back to the show",
            preferences: DictationPreferences()
        )
        XCTAssertEqual(result.accuracy, 100)
        XCTAssertTrue(result.passed)
        XCTAssertTrue(result.differences.allSatisfy { $0.kind == .correct })
    }

    func testStrictComparisonKeepsCaseAndPunctuation() throws {
        let preferences = DictationPreferences(ignoreCase: false, ignorePunctuation: false, passingPercentage: 100)
        let result = try DictationPractice.evaluate(expected: "Hello, world", answer: "hello world", preferences: preferences)
        XCTAssertFalse(result.passed)
        XCTAssertEqual(result.differences.map(\.kind), [.missing, .substituted, .correct])
        let exact = try DictationPractice.evaluate(expected: "Hello, world", answer: "Hello, world", preferences: preferences)
        XCTAssertTrue(exact.passed)
    }

    func testAlignmentReportsMissingExtraAndSubstitutedWords() throws {
        let missing = try DictationPractice.evaluate(
            expected: "Today we talk about sleep",
            answer: "Today we talk sleep",
            preferences: DictationPreferences()
        )
        XCTAssertEqual(missing.accuracy, 80)
        XCTAssertTrue(missing.passed)
        XCTAssertEqual(missing.differences.filter { $0.kind == .missing }.map(\.expected), ["about"])

        let extra = try DictationPractice.evaluate(
            expected: "Sleep helps memory",
            answer: "Sleep really helps memory",
            preferences: DictationPreferences()
        )
        XCTAssertEqual(extra.differences.filter { $0.kind == .extra }.map(\.actual), ["really"])
        XCTAssertFalse(extra.passed)

        let substituted = try DictationPractice.evaluate(
            expected: "Sleep helps memory",
            answer: "Sleep hurts memory",
            preferences: DictationPreferences()
        )
        XCTAssertEqual(substituted.differences[1].kind, .substituted)
        XCTAssertEqual(substituted.differences[1].expected, "helps")
        XCTAssertEqual(substituted.differences[1].actual, "hurts")
    }

    func testContractionsAndUnspacedLanguages() throws {
        let contraction = try DictationPractice.evaluate(
            expected: "Don't stop.",
            answer: "don’t stop",
            preferences: DictationPreferences()
        )
        XCTAssertEqual(contraction.accuracy, 100)
        XCTAssertEqual(DictationPractice.words("今日は、晴れ。"), ["今", "日", "は", "晴", "れ"])
        let japanese = try DictationPractice.evaluate(
            expected: "今日晴れ",
            answer: "今日雨れ",
            preferences: DictationPreferences()
        )
        XCTAssertEqual(japanese.accuracy, 75)
        XCTAssertEqual(DictationPractice.hint(for: "Sleep helps, memory."), "S____ h____ m_____")
    }

    func testInvalidAnswersAndSettingsThrow() {
        XCTAssertThrowsError(try DictationPractice.evaluate(expected: "Hello", answer: "  ... ", preferences: DictationPreferences())) {
            XCTAssertEqual($0 as? DictationPracticeError, .emptyAnswer)
        }
        XCTAssertThrowsError(try DictationPractice.evaluate(expected: "Hello", answer: String(repeating: "a", count: 2_001), preferences: DictationPreferences())) {
            XCTAssertEqual($0 as? DictationPracticeError, .answerTooLong)
        }
        XCTAssertThrowsError(try DictationPractice.evaluate(expected: "...", answer: "Hello", preferences: DictationPreferences())) {
            XCTAssertEqual($0 as? DictationPracticeError, .lineUnavailable)
        }
        XCTAssertThrowsError(try DictationPractice.evaluate(expected: "Hello", answer: "Hello", preferences: DictationPreferences(passingPercentage: 20))) {
            XCTAssertEqual($0 as? DictationPracticeError, .invalidSettings)
        }
    }

    func testLinesFilteringSummaryAndMarkdown() {
        let cues = [
            TranscriptCue(id: 0, startTime: 1, endTime: 3, text: "First\nline"),
            TranscriptCue(id: 1, startTime: 3, endTime: 5, text: "[music]"),
            TranscriptCue(id: 2, startTime: 5, endTime: 7, text: "..."),
            TranscriptCue(id: 3, startTime: 8, endTime: 8, text: "Invalid"),
            TranscriptCue(id: 4, startTime: 9, endTime: 12, text: "Second line"),
            TranscriptCue(id: 5, startTime: 13, endTime: 14, text: "Third line")
        ]
        let lines = DictationPractice.lines(from: cues)
        XCTAssertEqual(lines.map(\.text), ["First line", "[music]", "Second line", "Third line"])
        XCTAssertEqual(DictationPractice.words(lines[1].text), ["music"])

        var episode = DictationEpisodeProgress(trackID: UUID(), title: "Episode")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        episode.progress = [
            DictationProgress(lineID: lines[0].id, attempts: 1, bestAccuracy: 100, lastAccuracy: 100, lastAnswer: "First line", passed: true, revealed: false, updatedAt: now),
            DictationProgress(lineID: lines[2].id, attempts: 2, bestAccuracy: 50, lastAccuracy: 50, lastAnswer: "Second", passed: false, revealed: true, updatedAt: now)
        ]
        XCTAssertEqual(DictationPractice.filtered(lines, episode: episode, filter: .unfinished).map(\.id), [lines[1].id, lines[2].id, lines[3].id])
        XCTAssertEqual(DictationPractice.filtered(lines, episode: episode, filter: .needsPractice).map(\.id), [lines[2].id])
        XCTAssertEqual(
            DictationPractice.summary(lines: lines, episode: episode),
            DictationSummary(total: 4, attempted: 2, passed: 1, averageAccuracy: 75)
        )
        let report = DictationPractice.markdown(lines: lines, episode: episode)
        XCTAssertTrue(report.contains("# Dictation Practice: Episode"))
        XCTAssertTrue(report.contains("- Your answer: Second"))
        XCTAssertTrue(report.contains("- Answer revealed"))
        XCTAssertFalse(report.contains("Third line"))

        let changed = DictationPractice.lines(from: [TranscriptCue(id: 0, startTime: 1, endTime: 3, text: "Changed line")])
        XCTAssertNotEqual(changed.first?.id, lines[0].id)
    }
}
