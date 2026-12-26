import AppKit
import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    var sessionMixTrackInputs: [SessionMixTrackInput] {
        let priorityByShow = Dictionary(
            showPriorities.rules.map { ($0.showKey, $0.tier) },
            uniquingKeysWith: { lhs, _ in lhs }
        )
        return library.map { track in
            let showKey = ShowIdentity.key(for: track) ?? "__ungrouped__"
            let showName = ShowIdentity.name(for: track) ?? "Single Episodes"
            return SessionMixTrackInput(
                trackID: track.id,
                title: displayTitle(for: track),
                showKey: showKey,
                showName: showName,
                duration: track.duration,
                playbackRate: Double(playbackRateWhenPlayed(track).value),
                status: listeningStatus(for: track.id),
                priorityTier: priorityByShow[showKey] ?? .normal,
                isHidden: isTrackHidden(track.id),
                isFailed: isFailedTrack(track.id)
            )
        }
    }

    public var activeSessionMixTemplate: SessionMixTemplate {
        sessionMixPreferences.activeTemplate
    }

    public var sessionMixButtonTitle: String {
        "Session Mix"
    }

    public var sessionMixSummaryText: String {
        ListeningSessionMixGenerator.summaryText(plan: sessionMixPlan)
    }

    public var canPlayOrQueueSessionMix: Bool {
        !sessionMixPlan.items.isEmpty
    }

    public var hasSessionMixOverrides: Bool {
        !sessionMixLockedTrackIDs.isEmpty || !sessionMixExcludedTrackIDs.isEmpty
    }

    public func presentSessionMix() {
        sessionMixErrorText = nil
        sessionMixStatusText = nil
        regenerateSessionMix()
        isSessionMixPresented = true
        touch()
    }

    public func closeSessionMix() {
        isSessionMixPresented = false
    }

    @discardableResult
    public func regenerateSessionMix() -> SessionMixPlan {
        let plan = ListeningSessionMixGenerator.generate(
            inputs: sessionMixTrackInputs,
            template: activeSessionMixTemplate,
            lockedTrackIDs: sessionMixLockedTrackIDs,
            excludedTrackIDs: sessionMixExcludedTrackIDs
        )
        sessionMixPlan = plan
        touch()
        return plan
    }

    public func selectSessionMixTemplate(id: UUID) {
        guard sessionMixPreferences.templates.contains(where: { $0.id == id }) else {
            sessionMixStatusText = nil
            sessionMixErrorText = "Session template not found"
            touch()
            return
        }
        sessionMixPreferences.selectedTemplateID = id
        persistSessionMixPreferences()
        sessionMixErrorText = nil
        sessionMixStatusText = "Switched to \(activeSessionMixTemplate.name)"
        regenerateSessionMix()
    }

    @discardableResult
    public func createSessionMixTemplate(
        named name: String,
        targetMinutes: Int = 35,
        maxEpisodesPerShow: Int = 1,
        pace: SessionMixPace = .balanced,
        inProgressFirst: Bool = true,
        boostPriorityShows: Bool = true,
        usePlaybackSpeed: Bool = true,
        allowOverageMinutes: Int = 5
    ) -> SessionMixTemplate? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            sessionMixStatusText = nil
            sessionMixErrorText = "Template name cannot be empty"
            touch()
            return nil
        }
        let template = SessionMixTemplate(
            name: trimmed,
            targetMinutes: targetMinutes,
            maxEpisodesPerShow: maxEpisodesPerShow,
            pace: pace,
            inProgressFirst: inProgressFirst,
            boostPriorityShows: boostPriorityShows,
            usePlaybackSpeed: usePlaybackSpeed,
            allowOverageMinutes: allowOverageMinutes
        )
        sessionMixPreferences = ListeningSessionMixGenerator.upsertTemplate(template, in: sessionMixPreferences)
        persistSessionMixPreferences()
        sessionMixErrorText = nil
        sessionMixStatusText = "Created session template \(template.name)"
        regenerateSessionMix()
        return template
    }

    public func updateActiveSessionMixTemplate(_ mutate: (inout SessionMixTemplate) -> Void) {
        var template = activeSessionMixTemplate
        mutate(&template)
        template.targetMinutes = ListeningSessionMixGenerator.clampedTargetMinutes(template.targetMinutes)
        template.maxEpisodesPerShow = ListeningSessionMixGenerator.clampedMaxPerShow(template.maxEpisodesPerShow)
        template.allowOverageMinutes = ListeningSessionMixGenerator.clampedOverageMinutes(template.allowOverageMinutes)
        sessionMixPreferences = ListeningSessionMixGenerator.upsertTemplate(template, in: sessionMixPreferences)
        persistSessionMixPreferences()
        sessionMixErrorText = nil
        regenerateSessionMix()
    }

    @discardableResult
    public func deleteSessionMixTemplate(id: UUID) -> Bool {
        guard sessionMixPreferences.templates.count > 1 else {
            sessionMixStatusText = nil
            sessionMixErrorText = "At least one session template must remain"
            touch()
            return false
        }
        guard sessionMixPreferences.templates.contains(where: { $0.id == id }) else {
            sessionMixStatusText = nil
            sessionMixErrorText = "Session template not found"
            touch()
            return false
        }
        sessionMixPreferences = ListeningSessionMixGenerator.deleteTemplate(id: id, in: sessionMixPreferences)
        persistSessionMixPreferences()
        sessionMixErrorText = nil
        sessionMixStatusText = "Deleted session template"
        regenerateSessionMix()
        return true
    }

    public func toggleSessionMixLock(trackID: UUID) {
        if let index = sessionMixLockedTrackIDs.firstIndex(of: trackID) {
            sessionMixLockedTrackIDs.remove(at: index)
        } else {
            sessionMixExcludedTrackIDs.removeAll { $0 == trackID }
            sessionMixLockedTrackIDs.append(trackID)
        }
        sessionMixErrorText = nil
        regenerateSessionMix()
    }

    public func excludeFromSessionMix(trackID: UUID) {
        sessionMixLockedTrackIDs.removeAll { $0 == trackID }
        if !sessionMixExcludedTrackIDs.contains(trackID) {
            sessionMixExcludedTrackIDs.append(trackID)
        }
        sessionMixErrorText = nil
        sessionMixStatusText = "Swapped episode out of session mix"
        regenerateSessionMix()
    }

    public func resetSessionMixOverrides() {
        sessionMixLockedTrackIDs = []
        sessionMixExcludedTrackIDs = []
        sessionMixErrorText = nil
        sessionMixStatusText = "Reset locked and excluded episodes"
        regenerateSessionMix()
    }

    @discardableResult
    public func playSessionMix() -> Bool {
        let tracks = sessionMixTracksInOrder()
        guard let first = tracks.first else {
            sessionMixStatusText = nil
            sessionMixErrorText = "No episodes in the session mix to play"
            touch()
            return false
        }
        guard playFromLibrary(trackID: first.id) else {
            sessionMixStatusText = nil
            sessionMixErrorText = "Could not start session mix playback"
            touch()
            return false
        }
        var queued = 0
        for track in tracks.dropFirst().reversed() {
            if controller.playNext(track) || queue.contains(where: { $0.id == track.id }) {
                queued += 1
            }
        }
        sessionMixErrorText = nil
        sessionMixStatusText = "Playing \(displayTitle(for: first)) with \(queued) more in session mix"
        touch()
        return true
    }

    @discardableResult
    public func replaceUpNextWithSessionMix() -> Int {
        let tracks = sessionMixTracksInOrder()
        guard !tracks.isEmpty else {
            sessionMixStatusText = nil
            sessionMixErrorText = "No episodes in the session mix to queue"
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
        sessionMixErrorText = nil
        let word = added == 1 ? "episode" : "episodes"
        sessionMixStatusText = "Replaced Up Next with \(added) session \(word), removed \(removed)"
        touch()
        return added
    }

    @discardableResult
    public func saveSessionMixAsPlaylist(named customName: String? = nil) -> UUID? {
        let tracks = sessionMixTracksInOrder()
        guard !tracks.isEmpty else {
            sessionMixStatusText = nil
            sessionMixErrorText = "No episodes in the session mix to save"
            touch()
            return nil
        }
        let baseName = customName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetName = (baseName?.isEmpty == false ? baseName! : activeSessionMixTemplate.name)
        guard let playlistID = createUserPlaylist(named: targetName, adding: tracks.first?.id) else {
            sessionMixStatusText = nil
            sessionMixErrorText = "Playlist name \"\(targetName)\" is invalid or already exists"
            touch()
            return nil
        }
        for track in tracks.dropFirst() {
            _ = addTrack(track.id, toUserPlaylist: playlistID)
        }
        sessionMixErrorText = nil
        sessionMixStatusText = "Saved session mix as playlist \"\(targetName)\""
        touch()
        return playlistID
    }

    @discardableResult
    public func copySessionMixMarkdown() -> String {
        let markdown = ListeningSessionMixGenerator.exportMarkdown(
            plan: sessionMixPlan,
            template: activeSessionMixTemplate
        )
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown, forType: .string)
        sessionMixErrorText = nil
        sessionMixStatusText = "Copied session mix plan to clipboard"
        touch()
        return markdown
    }

    private func sessionMixTracksInOrder() -> [AudioTrack] {
        let byID = Dictionary(uniqueKeysWithValues: library.map { ($0.id, $0) })
        return sessionMixPlan.items.compactMap { byID[$0.trackID] }
    }

    func persistSessionMixPreferences() {
        guard libraryStore?.corruptionBackupURL == nil else { return }
        libraryStore?.saveSessionMixPreferences(sessionMixPreferences)
    }
}
