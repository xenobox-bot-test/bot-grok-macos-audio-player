import Foundation
import AudioPlayerCore

public enum ShadowingReviewTab: String, CaseIterable, Identifiable {
    case today
    case schedule
    case history
    case learning

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .today: return "Today"
        case .schedule: return "Next 7 Days"
        case .history: return "History"
        case .learning: return "Learning Progress"
        }
    }
}

@MainActor
public extension SpeakerShadowingModel {
    var dailyReview: ShadowingDailyReviewState { storage.saved.review }

    var reviewPlan: ShadowingReviewPlan {
        guard let player, !sourceFailed, !storage.loadFailed else { return ShadowingReviewPlan() }
        return ShadowingReviewPlanner.plan(
            state: storage.saved,
            map: player.speakerMap.saved,
            tracks: tracks,
            at: now(),
            calendar: reviewCalendar
        )
    }

    var reviewForecast: [ShadowingForecastDay] {
        guard let player, !sourceFailed, !storage.loadFailed else { return [] }
        return ShadowingReviewPlanner.forecast(
            state: storage.saved,
            map: player.speakerMap.saved,
            tracks: tracks,
            at: now(),
            calendar: reviewCalendar
        )
    }

    var reviewNewCards: [ShadowingReviewEntry] {
        guard let player, !sourceFailed, !storage.loadFailed else { return [] }
        return ShadowingReviewPlanner.unique(ShadowingReviewPlanner.entries(
            state: storage.saved, map: player.speakerMap.saved, tracks: tracks
        )).filter { $0.isNew }
    }

    var activeReviewItem: ShadowingReviewItem? {
        guard dailyReviewActive, let item = dailyReview.session?.current,
              playback.active?.id == item.turn.id else { return nil }
        return item
    }

    var activeReviewCard: ShadowingCard? {
        guard let item = activeReviewItem else { return nil }
        return storage.saved.reviewCard(item.key)
    }

    var reviewStreak: Int {
        let calendar = reviewCalendar
        let days = Set(dailyReview.history.map { calendar.startOfDay(for: $0.date) })
        var day = calendar.startOfDay(for: now())
        if !days.contains(day) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }
        var count = 0
        while days.contains(day) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    func openDailyReview(player: PlayerViewModel) {
        stop()
        open(player: player)
        showsDailyReview = true
    }

    func closeDailyReview() {
        stop()
        showsDailyReview = false
    }

    @discardableResult
    func updateReviewSettings(_ settings: ShadowingReviewSettings) -> Bool {
        let saved = storage.change("Saved daily review settings", recordUndo: false) { state in
            try settings.validate()
            var cleaned = settings
            let existing = Set(state.decks.map { $0.id })
            cleaned.excludedDeckIDs = cleaned.excludedDeckIDs.filter { existing.contains($0) }
            state.review.settings = cleaned
        }
        if saved, dailyReviewActive, let item = dailyReview.session?.current,
           dailyReview.settings.excludedDeckIDs.contains(item.key.deckID) {
            continueDailyReview()
        }
        return saved
    }

    @discardableResult
    func setReviewDeck(_ id: UUID, included: Bool) -> Bool {
        var settings = dailyReview.settings
        settings.excludedDeckIDs.removeAll { $0 == id }
        if !included { settings.excludedDeckIDs.append(id) }
        return updateReviewSettings(settings)
    }

    @discardableResult
    func startDailyReview() -> Bool {
        guard canUseDailyReview() else { return false }
        if let session = dailyReview.session, !session.isFinished {
            storage.errorText = "Resume or end the saved review session before starting another"
            return false
        }
        let plan = reviewPlan
        guard !plan.items.isEmpty else {
            storage.errorText = "There are no cards available for today's review. Check your daily limits and the upcoming schedule"
            return false
        }
        stop()
        let session = ShadowingReviewSession(items: plan.items, startedAt: now(), settings: dailyReview.settings)
        let saved = storage.change("Started daily review", recordUndo: false) { state in
            state.archiveCurrentFocusedSession()
            state.review.session = session
            state.review.lastUndo = nil
        }
        guard saved else { return false }
        return playReviewSession()
    }

    @discardableResult
    func resumeDailyReview() -> Bool {
        guard canUseDailyReview() else { return false }
        guard let session = dailyReview.session, !session.isFinished else {
            storage.errorText = "There is no unfinished review session"
            return false
        }
        stop()
        return playReviewSession()
    }

    @discardableResult
    func endDailyReview() -> Bool {
        stop()
        return storage.change("Ended review session. Unreviewed cards remain scheduled", recordUndo: false) { state in
            state.archiveCurrentFocusedSession()
            state.review.session = nil
            state.review.lastUndo = nil
        }
    }

    @discardableResult
    func rateDailyReview(_ rating: ShadowingRating) -> Bool {
        guard canUseDailyReview() else { return false }
        guard let item = activeReviewItem, let player else {
            storage.errorText = "Start a daily review before rating a card"
            return false
        }
        let date = now()
        let success = storage.change("Saved review", recordUndo: false) { state in
            guard var session = state.review.session, session.current?.id == item.id else {
                throw SpeakerMapError.invalid("The current review card changed")
            }
            guard let card = state.reviewCard(item.key), card.turn == item.turn, !card.suspended else {
                throw SpeakerMapError.invalid("This review card changed or was suspended. Skip it to continue")
            }
            guard !state.review.settings.excludedDeckIDs.contains(item.key.deckID) else {
                throw SpeakerMapError.invalid("This practice deck is excluded from daily reviews. Skip this card to continue")
            }
            if let expected = item.expectedProgress, ShadowingProgress(card) != expected {
                throw SpeakerMapError.invalid("This card's progress changed after focused practice started. Skip it to keep the newer progress")
            }
            guard player.speakerMap.saved.turns.contains(item.turn) else {
                throw SpeakerMapError.invalid("This turn changed in Speaker Map. Skip this card and update its practice deck")
            }
            let previousSession = session
            let change = try state.changeReviewCard(item.key) { card in
                card.rate(rating, at: date)
            }
            let isNew = card.lastRating == nil && card.scheduledBeforePractice != true && !item.retry
            var record = ShadowingReviewRecord(
                id: UUID(),
                key: item.key,
                deckName: state.decks.first(where: { $0.id == item.key.deckID })?.name ?? "Practice deck",
                text: item.turn.text,
                date: date,
                rating: rating,
                previousDue: card.dueAt,
                nextDue: change.after.dueAt,
                isNew: isNew,
                retry: item.retry
            )
            record.turn = item.turn
            record.coachingContext = state.coachingContext(for: item.key)
            if session.focusedTitle != nil {
                record.focused = true
                var results = state.focusedResults(for: session)
                if session.focusedResults == nil {
                    session.focusedReconstructed = true
                }
                results.append(ShadowingFocusedResult(key: item.key, rating: rating, after: change.after))
                session.focusedResults = results
                session.focusedPostponed?.removeAll { $0 == item.key }
            }
            session.reviewed += 1
            if rating == .again, !item.retry, session.settings.retryForgottenCards, session.items.count < 500 {
                var retry = ShadowingReviewItem(key: item.key, turn: item.turn, isNew: false, retry: true)
                if session.focusedTitle != nil {
                    retry.expectedProgress = change.after
                }
                session.items.append(retry)
            }
            session.position += 1
            state.review.session = session
            state.review.append(record)
            state.review.lastUndo = ShadowingReviewUndo(
                action: "review",
                changes: [change],
                previousSession: previousSession,
                recordID: record.id
            )
        }
        if success { continueDailyReview() }
        return success
    }

    @discardableResult
    func skipDailyReview() -> Bool {
        guard dailyReviewActive, let item = dailyReview.session?.current else {
            storage.errorText = "Start a daily review before skipping a card"
            return false
        }
        let success = storage.change("Skipped card. Its review date is unchanged", recordUndo: false) { state in
            guard state.review.session?.current?.id == item.id else {
                throw SpeakerMapError.invalid("The current review card changed")
            }
            state.review.session?.position += 1
            state.review.session?.skipped += 1
            state.review.lastUndo = nil
        }
        if success { continueDailyReview() }
        return success
    }

    @discardableResult
    func rescheduleReview(_ key: ShadowingReviewKey, inDays days: Int) -> Bool {
        guard canUseDailyReview() else { return false }
        guard (0...30).contains(days) else {
            storage.errorText = "Choose a review date between today and 30 days from now"
            return false
        }
        let date = now()
        let active = dailyReviewActive && dailyReview.session?.current?.key == key
        let success = storage.change(days == 0 ? "Scheduled card for today" : "Rescheduled review card", recordUndo: false) { state in
            guard let card = state.reviewCard(key), !card.suspended else {
                throw SpeakerMapError.invalid("This review card is unavailable or suspended")
            }
            let target = days == 0 ? date : try ShadowingReviewPlanner.day(days, from: date, calendar: self.reviewCalendar)
            let previousSession = state.review.session
            let change = try state.changeReviewCard(key) { card in
                card.dueAt = target
                if card.lastRating == nil {
                    card.scheduledBeforePractice = true
                }
            }
            if var session = state.review.session, !session.isFinished {
                if active {
                    session.position += 1
                    session.postponed += 1
                }
                if days > 0 {
                    if session.focusedTitle != nil, session.items.contains(where: { $0.key == key }) {
                        var postponed = session.focusedPostponed ?? []
                        if !postponed.contains(key) { postponed.append(key) }
                        session.focusedPostponed = postponed
                    }
                    let prefix = Array(session.items.prefix(session.position))
                    let suffix = session.items.dropFirst(session.position).filter { $0.key != key }
                    session.items = prefix + suffix
                } else {
                    session.focusedPostponed?.removeAll { $0 == key }
                    for index in session.position..<session.items.count where session.items[index].key == key {
                        if session.items[index].expectedProgress == change.before {
                            session.items[index].expectedProgress = change.after
                        }
                    }
                }
                state.review.session = session
            }
            state.review.lastUndo = ShadowingReviewUndo(
                action: "rescheduling",
                changes: [change],
                previousSession: previousSession,
                recordID: nil
            )
        }
        if success && active { continueDailyReview() }
        return success
    }

    @discardableResult
    func balanceOverdueReviews(over days: Int) -> Bool {
        guard canUseDailyReview(), let player else { return false }
        guard (2...14).contains(days) else {
            storage.errorText = "Spread overdue reviews over 2 to 14 days"
            return false
        }
        let date = now()
        let today = reviewCalendar.startOfDay(for: date)
        let overdue = ShadowingReviewPlanner.unique(ShadowingReviewPlanner.entries(
            state: storage.saved, map: player.speakerMap.saved, tracks: tracks
        )).filter { entry in
            guard entry.problem == nil, !entry.isNew, let due = entry.card.dueAt else { return false }
            return due < today
        }.sorted {
            let left = $0.card.dueAt ?? .distantPast
            let right = $1.card.dueAt ?? .distantPast
            return left == right ? $0.key.id < $1.key.id : left < right
        }
        guard !overdue.isEmpty else {
            storage.errorText = "There are no overdue reviews to spread out"
            return false
        }
        stop()
        return storage.change("Spread \(overdue.count) overdue reviews over \(days) days", recordUndo: false) { state in
            var changes: [ShadowingReviewChange] = []
            var moved = Set<ShadowingReviewKey>()
            for (index, entry) in overdue.enumerated() {
                let offset = index % days
                guard offset > 0 else { continue }
                let target = try ShadowingReviewPlanner.day(offset, from: date, calendar: self.reviewCalendar)
                changes.append(try state.changeReviewCard(entry.key) { $0.dueAt = target })
                moved.insert(entry.key)
            }
            let previousSession = state.review.session
            if var session = state.review.session, !session.isFinished {
                let prefix = Array(session.items.prefix(session.position))
                let suffix = session.items.dropFirst(session.position).filter { !moved.contains($0.key) }
                if session.focusedTitle != nil {
                    var postponed = session.focusedPostponed ?? []
                    for item in session.items.dropFirst(session.position) where moved.contains(item.key) && !postponed.contains(item.key) {
                        postponed.append(item.key)
                    }
                    session.focusedPostponed = postponed
                }
                session.items = prefix + suffix
                state.review.session = session
            }
            state.review.lastUndo = ShadowingReviewUndo(
                action: "spreading overdue reviews",
                changes: changes,
                previousSession: previousSession,
                recordID: nil
            )
        }
    }

    @discardableResult
    func undoDailyReview() -> Bool {
        guard !storage.loadFailed else {
            storage.errorText = "Recover the saved data before making changes"
            return false
        }
        guard let undo = dailyReview.lastUndo else {
            storage.errorText = "There is no daily review change to undo"
            return false
        }
        let success = storage.change("Undid the last daily review change", recordUndo: false) { state in
            for change in undo.changes {
                guard let deck = state.decks.first(where: { $0.id == change.key.deckID }),
                      deck.progressGeneration == change.generation,
                      let card = deck.cards.first(where: { $0.id == change.key.cardID }),
                      card.turn == change.turn,
                      ShadowingProgress(card) == change.after else {
                    throw SpeakerMapError.invalid("These cards changed after this action, so it can no longer be undone")
                }
                _ = try state.changeReviewCard(change.key) { card in
                    change.before.apply(to: &card)
                }
            }
            if let recordID = undo.recordID {
                state.review.history.removeAll { $0.id == recordID }
            }
            state.review.session = undo.previousSession
            state.review.lastUndo = nil
        }
        if success { stop() }
        return success
    }

    func reviewScheduleMarkdown() -> String {
        let forecast = reviewForecast
        guard forecast.contains(where: { !$0.entries.isEmpty }) || !reviewNewCards.isEmpty else { return "" }
        let formatter = DateFormatter()
        formatter.calendar = reviewCalendar
        formatter.timeZone = reviewCalendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        var lines = ["# Speaker Shadowing Review Schedule", ""]
        for day in forecast {
            lines.append("## \(formatter.string(from: day.date))")
            lines.append("")
            if day.entries.isEmpty { lines.append("No reviews scheduled") }
            for entry in day.entries {
                lines.append(reviewMarkdownLine(entry))
            }
            lines.append("")
        }
        if !reviewNewCards.isEmpty {
            lines.append("## New cards")
            lines.append("")
            lines.append(contentsOf: reviewNewCards.map { reviewMarkdownLine($0) })
        }
        return lines.joined(separator: "\n") + "\n"
    }

    @discardableResult
    func exportReviewSchedule(to url: URL) -> Bool {
        guard canUseDailyReview(), let player else { return false }
        return storage.export(reviewScheduleMarkdown(), to: url, tracks: tracks, speakerMap: player.speakerMap)
    }
}

@MainActor
extension SpeakerShadowingModel {
    func canUseDailyReview() -> Bool {
        guard player != nil else {
            storage.errorText = "Open Speaker Shadowing Practice before starting a daily review"
            return false
        }
        guard !storage.loadFailed, !sourceFailed else {
            storage.errorText = "Recover saved data before using daily reviews"
            return false
        }
        return true
    }

    func reviewMarkdownLine(_ entry: ShadowingReviewEntry) -> String {
        let text = entry.card.turn.text.isEmpty ? "(No transcript)" : SpeakerToolText.clean(entry.card.turn.text)
        let problem = entry.problem.map { " (Unavailable: \($0))" } ?? ""
        return "- **\(SpeakerToolText.clean(entry.deckName))** — \(SpeakerToolText.clean(title(for: entry.card.turn.trackID))) \(SpeakerMapTime.format(entry.card.turn.start)): \(text)\(problem)"
    }

    func continueDailyReview() {
        stop()
        _ = playReviewSession()
    }

    func reviewItemProblem(_ item: ShadowingReviewItem, state: SpeakerShadowingState) -> String? {
        guard let player else { return "The player is unavailable" }
        guard let card = state.reviewCard(item.key) else { return "Card or practice deck was removed" }
        if state.review.settings.excludedDeckIDs.contains(item.key.deckID) {
            return "Practice deck is excluded from daily reviews"
        }
        if card.suspended { return "Card is suspended" }
        if card.turn != item.turn || !player.speakerMap.saved.turns.contains(item.turn) {
            return "Turn changed in Speaker Map"
        }
        if let expected = item.expectedProgress, ShadowingProgress(card) != expected {
            return "Card progress changed after focused practice started"
        }
        if state.review.session?.focusedTitle == nil && !item.retry && !card.isDue(at: now()) {
            return "Card is no longer due"
        }
        return SpeakerSequencePlayer.unavailableReason(item.turn, tracks: tracks)
    }

    func playReviewSession() -> Bool {
        guard let player else { return false }
        var skippedMessages: [String] = []
        while let session = dailyReview.session, let item = session.current {
            if let problem = reviewItemProblem(item, state: storage.saved) {
                guard skipUnavailableReview(item, reason: problem) else { return false }
                skippedMessages.append(problem)
                continue
            }
            player.speakerMap.stopPlayback()
            dailyReviewActive = true
            sessionDeckID = nil
            sessionSettings = session.settings.practiceSettings
            loadedIndex = nil
            resetTurn()
            if playback.start([item.turn], player: player) {
                if !skippedMessages.isEmpty {
                    storage.statusText = "Skipped \(skippedMessages.count) unavailable or changed review cards"
                }
                return true
            }
            dailyReviewActive = false
            endSession()
            guard skipUnavailableReview(item, reason: "Audio could not be played") else { return false }
            skippedMessages.append("Audio could not be played")
        }
        dailyReviewActive = false
        if !skippedMessages.isEmpty {
            storage.statusText = "Review ended after skipping \(skippedMessages.count) unavailable or changed cards"
        } else if dailyReview.session?.isFinished == true {
            storage.statusText = dailyReview.session?.focusedTitle == nil ? "Daily review session finished" : "Focused practice finished"
        }
        return false
    }

    func skipUnavailableReview(_ item: ShadowingReviewItem, reason: String) -> Bool {
        storage.change(nil, recordUndo: false) { state in
            guard state.review.session?.current?.id == item.id else {
                throw SpeakerMapError.invalid("The current review card changed")
            }
            state.review.session?.position += 1
            state.review.session?.skipped += 1
        }
    }
}
