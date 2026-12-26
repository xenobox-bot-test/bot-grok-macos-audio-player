import AppKit
import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var guestDirectoryButtonTitle: String {
        let count = guestDirectoryPreferences.profiles.count
        return count == 0 ? "Guests" : "Guests (\(count))"
    }

    var guestDirectoryInputs: [GuestDirectoryInputItem] {
        let notesByTrack = Dictionary(
            episodeNotes.map { ($0.trackID, $0.text) },
            uniquingKeysWith: { _, latest in latest }
        )
        return library.map { track in
            GuestDirectoryInputItem(
                trackID: track.id,
                title: displayTitle(for: track),
                showKey: ShowIdentity.key(for: track) ?? "__ungrouped__",
                showName: ShowIdentity.name(for: track) ?? "Single Episodes",
                duration: track.duration,
                isPlayed: listeningStatus(for: track.id) == .played,
                isHidden: isTrackHidden(track.id),
                noteText: notesByTrack[track.id]
            )
        }
    }

    public var visibleGuestSummaries: [GuestProfileSummary] {
        GuestDirectoryAnalyzer.summaries(
            profiles: guestDirectoryPreferences.profiles,
            items: guestDirectoryInputs,
            searchText: guestDirectorySearchText,
            favoritesOnly: guestDirectoryPreferences.favoritesOnly,
            roleFilter: guestDirectoryPreferences.roleFilter,
            sortOrder: guestDirectoryPreferences.sortOrder
        )
    }

    public func presentGuestDirectory() {
        guestDirectoryErrorText = nil
        guestDirectoryStatusText = nil
        refreshGuestDirectorySuggestions()
        isGuestDirectoryPresented = true
        touch()
    }

    public func closeGuestDirectory() {
        isGuestDirectoryPresented = false
    }

    public func refreshGuestDirectorySuggestions() {
        guestDirectorySuggestions = GuestDirectoryAnalyzer.detectSuggestions(
            from: guestDirectoryInputs,
            existingProfiles: guestDirectoryPreferences.profiles
        )
        touch()
    }

    @discardableResult
    public func createGuestProfile(name: String, bio: String? = nil, now: Date = Date()) -> GuestProfile? {
        switch GuestDirectoryAnalyzer.createProfile(
            name: name,
            bio: bio,
            existing: guestDirectoryPreferences.profiles,
            now: now
        ) {
        case .failure(let error):
            guestDirectoryStatusText = nil
            guestDirectoryErrorText = error.localizedDescription
            touch()
            return nil
        case .success(let profile):
            guestDirectoryPreferences.profiles.append(profile)
            persistGuestDirectoryPreferences()
            refreshGuestDirectorySuggestions()
            guestDirectoryErrorText = nil
            guestDirectoryStatusText = "Added \(profile.name) to guest directory."
            touch()
            return profile
        }
    }

    @discardableResult
    public func updateGuestProfile(id: UUID, name: String, bio: String?, now: Date = Date()) -> Bool {
        switch GuestDirectoryAnalyzer.updateProfile(
            id: id,
            name: name,
            bio: bio,
            profiles: guestDirectoryPreferences.profiles,
            now: now
        ) {
        case .failure(let error):
            guestDirectoryStatusText = nil
            guestDirectoryErrorText = error.localizedDescription
            touch()
            return false
        case .success(let updated):
            guestDirectoryPreferences.profiles = updated
            persistGuestDirectoryPreferences()
            guestDirectoryErrorText = nil
            guestDirectoryStatusText = "Updated profile details."
            touch()
            return true
        }
    }

    public func toggleGuestProfileFavorite(id: UUID) {
        guard let index = guestDirectoryPreferences.profiles.firstIndex(where: { $0.id == id }) else { return }
        guestDirectoryPreferences.profiles[index].isFavorite.toggle()
        persistGuestDirectoryPreferences()
        touch()
    }

    public func deleteGuestProfile(id: UUID) {
        let before = guestDirectoryPreferences.profiles.count
        guestDirectoryPreferences.profiles.removeAll { $0.id == id }
        guard guestDirectoryPreferences.profiles.count != before else { return }
        persistGuestDirectoryPreferences()
        refreshGuestDirectorySuggestions()
        guestDirectoryErrorText = nil
        guestDirectoryStatusText = "Removed person from guest directory."
        touch()
    }

    @discardableResult
    public func addGuestAppearance(
        profileID: UUID,
        trackID: UUID,
        role: GuestRole = .guest,
        topicNote: String? = nil,
        now: Date = Date()
    ) -> Bool {
        switch GuestDirectoryAnalyzer.addAppearance(
            profileID: profileID,
            trackID: trackID,
            role: role,
            topicNote: topicNote,
            profiles: guestDirectoryPreferences.profiles,
            now: now
        ) {
        case .failure(let error):
            guestDirectoryStatusText = nil
            guestDirectoryErrorText = error.localizedDescription
            touch()
            return false
        case .success(let updated):
            guestDirectoryPreferences.profiles = updated
            persistGuestDirectoryPreferences()
            guestDirectoryErrorText = nil
            guestDirectoryStatusText = "Linked episode appearance."
            touch()
            return true
        }
    }

    @discardableResult
    public func removeGuestAppearance(profileID: UUID, trackID: UUID, now: Date = Date()) -> Bool {
        switch GuestDirectoryAnalyzer.removeAppearance(
            profileID: profileID,
            trackID: trackID,
            profiles: guestDirectoryPreferences.profiles,
            now: now
        ) {
        case .failure(let error):
            guestDirectoryStatusText = nil
            guestDirectoryErrorText = error.localizedDescription
            touch()
            return false
        case .success(let updated):
            guestDirectoryPreferences.profiles = updated
            persistGuestDirectoryPreferences()
            guestDirectoryErrorText = nil
            guestDirectoryStatusText = "Unlinked episode appearance."
            touch()
            return true
        }
    }

    @discardableResult
    public func mergeGuestProfiles(sourceID: UUID, into targetID: UUID, now: Date = Date()) -> Bool {
        switch GuestDirectoryAnalyzer.mergeProfiles(
            sourceID: sourceID,
            into: targetID,
            profiles: guestDirectoryPreferences.profiles,
            now: now
        ) {
        case .failure(let error):
            guestDirectoryStatusText = nil
            guestDirectoryErrorText = error.localizedDescription
            touch()
            return false
        case .success(let updated):
            guestDirectoryPreferences.profiles = updated
            persistGuestDirectoryPreferences()
            refreshGuestDirectorySuggestions()
            guestDirectoryErrorText = nil
            guestDirectoryStatusText = "Merged duplicate profiles."
            touch()
            return true
        }
    }

    @discardableResult
    public func acceptGuestSuggestion(_ suggestion: GuestAutoSuggestion, now: Date = Date()) -> GuestProfile? {
        guard let created = createGuestProfile(name: suggestion.personName, bio: nil, now: now) else {
            return nil
        }
        for trackID in suggestion.trackIDs {
            _ = addGuestAppearance(profileID: created.id, trackID: trackID, role: suggestion.role, now: now)
        }
        guestDirectoryErrorText = nil
        guestDirectoryStatusText = "Added \(created.name) with \(suggestion.trackIDs.count) episode(s)."
        touch()
        return guestDirectoryPreferences.profiles.first(where: { $0.id == created.id })
    }

    public func setGuestDirectorySortOrder(_ order: GuestDirectorySortOrder) {
        guestDirectoryPreferences.sortOrder = order
        persistGuestDirectoryPreferences()
        touch()
    }

    public func setGuestDirectoryFavoritesOnly(_ favoritesOnly: Bool) {
        guestDirectoryPreferences.favoritesOnly = favoritesOnly
        persistGuestDirectoryPreferences()
        touch()
    }

    public func setGuestDirectoryRoleFilter(_ role: GuestRole?) {
        guestDirectoryPreferences.roleFilter = role
        persistGuestDirectoryPreferences()
        touch()
    }

    @discardableResult
    public func playNextUnplayedForGuest(profileID: UUID) -> Bool {
        guard let summary = visibleGuestSummaries.first(where: { $0.id == profileID }) ??
            GuestDirectoryAnalyzer.summaries(
                profiles: guestDirectoryPreferences.profiles,
                items: guestDirectoryInputs
            ).first(where: { $0.id == profileID }) else {
            guestDirectoryStatusText = nil
            guestDirectoryErrorText = GuestDirectoryError.profileNotFound.localizedDescription
            touch()
            return false
        }
        guard let nextTrackID = summary.unplayedTrackIDs.first else {
            guestDirectoryStatusText = nil
            guestDirectoryErrorText = GuestDirectoryError.noUnplayedEpisodes(summary.profile.name).localizedDescription
            touch()
            return false
        }
        guard playFromLibrary(trackID: nextTrackID) else {
            guestDirectoryStatusText = nil
            guestDirectoryErrorText = "Could not start playback for \(summary.profile.name)."
            touch()
            return false
        }
        guestDirectoryErrorText = nil
        guestDirectoryStatusText = "Playing next unplayed episode featuring \(summary.profile.name)."
        touch()
        return true
    }

    @discardableResult
    public func queueAppearancesForGuest(profileID: UUID, unplayedOnly: Bool = true) -> Int {
        guard let summary = GuestDirectoryAnalyzer.summaries(
            profiles: guestDirectoryPreferences.profiles,
            items: guestDirectoryInputs
        ).first(where: { $0.id == profileID }) else {
            guestDirectoryStatusText = nil
            guestDirectoryErrorText = GuestDirectoryError.profileNotFound.localizedDescription
            touch()
            return 0
        }
        let targetIDs = unplayedOnly ? summary.unplayedTrackIDs : summary.allTrackIDs
        guard !targetIDs.isEmpty else {
            guestDirectoryStatusText = nil
            guestDirectoryErrorText = GuestDirectoryError.noAppearancesToQueue(summary.profile.name).localizedDescription
            touch()
            return 0
        }
        var queued = 0
        for trackID in targetIDs {
            if enqueueFromLibrary(trackID: trackID) {
                queued += 1
            }
        }
        guestDirectoryErrorText = nil
        guestDirectoryStatusText = "Queued \(queued) episode(s) featuring \(summary.profile.name)."
        touch()
        return queued
    }

    @discardableResult
    public func copyGuestDirectoryMarkdown() -> String {
        let titleMap = Dictionary(uniqueKeysWithValues: library.map { ($0.id, displayTitle(for: $0)) })
        let markdown = GuestDirectoryAnalyzer.exportMarkdown(
            summaries: visibleGuestSummaries,
            trackTitles: titleMap
        )
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown, forType: .string)
        guestDirectoryErrorText = nil
        guestDirectoryStatusText = "Copied guest directory Markdown to clipboard."
        touch()
        return markdown
    }

    func persistGuestDirectoryPreferences() {
        guard libraryStore?.corruptionBackupURL == nil else { return }
        libraryStore?.saveGuestDirectoryPreferences(guestDirectoryPreferences)
    }
}
