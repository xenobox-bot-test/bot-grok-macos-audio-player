import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var commandPaletteButtonTitle: String {
        let pinned = commandPalettePreferences.pinnedEntryIDs.count
        return pinned == 0 ? "Commands" : "Commands (\(pinned))"
    }

    public var commandPaletteMomentEntries: [CommandPaletteEntry] {
        let tracks = library + controller.queue
        return CommandPaletteEngine.momentEntries(
            bookmarks: bookmarkStore.bookmarks,
            chapters: allKnownChapters,
            researchNotes: episodeResearchPreferences.items,
            tracks: tracks
        )
    }

    public var allCommandPaletteEntries: [CommandPaletteEntry] {
        var entries = CommandPaletteEngine.builtInEntries
        if commandPalettePreferences.includeLibraryTracks {
            entries.append(contentsOf: CommandPaletteEngine.trackEntries(from: library))
        }
        if commandPalettePreferences.includeMoments {
            entries.append(contentsOf: commandPaletteMomentEntries)
        }
        return entries
    }

    public var visibleCommandPaletteMatches: [CommandPaletteScoredMatch] {
        CommandPaletteEngine.search(
            query: commandPaletteQuery,
            builtInEntries: CommandPaletteEngine.builtInEntries,
            trackEntries: CommandPaletteEngine.trackEntries(from: library),
            momentEntries: commandPaletteMomentEntries,
            preferences: commandPalettePreferences
        )
    }

    public var pinnedCommandPaletteMatches: [CommandPaletteScoredMatch] {
        var pinnedPrefs = commandPalettePreferences
        pinnedPrefs.showPinnedOnly = true
        pinnedPrefs.selectedCategory = nil
        return CommandPaletteEngine.search(
            query: "",
            builtInEntries: CommandPaletteEngine.builtInEntries,
            trackEntries: CommandPaletteEngine.trackEntries(from: library),
            momentEntries: commandPaletteMomentEntries,
            preferences: pinnedPrefs
        )
    }

    public var selectedCommandPaletteMatch: CommandPaletteScoredMatch? {
        let matches = visibleCommandPaletteMatches
        guard let resolvedID = CommandPaletteSelectionNavigator.reconciledSelectionID(
            currentID: selectedCommandPaletteEntryID,
            in: matches
        ) else {
            return nil
        }
        return matches.first(where: { $0.id == resolvedID })
    }

    public var selectedCommandPalettePreviewContext: CommandPalettePreviewContext? {
        guard let match = selectedCommandPaletteMatch else { return nil }
        let tracks = library + controller.queue
        return CommandPaletteEngine.previewContext(
            for: match.entry,
            tracks: tracks,
            bookmarks: bookmarkStore.bookmarks,
            chapters: allKnownChapters,
            researchNotes: episodeResearchPreferences.items,
            preferences: commandPalettePreferences
        )
    }

    public var selectedCommandPaletteAuditionWindow: CommandPaletteAuditionWindow? {
        guard let match = selectedCommandPaletteMatch else { return nil }
        let tracks = library + controller.queue
        return CommandPaletteEngine.auditionWindow(for: match.entry, tracks: tracks)
    }

    public var canQueueSelectedCommandPaletteEntryNext: Bool {
        guard let match = selectedCommandPaletteMatch,
              let trackID = CommandPaletteEngine.resolvableTrackID(for: match.entry) else {
            return false
        }
        return canPlayNext(trackID: trackID)
    }

    @discardableResult
    public func auditionSelectedCommandPaletteEntry(
        leadInSeconds: Double = 15,
        tailSeconds: Double = 15
    ) -> Bool {
        commandPaletteErrorText = nil
        guard let match = selectedCommandPaletteMatch else {
            commandPaletteErrorText = CommandPaletteError.entryNotFound.localizedDescription
            touch()
            return false
        }
        let tracks = library + controller.queue
        guard let window = CommandPaletteEngine.auditionWindow(
            for: match.entry,
            tracks: tracks,
            leadInSeconds: leadInSeconds,
            tailSeconds: tailSeconds
        ) else {
            commandPaletteStatusText = nil
            commandPaletteErrorText = "Cannot audition \(match.entry.title)."
            touch()
            return false
        }

        let capturedReturnPoint: CommandPaletteAuditionReturnPoint?
        if let existing = commandPaletteAuditionReturnPoint {
            capturedReturnPoint = existing
        } else if let priorTrack = currentTrack {
            capturedReturnPoint = CommandPaletteAuditionReturnPoint(
                trackID: priorTrack.id,
                positionSeconds: currentTime,
                wasPlaying: isPlaying
            )
        } else {
            capturedReturnPoint = nil
        }

        if currentTrack?.id != window.trackID {
            guard playFromLibrary(trackID: window.trackID), currentTrack?.id == window.trackID else {
                commandPaletteStatusText = nil
                commandPaletteErrorText = "Could not load track for \(match.entry.title)."
                touch()
                return false
            }
        }

        guard seek(to: window.startSeconds) else {
            commandPaletteStatusText = nil
            commandPaletteErrorText = "Could not seek to audition start for \(match.entry.title)."
            touch()
            return false
        }

        if !isPlaying {
            togglePlayPause()
        }

        commandPaletteAuditionReturnPoint = capturedReturnPoint
        activeCommandPaletteAuditionWindow = window
        commandPaletteStatusText = "Auditioning \(match.entry.title) (\(window.formattedRange))"
        touch()
        return true
    }

    @discardableResult
    public func restoreCommandPaletteAuditionReturnPoint() -> Bool {
        commandPaletteErrorText = nil
        guard let returnPoint = commandPaletteAuditionReturnPoint else {
            return false
        }
        if currentTrack?.id != returnPoint.trackID {
            let trackExists = library.contains(where: { $0.id == returnPoint.trackID })
                || controller.queue.contains(where: { $0.id == returnPoint.trackID })
            guard trackExists else {
                commandPaletteAuditionReturnPoint = nil
                activeCommandPaletteAuditionWindow = nil
                commandPaletteStatusText = nil
                commandPaletteErrorText = "Prior playback track is no longer available."
                touch()
                return false
            }
            guard playFromLibrary(trackID: returnPoint.trackID), currentTrack?.id == returnPoint.trackID else {
                commandPaletteStatusText = nil
                commandPaletteErrorText = "Could not restore prior playback track."
                touch()
                return false
            }
        }
        guard seek(to: returnPoint.positionSeconds) else {
            commandPaletteStatusText = nil
            commandPaletteErrorText = "Could not restore prior playback position."
            touch()
            return false
        }
        if isPlaying != returnPoint.wasPlaying {
            togglePlayPause()
        }
        commandPaletteAuditionReturnPoint = nil
        activeCommandPaletteAuditionWindow = nil
        commandPaletteStatusText = "Returned to \(returnPoint.formattedPosition)"
        touch()
        return true
    }

    public func keepListeningAtCommandPaletteAuditionPosition() {
        commandPaletteAuditionReturnPoint = nil
        activeCommandPaletteAuditionWindow = nil
        commandPaletteStatusText = "Staying at current playback position"
        touch()
    }

    public func setCommandPaletteAuditionEndBehavior(_ behavior: CommandPaletteAuditionEndBehavior) {
        commandPalettePreferences.auditionEndBehavior = behavior
        persistCommandPalettePreferences()
        touch()
    }

    @discardableResult
    public func evaluateCommandPaletteAuditionBoundary(
        currentTime overrideTime: Double? = nil
    ) -> CommandPaletteAuditionBoundaryAction {
        let evaluatedTime = overrideTime ?? currentTime
        let action = CommandPaletteEngine.auditionBoundaryAction(
            currentTrackID: currentTrack?.id,
            currentTime: evaluatedTime,
            activeWindow: activeCommandPaletteAuditionWindow,
            returnPoint: commandPaletteAuditionReturnPoint,
            behavior: commandPalettePreferences.auditionEndBehavior
        )
        switch action {
        case .none:
            return .none
        case .pauseAtEnd(let endSeconds):
            if isPlaying {
                togglePlayPause()
            }
            _ = seek(to: endSeconds)
            activeCommandPaletteAuditionWindow = nil
            commandPaletteStatusText = "Paused at end of audition (\(CommandPaletteEngine.formatTimestamp(endSeconds)))"
            touch()
            return action
        case .returnToPrior:
            _ = restoreCommandPaletteAuditionReturnPoint()
            return action
        case .clearAuditionKeepPlaying:
            keepListeningAtCommandPaletteAuditionPosition()
            return action
        }
    }

    @discardableResult
    public func toggleSelectedCommandPaletteAudition(
        leadInSeconds: Double = 15,
        tailSeconds: Double = 15
    ) -> Bool {
        if let match = selectedCommandPaletteMatch,
           let activeWindow = activeCommandPaletteAuditionWindow {
            let tracks = library + controller.queue
            let candidateWindow = CommandPaletteEngine.auditionWindow(
                for: match.entry,
                tracks: tracks,
                leadInSeconds: leadInSeconds,
                tailSeconds: tailSeconds
            )
            if candidateWindow == activeWindow {
                if commandPaletteAuditionReturnPoint != nil {
                    return restoreCommandPaletteAuditionReturnPoint()
                }
                if isPlaying {
                    togglePlayPause()
                }
                activeCommandPaletteAuditionWindow = nil
                commandPaletteStatusText = "Stopped audition"
                touch()
                return true
            }
        }
        return auditionSelectedCommandPaletteEntry(
            leadInSeconds: leadInSeconds,
            tailSeconds: tailSeconds
        )
    }

    public func handleCommandPaletteEscape() {
        if commandPaletteAuditionReturnPoint != nil {
            _ = restoreCommandPaletteAuditionReturnPoint()
        } else {
            closeCommandPalette()
            touch()
        }
    }

    @discardableResult
    public func queueSelectedCommandPaletteEntryNext() -> Bool {
        commandPaletteErrorText = nil
        guard let match = selectedCommandPaletteMatch,
              let trackID = CommandPaletteEngine.resolvableTrackID(for: match.entry) else {
            commandPaletteErrorText = CommandPaletteError.entryNotFound.localizedDescription
            touch()
            return false
        }
        guard let track = library.first(where: { $0.id == trackID }) ?? controller.queue.first(where: { $0.id == trackID }) else {
            commandPaletteStatusText = nil
            commandPaletteErrorText = "Episode for \(match.entry.title) is no longer in the library."
            touch()
            return false
        }
        guard canPlayNext(trackID: trackID) else {
            commandPaletteStatusText = "\(displayTitle(for: track)) is already playing or up next"
            touch()
            return false
        }
        let queued = playNextFromLibrary(trackID: trackID)
        if queued {
            commandPaletteStatusText = "Queued \(displayTitle(for: track)) to play next"
        } else {
            commandPaletteStatusText = nil
            commandPaletteErrorText = "Could not queue \(displayTitle(for: track)) next."
        }
        touch()
        return queued
    }

    public func reconcileCommandPaletteSelection() {
        selectedCommandPaletteEntryID = CommandPaletteSelectionNavigator.reconciledSelectionID(
            currentID: selectedCommandPaletteEntryID,
            in: visibleCommandPaletteMatches
        )
    }

    public func selectCommandPaletteEntry(id: String) {
        guard visibleCommandPaletteMatches.contains(where: { $0.id == id }) else { return }
        selectedCommandPaletteEntryID = id
        touch()
    }

    public func moveCommandPaletteSelection(delta: Int) {
        selectedCommandPaletteEntryID = CommandPaletteSelectionNavigator.movedSelectionID(
            currentID: selectedCommandPaletteEntryID,
            delta: delta,
            in: visibleCommandPaletteMatches
        )
        touch()
    }

    @discardableResult
    public func executeSelectedCommandPaletteEntry(now: Date = Date()) -> Bool {
        guard let match = selectedCommandPaletteMatch else {
            commandPaletteErrorText = CommandPaletteError.entryNotFound.localizedDescription
            touch()
            return false
        }
        return executeCommandPaletteEntry(match.entry, now: now)
    }

    public var commandPaletteStats: CommandPaletteStats {
        CommandPaletteEngine.stats(
            for: commandPalettePreferences,
            allEntries: allCommandPaletteEntries
        )
    }

    public func presentCommandPalette() {
        commandPaletteErrorText = nil
        commandPaletteStatusText = nil
        isCommandPalettePresented = true
        reconcileCommandPaletteSelection()
        touch()
    }

    public func closeCommandPalette() {
        isCommandPalettePresented = false
    }

    @discardableResult
    public func executeCommandPaletteEntry(_ entry: CommandPaletteEntry, now: Date = Date()) -> Bool {
        commandPaletteErrorText = nil
        let didRun: Bool
        var successMessage = "Ran \(entry.title)"

        if let trackID = entry.trackID, let timestamp = entry.timestampSeconds {
            isCommandPalettePresented = false
            guard let track = library.first(where: { $0.id == trackID }) ?? controller.queue.first(where: { $0.id == trackID }) else {
                commandPaletteStatusText = nil
                commandPaletteErrorText = "Episode for \(entry.title) is no longer in the library."
                touch()
                return false
            }
            if currentTrack?.id != track.id {
                guard playFromLibrary(trackID: track.id), currentTrack?.id == track.id else {
                    commandPaletteStatusText = nil
                    commandPaletteErrorText = "Could not load \(displayTitle(for: track))."
                    touch()
                    return false
                }
            }
            let maxDuration = controller.duration > 0 ? controller.duration : track.duration
            let clampedTime = maxDuration > 0 ? min(max(0, timestamp), maxDuration) : max(0, timestamp)
            let seeked = seek(to: clampedTime)
            if seeked && !isPlaying {
                togglePlayPause()
            }
            didRun = seeked
            successMessage = "Jumped to \(entry.title) at \(CommandPaletteEngine.formatTimestamp(clampedTime))"
        } else if let trackID = entry.trackID {
            isCommandPalettePresented = false
            didRun = playFromLibrary(trackID: trackID)
        } else if let actionID = entry.actionID {
            isCommandPalettePresented = false
            didRun = performCommandPaletteAction(actionID)
        } else {
            commandPaletteErrorText = CommandPaletteError.entryNotFound.localizedDescription
            touch()
            return false
        }

        if didRun {
            if entry.trackID != nil {
                commandPaletteAuditionReturnPoint = nil
                activeCommandPaletteAuditionWindow = nil
            }
            commandPalettePreferences = CommandPaletteEngine.recordExecution(
                entryID: entry.id,
                query: commandPaletteQuery,
                in: commandPalettePreferences,
                now: now
            )
            persistCommandPalettePreferences()
            commandPaletteStatusText = successMessage
        } else {
            commandPaletteStatusText = nil
            commandPaletteErrorText = "Could not run \(entry.title)."
        }
        touch()
        return didRun
    }

    @discardableResult
    public func executeTopCommandPaletteMatch(now: Date = Date()) -> Bool {
        guard let first = visibleCommandPaletteMatches.first else {
            commandPaletteErrorText = CommandPaletteError.entryNotFound.localizedDescription
            touch()
            return false
        }
        return executeCommandPaletteEntry(first.entry, now: now)
    }

    @discardableResult
    public func togglePinCommandPaletteEntry(entryID: String) -> Bool {
        switch CommandPaletteEngine.togglePin(entryID: entryID, in: commandPalettePreferences) {
        case .failure(let error):
            commandPaletteStatusText = nil
            commandPaletteErrorText = error.localizedDescription
            touch()
            return false
        case .success(let updated):
            commandPalettePreferences = updated
            persistCommandPalettePreferences()
            commandPaletteErrorText = nil
            commandPaletteStatusText = updated.pinnedEntryIDs.contains(entryID) ? "Pinned command." : "Unpinned command."
            touch()
            return true
        }
    }

    public func setCommandPaletteCategory(_ category: CommandPaletteCategory?) {
        commandPalettePreferences.selectedCategory = category
        persistCommandPalettePreferences()
        reconcileCommandPaletteSelection()
        touch()
    }

    public func setCommandPaletteShowPinnedOnly(_ value: Bool) {
        commandPalettePreferences.showPinnedOnly = value
        persistCommandPalettePreferences()
        reconcileCommandPaletteSelection()
        touch()
    }

    public func setCommandPaletteIncludeLibraryTracks(_ value: Bool) {
        commandPalettePreferences.includeLibraryTracks = value
        persistCommandPalettePreferences()
        reconcileCommandPaletteSelection()
        touch()
    }

    public func setCommandPaletteIncludeMoments(_ value: Bool) {
        commandPalettePreferences.includeMoments = value
        persistCommandPalettePreferences()
        reconcileCommandPaletteSelection()
        touch()
    }

    public func applyRecentCommandPaletteQuery(_ query: String) {
        commandPaletteQuery = query
        reconcileCommandPaletteSelection()
        touch()
    }

    public func clearCommandPaletteHistory() {
        commandPalettePreferences = CommandPaletteEngine.clearHistory(in: commandPalettePreferences)
        persistCommandPalettePreferences()
        commandPaletteErrorText = nil
        commandPaletteStatusText = "Cleared command history."
        touch()
    }

    public func exportCommandPaletteJSON() -> String? {
        guard let data = CommandPaletteEngine.exportJSON(commandPalettePreferences) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    public func importCommandPaletteJSON(_ text: String) -> Bool {
        guard let data = text.data(using: .utf8) else {
            commandPaletteErrorText = CommandPaletteError.invalidImportData.localizedDescription
            touch()
            return false
        }
        switch CommandPaletteEngine.importJSON(data) {
        case .failure(let error):
            commandPaletteStatusText = nil
            commandPaletteErrorText = error.localizedDescription
            touch()
            return false
        case .success(let decoded):
            let validTrackIDs = Set(library.map(\.id))
            commandPalettePreferences = CommandPaletteEngine.pruningOrphanedTrackEntries(
                in: decoded,
                validTrackIDs: validTrackIDs
            )
            persistCommandPalettePreferences()
            reconcileCommandPaletteSelection()
            commandPaletteErrorText = nil
            commandPaletteStatusText = "Imported command palette preferences."
            touch()
            return true
        }
    }

    private func performCommandPaletteAction(_ actionID: CommandPaletteActionID) -> Bool {
        switch actionID {
        case .togglePlayPause:
            return togglePlayPause()
        case .skipForward:
            return skipForward()
        case .skipBackward:
            return skipBackward()
        case .openShortcuts:
            isShortcutListPresented = true
            return true
        case .openListeningCalendar:
            presentListeningCalendar()
            return true
        case .openCatchUpPlanner:
            presentCatchUpPlanner()
            return true
        case .openBingeBuilder:
            presentBingeBuilder()
            return true
        case .openAllBookmarks:
            presentAllBookmarks()
            return true
        case .openEpisodeSpeeds:
            presentEpisodeSpeedOverrides()
            return true
        case .openFollowedShows:
            presentFollowedShows()
            return true
        case .openFollowedShowInbox:
            presentFollowedShowInbox()
            return true
        case .openShowAutoplay:
            presentShowAutoplay()
            return true
        case .openShowPriority:
            presentShowPriority()
            return true
        case .openLibraryFileHealth:
            presentLibraryFileHealth()
            return true
        case .openListeningRecap:
            presentListeningRecap()
            return true
        case .openStorageUsage:
            presentStorageUsage()
            return true
        case .openRetentionPolicy:
            presentRetentionPolicy()
            return true
        case .openSessionMix:
            presentSessionMix()
            return true
        case .openShowCadence:
            presentShowCadence()
            return true
        case .openSponsorSkip:
            presentSponsorSkip()
            return true
        case .openSeriesTracker:
            presentSeriesTracker()
            return true
        case .openEpisodeDigest:
            presentEpisodeDigest()
            return true
        case .openAudioEQ:
            presentAudioEQ()
            return true
        case .openGuestDirectory:
            presentGuestDirectory()
            return true
        case .openMediaRecovery:
            presentMediaRecovery()
            return true
        case .openHighlightReelStudio:
            presentHighlightReelStudio()
            return true
        case .openOPMLCatalog:
            presentOPMLCatalog()
            return true
        case .openEpisodeResearch:
            presentEpisodeResearch()
            return true
        }
    }

    func dropCommandPaletteEntriesForTracksNoLongerPresent() {
        let validTrackIDs = Set(library.map(\.id))
        let availableTrackIDs = validTrackIDs.union(controller.queue.map(\.id))
        let pruned = CommandPaletteEngine.pruningOrphanedTrackEntries(
            in: commandPalettePreferences,
            validTrackIDs: validTrackIDs
        )
        if pruned != commandPalettePreferences {
            commandPalettePreferences = pruned
            persistCommandPalettePreferences()
        }
        if let returnPoint = commandPaletteAuditionReturnPoint,
           !availableTrackIDs.contains(returnPoint.trackID) {
            commandPaletteAuditionReturnPoint = nil
        }
        if let activeWindow = activeCommandPaletteAuditionWindow,
           !availableTrackIDs.contains(activeWindow.trackID) {
            activeCommandPaletteAuditionWindow = nil
        }
        reconcileCommandPaletteSelection()
    }

    private func persistCommandPalettePreferences() {
        guard libraryStore?.corruptionBackupURL == nil else { return }
        libraryStore?.saveCommandPalettePreferences(commandPalettePreferences)
    }
}
