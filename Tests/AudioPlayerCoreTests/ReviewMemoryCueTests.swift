import Foundation
import XCTest
@testable import AudioPlayerCore

final class ReviewMemoryCueTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }

    private func clip(_ title: String, notes: String = "Original notes") -> ReviewReplayClip {
        ReviewReplayClip(
            title: title,
            source: PodcastGlossarySource(trackID: UUID(), episodeTitle: "Episode", show: "Show", timestamp: 10),
            notes: notes,
            start: 10,
            end: 40
        )
    }

    private func state(_ clips: [ReviewReplayClip]) -> ReviewReplayState {
        var value = ReviewReplayState()
        let playlist = ReviewReplayPlaylist(title: "Review", clips: clips, createdAt: now)
        value.playlists = [playlist]
        value.selectedID = playlist.id
        return value
    }

    private func item(_ value: ReviewReplayState, _ clip: ReviewReplayClip, playlist: Int? = nil) throws -> ReviewRecallItem {
        let key = ReviewRecallKey(clip)
        let items: [ReviewRecallItem]
        if let playlist {
            items = value.insightItems(playlistID: value.playlists[playlist].id)
        } else {
            items = value.recallItems()
        }
        return try XCTUnwrap(items.first(where: { $0.id == key }))
    }

    @discardableResult
    private func save(
        _ value: inout ReviewReplayState,
        _ clip: ReviewReplayClip,
        cue: String? = nil,
        notes: String? = nil,
        allCopies: Bool = false
    ) throws -> Bool {
        let current = try item(value, clip)
        var draft = try value.annotationDraft(for: current)
        if let cue { draft.cue = cue }
        if let notes { draft.notes = notes }
        draft.applyToAllCopies = allCopies
        return try value.saveAnnotation(draft, at: now)
    }

    func testSavingNormalizesCueAndPreservesScheduleAndPlayback() throws {
        let a = clip("Learning")
        var value = state([a])
        let key = ReviewRecallKey(a)
        try value.recordInsightRating(key, rating: .good, at: now)
        value.playlists[0].clips[0].position = 20
        value.playlists[0].clips[0].status = .inProgress
        let before = value

        let changed = try save(&value, a, cue: "  Think about\n morning   practice  ", notes: "  First line\r\nSecond line  ")

        XCTAssertTrue(changed)
        XCTAssertEqual(value.memoryCue(for: key)?.text, "Think about morning practice")
        XCTAssertEqual(value.memoryCue(for: key)?.updatedAt, now)
        XCTAssertEqual(value.playlists[0].clips[0].notes, "First line\nSecond line")
        XCTAssertEqual(value.playlists[0].clips[0].position, 20)
        XCTAssertEqual(value.playlists[0].clips[0].status, .inProgress)
        XCTAssertEqual(value.recallRecords, before.recallRecords)
        XCTAssertEqual(value.insights, before.insights)
        try value.validate()
    }

    func testUndoAndRedoRestoreNotesAndCuesAcrossMultipleEdits() throws {
        let a = clip("Learning")
        var value = state([a])
        let key = ReviewRecallKey(a)
        try save(&value, a, cue: "Morning", notes: "Updated")
        try save(&value, a, cue: "")
        XCTAssertNil(value.memoryCue(for: key))

        try value.undoAnnotation(key)
        XCTAssertEqual(value.memoryCue(for: key)?.text, "Morning")
        XCTAssertEqual(value.playlists[0].clips[0].notes, "Updated")

        try value.undoAnnotation(key)
        XCTAssertNil(value.memoryCue(for: key))
        XCTAssertEqual(value.playlists[0].clips[0].notes, "Original notes")
        XCTAssertNil(value.lastAnnotationChange(for: key))

        try value.redoAnnotation(key)
        XCTAssertEqual(value.memoryCue(for: key)?.text, "Morning")
        XCTAssertEqual(value.playlists[0].clips[0].notes, "Updated")

        try save(&value, a, notes: "Different branch")
        XCTAssertNil(value.lastAnnotationChange(for: key, redo: true))
        XCTAssertThrowsError(try value.redoAnnotation(key))
        try value.validate()
    }

    func testUndoIsIndependentForEachClipAndKeepsLaterRatings() throws {
        let a = clip("A")
        let b = clip("B")
        var value = state([a, b])
        try save(&value, a, cue: "Cue A")
        try save(&value, b, cue: "Cue B")
        try value.recordInsightRating(ReviewRecallKey(a), rating: .again, at: now)
        let schedules = value.recallRecords

        try value.undoAnnotation(ReviewRecallKey(a))

        XCTAssertNil(value.memoryCue(for: ReviewRecallKey(a)))
        XCTAssertEqual(value.memoryCue(for: ReviewRecallKey(b))?.text, "Cue B")
        XCTAssertEqual(value.recallRecords, schedules)
    }

    func testSharedClipsShareCueAndOnlyChangeOtherNotesWhenRequested() throws {
        let a = clip("Shared", notes: "Morning note")
        var copy = clip("Shared", notes: "Evening note")
        copy.source = a.source
        var value = state([a])
        value.playlists.append(ReviewReplayPlaylist(title: "Evening", clips: [copy], createdAt: now))
        let key = ReviewRecallKey(a)

        try save(&value, a, cue: "Shared cue", notes: "New morning note")
        XCTAssertEqual(value.playlists[0].clips[0].notes, "New morning note")
        XCTAssertEqual(value.playlists[1].clips[0].notes, "Evening note")
        XCTAssertEqual(value.memoryCues?.cues.count, 1)

        try save(&value, a, allCopies: true)
        XCTAssertEqual(value.playlists.map { $0.clips[0].notes }, ["New morning note", "New morning note"])

        try value.undoAnnotation(key)
        XCTAssertEqual(value.playlists.map { $0.clips[0].notes }, ["New morning note", "Evening note"])

        try value.undoAnnotation(key)
        XCTAssertEqual(value.playlists[0].clips[0].notes, "Morning note")
        XCTAssertNil(value.memoryCue(for: key))
    }

    func testInvalidEditsLeaveStateUnchanged() throws {
        let a = clip("Learning")
        var value = state([a])
        let before = value

        XCTAssertThrowsError(try save(&value, a, cue: String(repeating: "x", count: 161)))
        XCTAssertThrowsError(try save(&value, a, notes: String(repeating: "x", count: 10_001)))
        XCTAssertThrowsError(try save(&value, a, cue: "Bad\u{0007}cue"))
        XCTAssertEqual(value, before)

        let unchanged = try save(&value, a)
        XCTAssertFalse(unchanged)
        XCTAssertEqual(value, before)

        let maximum = try save(&value, a, cue: String(repeating: "가", count: 160))
        XCTAssertTrue(maximum)
        try value.validate()
    }

    func testStaleDraftDoesNotOverwriteNewerChanges() throws {
        let a = clip("Learning")
        var value = state([a])
        let current = try item(value, a)
        var stale = try value.annotationDraft(for: current)
        stale.notes = "Stale notes"
        stale.cue = "Stale cue"

        try save(&value, a, cue: "Newer cue", notes: "Newer notes")
        let before = value
        XCTAssertThrowsError(try value.saveAnnotation(stale, at: now))
        XCTAssertEqual(value, before)

        value.playlists[0].clips.removeAll()
        value.playlists[0].currentClipID = nil
        XCTAssertThrowsError(try value.saveAnnotation(stale, at: now))
        XCTAssertThrowsError(try value.undoAnnotation(ReviewRecallKey(a)))
    }

    func testUndoRefusesToOverwriteNotesEditedInPlaylist() throws {
        let a = clip("Learning")
        var value = state([a])
        try save(&value, a, cue: "Cue", notes: "Inline note")
        value.playlists[0].clips[0].notes = "Playlist editor note"
        let before = value

        XCTAssertThrowsError(try value.undoAnnotation(ReviewRecallKey(a)))
        XCTAssertEqual(value, before)
    }

    func testCueOnlyEditPreservesExistingNoteFormatting() throws {
        let a = clip("Learning", notes: "  Indented note\n")
        var value = state([a])
        try save(&value, a, cue: "Cue")
        XCTAssertEqual(value.playlists[0].clips[0].notes, "  Indented note\n")
    }

    func testHintModesAndAutomaticDisplayAfterRepeatedForgetting() throws {
        let a = clip("Learning")
        var value = state([a])
        let key = ReviewRecallKey(a)
        XCTAssertEqual(
            value.hintPresentation(for: key),
            ReviewHintPresentation(cue: nil, visible: false, automatic: false, difficulty: 0)
        )
        try save(&value, a, cue: "Remember the morning")
        XCTAssertFalse(value.hintPresentation(for: key).visible)
        XCTAssertTrue(value.hintPresentation(for: key, override: true).visible)

        try value.recordInsightRating(key, rating: .again, at: now)
        XCTAssertFalse(value.hintPresentation(for: key).visible)
        try value.recordInsightRating(key, rating: .again, at: now)
        XCTAssertTrue(value.hintPresentation(for: key).visible)
        XCTAssertTrue(value.hintPresentation(for: key).automatic)
        XCTAssertFalse(value.hintPresentation(for: key, override: false).visible)

        for _ in 0..<3 {
            try value.recordInsightRating(key, rating: .good, at: now)
        }
        XCTAssertFalse(value.hintPresentation(for: key).automatic)

        value.memoryCues?.preferences.hideAfterRecovery = false
        XCTAssertTrue(value.hintPresentation(for: key).automatic)

        value.memoryCues?.preferences.mode = .manual
        XCTAssertFalse(value.hintPresentation(for: key).visible)

        value.memoryCues?.preferences.mode = .always
        XCTAssertTrue(value.hintPresentation(for: key).visible)

        value.memoryCues?.preferences.mode = .automatic
        value.memoryCues?.preferences.difficultyThreshold = 3
        XCTAssertFalse(value.hintPresentation(for: key).automatic)
    }

    func testCoverageAndFiltersRespectPlaylistAndSuspendedClips() throws {
        let a = clip("A")
        let b = clip("B")
        let c = clip("C")
        var value = state([a, b, c])
        var copy = b
        copy = ReviewReplayClip(title: b.title, source: b.source, notes: b.notes, start: b.start, end: b.end)
        let evening = ReviewReplayPlaylist(title: "Evening", clips: [copy], createdAt: now)
        value.playlists.append(evening)

        for clip in [a, b, c] {
            try value.recordInsightRating(ReviewRecallKey(clip), rating: .again, at: now)
            try value.recordInsightRating(ReviewRecallKey(clip), rating: .again, at: now)
        }
        try save(&value, a, cue: "Cue A")
        try save(&value, c, cue: "Cue C")
        try value.updateRecall(ReviewRecallKey(c)) { $0.withSuspended(true) }

        let all = value.cueCoverage(at: now, calendar: calendar)
        XCTAssertEqual(all.total, 2)
        XCTAssertEqual(all.withCue, 1)
        XCTAssertEqual(all.fraction, 0.5)
        XCTAssertEqual(all.difficult, 2)
        XCTAssertEqual(all.difficultWithCue, 1)
        XCTAssertEqual(all.automatic, 1)
        XCTAssertEqual(all.missingDifficult.map(\.id), [ReviewRecallKey(b)])

        let scoped = value.cueCoverage(at: now, playlistID: evening.id, calendar: calendar)
        XCTAssertEqual(scoped.total, 1)
        XCTAssertEqual(scoped.withCue, 0)
        XCTAssertEqual(scoped.unhintedReviews, 2)

        let report = value.insightReport(at: now, calendar: calendar)
        XCTAssertEqual(
            Set(value.filterDifficultClips(report.difficult, by: .withCue).map(\.id)),
            Set([ReviewRecallKey(a), ReviewRecallKey(c)])
        )
        XCTAssertEqual(
            value.filterDifficultClips(report.difficult, by: .withoutCue).map(\.id),
            [ReviewRecallKey(b)]
        )
        XCTAssertEqual(value.filterDifficultClips(report.difficult, by: .all).count, 3)

        let empty = ReviewReplayState().cueCoverage(at: now, calendar: calendar)
        XCTAssertEqual(empty.total, 0)
        XCTAssertEqual(empty.fraction, 0)
        XCTAssertNil(empty.hintedRetention)
    }

    func testHintedReviewStatisticsUseSelectedWeekAndIgnoreUndoneRatings() throws {
        let a = clip("A")
        var value = state([a])
        let key = ReviewRecallKey(a)
        let previous = now.addingTimeInterval(-8 * 86_400)

        let old = try value.recordInsightRating(key, rating: .again, at: previous)
        value.recordHintedReview(old)
        let hinted = try value.recordInsightRating(key, rating: .good, at: now)
        value.recordHintedReview(hinted)
        value.recordHintedReview(hinted)
        try value.recordInsightRating(key, rating: .again, at: now)

        var coverage = value.cueCoverage(at: now, calendar: calendar)
        XCTAssertEqual(coverage.hintedReviews, 1)
        XCTAssertEqual(coverage.hintedRemembered, 1)
        XCTAssertEqual(coverage.hintedRetention, 1)
        XCTAssertEqual(coverage.unhintedReviews, 1)
        XCTAssertEqual(coverage.unhintedRetention, 0)

        let earlier = value.cueCoverage(at: now, weeksAgo: 1, calendar: calendar)
        XCTAssertEqual(earlier.hintedReviews, 1)
        XCTAssertEqual(earlier.hintedRemembered, 0)

        try value.startFocusedDrill(at: now, available: { _ in true })
        try value.rateFocusedDrill(key, rating: .good, at: now)
        let drillEvent = try XCTUnwrap(value.insights?.events.last)
        value.recordHintedReview(drillEvent)
        XCTAssertEqual(value.cueCoverage(at: now, calendar: calendar).hintedReviews, 2)

        try value.undoFocusedDrill()
        coverage = value.cueCoverage(at: now, calendar: calendar)
        XCTAssertEqual(coverage.hintedReviews, 1)
    }

    func testLegacyDataLoadsAndSavedCuesRoundTrip() throws {
        let a = clip("Learning")
        var value = state([a])
        let legacy = try JSONEncoder().encode(value)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: legacy) as? [String: Any])
        XCTAssertNil(object["memoryCues"])
        let decodedLegacy = try JSONDecoder().decode(ReviewReplayState.self, from: legacy)
        XCTAssertNil(decodedLegacy.memoryCues)
        XCTAssertEqual(decodedLegacy.hintPreferences, ReviewHintPreferences())
        try decodedLegacy.validate()

        try save(&value, a, cue: "Morning", notes: "Saved")
        let data = try JSONEncoder().encode(value)
        var restored = try JSONDecoder().decode(ReviewReplayState.self, from: data)
        XCTAssertEqual(restored, value)
        try restored.undoAnnotation(ReviewRecallKey(a))
        XCTAssertEqual(restored.playlists[0].clips[0].notes, "Original notes")
    }

    func testInvalidSavedCueDataIsRejected() throws {
        let a = clip("Learning")
        var value = state([a])
        try save(&value, a, cue: "Morning")
        let cue = try XCTUnwrap(value.memoryCues?.cues.first)

        var duplicate = value
        duplicate.memoryCues?.cues.append(cue)
        XCTAssertThrowsError(try duplicate.validate())

        var invalid = value
        invalid.memoryCues?.preferences.difficultyThreshold = 0
        XCTAssertThrowsError(try invalid.validate())

        var blank = value
        blank.memoryCues?.cues[0].text = ""
        XCTAssertThrowsError(try blank.validate())
    }

    func testHistoryLimitKeepsMostRecentEdits() throws {
        let a = clip("Learning")
        var value = state([a])
        for index in 0..<55 {
            try save(&value, a, cue: "Cue \(index)")
        }
        XCTAssertEqual(value.memoryCues?.undoHistory.count, ReviewMemoryCueState.maximumHistory)
        try value.undoAnnotation(ReviewRecallKey(a))
        XCTAssertEqual(value.memoryCue(for: ReviewRecallKey(a))?.text, "Cue 53")
    }

    func testMovingClipRangeMovesCueAndUndoHistory() throws {
        let a = clip("Learning")
        var value = state([a])
        let old = ReviewRecallKey(a)
        try save(&value, a, cue: "Morning")
        value.playlists[0].clips[0].end = 50
        let new = ReviewRecallKey(value.playlists[0].clips[0])

        value.moveMemoryCue(from: old, to: new)

        XCTAssertNil(value.memoryCue(for: old))
        XCTAssertEqual(value.memoryCue(for: new)?.text, "Morning")
        try value.undoAnnotation(new)
        XCTAssertNil(value.memoryCue(for: new))
        try value.redoAnnotation(new)
        XCTAssertEqual(value.memoryCue(for: new)?.text, "Morning")
        try value.validate()
    }

    func testSuggestedCueMasksAnswerAndWarnsAboutRevealingCues() {
        let a = clip("Habit Formation", notes: "Practice recall every morning")
        let suggestion = ReviewAnnotationText.suggestedCue(for: a)
        XCTAssertEqual(suggestion, "First letters: P… r… e… m…")
        XCTAssertFalse(ReviewAnnotationText.revealsAnswer(suggestion, clip: a))
        XCTAssertTrue(ReviewAnnotationText.revealsAnswer("Think about HABIT FORMATION", clip: a))
        XCTAssertTrue(ReviewAnnotationText.revealsAnswer("Practice recall every morning", clip: a))
        XCTAssertFalse(ReviewAnnotationText.revealsAnswer("", clip: a))

        let empty = clip("기억 연습", notes: "")
        XCTAssertEqual(ReviewAnnotationText.suggestedCue(for: empty), "First letters: 기… 연…")
    }
}
