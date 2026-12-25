import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    var showPriorityEpisodeInputs: [ShowPriorityEpisodeInput] {
        let hidden = hiddenTrackIDs
        var inputs: [ShowPriorityEpisodeInput] = []
        for (index, track) in library.enumerated() {
            guard !hidden.contains(track.id), !isFailedTrack(track.id) else { continue }
            let storedResume = controller.resumeStore?.position(for: track.id) ?? 0
            let liveResume = currentTrack?.id == track.id ? max(storedResume, currentTime) : storedResume
            inputs.append(ShowPriorityEpisodeInput(
                trackID: track.id,
                title: displayTitle(for: track),
                showKey: ShowIdentity.key(for: track),
                showName: ShowIdentity.name(for: track),
                duration: track.duration,
                resumePosition: liveResume,
                status: listeningStatus(for: track.id),
                libraryIndex: index
            ))
        }
        return inputs
    }

    public var showPriorityRows: [ShowPriorityRow] {
        ShowPriorityLog.rows(settings: showPriorities, episodes: showPriorityEpisodeInputs)
    }

    public var visibleShowPriorityRows: [ShowPriorityRow] {
        ShowPriorityLog.matching(showPriorityRows, filter: showPriorityTierFilter, search: showPrioritySearchText)
    }

    public var showPriorityQueuePlan: ShowPriorityQueuePlan {
        ShowPriorityLog.buildQueuePlan(settings: showPriorities, episodes: showPriorityEpisodeInputs)
    }

    public var showPriorityButtonTitle: String {
        let customCount = showPriorities.rules.count
        return customCount == 0 ? "Priorities" : "Priorities (\(customCount))"
    }

    public var showPrioritySummaryText: String {
        ShowPriorityLog.summaryText(plan: showPriorityQueuePlan)
    }

    public var canApplyShowPriorityQueue: Bool {
        !showPriorityQueuePlan.episodes.isEmpty
    }

    public var canResetShowPriorities: Bool {
        !showPriorities.rules.isEmpty ||
        showPriorities.durationBudget != .unlimited ||
        !showPriorities.preferInProgressFirst
    }

    public func presentShowPriority() {
        showPriorityErrorText = nil
        showPriorityStatusText = nil
        isShowPriorityPresented = true
    }

    public func closeShowPriority() {
        isShowPriorityPresented = false
    }

    public func priorityTier(forShow showKey: String) -> ShowPriorityTier {
        ShowPriorityLog.rule(for: showKey, in: showPriorities)?.tier ?? .normal
    }

    @discardableResult
    public func setShowPriorityTier(
        _ tier: ShowPriorityTier,
        forShow showKey: String,
        showName: String? = nil
    ) -> Bool {
        let row = showPriorityRows.first { $0.showKey == showKey }
        guard row != nil || ShowPriorityLog.rule(for: showKey, in: showPriorities) != nil else {
            showPriorityStatusText = nil
            showPriorityErrorText = "That show is not in the library"
            return false
        }
        let existing = ShowPriorityLog.rule(for: showKey, in: showPriorities)
        let resolvedName = showName ?? row?.showName ?? existing?.showName ?? showKey
        let updated = ShowPriorityRule(
            showKey: showKey,
            showName: resolvedName,
            tier: tier,
            maxEpisodes: existing?.maxEpisodes ?? 0,
            order: existing?.order ?? .oldestFirst
        )
        showPriorities.rules = ShowPriorityLog.upserting(updated, in: showPriorities.rules)
        showPriorityErrorText = nil
        showPriorityStatusText = "\(resolvedName) set to \(tier.title)"
        persistShowPriorities()
        touch()
        return true
    }

    @discardableResult
    public func setShowPriorityMaxEpisodes(
        _ maxEpisodes: Int,
        forShow showKey: String,
        showName: String? = nil
    ) -> Bool {
        guard maxEpisodes >= 0, maxEpisodes <= ShowPriorityLog.maximumEpisodesPerShow else {
            showPriorityStatusText = nil
            showPriorityErrorText = "Episode cap must be between 0 and \(ShowPriorityLog.maximumEpisodesPerShow)"
            return false
        }
        let row = showPriorityRows.first { $0.showKey == showKey }
        guard row != nil || ShowPriorityLog.rule(for: showKey, in: showPriorities) != nil else {
            showPriorityStatusText = nil
            showPriorityErrorText = "That show is not in the library"
            return false
        }
        let existing = ShowPriorityLog.rule(for: showKey, in: showPriorities)
        let resolvedName = showName ?? row?.showName ?? existing?.showName ?? showKey
        let updated = ShowPriorityRule(
            showKey: showKey,
            showName: resolvedName,
            tier: existing?.tier ?? .normal,
            maxEpisodes: maxEpisodes,
            order: existing?.order ?? .oldestFirst
        )
        showPriorities.rules = ShowPriorityLog.upserting(updated, in: showPriorities.rules)
        showPriorityErrorText = nil
        showPriorityStatusText = maxEpisodes == 0
            ? "\(resolvedName) episode cap cleared"
            : "\(resolvedName) limited to \(ShowPriorityLog.capTitle(maxEpisodes))"
        persistShowPriorities()
        touch()
        return true
    }

    @discardableResult
    public func setShowPriorityOrder(
        _ order: ShowPriorityEpisodeOrder,
        forShow showKey: String,
        showName: String? = nil
    ) -> Bool {
        let row = showPriorityRows.first { $0.showKey == showKey }
        guard row != nil || ShowPriorityLog.rule(for: showKey, in: showPriorities) != nil else {
            showPriorityStatusText = nil
            showPriorityErrorText = "That show is not in the library"
            return false
        }
        let existing = ShowPriorityLog.rule(for: showKey, in: showPriorities)
        let resolvedName = showName ?? row?.showName ?? existing?.showName ?? showKey
        let updated = ShowPriorityRule(
            showKey: showKey,
            showName: resolvedName,
            tier: existing?.tier ?? .normal,
            maxEpisodes: existing?.maxEpisodes ?? 0,
            order: order
        )
        showPriorities.rules = ShowPriorityLog.upserting(updated, in: showPriorities.rules)
        showPriorityErrorText = nil
        showPriorityStatusText = "\(resolvedName) ordered \(order.title.lowercased())"
        persistShowPriorities()
        touch()
        return true
    }

    public func setShowPriorityDurationBudget(_ budget: ShowPriorityDurationBudget) {
        guard showPriorities.durationBudget != budget else { return }
        showPriorities.durationBudget = budget
        showPriorityErrorText = nil
        showPriorityStatusText = "Duration budget set to \(budget.title)"
        persistShowPriorities()
        touch()
    }

    public func setShowPriorityPreferInProgressFirst(_ enabled: Bool) {
        guard showPriorities.preferInProgressFirst != enabled else { return }
        showPriorities.preferInProgressFirst = enabled
        showPriorityErrorText = nil
        showPriorityStatusText = enabled ? "In-progress episodes prioritized first" : "Episodes ordered strictly by release order"
        persistShowPriorities()
        touch()
    }

    public func removeShowPriorityRule(forShow showKey: String) {
        guard ShowPriorityLog.rule(for: showKey, in: showPriorities) != nil else { return }
        showPriorities.rules = ShowPriorityLog.removing(showKey, in: showPriorities.rules)
        showPriorityErrorText = nil
        showPriorityStatusText = "Removed custom priority rule"
        persistShowPriorities()
        touch()
    }

    @discardableResult
    public func resetAllShowPriorities() -> Int {
        let count = showPriorities.rules.count
        guard canResetShowPriorities else { return 0 }
        showPriorities = .empty
        showPriorityErrorText = nil
        showPriorityStatusText = "Reset all show priorities"
        persistShowPriorities()
        touch()
        return count
    }

    private func showPriorityTracksInPlanOrder() -> [AudioTrack] {
        showPriorityQueuePlan.episodes.compactMap { episode in
            library.first(where: { $0.id == episode.trackID })
        }
    }

    @discardableResult
    public func addShowPriorityQueueToUpNext() -> Int {
        let tracks = showPriorityTracksInPlanOrder()
        guard !tracks.isEmpty else {
            showPriorityStatusText = nil
            showPriorityErrorText = "There are no priority episodes to queue"
            touch()
            return 0
        }
        var added = 0
        var alreadyQueued = 0
        for track in tracks {
            if queue.contains(where: { $0.id == track.id }) {
                alreadyQueued += 1
            } else if enqueue(track) {
                added += 1
            }
        }
        showPriorityErrorText = nil
        let word = added == 1 ? "episode" : "episodes"
        var status = "Added \(added) priority \(word) to Up Next"
        if alreadyQueued > 0 {
            status += ", \(alreadyQueued) already queued"
        }
        showPriorityStatusText = status
        touch()
        return added
    }

    @discardableResult
    public func replaceUpNextWithShowPriorityQueue() -> Int {
        let tracks = showPriorityTracksInPlanOrder()
        guard !tracks.isEmpty else {
            showPriorityStatusText = nil
            showPriorityErrorText = "There are no priority episodes to queue"
            touch()
            return 0
        }
        let removed = clearUpNext()
        var added = 0
        for track in tracks where currentTrack?.id != track.id {
            if enqueue(track) {
                added += 1
            }
        }
        showPriorityErrorText = nil
        let word = added == 1 ? "episode" : "episodes"
        showPriorityStatusText = "Replaced Up Next with \(added) priority \(word), removed \(removed)"
        touch()
        return added
    }

    @discardableResult
    public func playShowPriorityQueue() -> Bool {
        let tracks = showPriorityTracksInPlanOrder()
        guard let first = tracks.first else {
            showPriorityStatusText = nil
            showPriorityErrorText = "There are no priority episodes to play"
            touch()
            return false
        }
        guard playFromLibrary(trackID: first.id) else {
            showPriorityStatusText = nil
            showPriorityErrorText = "Could not start the priority queue"
            touch()
            return false
        }
        _ = clearUpNext()
        var queued = 0
        for track in tracks.dropFirst() where currentTrack?.id != track.id {
            if enqueue(track) {
                queued += 1
            }
        }
        showPriorityErrorText = nil
        showPriorityStatusText = "Playing \(displayTitle(for: first)) with \(queued) more queued"
        touch()
        return true
    }

    func persistShowPriorities() {
        guard libraryStore?.corruptionBackupURL == nil else { return }
        libraryStore?.saveShowPriorities(showPriorities)
    }
}
