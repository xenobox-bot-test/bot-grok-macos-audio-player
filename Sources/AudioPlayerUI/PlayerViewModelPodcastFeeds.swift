import Foundation
import AudioPlayerCore

public enum PodcastFeedSelection: Hashable, Sendable {
    case inbox
    case subscription(UUID)
}

public struct PodcastEpisodeRow: Identifiable, Equatable, Sendable {
    public let subscriptionID: UUID
    public let showTitle: String
    public let episode: PodcastFeedEpisode
    public let localTrackID: UUID?

    public var id: String {
        subscriptionID.uuidString + "|" + episode.id
    }

    public var isInLibrary: Bool {
        localTrackID != nil
    }
}

extension PlayerViewModel {
    public var isPodcastFeedSelectionActive: Bool {
        podcastFeedSelection != nil
    }

    public var selectedPodcastSubscription: PodcastSubscription? {
        guard case .subscription(let id)? = podcastFeedSelection else { return nil }
        return podcastSubscriptions.first { $0.id == id }
    }

    public func podcastSubscription(id: UUID) -> PodcastSubscription? {
        podcastSubscriptions.first { $0.id == id }
    }

    func clearPodcastFeedSelection() {
        podcastFeedSelection = nil
        selectedSavedLibrarySearchID = nil
    }

    func clearPodcastFeedSelectionIfMissing() {
        guard case .subscription(let id)? = podcastFeedSelection else { return }
        if podcastSubscription(id: id) == nil {
            podcastFeedSelection = nil
        }
    }

    private func persistPodcastSubscriptions() {
        libraryStore?.savePodcastSubscriptions(podcastSubscriptions)
    }

    private func setPodcastFeedError(_ error: Error) {
        if let feedError = error as? PodcastFeedError {
            podcastFeedErrorText = feedError.errorDescription
        } else {
            podcastFeedErrorText = error.localizedDescription
        }
        podcastFeedStatusText = nil
    }

    public func clearPodcastFeedError() {
        podcastFeedErrorText = nil
        touch()
    }

    public func clearPodcastFeedStatus() {
        podcastFeedStatusText = nil
        touch()
    }

    @discardableResult
    public func selectPodcastInbox() -> Bool {
        podcastFeedSelection = .inbox
        selectedSavedLibrarySearchID = nil
        isAudioClipLibrarySelected = false
        isHiddenTracksSelected = false
        isListenLaterSelected = false
        isRenamedTracksSelected = false
        isListeningRemindersSelected = false
        isEpisodeLinksSelected = false
        isListeningProfilesSelected = false
        isTimeBudgetsSelected = false
        selectedPlaylistID = nil
        selectedTrackTagKey = nil
        selectedSmartPlaylistID = nil
        touch()
        return true
    }

    @discardableResult
    public func selectPodcastSubscription(id: UUID) -> Bool {
        guard podcastSubscription(id: id) != nil else { return false }
        podcastFeedSelection = .subscription(id)
        selectedSavedLibrarySearchID = nil
        isAudioClipLibrarySelected = false
        isHiddenTracksSelected = false
        isListenLaterSelected = false
        isRenamedTracksSelected = false
        isListeningRemindersSelected = false
        isEpisodeLinksSelected = false
        isListeningProfilesSelected = false
        isTimeBudgetsSelected = false
        selectedPlaylistID = nil
        selectedTrackTagKey = nil
        selectedSmartPlaylistID = nil
        touch()
        return true
    }

    @discardableResult
    public func subscribeToPodcastFeed(at url: URL, now: Date = Date()) -> UUID? {
        let feed: ParsedPodcastFeed
        do {
            feed = try PodcastFeedParser.parseFile(at: url)
        } catch {
            setPodcastFeedError(error)
            touch()
            return nil
        }
        if let existing = PodcastSubscriptionCollection.subscription(matchingTitle: feed.title, in: podcastSubscriptions) {
            setPodcastFeedError(PodcastFeedError.duplicateSubscription(existing.title))
            touch()
            return nil
        }
        let subscription = PodcastSubscriptionCollection.subscription(from: feed, sourcePath: url.path, now: now)
        podcastSubscriptions.append(subscription)
        podcastSubscriptions = PodcastSubscriptionCollection.normalized(podcastSubscriptions)
        persistPodcastSubscriptions()
        podcastFeedErrorText = nil
        podcastFeedStatusText = PlayerViewModel.subscriptionStatusText(title: subscription.title, episodeCount: subscription.episodes.count)
        selectPodcastSubscription(id: subscription.id)
        return subscription.id
    }

    @discardableResult
    public func subscribeToPodcastFeeds(at urls: [URL], now: Date = Date()) -> Int {
        var added = 0
        var failures: [String] = []
        for url in urls {
            if subscribeToPodcastFeed(at: url, now: now) != nil {
                added += 1
            } else if let error = podcastFeedErrorText {
                failures.append(error)
            }
        }
        if urls.count > 1 {
            podcastFeedStatusText = added == 1 ? "Subscribed to 1 feed" : "Subscribed to \(added) feeds"
            podcastFeedErrorText = failures.isEmpty ? nil : failures.joined(separator: ". ")
            touch()
        }
        return added
    }

    static func subscriptionStatusText(title: String, episodeCount: Int) -> String {
        episodeCount == 1 ? "Subscribed to \(title) with 1 episode" : "Subscribed to \(title) with \(episodeCount) episodes"
    }

    @discardableResult
    public func refreshPodcastSubscription(id: UUID, from url: URL? = nil, now: Date = Date()) -> Int? {
        guard let index = podcastSubscriptions.firstIndex(where: { $0.id == id }) else {
            setPodcastFeedError(PodcastFeedError.subscriptionNotFound)
            touch()
            return nil
        }
        let subscription = podcastSubscriptions[index]
        guard let source = url ?? subscription.sourcePath.map({ URL(fileURLWithPath: $0) }) else {
            setPodcastFeedError(PodcastFeedError.unreadableFile(subscription.title))
            touch()
            return nil
        }
        let feed: ParsedPodcastFeed
        do {
            feed = try PodcastFeedParser.parseFile(at: source)
        } catch {
            setPodcastFeedError(error)
            touch()
            return nil
        }
        let result = PodcastSubscriptionCollection.refreshed(subscription, with: feed, sourcePath: source.path, now: now)
        podcastSubscriptions[index] = result.subscription
        persistPodcastSubscriptions()
        podcastFeedErrorText = nil
        podcastFeedStatusText = PlayerViewModel.refreshStatusText(title: result.subscription.title, newEpisodeCount: result.newEpisodeCount)
        touch()
        return result.newEpisodeCount
    }

    static func refreshStatusText(title: String, newEpisodeCount: Int) -> String {
        switch newEpisodeCount {
        case 0: return "\(title) is up to date"
        case 1: return "\(title) has 1 new episode"
        default: return "\(title) has \(newEpisodeCount) new episodes"
        }
    }

    @discardableResult
    public func refreshAllPodcastSubscriptions(now: Date = Date()) -> Int {
        var newEpisodes = 0
        var refreshed = 0
        var failures: [String] = []
        for subscription in podcastSubscriptions {
            guard let path = subscription.sourcePath else { continue }
            guard let index = podcastSubscriptions.firstIndex(where: { $0.id == subscription.id }) else { continue }
            do {
                let feed = try PodcastFeedParser.parseFile(at: URL(fileURLWithPath: path))
                let result = PodcastSubscriptionCollection.refreshed(podcastSubscriptions[index], with: feed, sourcePath: path, now: now)
                podcastSubscriptions[index] = result.subscription
                newEpisodes += result.newEpisodeCount
                refreshed += 1
            } catch let error as PodcastFeedError {
                failures.append(error.errorDescription ?? subscription.title)
            } catch {
                failures.append(error.localizedDescription)
            }
        }
        if refreshed > 0 {
            persistPodcastSubscriptions()
        }
        podcastFeedStatusText = newEpisodes == 1 ? "Found 1 new episode" : "Found \(newEpisodes) new episodes"
        podcastFeedErrorText = failures.isEmpty ? nil : failures.joined(separator: ". ")
        touch()
        return newEpisodes
    }

    @discardableResult
    public func renamePodcastSubscription(id: UUID, to name: String) -> Bool {
        guard let index = podcastSubscriptions.firstIndex(where: { $0.id == id }) else {
            setPodcastFeedError(PodcastFeedError.subscriptionNotFound)
            touch()
            return false
        }
        let title = PodcastFeedText.collapsed(name)
        guard !title.isEmpty else {
            setPodcastFeedError(PodcastFeedError.emptyTitle)
            touch()
            return false
        }
        if let clash = PodcastSubscriptionCollection.subscription(matchingTitle: title, in: podcastSubscriptions), clash.id != id {
            setPodcastFeedError(PodcastFeedError.duplicateSubscription(clash.title))
            touch()
            return false
        }
        podcastSubscriptions[index].title = title
        persistPodcastSubscriptions()
        podcastFeedErrorText = nil
        touch()
        return true
    }

    @discardableResult
    public func unsubscribeFromPodcast(id: UUID) -> Bool {
        guard podcastSubscriptions.contains(where: { $0.id == id }) else {
            setPodcastFeedError(PodcastFeedError.subscriptionNotFound)
            touch()
            return false
        }
        podcastSubscriptions.removeAll { $0.id == id }
        if podcastSubscriptions.isEmpty {
            podcastFeedSelection = nil
        } else if podcastFeedSelection == .subscription(id) {
            podcastFeedSelection = .inbox
        }
        persistPodcastSubscriptions()
        podcastFeedErrorText = nil
        touch()
        return true
    }

    @discardableResult
    public func movePodcastSubscription(id: UUID, by offset: Int) -> Bool {
        guard let index = podcastSubscriptions.firstIndex(where: { $0.id == id }) else { return false }
        let target = index + offset
        guard podcastSubscriptions.indices.contains(target) else { return false }
        podcastSubscriptions.swapAt(index, target)
        persistPodcastSubscriptions()
        touch()
        return true
    }

    public func canMovePodcastSubscription(id: UUID, by offset: Int) -> Bool {
        guard let index = podcastSubscriptions.firstIndex(where: { $0.id == id }) else { return false }
        return podcastSubscriptions.indices.contains(index + offset)
    }

    @discardableResult
    public func setPodcastEpisodeState(subscriptionID: UUID, episodeID: String, _ state: PodcastEpisodeInboxState) -> Bool {
        guard let subscriptionIndex = podcastSubscriptions.firstIndex(where: { $0.id == subscriptionID }) else {
            setPodcastFeedError(PodcastFeedError.subscriptionNotFound)
            touch()
            return false
        }
        guard let episodeIndex = podcastSubscriptions[subscriptionIndex].episodes.firstIndex(where: { $0.id == episodeID }) else {
            setPodcastFeedError(PodcastFeedError.episodeNotFound)
            touch()
            return false
        }
        guard podcastSubscriptions[subscriptionIndex].episodes[episodeIndex].inboxState != state else { return false }
        podcastSubscriptions[subscriptionIndex].episodes[episodeIndex].inboxState = state
        persistPodcastSubscriptions()
        podcastFeedErrorText = nil
        touch()
        return true
    }

    @discardableResult
    public func archiveAllInboxEpisodes(subscriptionID: UUID? = nil) -> Int {
        var changed = 0
        for index in podcastSubscriptions.indices where subscriptionID == nil || podcastSubscriptions[index].id == subscriptionID {
            for episodeIndex in podcastSubscriptions[index].episodes.indices where podcastSubscriptions[index].episodes[episodeIndex].inboxState == .inbox {
                podcastSubscriptions[index].episodes[episodeIndex].inboxState = .archived
                changed += 1
            }
        }
        if changed > 0 {
            persistPodcastSubscriptions()
        }
        podcastFeedStatusText = changed == 1 ? "Archived 1 episode" : "Archived \(changed) episodes"
        touch()
        return changed
    }

    public func localTrack(for row: PodcastEpisodeRow) -> AudioTrack? {
        guard let id = row.localTrackID else { return nil }
        return library.first { $0.id == id }
    }

    @discardableResult
    public func addPodcastEpisodeToQueue(subscriptionID: UUID, episodeID: String) -> Bool {
        guard let row = podcastEpisodeRow(subscriptionID: subscriptionID, episodeID: episodeID) else {
            setPodcastFeedError(PodcastFeedError.episodeNotFound)
            touch()
            return false
        }
        guard let track = localTrack(for: row) else {
            setPodcastFeedError(PodcastFeedError.episodeNotInLibrary(row.episode.title))
            touch()
            return false
        }
        if !controller.queue.contains(where: { $0.id == track.id }) {
            controller.enqueue(track)
        }
        if row.episode.inboxState == .inbox {
            setPodcastEpisodeState(subscriptionID: subscriptionID, episodeID: episodeID, .queued)
        }
        podcastFeedErrorText = nil
        podcastFeedStatusText = "Added \(track.title) to Up Next"
        touch()
        return true
    }

    @discardableResult
    public func playPodcastEpisode(subscriptionID: UUID, episodeID: String) -> Bool {
        guard let row = podcastEpisodeRow(subscriptionID: subscriptionID, episodeID: episodeID) else {
            setPodcastFeedError(PodcastFeedError.episodeNotFound)
            touch()
            return false
        }
        guard let track = localTrack(for: row) else {
            setPodcastFeedError(PodcastFeedError.episodeNotInLibrary(row.episode.title))
            touch()
            return false
        }
        let started = playFromLibrary(trackID: track.id)
        if started, row.episode.inboxState == .inbox {
            setPodcastEpisodeState(subscriptionID: subscriptionID, episodeID: episodeID, .queued)
        }
        if started {
            podcastFeedErrorText = nil
        }
        touch()
        return started
    }

    @discardableResult
    public func addPodcastInboxToQueue() -> Int {
        var added = 0
        for row in podcastEpisodeRows(for: .inbox, filter: .inbox, search: "") where row.isInLibrary {
            if addPodcastEpisodeToQueue(subscriptionID: row.subscriptionID, episodeID: row.episode.id) {
                added += 1
            }
        }
        podcastFeedStatusText = added == 1 ? "Added 1 inbox episode to Up Next" : "Added \(added) inbox episodes to Up Next"
        touch()
        return added
    }

    public func podcastEpisodeRow(subscriptionID: UUID, episodeID: String) -> PodcastEpisodeRow? {
        guard let subscription = podcastSubscription(id: subscriptionID),
              let episode = subscription.episodes.first(where: { $0.id == episodeID }) else { return nil }
        return PodcastEpisodeRow(
            subscriptionID: subscription.id,
            showTitle: subscription.title,
            episode: episode,
            localTrackID: PodcastSubscriptionCollection.localTrack(for: episode, showTitle: subscription.title, in: library)?.id
        )
    }

    public func podcastEpisodeRows(for selection: PodcastFeedSelection, filter: PodcastEpisodeFilter, search: String) -> [PodcastEpisodeRow] {
        let subscriptions: [PodcastSubscription]
        switch selection {
        case .inbox:
            subscriptions = podcastSubscriptions
        case .subscription(let id):
            subscriptions = podcastSubscriptions.filter { $0.id == id }
        }
        let effectiveFilter: PodcastEpisodeFilter = selection == .inbox && filter == .all ? .inbox : filter
        let query = PodcastFeedText.matchKey(search)
        var rows: [PodcastEpisodeRow] = []
        for subscription in subscriptions {
            for episode in subscription.episodes {
                if selection == .inbox {
                    guard episode.inboxState == .inbox else { continue }
                } else {
                    guard effectiveFilter.includes(episode.inboxState) else { continue }
                }
                if !query.isEmpty {
                    let haystack = PodcastFeedText.matchKey(episode.title + " " + subscription.title + " " + (episode.summary ?? ""))
                    guard haystack.contains(query) else { continue }
                }
                rows.append(PodcastEpisodeRow(
                    subscriptionID: subscription.id,
                    showTitle: subscription.title,
                    episode: episode,
                    localTrackID: PodcastSubscriptionCollection.localTrack(for: episode, showTitle: subscription.title, in: library)?.id
                ))
            }
        }
        return rows.sorted { lhs, rhs in
            switch (lhs.episode.publishedAt, rhs.episode.publishedAt) {
            case (let left?, let right?) where left != right:
                return left > right
            case (nil, _?):
                return false
            case (_?, nil):
                return true
            default:
                return lhs.episode.title.localizedStandardCompare(rhs.episode.title) == .orderedAscending
            }
        }
    }

    public var visiblePodcastEpisodeRows: [PodcastEpisodeRow] {
        guard let selection = podcastFeedSelection else { return [] }
        return podcastEpisodeRows(for: selection, filter: podcastEpisodeFilter, search: podcastEpisodeSearchText)
    }

    public var podcastInboxCount: Int {
        podcastSubscriptions.reduce(0) { $0 + $1.inboxCount }
    }

    public var podcastInboxSidebarTitle: String {
        podcastInboxCount > 0 ? "Episode Inbox (\(podcastInboxCount))" : "Episode Inbox"
    }

    public func podcastSubscriptionSidebarTitle(_ subscription: PodcastSubscription) -> String {
        subscription.inboxCount > 0 ? "\(subscription.title) (\(subscription.inboxCount))" : subscription.title
    }

    public var podcastFeedContentTitle: String {
        switch podcastFeedSelection {
        case .inbox?:
            return "Episode Inbox"
        case .subscription(let id)?:
            return podcastSubscription(id: id)?.title ?? "Podcast Feed"
        case nil:
            return ""
        }
    }

    public var podcastFeedSummaryText: String {
        let rows = visiblePodcastEpisodeRows
        let inLibrary = rows.filter(\.isInLibrary).count
        let episodeText = rows.count == 1 ? "1 episode" : "\(rows.count) episodes"
        var parts = [episodeText, "\(inLibrary) in library"]
        if let subscription = selectedPodcastSubscription {
            if let author = subscription.author {
                parts.insert(author, at: 0)
            }
            parts.append(subscription.format.title)
            if let refreshed = subscription.lastRefreshedAt {
                parts.append("Updated \(PlayerViewModel.podcastDateText(refreshed))")
            }
        }
        return parts.joined(separator: " · ")
    }

    public static func podcastDateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    public func podcastEpisodeDetailText(_ row: PodcastEpisodeRow) -> String {
        var parts: [String] = []
        if podcastFeedSelection == .inbox {
            parts.append(row.showTitle)
        }
        if let published = row.episode.publishedAt {
            parts.append(PlayerViewModel.podcastDateText(published))
        }
        if let duration = PodcastFeedText.durationText(row.episode.duration) {
            parts.append(duration)
        }
        parts.append(row.isInLibrary ? "In Library" : "Not in Library")
        if row.episode.inboxState != .inbox {
            parts.append(row.episode.inboxState.title)
        }
        return parts.joined(separator: " · ")
    }

    public var podcastFeedEmptyText: String {
        if podcastSubscriptions.isEmpty {
            return "Import a saved RSS or Atom feed file to subscribe to a podcast"
        }
        if !podcastEpisodeSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "No episodes match \(podcastEpisodeSearchText)"
        }
        if podcastFeedSelection == .inbox {
            return "Your episode inbox is empty"
        }
        switch podcastEpisodeFilter {
        case .inbox: return "No episodes in the inbox for this show"
        case .queued: return "No queued episodes for this show"
        case .archived: return "No archived episodes for this show"
        case .all: return "This feed has no episodes"
        }
    }

    public var canArchiveVisibleInboxEpisodes: Bool {
        visiblePodcastEpisodeRows.contains { $0.episode.inboxState == .inbox }
    }

    public var canAddPodcastInboxToQueue: Bool {
        podcastEpisodeRows(for: .inbox, filter: .inbox, search: "").contains { $0.isInLibrary }
    }
}
