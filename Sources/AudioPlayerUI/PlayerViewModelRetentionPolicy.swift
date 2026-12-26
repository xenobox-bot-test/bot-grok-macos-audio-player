import AppKit
import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    var retentionTrackInputs: [EpisodeRetentionTrackInput] {
        let playingID = currentTrack?.id
        let pinnedSet = Set(pinnedTrackIDs)
        let lastPlayedByTrack = Dictionary(
            listeningHistory.map { ($0.trackID, $0.lastPlayedAt) },
            uniquingKeysWith: { lhs, rhs in max(lhs, rhs) }
        )
        let ratingByTrack = Dictionary(
            trackRatings.map { ($0.trackID, $0.stars) },
            uniquingKeysWith: { lhs, _ in lhs }
        )
        return library.enumerated().map { index, track in
            EpisodeRetentionTrackInput(
                trackID: track.id,
                title: displayTitle(for: track),
                showKey: ShowIdentity.key(for: track) ?? "__ungrouped__",
                showName: ShowIdentity.name(for: track) ?? "Single Episodes",
                duration: track.duration,
                status: listeningStatus(for: track.id),
                lastPlayedAt: lastPlayedByTrack[track.id],
                libraryOrderIndex: index,
                isPinned: pinnedSet.contains(track.id),
                bookmarkCount: bookmarkStore.bookmarks(for: track.id).count,
                ratingStars: ratingByTrack[track.id],
                isHidden: isTrackHidden(track.id),
                isCurrentlyPlaying: track.id == playingID
            )
        }
    }

    public var retentionButtonTitle: String {
        let count = retentionReport.candidates.count
        if count > 0 {
            return "Retention (\(count))"
        }
        return "Retention"
    }

    public var retentionSummaryText: String {
        EpisodeRetentionEvaluator.summaryText(
            report: retentionReport,
            preferences: retentionPreferences
        )
    }

    public var visibleRetentionCandidates: [RetentionCandidate] {
        EpisodeRetentionEvaluator.filteredCandidates(
            in: retentionReport,
            searchText: retentionSearchText,
            showKey: retentionSelectedShowKey
        )
    }

    public var visibleRetentionShows: [RetentionShowSummary] {
        EpisodeRetentionEvaluator.filteredShows(
            in: retentionReport,
            searchText: retentionSearchText
        )
    }

    public var visibleRetentionProtectedEntries: [RetentionProtectedEntry] {
        EpisodeRetentionEvaluator.filteredProtected(
            in: retentionReport,
            searchText: retentionSearchText
        )
    }

    public var canApplyRetentionPolicyToAll: Bool {
        !retentionReport.candidates.isEmpty
    }

    public var canUndoLastHiddenRetentionBatch: Bool {
        !retentionLastAppliedHiddenTrackIDs.isEmpty
    }

    public func presentRetentionPolicy(now: Date = Date()) {
        retentionErrorText = nil
        retentionStatusText = nil
        retentionReport = EpisodeRetentionEvaluator.evaluate(
            inputs: retentionTrackInputs,
            preferences: retentionPreferences,
            now: now
        )
        isRetentionPolicyPresented = true
        touch()
    }

    public func closeRetentionPolicy() {
        isRetentionPolicyPresented = false
    }

    @discardableResult
    public func refreshRetentionReport(now: Date = Date()) -> EpisodeRetentionReport {
        let report = EpisodeRetentionEvaluator.evaluate(
            inputs: retentionTrackInputs,
            preferences: retentionPreferences,
            now: now
        )
        retentionReport = report
        touch()
        return report
    }

    public func setRetentionDefaultMaxEpisodes(_ limit: RetentionMaxEpisodesLimit, now: Date = Date()) {
        retentionPreferences.defaultMaxEpisodes = limit
        persistRetentionPreferences()
        retentionErrorText = nil
        retentionStatusText = "Default episode cap set to \(limit.title)"
        retentionReport = EpisodeRetentionEvaluator.evaluate(
            inputs: retentionTrackInputs,
            preferences: retentionPreferences,
            now: now
        )
        touch()
    }

    public func setRetentionDefaultPlayedAgeLimit(_ limit: RetentionPlayedAgeLimit, now: Date = Date()) {
        retentionPreferences.defaultPlayedAgeLimit = limit
        persistRetentionPreferences()
        retentionErrorText = nil
        retentionStatusText = "Played age limit set to \(limit.title)"
        retentionReport = EpisodeRetentionEvaluator.evaluate(
            inputs: retentionTrackInputs,
            preferences: retentionPreferences,
            now: now
        )
        touch()
    }

    public func setRetentionArchiveAction(_ action: RetentionArchiveAction, now: Date = Date()) {
        retentionPreferences.archiveAction = action
        persistRetentionPreferences()
        retentionErrorText = nil
        retentionStatusText = "Archive action set to \(action.title)"
        retentionReport = EpisodeRetentionEvaluator.evaluate(
            inputs: retentionTrackInputs,
            preferences: retentionPreferences,
            now: now
        )
        touch()
    }

    public func setRetentionProtectPinned(_ protect: Bool, now: Date = Date()) {
        retentionPreferences.protectPinned = protect
        persistRetentionPreferences()
        retentionReport = EpisodeRetentionEvaluator.evaluate(
            inputs: retentionTrackInputs,
            preferences: retentionPreferences,
            now: now
        )
        touch()
    }

    public func setRetentionProtectBookmarked(_ protect: Bool, now: Date = Date()) {
        retentionPreferences.protectBookmarked = protect
        persistRetentionPreferences()
        retentionReport = EpisodeRetentionEvaluator.evaluate(
            inputs: retentionTrackInputs,
            preferences: retentionPreferences,
            now: now
        )
        touch()
    }

    public func setRetentionProtectHighRated(_ protect: Bool, now: Date = Date()) {
        retentionPreferences.protectHighRated = protect
        persistRetentionPreferences()
        retentionReport = EpisodeRetentionEvaluator.evaluate(
            inputs: retentionTrackInputs,
            preferences: retentionPreferences,
            now: now
        )
        touch()
    }

    public func setRetentionProtectInProgress(_ protect: Bool, now: Date = Date()) {
        retentionPreferences.protectInProgress = protect
        persistRetentionPreferences()
        retentionReport = EpisodeRetentionEvaluator.evaluate(
            inputs: retentionTrackInputs,
            preferences: retentionPreferences,
            now: now
        )
        touch()
    }

    public func setShowRetentionRule(
        showKey: String,
        showName: String,
        maxEpisodes: RetentionMaxEpisodesLimit,
        playedAgeLimit: RetentionPlayedAgeLimit,
        exemptFromGlobalPolicy: Bool,
        now: Date = Date()
    ) {
        let trimmedKey = showKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            retentionStatusText = nil
            retentionErrorText = "Show key cannot be empty"
            touch()
            return
        }
        let rule = ShowRetentionRule(
            showKey: trimmedKey,
            showName: showName,
            maxEpisodes: maxEpisodes,
            playedAgeLimit: playedAgeLimit,
            exemptFromGlobalPolicy: exemptFromGlobalPolicy
        )
        retentionPreferences = EpisodeRetentionEvaluator.upsertRule(rule, in: retentionPreferences)
        persistRetentionPreferences()
        retentionErrorText = nil
        retentionStatusText = exemptFromGlobalPolicy
            ? "Marked \(rule.showName) exempt from retention"
            : "Saved retention rule for \(rule.showName)"
        retentionReport = EpisodeRetentionEvaluator.evaluate(
            inputs: retentionTrackInputs,
            preferences: retentionPreferences,
            now: now
        )
        touch()
    }

    public func clearShowRetentionRule(showKey: String, now: Date = Date()) {
        retentionPreferences = EpisodeRetentionEvaluator.removeRule(showKey: showKey, in: retentionPreferences)
        persistRetentionPreferences()
        retentionErrorText = nil
        retentionStatusText = "Reset show to default retention policy"
        retentionReport = EpisodeRetentionEvaluator.evaluate(
            inputs: retentionTrackInputs,
            preferences: retentionPreferences,
            now: now
        )
        touch()
    }

    @discardableResult
    public func applyRetentionPolicyToAll(now: Date = Date()) -> Int {
        retentionReport = EpisodeRetentionEvaluator.evaluate(
            inputs: retentionTrackInputs,
            preferences: retentionPreferences,
            now: now
        )
        let ids = retentionReport.candidateTrackIDs
        guard !ids.isEmpty else {
            retentionStatusText = nil
            retentionErrorText = "No episodes match the current retention policy"
            touch()
            return 0
        }
        return applyRetentionToTrackIDs(ids, scopeDescription: nil, now: now)
    }

    @discardableResult
    public func applyRetentionPolicyForShow(showKey: String, now: Date = Date()) -> Int {
        retentionReport = EpisodeRetentionEvaluator.evaluate(
            inputs: retentionTrackInputs,
            preferences: retentionPreferences,
            now: now
        )
        let matching = retentionReport.candidates.filter { $0.showKey == showKey }
        guard !matching.isEmpty else {
            retentionStatusText = nil
            retentionErrorText = "No matching episodes for this show"
            touch()
            return 0
        }
        let showName = matching.first?.showName
        return applyRetentionToTrackIDs(matching.map(\.trackID), scopeDescription: showName, now: now)
    }

    @discardableResult
    public func applyRetentionToCandidate(trackID: UUID, now: Date = Date()) -> Bool {
        if currentTrack?.id == trackID {
            retentionStatusText = nil
            retentionErrorText = "Cannot archive the currently playing episode"
            touch()
            return false
        }
        guard let candidate = retentionReport.candidates.first(where: { $0.trackID == trackID }) else {
            retentionStatusText = nil
            retentionErrorText = "Episode is not a retention candidate"
            touch()
            return false
        }
        let applied = applyRetentionToTrackIDs([trackID], scopeDescription: candidate.title, now: now)
        return applied > 0
    }

    @discardableResult
    public func undoLastHiddenRetentionBatch(now: Date = Date()) -> Int {
        guard !retentionLastAppliedHiddenTrackIDs.isEmpty else {
            retentionStatusText = nil
            retentionErrorText = "No hidden retention batch to undo"
            touch()
            return 0
        }
        let ids = retentionLastAppliedHiddenTrackIDs
        let restored = unhideTracks(ids)
        retentionLastAppliedHiddenTrackIDs = []
        retentionReport = EpisodeRetentionEvaluator.evaluate(
            inputs: retentionTrackInputs,
            preferences: retentionPreferences,
            now: now
        )
        retentionErrorText = nil
        retentionStatusText = "Restored \(restored) hidden episode\(restored == 1 ? "" : "s")"
        touch()
        return restored
    }

    @discardableResult
    public func copyRetentionMarkdown() -> String {
        let markdown = EpisodeRetentionEvaluator.exportMarkdown(
            report: retentionReport,
            preferences: retentionPreferences
        )
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown, forType: .string)
        retentionErrorText = nil
        retentionStatusText = "Copied retention audit to clipboard"
        touch()
        return markdown
    }

    private func applyRetentionToTrackIDs(_ trackIDs: [UUID], scopeDescription: String?, now: Date) -> Int {
        let playingID = currentTrack?.id
        var applied = 0
        var hiddenBatch: [UUID] = []

        for id in trackIDs {
            if id == playingID {
                continue
            }
            switch retentionPreferences.archiveAction {
            case .hideFromLibrary:
                if hideTrack(id) {
                    applied += 1
                    hiddenBatch.append(id)
                }
            case .removeFromLibrary:
                if removeFromLibrary(trackID: id) {
                    applied += 1
                }
            }
        }

        if retentionPreferences.archiveAction == .hideFromLibrary && !hiddenBatch.isEmpty {
            retentionLastAppliedHiddenTrackIDs = hiddenBatch
        } else if retentionPreferences.archiveAction == .removeFromLibrary {
            retentionLastAppliedHiddenTrackIDs = []
        }

        retentionReport = EpisodeRetentionEvaluator.evaluate(
            inputs: retentionTrackInputs,
            preferences: retentionPreferences,
            now: now
        )

        if applied > 0 {
            let verb = retentionPreferences.archiveAction.verbPastTense
            let word = applied == 1 ? "episode" : "episodes"
            retentionErrorText = nil
            if let scopeDescription {
                retentionStatusText = "\(verb) \(applied) \(word) (\(scopeDescription))"
            } else {
                retentionStatusText = "\(verb) \(applied) \(word)"
            }
        } else {
            retentionStatusText = nil
            retentionErrorText = "Could not archive matching episodes"
        }
        touch()
        return applied
    }

    func persistRetentionPreferences() {
        guard libraryStore?.corruptionBackupURL == nil else { return }
        libraryStore?.saveRetentionPreferences(retentionPreferences)
    }
}
