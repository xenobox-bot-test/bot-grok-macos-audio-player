import Foundation
import AudioPlayerCore

public struct ListeningProfileEditorTarget: Identifiable, Equatable {
    public let id: UUID
    public let existingProfileID: UUID?

    public init(existingProfileID: UUID? = nil) {
        self.id = existingProfileID ?? UUID()
        self.existingProfileID = existingProfileID
    }
}

extension PlayerViewModel {
    func persistListeningProfiles() {
        libraryStore?.saveListeningProfiles(listeningProfiles)
    }

    public var totalListeningProfileCount: Int {
        listeningProfiles.count
    }

    public var listeningProfilesSidebarTitle: String {
        totalListeningProfileCount == 0 ? "Profiles" : "Profiles (\(totalListeningProfileCount))"
    }

    public var activeListeningProfile: ListeningProfile? {
        guard let activeID = activeListeningProfileID else { return nil }
        return listeningProfiles.first { $0.id == activeID }
    }

    public var canRevertListeningProfile: Bool {
        previousSettingsBeforeProfile != nil
    }

    public var visibleListeningProfiles: [ListeningProfile] {
        ListeningProfileLog.ordered(listeningProfiles, search: listeningProfileSearchText)
    }

    public func listeningProfile(id: UUID) -> ListeningProfile? {
        listeningProfiles.first { $0.id == id }
    }

    public var currentListeningProfileSettings: ListeningProfileSettings {
        let activeSleepMinutes: Int?
        if controller.sleepTimer.isActive, controller.sleepTimer.mode == .countdown {
            let mins = Int((controller.sleepTimer.remaining / 60.0).rounded(.up))
            activeSleepMinutes = mins >= 1 ? min(mins, ListeningProfileLog.maxSleepMinutes) : nil
        } else {
            activeSleepMinutes = nil
        }
        return ListeningProfileSettings(
            playbackRate: controller.rate.value,
            volume: volume,
            stereoBalance: stereoBalance,
            backwardSkipSeconds: backwardSkipSeconds,
            forwardSkipSeconds: forwardSkipSeconds,
            silenceSkippingEnabled: isSilenceSkippingEnabled,
            crossfadeEnabled: isCrossfadeEnabled,
            crossfadeLength: crossfadeLength,
            sleepTimerMinutes: activeSleepMinutes
        )
    }

    @discardableResult
    public func selectListeningProfiles() -> Bool {
        isListeningProfilesSelected = true
        isTimeBudgetsSelected = false
        selectedPlaylistID = nil
        selectedTrackTagKey = nil
        selectedSmartPlaylistID = nil
        podcastFeedSelection = nil
        selectedSavedLibrarySearchID = nil
        isAudioClipLibrarySelected = false
        isHiddenTracksSelected = false
        isListenLaterSelected = false
        isRenamedTracksSelected = false
        isListeningRemindersSelected = false
        isEpisodeLinksSelected = false
        touch()
        return true
    }

    public func clearListeningProfileStatus() {
        listeningProfileStatusText = nil
        listeningProfileErrorText = nil
        touch()
    }

    public func openListeningProfileEditor(existingProfileID: UUID? = nil) {
        listeningProfileErrorText = nil
        listeningProfileEditorTarget = ListeningProfileEditorTarget(existingProfileID: existingProfileID)
        touch()
    }

    @discardableResult
    public func createListeningProfile(
        name: String,
        icon: ListeningProfileIcon = .headphones,
        settings: ListeningProfileSettings,
        isPinned: Bool = false
    ) -> UUID? {
        switch ListeningProfileLog.create(
            in: listeningProfiles,
            name: name,
            icon: icon,
            settings: settings,
            isPinned: isPinned,
            now: currentDate()
        ) {
        case .success(let result):
            listeningProfiles = result.profiles
            persistListeningProfiles()
            listeningProfileErrorText = nil
            listeningProfileStatusText = "Created profile \(result.profile.name)"
            touch()
            return result.profile.id
        case .failure(let error):
            listeningProfileErrorText = error.message
            touch()
            return nil
        }
    }

    @discardableResult
    public func saveCurrentSettingsAsListeningProfile(
        name: String,
        icon: ListeningProfileIcon = .headphones,
        isPinned: Bool = false
    ) -> UUID? {
        createListeningProfile(
            name: name,
            icon: icon,
            settings: currentListeningProfileSettings,
            isPinned: isPinned
        )
    }

    @discardableResult
    public func installBuiltInListeningProfiles() -> Int {
        let templates = ListeningProfileLog.builtInTemplates(now: currentDate())
        var added = 0
        var updated = listeningProfiles
        for template in templates {
            if case .success(let result) = ListeningProfileLog.create(
                in: updated,
                name: template.name,
                icon: template.icon,
                settings: template.settings,
                isPinned: template.isPinned,
                now: currentDate()
            ) {
                updated = result.profiles
                added += 1
            }
        }
        if added > 0 {
            listeningProfiles = updated
            persistListeningProfiles()
            listeningProfileErrorText = nil
            listeningProfileStatusText = added == 1 ? "Added 1 starter profile" : "Added \(added) starter profiles"
        } else {
            listeningProfileErrorText = nil
            listeningProfileStatusText = "All starter profiles are already installed"
        }
        touch()
        return added
    }

    @discardableResult
    public func updateListeningProfile(
        id: UUID,
        name: String,
        icon: ListeningProfileIcon,
        settings: ListeningProfileSettings,
        isPinned: Bool
    ) -> Bool {
        switch ListeningProfileLog.update(
            in: listeningProfiles,
            id: id,
            name: name,
            icon: icon,
            settings: settings,
            isPinned: isPinned,
            now: currentDate()
        ) {
        case .success(let result):
            listeningProfiles = result.profiles
            persistListeningProfiles()
            listeningProfileErrorText = nil
            listeningProfileStatusText = "Updated profile \(result.profile.name)"
            touch()
            return true
        case .failure(let error):
            listeningProfileErrorText = error.message
            touch()
            return false
        }
    }

    @discardableResult
    public func duplicateListeningProfile(id: UUID) -> UUID? {
        switch ListeningProfileLog.duplicate(in: listeningProfiles, id: id, now: currentDate()) {
        case .success(let result):
            listeningProfiles = result.profiles
            persistListeningProfiles()
            listeningProfileErrorText = nil
            listeningProfileStatusText = "Duplicated as \(result.profile.name)"
            touch()
            return result.profile.id
        case .failure(let error):
            listeningProfileErrorText = error.message
            touch()
            return nil
        }
    }

    @discardableResult
    public func toggleListeningProfilePinned(id: UUID) -> Bool {
        switch ListeningProfileLog.togglePinned(in: listeningProfiles, id: id, now: currentDate()) {
        case .success(let result):
            listeningProfiles = result.profiles
            persistListeningProfiles()
            listeningProfileErrorText = nil
            listeningProfileStatusText = result.profile.isPinned
                ? "Pinned \(result.profile.name)"
                : "Unpinned \(result.profile.name)"
            touch()
            return true
        case .failure(let error):
            listeningProfileErrorText = error.message
            touch()
            return false
        }
    }

    @discardableResult
    public func deleteListeningProfile(id: UUID) -> Bool {
        let removedName = listeningProfile(id: id)?.name
        switch ListeningProfileLog.remove(from: listeningProfiles, id: id) {
        case .success(let updated):
            listeningProfiles = updated
            if activeListeningProfileID == id {
                activeListeningProfileID = nil
            }
            persistListeningProfiles()
            listeningProfileErrorText = nil
            if let removedName {
                listeningProfileStatusText = "Deleted profile \(removedName)"
            }
            touch()
            return true
        case .failure(let error):
            listeningProfileErrorText = error.message
            touch()
            return false
        }
    }

    @discardableResult
    public func applyListeningProfile(id: UUID) -> Bool {
        guard let profile = listeningProfile(id: id) else {
            listeningProfileErrorText = ListeningProfileError.profileNotFound.message
            touch()
            return false
        }
        if previousSettingsBeforeProfile == nil {
            previousSettingsBeforeProfile = currentListeningProfileSettings
        }
        applyRawListeningProfileSettings(profile.settings)
        activeListeningProfileID = profile.id
        listeningProfileErrorText = nil
        listeningProfileStatusText = "Applied profile \(profile.name)"
        touch()
        return true
    }

    @discardableResult
    public func revertToSettingsBeforeProfile() -> Bool {
        guard let previous = previousSettingsBeforeProfile else {
            listeningProfileErrorText = ListeningProfileError.noPreviousSettings.message
            touch()
            return false
        }
        applyRawListeningProfileSettings(previous)
        previousSettingsBeforeProfile = nil
        activeListeningProfileID = nil
        listeningProfileErrorText = nil
        listeningProfileStatusText = "Restored previous playback settings"
        touch()
        return true
    }

    private func applyRawListeningProfileSettings(_ settings: ListeningProfileSettings) {
        setRate(settings.playbackRate)
        setVolume(settings.volume)
        setStereoBalance(settings.stereoBalance)
        setBackwardSkipSeconds(settings.backwardSkipSeconds)
        setForwardSkipSeconds(settings.forwardSkipSeconds)
        setSilenceSkipping(enabled: settings.silenceSkippingEnabled)
        _ = setCrossfadeLength(settings.crossfadeLength)
        setCrossfade(enabled: settings.crossfadeEnabled)
        if let minutes = settings.sleepTimerMinutes {
            startSleepTimer(minutes: Double(minutes))
        } else if controller.sleepTimer.isActive {
            cancelSleepTimer()
        }
    }

    public var listeningProfilesEmptyText: String {
        if listeningProfiles.isEmpty {
            return "No listening profiles yet. Add starter profiles or capture your current playback settings."
        }
        return "No listening profiles match your search."
    }
}
