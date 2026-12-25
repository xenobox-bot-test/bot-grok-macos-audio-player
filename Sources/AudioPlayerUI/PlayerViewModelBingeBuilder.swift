import AppKit
import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    private var bingeEpisodeInputs: [BingeEpisodeInput] {
        library.enumerated().compactMap { index, track in
            guard !isTrackHidden(track.id), !isFailedTrack(track.id) else { return nil }
            let show = CatchUpPlanner.showKeyAndName(for: track)
            let storedResume = controller.resumeStore?.position(for: track.id) ?? 0
            let liveResume = currentTrack?.id == track.id ? max(storedResume, currentTime) : storedResume
            return BingeEpisodeInput(
                trackID: track.id,
                title: displayTitle(for: track),
                showKey: show.key,
                showName: show.name,
                duration: track.duration,
                resumePosition: liveResume,
                status: listeningStatus(for: track.id),
                libraryIndex: index
            )
        }
    }

    public var bingePlan: BingePlan {
        BingeQueueBuilder.buildPlan(
            inputs: bingeEpisodeInputs,
            preferences: bingeBuilderPreferences,
            startFromTrackID: bingeStartFromTrackID
        )
    }

    public var bingeBuilderButtonTitle: String {
        let plan = bingePlan
        guard !plan.episodes.isEmpty else { return "Binge" }
        return "Binge (\(plan.episodes.count))"
    }

    public var bingeSummaryText: String {
        let plan = bingePlan
        guard let showName = plan.selectedShowName else { return "No shows in the library" }
        guard !plan.episodes.isEmpty else { return "\(showName): nothing left to binge with this filter" }
        let word = plan.episodes.count == 1 ? "episode" : "episodes"
        var text = "\(showName): \(plan.episodes.count) \(word), \(BingeQueueBuilder.formatDuration(plan.totalRemainingSeconds)) left"
        if plan.matchingCountBeforeLimit > plan.episodes.count {
            text += " (limited from \(plan.matchingCountBeforeLimit))"
        }
        return text
    }

    public var bingeGapText: String? {
        BingeQueueBuilder.gapText(bingePlan.gaps)
    }

    public var bingeNumberingText: String? {
        let plan = bingePlan
        guard plan.selectedShowKey != nil else { return nil }
        let total = plan.startChoices.count
        guard total > 0 else { return nil }
        if plan.numberedEpisodeCount == 0 {
            return "No episode numbers found, using library order within the show"
        }
        return "\(plan.numberedEpisodeCount) of \(total) episodes have episode numbers"
    }

    public var canQueueBinge: Bool {
        !bingePlan.episodes.isEmpty
    }

    public var bingeExportText: String {
        BingeQueueBuilder.exportText(for: bingePlan, order: bingeBuilderPreferences.order)
    }

    public func bingeRemainingText(for episode: BingeEpisode) -> String {
        if episode.status == .played {
            return "Played"
        }
        return "\(BingeQueueBuilder.formatDuration(episode.remainingSeconds)) left"
    }

    public func presentBingeBuilder() {
        bingeBuilderErrorText = nil
        bingeBuilderStatusText = nil
        if let start = bingeStartFromTrackID, !bingePlan.startChoices.contains(where: { $0.trackID == start }) {
            bingeStartFromTrackID = nil
        }
        isBingeBuilderPresented = true
    }

    public func closeBingeBuilder() {
        isBingeBuilderPresented = false
    }

    public func selectBingeShow(_ showKey: String?) {
        guard bingeBuilderPreferences.selectedShowKey != showKey else { return }
        bingeBuilderPreferences.selectedShowKey = showKey
        bingeStartFromTrackID = nil
        libraryStore?.saveBingeBuilderPreferences(bingeBuilderPreferences)
        bingeBuilderErrorText = nil
        if let name = bingePlan.selectedShowName {
            bingeBuilderStatusText = "Building a binge for \(name)"
        }
        touch()
    }

    public func setBingeScope(_ scope: BingeScope) {
        guard bingeBuilderPreferences.scope != scope else { return }
        bingeBuilderPreferences.scope = scope
        libraryStore?.saveBingeBuilderPreferences(bingeBuilderPreferences)
        bingeBuilderErrorText = nil
        bingeBuilderStatusText = "Showing \(scope.title.lowercased()) episodes"
        touch()
    }

    public func setBingeOrder(_ order: BingeOrder) {
        guard bingeBuilderPreferences.order != order else { return }
        bingeBuilderPreferences.order = order
        libraryStore?.saveBingeBuilderPreferences(bingeBuilderPreferences)
        bingeBuilderErrorText = nil
        bingeBuilderStatusText = "Ordered by \(order.title)"
        touch()
    }

    @discardableResult
    public func setBingeEpisodeLimit(_ limit: Int) -> Bool {
        guard limit >= 0, limit <= BingeQueueBuilder.maximumLimit else {
            bingeBuilderStatusText = nil
            bingeBuilderErrorText = "Episode limit must be between 0 and \(BingeQueueBuilder.maximumLimit)"
            touch()
            return false
        }
        bingeBuilderPreferences.episodeLimit = limit
        libraryStore?.saveBingeBuilderPreferences(bingeBuilderPreferences)
        bingeBuilderErrorText = nil
        bingeBuilderStatusText = limit == 0 ? "No episode limit" : "Limited to \(BingeQueueBuilder.limitTitle(limit).lowercased()) episodes"
        touch()
        return true
    }

    @discardableResult
    public func applyBingeEpisodeLimitText(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.allSatisfy(\.isNumber), let value = Int(trimmed) else {
            bingeBuilderStatusText = nil
            bingeBuilderErrorText = "Enter a whole number of episodes"
            touch()
            return false
        }
        return setBingeEpisodeLimit(value)
    }

    public func setBingeStartFrom(trackID: UUID?) {
        if let trackID, !bingePlan.startChoices.contains(where: { $0.trackID == trackID }) {
            bingeBuilderStatusText = nil
            bingeBuilderErrorText = "That episode is not part of the selected show"
            touch()
            return
        }
        bingeStartFromTrackID = trackID
        bingeBuilderErrorText = nil
        if let trackID, let choice = bingePlan.startChoices.first(where: { $0.trackID == trackID }) {
            bingeBuilderStatusText = "Starting from \(choice.title)"
        } else {
            bingeBuilderStatusText = "Starting from the beginning"
        }
        touch()
    }

    private func bingeTracksInPlanOrder() -> [AudioTrack] {
        bingePlan.episodes.compactMap { episode in
            library.first(where: { $0.id == episode.trackID })
        }
    }

    @discardableResult
    public func addBingeToUpNext() -> Int {
        let tracks = bingeTracksInPlanOrder()
        guard !tracks.isEmpty else {
            bingeBuilderStatusText = nil
            bingeBuilderErrorText = "There are no binge episodes to queue"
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
        bingeBuilderErrorText = nil
        let word = added == 1 ? "episode" : "episodes"
        var status = "Added \(added) \(word) to Up Next"
        if alreadyQueued > 0 {
            status += ", \(alreadyQueued) already in the queue"
        }
        bingeBuilderStatusText = status
        touch()
        return added
    }

    @discardableResult
    public func replaceUpNextWithBinge() -> Int {
        let tracks = bingeTracksInPlanOrder()
        guard !tracks.isEmpty else {
            bingeBuilderStatusText = nil
            bingeBuilderErrorText = "There are no binge episodes to queue"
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
        bingeBuilderErrorText = nil
        let word = added == 1 ? "episode" : "episodes"
        bingeBuilderStatusText = "Replaced Up Next with \(added) binge \(word), removed \(removed)"
        touch()
        return added
    }

    @discardableResult
    public func playBinge() -> Bool {
        let tracks = bingeTracksInPlanOrder()
        guard let first = tracks.first else {
            bingeBuilderStatusText = nil
            bingeBuilderErrorText = "There are no binge episodes to play"
            touch()
            return false
        }
        guard playFromLibrary(trackID: first.id) else {
            bingeBuilderStatusText = nil
            bingeBuilderErrorText = "Could not start the binge"
            touch()
            return false
        }
        var queued = 0
        for track in tracks.dropFirst().reversed() {
            if playNextInBingeOrder(track, after: queued) || queue.contains(where: { $0.id == track.id }) {
                queued += 1
            }
        }
        bingeBuilderErrorText = nil
        bingeBuilderStatusText = "Playing \(first.title) with \(queued) more in binge order"
        touch()
        return true
    }

    private func playNextInBingeOrder(_ track: AudioTrack, after offset: Int) -> Bool {
        controller.playNext(track)
    }

    @discardableResult
    public func playBingeEpisode(trackID: UUID) -> Bool {
        guard bingePlan.startChoices.contains(where: { $0.trackID == trackID }) else { return false }
        let played = playFromLibrary(trackID: trackID)
        if played {
            bingeBuilderErrorText = nil
            bingeBuilderStatusText = "Started playing episode"
        }
        touch()
        return played
    }

    @discardableResult
    public func copyBingePlan(to pasteboard: NSPasteboard = .general) -> Bool {
        let text = bingeExportText
        guard !text.isEmpty else {
            bingeBuilderStatusText = nil
            bingeBuilderErrorText = "There is no binge plan to copy"
            touch()
            return false
        }
        pasteboard.clearContents()
        let copied = pasteboard.setString(text, forType: .string)
        bingeBuilderErrorText = copied ? nil : "Could not copy the binge plan"
        bingeBuilderStatusText = copied ? "Copied binge plan" : nil
        touch()
        return copied
    }
}
