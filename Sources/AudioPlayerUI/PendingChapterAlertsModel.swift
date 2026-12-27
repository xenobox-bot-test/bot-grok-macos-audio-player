import Combine
import Foundation
import AudioPlayerCore

public struct PendingChapterReviewRequest: Identifiable, Equatable {
    public let id: UUID
}

@MainActor
public final class PendingChapterAlertsModel: ObservableObject {
    @Published public private(set) var preferences = PendingChapterAlertPreferences()
    @Published public private(set) var alerts: [PendingChapterAlert] = []
    @Published public private(set) var visibleAlerts: [PendingChapterAlert] = []
    @Published public private(set) var errorText: String?
    @Published public var reviewRequest: PendingChapterReviewRequest?

    private weak var playlists: ChapterPlaylistModel?
    private weak var player: PlayerViewModel?
    private var store: StudyFileStore<PendingChapterAlertPreferences>?
    private let now: () -> Date
    private var lastSnapshot: Snapshot?
    private var subscriptions = Set<AnyCancellable>()
    private var scheduledRefresh: Task<Void, Never>?
    private var snoozeTimer: Task<Void, Never>?

    private struct Snapshot: Equatable {
        let tracks: [AudioTrack]
        let titles: [String]
        let chapters: [Chapter]
        let revision: Int
        let pending: [PendingChapterPlaylistImport]
        let destinations: [UUID: String]
        let loadFailed: Bool
    }

    public init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    public func startMonitoring(player: PlayerViewModel) {
        guard let playlists else { return }
        if self.player !== player || subscriptions.isEmpty {
            self.player = player
            subscriptions.removeAll()
            Publishers.Merge(player.objectWillChange, playlists.objectWillChange)
                .sink { [weak self] _ in
                    Task { @MainActor in
                        self?.scheduleRefresh()
                    }
                }
                .store(in: &subscriptions)
        }
        refresh(player: player, force: true)
        scheduleSnoozeTimer()
    }

    private func scheduleRefresh() {
        guard scheduledRefresh == nil else { return }
        scheduledRefresh = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(nanoseconds: 100_000_000)
            } catch {
                return
            }
            guard let self else { return }
            self.scheduledRefresh = nil
            self.refresh()
        }
    }

    private func scheduleSnoozeTimer() {
        snoozeTimer?.cancel()
        snoozeTimer = nil
        guard let expiry = nextSnoozeExpiry else { return }
        let delay = max(0.05, expiry.timeIntervalSince(now()))
        snoozeTimer = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(nanoseconds: UInt64(min(delay, 86_400) * 1_000_000_000))
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            self.updateVisibility()
            self.scheduleSnoozeTimer()
        }
    }

    public private(set) lazy var quickChoices: SharedChapterBannerModel = SharedChapterBannerModel(alerts: self)

    var connectedPlaylists: ChapterPlaylistModel? { playlists }
    var connectedPlayer: PlayerViewModel? { player }

    func connect(playlists: ChapterPlaylistModel) {
        self.playlists = playlists
    }

    func attach(_ store: StudyFileStore<PendingChapterAlertPreferences>) {
        self.store = store
        lastSnapshot = nil
        do {
            preferences = try store.load() ?? PendingChapterAlertPreferences()
            errorText = nil
        } catch {
            preferences = PendingChapterAlertPreferences()
            errorText = "Could not read shared chapter notification settings: \(error.localizedDescription)"
        }
        refresh(force: true)
        scheduleSnoozeTimer()
    }

    public var hiddenAlerts: [PendingChapterAlert] {
        let visible = Set(visibleAlerts.map { $0.id })
        return alerts.filter { !visible.contains($0.id) }
    }

    public var nextSnoozeExpiry: Date? {
        let current = now()
        return preferences.suppressions.compactMap { $0.snoozedUntil }
            .filter { $0 > current }
            .min()
    }

    public func suppression(for id: UUID) -> PendingChapterAlertSuppression? {
        preferences.suppressions.first { $0.pendingID == id }
    }

    public func refresh(player: PlayerViewModel? = nil, force: Bool = false) {
        if let player { self.player = player }
        guard let playlists, let player = self.player else { return }
        let pending = playlists.pendingChapterImports

        if pending.isEmpty || playlists.loadFailed {
            if !alerts.isEmpty { alerts = [] }
            if !visibleAlerts.isEmpty { visibleAlerts = [] }
            lastSnapshot = nil
            if !playlists.loadFailed, !preferences.suppressions.isEmpty {
                var next = preferences
                next.suppressions = []
                _ = save(next)
            }
            return
        }

        let tracks = player.batchTranscriptChapterTracks
        let snapshot = Snapshot(
            tracks: tracks,
            titles: tracks.map { player.displayTitle(for: $0) },
            chapters: player.allKnownChapters,
            revision: playlists.catalogRevision,
            pending: pending,
            destinations: Dictionary(
                playlists.saved.playlists.map { ($0.id, $0.name) },
                uniquingKeysWith: { first, _ in first }
            ),
            loadFailed: playlists.loadFailed
        )

        if force || snapshot != lastSnapshot {
            let library = playlists.sharedPlaylistLocalEpisodes(player: player)
            let computed = pending.compactMap { item in
                makeAlert(item, library: library, destinations: snapshot.destinations)
            }
            if alerts != computed { alerts = computed }
            lastSnapshot = snapshot

            let existing = Set(pending.map { $0.id })
            let retained = preferences.suppressions.filter { existing.contains($0.pendingID) }
            if retained != preferences.suppressions {
                var next = preferences
                next.suppressions = retained
                _ = save(next)
            }
        }
        updateVisibility()
    }

    public func updateVisibility() {
        let current = now()
        let visible = preferences.enabled ? alerts.filter { alert in
            if preferences.onlyCompletePlaylists && !alert.isComplete { return false }
            if let suppression = suppression(for: alert.id), suppression.hides(alert, at: current) {
                return false
            }
            return true
        } : []
        if visibleAlerts != visible { visibleAlerts = visible }
    }

    @discardableResult
    public func openReview(_ id: UUID) -> Bool {
        quickChoices.stopPreview()
        refresh()
        guard let playlists, !playlists.loadFailed,
              playlists.pendingChapterImports.contains(where: { $0.id == id }) else {
            return false
        }
        reviewRequest = PendingChapterReviewRequest(id: id)
        return true
    }

    public func closeReview() {
        reviewRequest = nil
        refresh()
    }

    @discardableResult
    public func dismiss(_ id: UUID) -> Bool {
        suppress([id], until: nil)
    }

    @discardableResult
    public func dismissAll() -> Bool {
        suppress(visibleAlerts.map { $0.id }, until: nil)
    }

    @discardableResult
    public func snooze(_ id: UUID, for duration: PendingChapterSnooze, calendar: Calendar = .current) -> Bool {
        suppress([id], until: duration.date(after: now(), calendar: calendar))
    }

    @discardableResult
    public func snoozeAll(for duration: PendingChapterSnooze, calendar: Calendar = .current) -> Bool {
        suppress(visibleAlerts.map { $0.id }, until: duration.date(after: now(), calendar: calendar))
    }

    @discardableResult
    public func restore(_ id: UUID? = nil) -> Bool {
        var next = preferences
        if let id {
            next.suppressions.removeAll { $0.pendingID == id }
        } else {
            next.suppressions = []
        }
        next.enabled = true
        guard save(next) else { return false }
        refresh()
        return true
    }

    @discardableResult
    public func restoreHiddenNotifications() -> Bool {
        var next = preferences
        next.suppressions = []
        next.enabled = true
        next.onlyCompletePlaylists = false
        guard save(next) else { return false }
        refresh()
        return true
    }

    @discardableResult
    public func setEnabled(_ enabled: Bool) -> Bool {
        var next = preferences
        next.enabled = enabled
        guard save(next) else { return false }
        refresh()
        return true
    }

    @discardableResult
    public func setOnlyCompletePlaylists(_ onlyComplete: Bool) -> Bool {
        var next = preferences
        next.onlyCompletePlaylists = onlyComplete
        guard save(next) else { return false }
        refresh()
        return true
    }

    private func suppress(_ ids: [UUID], until: Date?) -> Bool {
        refresh()
        let selected = alerts.filter { ids.contains($0.id) }
        guard !selected.isEmpty else { return false }
        var next = preferences
        let selectedIDs = Set(selected.map { $0.id })
        next.suppressions.removeAll { selectedIDs.contains($0.pendingID) }
        for alert in selected {
            next.suppressions.append(PendingChapterAlertSuppression(
                pendingID: alert.id,
                acknowledged: alert.items,
                snoozedUntil: until
            ))
        }
        guard save(next) else { return false }
        updateVisibility()
        return true
    }

    private func save(_ next: PendingChapterAlertPreferences) -> Bool {
        guard next != preferences else { return true }
        do {
            try store?.save(next)
            preferences = next
            errorText = nil
            scheduleSnoozeTimer()
            return true
        } catch {
            errorText = "Could not save shared chapter notification settings: \(error.localizedDescription)"
            return false
        }
    }

    private func makeAlert(
        _ pending: PendingChapterPlaylistImport,
        library: [ChapterPlaylistLocalEpisode],
        destinations: [UUID: String]
    ) -> PendingChapterAlert? {
        let matches = pending.automaticMatches(in: library)
        let plan = pending.plan(library: library, matches: matches)
        let localByID = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var items: [PendingChapterAlertItem] = []
        var ready: [Int] = []
        var episodeTitles: [String] = []
        var reviewEpisodes: [String] = []

        for resolution in plan.resolutions where !resolution.skipped {
            if let entry = resolution.entry {
                ready.append(resolution.id)
                items.append(PendingChapterAlertItem(chapter: resolution.id, trackID: entry.trackID))
                let title = localByID[entry.trackID]?.displayTitle ?? entry.episodeTitle
                if !episodeTitles.contains(title) { episodeTitles.append(title) }
            }
        }

        for episode in pending.pendingEpisodes {
            guard let match = matches[episode.id] else { continue }
            let chapters = pending.shared.chapters.filter {
                $0.episode == episode.id && pending.pendingChapters.contains($0.id)
            }
            if let trackID = match.trackID {
                let unresolved = chapters.filter { !ready.contains($0.id) }
                if !unresolved.isEmpty {
                    reviewEpisodes.append(episode.title)
                    for chapter in unresolved {
                        items.append(PendingChapterAlertItem(chapter: chapter.id, trackID: trackID))
                    }
                }
            } else if match.kind == .ambiguous {
                let names = Set(
                    [pendingTitle(episode.title), pendingTitle(episode.originalTitle)]
                        .filter { !$0.isEmpty }
                )
                let exact = library.filter {
                    names.contains(pendingTitle($0.displayTitle)) || names.contains(pendingTitle($0.track.title))
                }
                if exact.count > 1 {
                    reviewEpisodes.append(episode.title)
                    for chapter in chapters {
                        for candidate in exact {
                            items.append(PendingChapterAlertItem(chapter: chapter.id, trackID: candidate.id))
                        }
                    }
                }
            }
        }

        guard !items.isEmpty else { return nil }
        return PendingChapterAlert(
            id: pending.id,
            playlistName: pending.shared.name,
            destinationName: destinations[pending.playlistID],
            readyChapters: ready,
            reviewEpisodes: reviewEpisodes,
            episodeTitles: episodeTitles,
            pendingCount: pending.pendingChapters.count,
            items: items
        )
    }

    private func pendingTitle(_ text: String) -> String {
        SharedChapterPlaylistMatcher.normalize(text)
    }
}
