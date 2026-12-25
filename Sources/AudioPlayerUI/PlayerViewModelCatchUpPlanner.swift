import AppKit
import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    private var catchUpEpisodeInputs: [CatchUpEpisodeInput] {
        library.compactMap { track in
            guard !isTrackHidden(track.id), !isFailedTrack(track.id) else { return nil }
            let status = listeningStatus(for: track.id)
            let storedResume = controller.resumeStore?.position(for: track.id) ?? 0
            let liveResume = currentTrack?.id == track.id ? max(storedResume, currentTime) : storedResume
            let show = CatchUpPlanner.showKeyAndName(for: track)
            return CatchUpEpisodeInput(
                trackID: track.id,
                title: displayTitle(for: track),
                showKey: show.key,
                showName: show.name,
                rawDuration: track.duration,
                resumePosition: liveResume,
                playbackRate: playbackRateWhenPlayed(track).value,
                status: status
            )
        }
    }

    public var catchUpPlan: CatchUpPlan {
        CatchUpPlanner.buildPlan(
            inputs: catchUpEpisodeInputs,
            preferences: catchUpPlannerPreferences,
            selectedShowKey: catchUpPlannerSelectedShowKey,
            startDate: currentDate(),
            calendar: statisticsCalendar
        )
    }

    public var catchUpPlannerButtonTitle: String {
        let plan = catchUpPlan
        guard !plan.isEmpty else { return "Catch-Up" }
        let dayWord = plan.estimatedDays == 1 ? "day" : "days"
        return "Catch-Up (\(plan.estimatedDays) \(dayWord))"
    }

    public var catchUpSelectedShowName: String? {
        guard let key = catchUpPlannerSelectedShowKey else { return nil }
        return catchUpPlan.shows.first(where: { $0.showKey == key })?.showName
    }

    public var catchUpSummaryText: String {
        let plan = catchUpPlan
        guard !plan.isEmpty else {
            return "All caught up for this filter"
        }
        let episodeWord = plan.episodes.count == 1 ? "episode" : "episodes"
        let dayWord = plan.estimatedDays == 1 ? "day" : "days"
        return "\(plan.episodes.count) \(episodeWord) · \(CatchUpPlanner.formatDuration(plan.totalEffectiveRemainingSeconds)) left · \(plan.estimatedDays) \(dayWord) at \(plan.dailyMinutes) min/day"
    }

    public var catchUpProjectedFinishText: String {
        let plan = catchUpPlan
        guard let finish = plan.projectedFinishDate else {
            return "Caught up"
        }
        return "Projected finish: \(CatchUpPlanner.formattedDate(finish, calendar: statisticsCalendar))"
    }

    public var catchUpTimeSavedBySpeedText: String? {
        guard catchUpPlannerPreferences.usePlaybackSpeeds else { return nil }
        let plan = catchUpPlan
        let saved = plan.totalRawRemainingSeconds - plan.totalEffectiveRemainingSeconds
        guard saved >= 60 else { return nil }
        return "Saves \(CatchUpPlanner.formatDuration(saved)) with show speeds"
    }

    public var canUseDailyGoalForCatchUp: Bool {
        dailyListeningGoalMinutes > 0
    }

    public var canQueueTodayCatchUpPlan: Bool {
        !(catchUpPlan.days.first?.episodeIDs.isEmpty ?? true)
    }

    public var catchUpExportText: String {
        CatchUpPlanner.exportText(
            for: catchUpPlan,
            selectedShowName: catchUpSelectedShowName,
            startDate: currentDate(),
            calendar: statisticsCalendar
        )
    }

    public func catchUpDayTitle(for day: CatchUpDayPlan) -> String {
        CatchUpPlanner.dayTitle(for: day, startDate: currentDate(), calendar: statisticsCalendar)
    }

    public func presentCatchUpPlanner() {
        catchUpPlannerErrorText = nil
        catchUpPlannerStatusText = nil
        if let selected = catchUpPlannerSelectedShowKey,
           !catchUpPlan.shows.contains(where: { $0.showKey == selected }) {
            catchUpPlannerSelectedShowKey = nil
        }
        isCatchUpPlannerPresented = true
    }

    public func closeCatchUpPlanner() {
        isCatchUpPlannerPresented = false
    }

    public func setCatchUpScope(_ scope: CatchUpScope) {
        guard catchUpPlannerPreferences.scope != scope else { return }
        catchUpPlannerPreferences.scope = scope
        libraryStore?.saveCatchUpPlannerPreferences(catchUpPlannerPreferences)
        if let selected = catchUpPlannerSelectedShowKey,
           !catchUpPlan.shows.contains(where: { $0.showKey == selected }) {
            catchUpPlannerSelectedShowKey = nil
        }
        catchUpPlannerErrorText = nil
        catchUpPlannerStatusText = "Showing \(scope.title)"
        touch()
    }

    public func setCatchUpPriority(_ priority: CatchUpPriority) {
        guard catchUpPlannerPreferences.priority != priority else { return }
        catchUpPlannerPreferences.priority = priority
        libraryStore?.saveCatchUpPlannerPreferences(catchUpPlannerPreferences)
        catchUpPlannerErrorText = nil
        catchUpPlannerStatusText = "Ordered by \(priority.title)"
        touch()
    }

    public func setCatchUpUsePlaybackSpeeds(_ enabled: Bool) {
        guard catchUpPlannerPreferences.usePlaybackSpeeds != enabled else { return }
        catchUpPlannerPreferences.usePlaybackSpeeds = enabled
        libraryStore?.saveCatchUpPlannerPreferences(catchUpPlannerPreferences)
        catchUpPlannerErrorText = nil
        catchUpPlannerStatusText = enabled ? "Using playback speeds" : "Using original episode speeds"
        touch()
    }

    @discardableResult
    public func setCatchUpDailyMinutes(_ minutes: Int) -> Bool {
        guard minutes >= CatchUpPlanner.minimumDailyMinutes,
              minutes <= CatchUpPlanner.maximumDailyMinutes else {
            return failCatchUpPlanner(.invalidDailyMinutes)
        }
        catchUpPlannerPreferences.dailyMinutes = minutes
        libraryStore?.saveCatchUpPlannerPreferences(catchUpPlannerPreferences)
        catchUpPlannerErrorText = nil
        catchUpPlannerStatusText = "Daily pace set to \(minutes) min"
        touch()
        return true
    }

    @discardableResult
    public func applyCatchUpDailyMinutesText(_ text: String) -> Bool {
        guard let minutes = CatchUpPlanner.parseDailyMinutes(text) else {
            return failCatchUpPlanner(.invalidDailyMinutes)
        }
        return setCatchUpDailyMinutes(minutes)
    }

    @discardableResult
    public func useDailyGoalForCatchUp() -> Bool {
        guard dailyListeningGoalMinutes > 0 else {
            return failCatchUpPlanner(.noDailyGoalSet)
        }
        let clamped = CatchUpPlanner.clampedDailyMinutes(dailyListeningGoalMinutes)
        catchUpPlannerPreferences.dailyMinutes = clamped
        libraryStore?.saveCatchUpPlannerPreferences(catchUpPlannerPreferences)
        catchUpPlannerErrorText = nil
        catchUpPlannerStatusText = "Matched daily listening goal (\(clamped) min/day)"
        touch()
        return true
    }

    public func selectCatchUpShow(_ showKey: String?) {
        catchUpPlannerSelectedShowKey = showKey
        catchUpPlannerErrorText = nil
        if let key = showKey, let name = catchUpPlan.shows.first(where: { $0.showKey == key })?.showName {
            catchUpPlannerStatusText = "Focused on \(name)"
        } else {
            catchUpPlannerStatusText = "Showing all shows"
        }
        touch()
    }

    @discardableResult
    public func queueTodayCatchUpPlan() -> Int {
        guard let firstDay = catchUpPlan.days.first, !firstDay.episodeIDs.isEmpty else {
            _ = failCatchUpPlanner(.nothingToQueue)
            return 0
        }
        var added = 0
        for id in firstDay.episodeIDs {
            if enqueueFromLibrary(trackID: id) {
                added += 1
            }
        }
        guard added > 0 else {
            _ = failCatchUpPlanner(.nothingToQueue)
            return 0
        }
        let word = added == 1 ? "episode" : "episodes"
        catchUpPlannerErrorText = nil
        catchUpPlannerStatusText = "Added \(added) \(word) from Day 1 to Up Next"
        touch()
        return added
    }

    @discardableResult
    public func playCatchUpEpisode(trackID: UUID) -> Bool {
        let played = playFromLibrary(trackID: trackID)
        if played {
            catchUpPlannerErrorText = nil
            catchUpPlannerStatusText = "Started playing episode"
        }
        touch()
        return played
    }

    @discardableResult
    public func playFirstCatchUpEpisode() -> Bool {
        guard let firstID = catchUpPlan.episodes.first?.trackID else {
            return failCatchUpPlanner(.nothingToQueue)
        }
        return playCatchUpEpisode(trackID: firstID)
    }

    @discardableResult
    public func copyCatchUpPlan(to pasteboard: NSPasteboard = .general) -> Bool {
        let text = catchUpExportText
        guard !text.isEmpty else {
            catchUpPlannerStatusText = nil
            return failCatchUpPlanner(.nothingToCopy)
        }
        pasteboard.clearContents()
        let copied = pasteboard.setString(text, forType: .string)
        catchUpPlannerErrorText = copied ? nil : "Could not copy the catch-up plan"
        catchUpPlannerStatusText = copied ? "Copied catch-up plan" : nil
        touch()
        return copied
    }

    private func failCatchUpPlanner(_ error: CatchUpPlannerError) -> Bool {
        catchUpPlannerErrorText = error.message
        touch()
        return false
    }
}
