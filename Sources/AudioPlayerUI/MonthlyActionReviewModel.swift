import Combine
import Foundation
import AudioPlayerCore

public enum MonthlyReviewDraft: Equatable {
    case summary(MonthlyActionReview)
    case focus(MonthlyFocus, timestamp: String)
}

public enum MonthlyEpisodeFilter: String, CaseIterable, Identifiable {
    case all = "All Episodes"
    case highImpact = "High Impact"
    case blocked = "Blocked or Partial"
    case carriedOver = "Has Carried-Over Actions"

    public var id: String { rawValue }
}

@MainActor
public final class MonthlyActionReviewModel: ObservableObject {
    @Published public private(set) var saved = MonthlyReviewState()
    @Published public var draft: MonthlyReviewDraft?
    @Published public private(set) var selectedMonth = ReviewMonth(Date())
    @Published public var search = ""
    @Published public var episodeFilter: MonthlyEpisodeFilter = .all
    @Published public var selection: Set<UUID> = []
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var undoStack: [MonthlyReviewState] = []
    private var store: StudyFileStore<MonthlyReviewState>?
    private weak var player: PlayerViewModel?

    public init() {}

    public var now: Date { player?.currentDate() ?? Date() }
    public var currentMonth: ReviewMonth { ReviewMonth(now) }
    public var tracks: [AudioTrack] { player?.portableToolTracks ?? [] }
    public var actionItems: [PodcastActionItem] { player?.podcastActions.saved.items ?? [] }
    public var weeklyState: WeeklyReviewState { player?.weeklyActionReview.saved ?? WeeklyReviewState() }
    public var review: MonthlyActionReview { saved.review(for: selectedMonth) }
    public var canEdit: Bool { !loadFailed && draft == nil }
    public var canEditMonth: Bool { canEdit && !review.isFinalized }

    public var liveSnapshot: MonthlyReviewSnapshot {
        saved.liveSnapshot(for: selectedMonth, actions: actionItems, weekly: weeklyState)
    }

    public var snapshot: MonthlyReviewSnapshot {
        saved.snapshot(for: selectedMonth, actions: actionItems, weekly: weeklyState)
    }

    public var hasChangedSinceFinalizing: Bool {
        guard let frozen = review.snapshot else { return false }
        return frozen != liveSnapshot
    }

    public var trends: [MonthlyReviewTrend] {
        saved.trend(endingAt: selectedMonth, actions: actionItems, weekly: weeklyState)
    }

    public var visibleEpisodes: [MonthlyEpisode] {
        let data = snapshot
        let terms = PodcastGlossaryText.key(search).split(whereSeparator: { $0.isWhitespace }).map(String.init)
        return data.episodes.filter { episode in
            switch episodeFilter {
            case .all: break
            case .highImpact:
                guard let impact = episode.averageImpact, impact >= 4 else { return false }
            case .blocked:
                let blocked = episode.reflections.contains {
                    $0.reflection.outcome == .blocked || $0.reflection.outcome == .partial
                }
                if !blocked { return false }
            case .carriedOver:
                if episode.carriedOver == 0 { return false }
            }
            var fields = [episode.source.episodeTitle, episode.source.show]
            fields += (data.completed + data.carriedOver)
                .filter { $0.source.trackID == episode.id }
                .flatMap { [$0.title, $0.completionNote] }
            fields += episode.reflections.flatMap { [$0.reflection.reflection, $0.reflection.nextStep] }
            let text = PodcastGlossaryText.key(fields.joined(separator: " "))
            return terms.allSatisfy { text.contains($0) }
        }
    }

    public var openCarryOver: [WeeklyReviewEntry] {
        let open = Set(actionItems.filter { $0.status.isOpen }.map(\.id))
        return snapshot.carriedOver.filter { open.contains($0.id) }
    }

    public var protectedStorageURLs: Set<URL> {
        var result = Set<URL>()
        for value in [store, previousBackup].compactMap({ $0 }) {
            result.insert(value.fileURL.standardizedFileURL.resolvingSymlinksInPath())
            result.insert(value.backupURL.standardizedFileURL.resolvingSymlinksInPath())
        }
        return result
    }

    private var previousBackup: StudyFileStore<MonthlyReviewState>? {
        guard let store else { return nil }
        return StudyFileStore(fileURL: store.fileURL.appendingPathExtension("previous"))
    }

    public func attach(_ store: StudyFileStore<MonthlyReviewState>) {
        self.store = store
        reload()
    }

    public func open(player: PlayerViewModel, month: ReviewMonth? = nil) {
        self.player = player
        if draft == nil {
            let requested = month ?? currentMonth
            if requested.isValid && requested <= currentMonth {
                selectedMonth = requested
            } else {
                selectedMonth = currentMonth
            }
            selection = []
        }
        objectWillChange.send()
    }

    @discardableResult
    public func select(_ month: ReviewMonth) -> Bool {
        guard draft == nil else {
            errorText = "Save or cancel your current edits before changing months"
            return false
        }
        guard month.isValid, month <= currentMonth else {
            errorText = "Choose the current month or an earlier month"
            return false
        }
        selectedMonth = month
        selection = []
        if !loadFailed { errorText = nil }
        return true
    }

    public func reload() {
        guard let store else { return }
        do {
            saved = try store.load() ?? MonthlyReviewState()
            loadFailed = false
            errorText = nil
            draft = nil
            selection = []
            undoStack = []
        } catch {
            loadFailed = true
            errorText = "Could not read the saved monthly reviews: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recover() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            var value = MonthlyReviewState()
            var message = "Monthly reviews recovered"
            do {
                value = try store.load() ?? MonthlyReviewState()
            } catch {
                guard error is DecodingError || error is WeeklyReviewError || error is PodcastGlossaryError else {
                    throw error
                }
                let corrupt = try Data(contentsOf: store.fileURL)
                let archive = store.fileURL.appendingPathExtension("corrupt-\(UUID().uuidString)")
                try corrupt.write(to: archive, options: .atomic)
                if let backup = previousBackup, let restored = try? backup.load() {
                    value = restored
                    message = "Restored the previous monthly reviews and kept the unreadable data in a backup file"
                } else {
                    message = "Started new monthly reviews and kept the unreadable data in a backup file"
                }
            }
            try store.save(value)
            saved = value
            loadFailed = false
            errorText = nil
            draft = nil
            selection = []
            undoStack = []
            statusText = message
            return true
        } catch {
            errorText = "Could not recover monthly reviews: \(error.localizedDescription)"
            return false
        }
    }

    private func persist(_ value: MonthlyReviewState) throws {
        try value.validate()
        if let store {
            if FileManager.default.fileExists(atPath: store.fileURL.path) {
                try previousBackup?.save(saved)
            }
            try store.save(value)
        }
    }

    private func editProblem() -> String? {
        if loadFailed { return "Recover the saved monthly reviews before making changes" }
        if draft != nil { return "Save or cancel your current edits first" }
        if review.isFinalized { return "Reopen this monthly review before changing it" }
        return nil
    }

    private func requireEdit() -> Bool {
        if let problem = editProblem() {
            errorText = problem
            return false
        }
        return true
    }

    @discardableResult
    private func change(
        _ message: String,
        savingDraft: Bool = false,
        allowingFinalized: Bool = false,
        _ body: (inout MonthlyActionReview) throws -> Void
    ) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved monthly reviews before making changes"
            return false
        }
        guard draft == nil || savingDraft else {
            errorText = "Save or cancel your current edits first"
            return false
        }
        do {
            var value = review
            guard !value.isFinalized || allowingFinalized else {
                throw WeeklyReviewError.invalid("Reopen this monthly review before changing it")
            }
            try body(&value)
            var next = saved
            try next.put(value)
            try next.validate()
            if next != saved {
                try persist(next)
                undoStack.append(saved)
                if undoStack.count > 30 { undoStack.removeFirst() }
                saved = next
            }
            errorText = nil
            statusText = message
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func beginSummary() -> Bool {
        guard requireEdit() else { return false }
        errorText = nil
        draft = .summary(review)
        return true
    }

    @discardableResult
    public func beginFocus(_ existing: MonthlyFocus? = nil) -> Bool {
        guard requireEdit() else { return false }
        if existing == nil && review.focus.count >= 20 {
            errorText = "Use up to 20 different focus items for next month"
            return false
        }
        let value = existing ?? MonthlyFocus()
        errorText = nil
        draft = .focus(value, timestamp: PodcastGlossaryText.timestamp(value.source?.timestamp ?? 0))
        return true
    }

    @discardableResult
    public func chooseFocusEpisode(_ trackID: UUID?, useCurrentMoment: Bool = false) -> Bool {
        guard case .focus(var focus, _) = draft else { return false }
        do {
            guard let trackID else {
                focus.source = nil
                draft = .focus(focus, timestamp: "0:00")
                errorText = nil
                return true
            }
            guard let track = tracks.first(where: { $0.id == trackID }) else {
                throw WeeklyReviewError.invalid("Choose an episode that is still in the library")
            }
            var time: TimeInterval = 0
            if useCurrentMoment {
                guard let player, player.currentTrack?.id == trackID else {
                    throw WeeklyReviewError.invalid("Play this episode to use the current moment")
                }
                time = player.currentTime
            }
            focus.source = try PodcastGlossarySource(track: track, timestamp: time)
            draft = .focus(focus, timestamp: PodcastGlossaryText.timestamp(time))
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func saveDraft() -> Bool {
        guard let draft else { return false }
        switch draft {
        case .summary(let input):
            let success = change("Saved monthly reflection", savingDraft: true) { value in
                value.reflection = PodcastGlossaryText.clean(input.reflection)
                value.lessons = PodcastGlossaryText.clean(input.lessons)
                value.nextTarget = input.nextTarget
            }
            if success { self.draft = nil }
            return success
        case .focus(let input, let timestamp):
            do {
                var value = input
                value.title = PodcastGlossaryText.clean(value.title)
                value.notes = PodcastGlossaryText.clean(value.notes)
                if var source = value.source {
                    let time = timestamp == PodcastGlossaryText.timestamp(source.timestamp)
                        ? source.timestamp
                        : try PodcastGlossaryText.parseTimestamp(timestamp)
                    if let track = tracks.first(where: { $0.id == source.trackID }),
                       track.duration > 0, time > track.duration {
                        throw WeeklyReviewError.invalid("The timestamp is beyond the end of this episode")
                    }
                    source.timestamp = time
                    value.source = source
                }
                try value.validate()
                let cleaned = value
                let success = change("Saved focus item", savingDraft: true) { review in
                    let duplicate = review.focus.contains {
                        $0.id != cleaned.id && PodcastGlossaryText.key($0.title) == PodcastGlossaryText.key(cleaned.title)
                    }
                    guard !duplicate else {
                        throw WeeklyReviewError.invalid("This focus item is already in next month's plan")
                    }
                    if let index = review.focus.firstIndex(where: { $0.id == cleaned.id }) {
                        var updated = cleaned
                        updated.linkedActionID = review.focus[index].linkedActionID
                        review.focus[index] = updated
                    } else {
                        review.focus.append(cleaned)
                    }
                }
                if success { self.draft = nil }
                return success
            } catch {
                errorText = error.localizedDescription
                return false
            }
        }
    }

    public func cancelDraft() {
        draft = nil
        if !loadFailed { errorText = nil }
    }

    private func appendFocus(_ input: MonthlyFocus, to review: inout MonthlyActionReview) throws {
        var value = input
        value.title = String(PodcastGlossaryText.clean(value.title).prefix(300))
        value.notes = String(PodcastGlossaryText.clean(value.notes).prefix(5_000))
        try value.validate()
        guard !review.focus.contains(where: {
            PodcastGlossaryText.key($0.title) == PodcastGlossaryText.key(value.title) ||
                (value.linkedActionID != nil && $0.linkedActionID == value.linkedActionID)
        }) else {
            throw WeeklyReviewError.invalid("This focus item is already in next month's plan")
        }
        review.focus.append(value)
    }

    @discardableResult
    public func addEpisodeFocus(_ episodeID: UUID) -> Bool {
        guard requireEdit() else { return false }
        guard let episode = snapshot.episodes.first(where: { $0.id == episodeID }) else {
            errorText = "This episode is not part of the selected month"
            return false
        }
        let best = episode.reflections.max { $0.reflection.impact < $1.reflection.impact }?.reflection
        let nextStep = best.map { PodcastGlossaryText.clean($0.nextStep) } ?? ""
        let title = nextStep.isEmpty ? "Revisit \(episode.source.episodeTitle)" : nextStep
        return change("Added episode to next month's focus") { value in
            try appendFocus(
                MonthlyFocus(title: title, notes: best?.reflection ?? "", source: episode.source),
                to: &value
            )
        }
    }

    @discardableResult
    public func addPatternFocus(_ pattern: MonthlyPattern, blocker: Bool) -> Bool {
        change("Added focus item for next month") { value in
            let title = blocker ? "Address: \(pattern.label)" : "Continue: \(pattern.label)"
            try appendFocus(
                MonthlyFocus(
                    title: title,
                    notes: pattern.examples.joined(separator: "\n"),
                    source: pattern.sources.first
                ),
                to: &value
            )
        }
    }

    public func isAchieved(_ focus: MonthlyFocus) -> Bool {
        if review.achievedFocus.contains(focus.id) { return true }
        guard !review.isFinalized, let id = focus.linkedActionID else { return false }
        return actionItems.contains { $0.id == id && $0.status == .completed }
    }

    @discardableResult
    public func toggleIncomingFocus(_ id: UUID) -> Bool {
        guard requireEdit() else { return false }
        guard let focus = snapshot.incoming.focus.first(where: { $0.id == id }) else {
            errorText = "This focus item is no longer part of this month"
            return false
        }
        let achieved = isAchieved(focus)
        if achieved, let linked = focus.linkedActionID,
           actionItems.contains(where: { $0.id == linked && $0.status == .completed }) {
            errorText = "Reopen the linked action in Podcast Action Items before marking this focus unfinished"
            return false
        }
        return change(achieved ? "Marked focus item unfinished" : "Marked focus item achieved") { value in
            if achieved {
                value.achievedFocus.removeAll { $0 == id }
            } else if !value.achievedFocus.contains(id) {
                value.achievedFocus.append(id)
            }
        }
    }

    @discardableResult
    public func continueUnfinishedFocus() -> Bool {
        guard requireEdit() else { return false }
        let unfinished = snapshot.incoming.focus.filter { !isAchieved($0) }
        guard !unfinished.isEmpty else {
            errorText = "There are no unfinished focus items to continue"
            return false
        }
        return change("Continued unfinished focus items into next month") { value in
            var added = 0
            for focus in unfinished {
                let exists = value.focus.contains {
                    PodcastGlossaryText.key($0.title) == PodcastGlossaryText.key(focus.title) ||
                        (focus.linkedActionID != nil && $0.linkedActionID == focus.linkedActionID)
                }
                if !exists {
                    try appendFocus(
                        MonthlyFocus(
                            title: focus.title,
                            notes: focus.notes,
                            source: focus.source,
                            linkedActionID: focus.linkedActionID
                        ),
                        to: &value
                    )
                    added += 1
                }
            }
            guard added > 0 else {
                throw WeeklyReviewError.invalid("All unfinished focus items are already planned for next month")
            }
        }
    }

    @discardableResult
    public func removeFocus(_ id: UUID) -> Bool {
        change("Removed focus item") { value in
            guard value.focus.contains(where: { $0.id == id }) else {
                throw WeeklyReviewError.invalid("This focus item no longer exists")
            }
            value.focus.removeAll { $0.id == id }
        }
    }

    @discardableResult
    public func moveFocus(_ id: UUID, by offset: Int) -> Bool {
        change("Reordered next month's focus") { value in
            guard let index = value.focus.firstIndex(where: { $0.id == id }) else {
                throw WeeklyReviewError.invalid("This focus item no longer exists")
            }
            let target = index + offset
            guard value.focus.indices.contains(target) else {
                throw WeeklyReviewError.invalid("This focus item cannot move further")
            }
            value.focus.swapAt(index, target)
        }
    }

    @discardableResult
    public func carryForward(_ ids: Set<UUID>, reschedule: Bool) -> Bool {
        guard requireEdit() else { return false }
        let entries = openCarryOver.filter { ids.contains($0.id) }
        guard !ids.isEmpty, entries.count == ids.count else {
            errorText = "Select carried-over actions that are still open"
            return false
        }
        var planned = review
        do {
            for entry in entries {
                let alreadyPlanned = planned.focus.contains {
                    $0.linkedActionID == entry.id ||
                        PodcastGlossaryText.key($0.title) == PodcastGlossaryText.key(entry.title)
                }
                if !alreadyPlanned {
                    try appendFocus(
                        MonthlyFocus(title: entry.title, source: entry.source, linkedActionID: entry.id),
                        to: &planned
                    )
                } else if let index = planned.focus.firstIndex(where: {
                    $0.linkedActionID == nil &&
                        PodcastGlossaryText.key($0.title) == PodcastGlossaryText.key(entry.title)
                }) {
                    planned.focus[index].linkedActionID = entry.id
                }
            }
            try planned.validate()
        } catch {
            errorText = error.localizedDescription
            return false
        }
        if reschedule {
            guard let player else {
                errorText = "Open the monthly review from the player to reschedule actions"
                return false
            }
            guard player.podcastActions.scheduleMonthlyCarryOver(ids, from: selectedMonth) else {
                errorText = player.podcastActions.errorText ?? "Could not reschedule the selected actions"
                return false
            }
        }
        let focus = planned.focus
        let success = change(reschedule ? "Carried actions into next month and scheduled due dates" : "Added carried-over actions to next month's focus") { value in
            value.focus = focus
        }
        if success {
            selection.subtract(ids)
        } else if reschedule {
            let reason = errorText ?? "Unknown error"
            errorText = "The action due dates were changed, but the monthly plan could not be saved: \(reason)"
        }
        return success
    }

    @discardableResult
    public func completeAction(_ id: UUID) -> Bool {
        guard requireEdit(), let player else { return false }
        guard openCarryOver.contains(where: { $0.id == id }) else {
            errorText = "This action is no longer open"
            return false
        }
        guard player.podcastActions.setStatus(.completed, for: [id]) else {
            errorText = player.podcastActions.errorText
            return false
        }
        selection.remove(id)
        errorText = nil
        statusText = "Completed the action in the current month"
        return true
    }

    @discardableResult
    public func createAction(for focusID: UUID) -> Bool {
        guard requireEdit(), let player else { return false }
        guard let focus = review.focus.first(where: { $0.id == focusID }) else {
            errorText = "This focus item no longer exists"
            return false
        }
        guard let source = focus.source else {
            errorText = "Link this focus item to an episode before creating an action"
            return false
        }
        if let existing = focus.linkedActionID,
           player.podcastActions.saved.items.contains(where: { $0.id == existing }) {
            errorText = "This focus item already has a linked action"
            return false
        }
        let due = max(selectedMonth.offset(by: 1).start, PodcastActionDay(now))
        let item = PodcastActionItem(
            title: focus.title,
            notes: focus.notes,
            source: source,
            priority: .high,
            due: due,
            createdAt: now
        )
        guard player.podcastActions.addWeeklyFollowUp(item) else {
            errorText = player.podcastActions.errorText ?? "Could not create the action"
            return false
        }
        let success = change("Created an action for next month's focus") { value in
            if let index = value.focus.firstIndex(where: { $0.id == focusID }) {
                value.focus[index].linkedActionID = item.id
            }
        }
        if !success {
            let reason = errorText ?? "Unknown error"
            errorText = "The action was created, but the monthly review could not be saved: \(reason)"
        }
        return success
    }

    private func sourceStorageProblem() -> String? {
        if player?.podcastActions.loadFailed == true {
            return "Recover the saved action items first"
        }
        if player?.weeklyActionReview.loadFailed == true {
            return "Recover the saved weekly reviews first"
        }
        return nil
    }

    @discardableResult
    public func finalize() -> Bool {
        guard requireEdit() else { return false }
        if let problem = sourceStorageProblem() {
            errorText = problem
            return false
        }
        let date = now
        let data = liveSnapshot
        var achieved = review.achievedFocus
        for focus in data.incoming.focus {
            if let id = focus.linkedActionID,
               actionItems.contains(where: { $0.id == id && $0.status == .completed }),
               !achieved.contains(focus.id) {
                achieved.append(focus.id)
            }
        }
        let frozenAchieved = achieved
        let success = change("Finalized monthly review") { value in
            guard !value.reflection.isEmpty || !value.lessons.isEmpty || !value.focus.isEmpty else {
                throw WeeklyReviewError.invalid("Write a monthly reflection or plan next month's focus before finalizing")
            }
            value.achievedFocus = frozenAchieved
            value.finalizedAt = date
            value.snapshot = data
        }
        if success { selection = [] }
        return success
    }

    @discardableResult
    public func reopen() -> Bool {
        change("Reopened monthly review", allowingFinalized: true) { value in
            guard value.isFinalized else {
                throw WeeklyReviewError.invalid("This monthly review is already open")
            }
            value.finalizedAt = nil
            value.snapshot = nil
        }
    }

    @discardableResult
    public func undo() -> Bool {
        guard canEdit, let previous = undoStack.last else { return false }
        do {
            try persist(previous)
            saved = previous
            undoStack.removeLast()
            selection = []
            errorText = nil
            statusText = "Undid the last monthly review change"
            return true
        } catch {
            errorText = "Could not undo the change: \(error.localizedDescription)"
            return false
        }
    }

    public func isAvailable(_ source: PodcastGlossarySource) -> Bool {
        guard let track = tracks.first(where: { $0.id == source.trackID }) else { return false }
        return track.duration == 0 || source.timestamp <= track.duration
    }

    @discardableResult
    public func play(_ source: PodcastGlossarySource) -> Bool {
        guard let player, isAvailable(source) else {
            errorText = "This episode moment is no longer available in the library"
            return false
        }
        guard player.playFromLibrary(trackID: source.trackID), player.seek(to: source.timestamp) else {
            errorText = "Could not play this episode"
            return false
        }
        if !loadFailed { errorText = nil }
        return true
    }

    @discardableResult
    public func export(to url: URL) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved monthly reviews before exporting"
            return false
        }
        guard draft == nil else {
            errorText = "Save or cancel your current edits before exporting"
            return false
        }
        if let problem = sourceStorageProblem(), !review.isFinalized {
            errorText = problem
            return false
        }
        guard url.isFileURL, url.pathExtension.lowercased() == "md" else {
            errorText = "Save this export as a .md file"
            return false
        }
        let destination = url.standardizedFileURL.resolvingSymlinksInPath()
        var protected = Set(tracks.map { $0.url.standardizedFileURL.resolvingSymlinksInPath() })
        protected.formUnion(player?.podcastActions.protectedStorageURLs ?? [])
        protected.formUnion(player?.weeklyActionReview.protectedStorageURLs ?? [])
        protected.formUnion(protectedStorageURLs)
        guard !protected.contains(destination) else {
            errorText = "Choose another file to avoid overwriting audio or saved review data"
            return false
        }
        do {
            let content = saved.markdown(for: selectedMonth, actions: actionItems, weekly: weeklyState)
            try Data(content.utf8).write(to: url, options: .atomic)
            statusText = "Exported monthly review"
            errorText = nil
            return true
        } catch {
            errorText = "Could not export monthly review: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }
}
