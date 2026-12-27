import Combine
import Foundation
import AudioPlayerCore

public enum WeeklyReviewDraft: Equatable {
    case summary(WeeklyActionReview)
    case episode(WeeklyEpisodeReflection)
}

public enum WeeklyReviewEpisodeFilter: String, CaseIterable, Identifiable {
    case all = "All Episodes"
    case unreviewed = "Needs Reflection"
    case reviewed = "Reflected"
    case carriedOver = "Has Carried-Over Actions"

    public var id: String { rawValue }
}

@MainActor
public final class WeeklyActionReviewModel: ObservableObject {
    @Published public private(set) var saved = WeeklyReviewState()
    @Published public var draft: WeeklyReviewDraft?
    @Published public private(set) var selectedWeek = ReviewWeek(Date())
    @Published public var search = ""
    @Published public var episodeFilter: WeeklyReviewEpisodeFilter = .all
    @Published public var selection: Set<UUID> = []
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var undoStack: [WeeklyReviewState] = []
    private var store: StudyFileStore<WeeklyReviewState>?
    private weak var player: PlayerViewModel?

    public init() {}

    public var now: Date { player?.currentDate() ?? Date() }
    public var currentWeek: ReviewWeek { ReviewWeek(now) }
    public var tracks: [AudioTrack] { player?.portableToolTracks ?? [] }
    public var actionItems: [PodcastActionItem] { player?.podcastActions.saved.items ?? [] }
    public var review: WeeklyActionReview { saved.review(for: selectedWeek) }
    public var snapshot: WeeklyReviewSnapshot { saved.snapshot(for: selectedWeek, actions: actionItems) }
    public var canEdit: Bool { !loadFailed && draft == nil }
    public var canEditWeek: Bool { canEdit && !review.isFinalized }

    public var hasChangedSinceFinalizing: Bool {
        guard let frozen = review.snapshot else { return false }
        return frozen != WeeklyReviewSnapshot.make(week: selectedWeek, actions: actionItems)
    }

    public var episodes: [WeeklyReviewEpisode] {
        saved.episodes(for: selectedWeek, actions: actionItems)
    }

    public var visibleEpisodes: [WeeklyReviewEpisode] {
        let terms = PodcastGlossaryText.key(search).split(whereSeparator: { $0.isWhitespace }).map(String.init)
        return episodes.filter { episode in
            switch episodeFilter {
            case .all: break
            case .unreviewed: if episode.reflection != nil { return false }
            case .reviewed: if episode.reflection == nil { return false }
            case .carriedOver: if episode.carriedOver.isEmpty { return false }
            }
            var fields = [episode.source.episodeTitle, episode.source.show]
            fields += (episode.completed + episode.carriedOver).flatMap { [$0.title, $0.completionNote] }
            if let reflection = episode.reflection {
                fields += [reflection.reflection, reflection.nextStep, reflection.outcome.rawValue]
            }
            let text = PodcastGlossaryText.key(fields.joined(separator: " "))
            return terms.allSatisfy { text.contains($0) }
        }
    }

    public var trends: [WeeklyReviewTrend] {
        saved.trend(endingAt: selectedWeek, actions: actionItems)
    }

    public var completionStreak: Int {
        saved.completionStreak(through: selectedWeek, current: currentWeek, actions: actionItems)
    }

    public var reviewStreak: Int {
        saved.reviewStreak(through: selectedWeek, current: currentWeek)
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

    private var previousBackup: StudyFileStore<WeeklyReviewState>? {
        guard let store else { return nil }
        return StudyFileStore(fileURL: store.fileURL.appendingPathExtension("previous"))
    }

    public func attach(_ store: StudyFileStore<WeeklyReviewState>) {
        self.store = store
        reload()
    }

    public func open(player: PlayerViewModel) {
        self.player = player
        if draft == nil {
            selectedWeek = currentWeek
            selection = []
        }
        objectWillChange.send()
    }

    @discardableResult
    public func select(_ week: ReviewWeek) -> Bool {
        guard draft == nil else {
            errorText = "Save or cancel your current edits before changing weeks"
            return false
        }
        guard week.isValid, week <= currentWeek else {
            errorText = "Choose the current week or an earlier week"
            return false
        }
        selectedWeek = week
        selection = []
        if !loadFailed { errorText = nil }
        return true
    }

    public func reload() {
        guard let store else { return }
        do {
            saved = try store.load() ?? WeeklyReviewState()
            loadFailed = false
            errorText = nil
            draft = nil
            selection = []
            undoStack = []
        } catch {
            loadFailed = true
            errorText = "Could not read the saved weekly reviews: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recover() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            var value = WeeklyReviewState()
            var message = "Weekly reviews recovered"
            do {
                value = try store.load() ?? WeeklyReviewState()
            } catch {
                guard error is DecodingError || error is WeeklyReviewError || error is PodcastGlossaryError else {
                    throw error
                }
                let corrupt = try Data(contentsOf: store.fileURL)
                let archive = store.fileURL.appendingPathExtension("corrupt-\(UUID().uuidString)")
                try corrupt.write(to: archive, options: .atomic)
                if let backup = previousBackup, let restored = try? backup.load() {
                    value = restored
                    message = "Restored the previous weekly reviews and kept the unreadable data in a backup file"
                } else {
                    message = "Started new weekly reviews and kept the unreadable data in a backup file"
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
            errorText = "Could not recover weekly reviews: \(error.localizedDescription)"
            return false
        }
    }

    private func persist(_ value: WeeklyReviewState) throws {
        try value.validate()
        if let store {
            if FileManager.default.fileExists(atPath: store.fileURL.path) {
                try previousBackup?.save(saved)
            }
            try store.save(value)
        }
    }

    @discardableResult
    private func change(
        _ message: String,
        savingDraft: Bool = false,
        allowingFinalized: Bool = false,
        _ body: (inout WeeklyActionReview) throws -> Void
    ) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved weekly reviews before making changes"
            return false
        }
        guard draft == nil || savingDraft else {
            errorText = "Save or cancel your current edits first"
            return false
        }
        do {
            var value = review
            guard !value.isFinalized || allowingFinalized else {
                throw WeeklyReviewError.invalid("Reopen this weekly review before changing it")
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

    private func allowDraft() -> Bool {
        if loadFailed {
            errorText = "Recover the saved weekly reviews before making changes"
            return false
        }
        if draft != nil {
            errorText = "Save or cancel your current edits first"
            return false
        }
        if review.isFinalized {
            errorText = "Reopen this weekly review before changing it"
            return false
        }
        errorText = nil
        return true
    }

    @discardableResult
    public func beginSummary() -> Bool {
        guard allowDraft() else { return false }
        draft = .summary(review)
        return true
    }

    @discardableResult
    public func beginEpisode(source: PodcastGlossarySource) -> Bool {
        guard allowDraft() else { return false }
        if let existing = review.reflections.first(where: { $0.source.trackID == source.trackID }) {
            draft = .episode(existing)
        } else {
            draft = .episode(WeeklyEpisodeReflection(source: source, updatedAt: now))
        }
        return true
    }

    @discardableResult
    public func beginEpisode(trackID: UUID, useCurrentMoment: Bool = false) -> Bool {
        guard allowDraft() else { return false }
        if let existing = review.reflections.first(where: { $0.source.trackID == trackID }) {
            draft = .episode(existing)
            if useCurrentMoment && !useCurrentPlaybackMoment() {
                draft = nil
                return false
            }
            return true
        }
        if !useCurrentMoment, let episode = episodes.first(where: { $0.id == trackID }) {
            return beginEpisode(source: episode.source)
        }
        do {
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
            draft = .episode(WeeklyEpisodeReflection(source: try PodcastGlossarySource(track: track, timestamp: time), updatedAt: now))
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func useCurrentPlaybackMoment() -> Bool {
        guard case .episode(var reflection) = draft else { return false }
        do {
            guard let player, let track = player.currentTrack, track.id == reflection.source.trackID else {
                throw WeeklyReviewError.invalid("Play this episode to use the current moment")
            }
            reflection.source = try PodcastGlossarySource(track: track, timestamp: player.currentTime)
            draft = .episode(reflection)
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
        let date = now
        switch draft {
        case .summary(let input):
            let success = change("Saved weekly notes", savingDraft: true) { value in
                value.wins = PodcastGlossaryText.clean(input.wins)
                value.challenges = PodcastGlossaryText.clean(input.challenges)
                value.nextFocus = PodcastGlossaryText.clean(input.nextFocus)
                value.goal = input.goal
            }
            if success { self.draft = nil }
            return success
        case .episode(let input):
            var value = input
            value.reflection = PodcastGlossaryText.clean(value.reflection)
            value.nextStep = PodcastGlossaryText.clean(value.nextStep)
            value.updatedAt = date
            let cleaned = value
            let success = change("Saved episode reflection", savingDraft: true) { review in
                try cleaned.validate()
                if let index = review.reflections.firstIndex(where: { $0.id == cleaned.id }) {
                    var updated = cleaned
                    updated.followUpActionID = review.reflections[index].followUpActionID
                    review.reflections[index] = updated
                } else {
                    review.reflections.append(cleaned)
                }
            }
            if success { self.draft = nil }
            return success
        }
    }

    public func cancelDraft() {
        draft = nil
        if !loadFailed { errorText = nil }
    }

    @discardableResult
    public func deleteReflection(_ episodeID: UUID) -> Bool {
        change("Deleted episode reflection") { value in
            guard value.reflections.contains(where: { $0.id == episodeID }) else {
                throw WeeklyReviewError.invalid("This reflection no longer exists")
            }
            value.reflections.removeAll { $0.id == episodeID }
        }
    }

    @discardableResult
    public func usePreviousFocus() -> Bool {
        change("Used the previous week's focus as a starting point") { value in
            let previous = saved.review(for: value.week.offset(by: -1))
            guard !previous.nextFocus.isEmpty else {
                throw WeeklyReviewError.invalid("The previous week has no focus to reuse")
            }
            guard value.nextFocus.isEmpty else {
                throw WeeklyReviewError.invalid("This week already has a focus for next week")
            }
            value.nextFocus = previous.nextFocus
        }
    }

    @discardableResult
    public func carryForward(_ ids: Set<UUID>, reschedule: Bool) -> Bool {
        guard canEditWeek else {
            errorText = loadFailed ? "Recover the saved weekly reviews before making changes" :
                (review.isFinalized ? "Reopen this weekly review before changing it" : "Save or cancel your current edits first")
            return false
        }
        let eligible = Set(openCarryOver.map(\.id))
        guard !ids.isEmpty, ids.isSubset(of: eligible) else {
            errorText = "Select carried-over actions that are still open"
            return false
        }
        if reschedule {
            guard let player else {
                errorText = "Open the weekly review from the player to reschedule actions"
                return false
            }
            guard player.podcastActions.scheduleCarryOver(ids, from: selectedWeek) else {
                errorText = player.podcastActions.errorText ?? "Could not reschedule the selected actions"
                return false
            }
        }
        let ordered = snapshot.carriedOver.map(\.id).filter { ids.contains($0) }
        let success = change(reschedule ? "Carried actions forward and scheduled their due dates" : "Planned actions for next week") { value in
            for id in ordered where !value.plannedCarryOver.contains(id) {
                value.plannedCarryOver.append(id)
            }
        }
        if success {
            selection.subtract(ids)
        } else if reschedule {
            let reason = errorText ?? "Unknown error"
            errorText = "The action due dates were changed, but the weekly plan could not be saved: \(reason)"
        }
        return success
    }

    @discardableResult
    public func removeFromPlan(_ id: UUID) -> Bool {
        change("Removed action from next week's plan") { value in
            value.plannedCarryOver.removeAll { $0 == id }
        }
    }

    @discardableResult
    public func completeAction(_ id: UUID) -> Bool {
        guard canEditWeek, let player else { return false }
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
        statusText = "Completed the action in the current week"
        return true
    }

    @discardableResult
    public func createFollowUp(for episodeID: UUID) -> Bool {
        guard canEditWeek else {
            errorText = "Save your edits or reopen this review before creating a follow-up action"
            return false
        }
        guard let player else { return false }
        guard let reflection = review.reflections.first(where: { $0.id == episodeID }),
              !reflection.nextStep.isEmpty else {
            errorText = "Save a next step for this episode first"
            return false
        }
        if let existing = reflection.followUpActionID,
           player.podcastActions.saved.items.contains(where: { $0.id == existing }) {
            errorText = "A follow-up action already exists for this reflection"
            return false
        }
        let today = PodcastActionDay(now)
        let due = max(selectedWeek.offset(by: 1).start, today)
        let item = PodcastActionItem(
            title: reflection.nextStep,
            notes: reflection.reflection,
            source: reflection.source,
            priority: reflection.impact >= 4 ? .high : .normal,
            due: due,
            createdAt: now
        )
        guard player.podcastActions.addWeeklyFollowUp(item) else {
            errorText = player.podcastActions.errorText ?? "Could not create the follow-up action"
            return false
        }
        let success = change("Created a follow-up action") { value in
            if let index = value.reflections.firstIndex(where: { $0.id == episodeID }) {
                value.reflections[index].followUpActionID = item.id
            }
        }
        if !success {
            let reason = errorText ?? "Unknown error"
            errorText = "The follow-up action was created, but the weekly review could not be saved: \(reason)"
        }
        return success
    }

    @discardableResult
    public func finalize() -> Bool {
        if let actions = player?.podcastActions, actions.loadFailed {
            errorText = "Recover the saved action items before finalizing this review"
            return false
        }
        let date = now
        let data = WeeklyReviewSnapshot.make(week: selectedWeek, actions: actionItems)
        let success = change("Finalized weekly review") { value in
            let hasReflection = !value.wins.isEmpty || !value.challenges.isEmpty ||
                !value.nextFocus.isEmpty || !value.reflections.isEmpty
            guard hasReflection else {
                throw WeeklyReviewError.invalid("Write weekly notes or an episode reflection before finalizing")
            }
            value.finalizedAt = date
            value.snapshot = data
        }
        if success { selection = [] }
        return success
    }

    @discardableResult
    public func reopen() -> Bool {
        change("Reopened weekly review", allowingFinalized: true) { value in
            guard value.isFinalized else {
                throw WeeklyReviewError.invalid("This weekly review is already open")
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
            statusText = "Undid the last weekly review change"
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
            errorText = "Recover the saved weekly reviews before exporting"
            return false
        }
        guard draft == nil else {
            errorText = "Save or cancel your current edits before exporting"
            return false
        }
        if player?.podcastActions.loadFailed == true {
            errorText = "Recover the saved action items before exporting"
            return false
        }
        guard url.isFileURL, url.pathExtension.lowercased() == "md" else {
            errorText = "Save this export as a .md file"
            return false
        }
        let destination = url.standardizedFileURL.resolvingSymlinksInPath()
        var protected = Set(tracks.map { $0.url.standardizedFileURL.resolvingSymlinksInPath() })
        protected.formUnion(player?.podcastActions.protectedStorageURLs ?? [])
        if let store {
            protected.insert(store.fileURL.standardizedFileURL.resolvingSymlinksInPath())
            protected.insert(store.backupURL.standardizedFileURL.resolvingSymlinksInPath())
        }
        if let backup = previousBackup {
            protected.insert(backup.fileURL.standardizedFileURL.resolvingSymlinksInPath())
            protected.insert(backup.backupURL.standardizedFileURL.resolvingSymlinksInPath())
        }
        guard !protected.contains(destination) else {
            errorText = "Choose another file to avoid overwriting audio or saved review data"
            return false
        }
        do {
            let content = saved.markdown(for: selectedWeek, actions: actionItems)
            try Data(content.utf8).write(to: url, options: .atomic)
            statusText = "Exported weekly review"
            errorText = nil
            return true
        } catch {
            errorText = "Could not export weekly review: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }
}
