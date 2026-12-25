import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    private var presentTrackIDsForTags: Set<UUID> {
        Set(library.map(\.id) + controller.queue.map(\.id))
    }

    public var trackTagSummaries: [TrackTagSummary] {
        TrackTagLog.summaries(trackTags, present: presentTrackIDsForTags)
    }

    public var hasAnyTrackTags: Bool {
        !trackTagSummaries.isEmpty
    }

    public var selectedTrackTagName: String? {
        guard let selectedTrackTagKey else { return nil }
        return trackTagSummaries.first { $0.key == selectedTrackTagKey }?.name
    }

    public var isTrackTagSelectionActive: Bool {
        selectedTrackTagKey != nil
    }

    @discardableResult
    public func selectTrackTag(_ key: String) -> Bool {
        guard trackTagSummaries.contains(where: { $0.key == key }) else { return false }
        selectedTrackTagKey = key
        selectedPlaylistID = nil
        selectedSmartPlaylistID = nil
        podcastFeedSelection = nil
        selectedSavedLibrarySearchID = nil
        isAudioClipLibrarySelected = false
        isHiddenTracksSelected = false
        isListenLaterSelected = false
        isRenamedTracksSelected = false
        isListeningRemindersSelected = false
        isEpisodeLinksSelected = false
        isListeningProfilesSelected = false
        isTimeBudgetsSelected = false
        touch()
        return true
    }

    public func trackTags(for trackID: UUID) -> [String] {
        TrackTagLog.tags(for: trackID, in: trackTags)
    }

    public func trackTagBadgeText(for trackID: UUID) -> String? {
        TrackTagLog.badgeText(for: trackTags(for: trackID))
    }

    public func trackTagHelp(for trackID: UUID) -> String? {
        TrackTagLog.helpText(for: trackTags(for: trackID))
    }

    public func isTrackTagged(_ name: String, trackID: UUID) -> Bool {
        TrackTagLog.contains(name, trackID: trackID, in: trackTags)
    }

    public func trackTagToggleTitle(_ name: String, trackID: UUID) -> String {
        isTrackTagged(name, trackID: trackID) ? "Remove \(name)" : "Add \(name)"
    }

    public var canAddTrackTagDraft: Bool {
        guard let trackID = trackTagEditorTrackID, let name = TrackTagLog.normalizedName(trackTagDraft) else { return false }
        return !isTrackTagged(name, trackID: trackID)
    }

    public var trackTagDraftProblemText: String? {
        let trimmed = trackTagDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let name = TrackTagLog.normalizedName(trackTagDraft) else {
            return "Tag names can be up to \(TrackTagLog.maximumNameLength) characters"
        }
        if let trackID = trackTagEditorTrackID, isTrackTagged(name, trackID: trackID) {
            return "This track already has \(name)"
        }
        return nil
    }

    public var trackTagEditorTitle: String {
        guard let trackID = trackTagEditorTrackID, let track = knownTrack(forTags: trackID) else { return "Tags" }
        return "Tags for \(track.title)"
    }

    public var trackTagEditorTags: [String] {
        guard let trackID = trackTagEditorTrackID else { return [] }
        return trackTags(for: trackID)
    }

    public var trackTagEditorSuggestions: [TrackTagSummary] {
        guard let trackID = trackTagEditorTrackID else { return [] }
        return trackTagSummaries.filter { !isTrackTagged($0.name, trackID: trackID) }
    }

    public var canRemoveAllTagsFromEditedTrack: Bool {
        guard let trackID = trackTagEditorTrackID else { return false }
        return !trackTags(for: trackID).isEmpty
    }

    private func knownTrack(forTags trackID: UUID) -> AudioTrack? {
        library.first { $0.id == trackID } ?? controller.queue.first { $0.id == trackID }
    }

    @discardableResult
    public func presentTrackTagEditor(for trackID: UUID) -> Bool {
        guard knownTrack(forTags: trackID) != nil else { return false }
        trackTagEditorTrackID = trackID
        trackTagDraft = ""
        trackTagErrorText = nil
        touch()
        return true
    }

    public func dismissTrackTagEditor() {
        trackTagEditorTrackID = nil
        trackTagDraft = ""
        trackTagErrorText = nil
        touch()
    }

    @discardableResult
    public func addTrackTag(_ name: String, to trackID: UUID) -> Bool {
        guard let normalized = TrackTagLog.normalizedName(name) else {
            trackTagErrorText = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Enter a tag name"
                : "Tag names can be up to \(TrackTagLog.maximumNameLength) characters"
            touch()
            return false
        }
        guard knownTrack(forTags: trackID) != nil else {
            trackTagErrorText = "That track is no longer in the library"
            touch()
            return false
        }
        guard !isTrackTagged(normalized, trackID: trackID) else {
            trackTagErrorText = "This track already has \(normalized)"
            touch()
            return false
        }
        guard trackTags(for: trackID).count < TrackTagLog.maximumTagsPerTrack else {
            trackTagErrorText = "A track can have up to \(TrackTagLog.maximumTagsPerTrack) tags"
            touch()
            return false
        }
        trackTags = TrackTagLog.adding(normalized, to: trackID, in: trackTags)
        trackTagErrorText = nil
        persistTrackTags()
        touch()
        return true
    }

    @discardableResult
    public func addTrackTagDraft() -> Bool {
        guard let trackID = trackTagEditorTrackID else { return false }
        guard addTrackTag(trackTagDraft, to: trackID) else { return false }
        trackTagDraft = ""
        return true
    }

    @discardableResult
    public func removeTrackTag(_ name: String, from trackID: UUID) -> Bool {
        guard isTrackTagged(name, trackID: trackID) else { return false }
        trackTags = TrackTagLog.removing(name, from: trackID, in: trackTags)
        trackTagErrorText = nil
        persistTrackTags()
        clearSelectedTrackTagIfMissing()
        touch()
        return true
    }

    @discardableResult
    public func toggleTrackTag(_ name: String, for trackID: UUID) -> Bool {
        if isTrackTagged(name, trackID: trackID) {
            return removeTrackTag(name, from: trackID)
        }
        return addTrackTag(name, to: trackID)
    }

    public func canRemoveAllTrackTags(from trackID: UUID) -> Bool {
        !trackTags(for: trackID).isEmpty
    }

    @discardableResult
    public func removeAllTrackTags(from trackID: UUID) -> Bool {
        guard canRemoveAllTrackTags(from: trackID) else { return false }
        trackTags = TrackTagLog.removingAll(from: trackID, in: trackTags)
        trackTagErrorText = nil
        persistTrackTags()
        clearSelectedTrackTagIfMissing()
        touch()
        return true
    }

    public func trackTagExists(_ name: String) -> Bool {
        let tagKey = TrackTagLog.key(name)
        return trackTagSummaries.contains { $0.key == tagKey }
    }

    public func canRenameTrackTag(_ oldName: String, to newName: String) -> Bool {
        guard trackTagExists(oldName), let normalized = TrackTagLog.normalizedName(newName) else { return false }
        if TrackTagLog.key(oldName) == normalized.lowercased() {
            return TrackTagLog.displayName(for: TrackTagLog.key(oldName), in: trackTags) != normalized
        }
        return true
    }

    public func trackTagRenameProblemText(from oldName: String, to newName: String) -> String? {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard TrackTagLog.normalizedName(newName) != nil else {
            return "Tag names can be up to \(TrackTagLog.maximumNameLength) characters"
        }
        return nil
    }

    public func trackTagRenameMergeText(from oldName: String, to newName: String) -> String? {
        guard let normalized = TrackTagLog.normalizedName(newName) else { return nil }
        let newKey = normalized.lowercased()
        guard newKey != TrackTagLog.key(oldName), let existing = trackTagSummaries.first(where: { $0.key == newKey }) else { return nil }
        return "Merges into the existing tag \(existing.name)"
    }

    @discardableResult
    public func renameTrackTag(_ oldName: String, to newName: String) -> Bool {
        guard trackTagExists(oldName) else {
            trackTagErrorText = "That tag no longer exists"
            touch()
            return false
        }
        guard TrackTagLog.normalizedName(newName) != nil else {
            trackTagErrorText = newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Enter a tag name"
                : "Tag names can be up to \(TrackTagLog.maximumNameLength) characters"
            touch()
            return false
        }
        guard canRenameTrackTag(oldName, to: newName) else { return false }
        let oldKey = TrackTagLog.key(oldName)
        let wasSelected = selectedTrackTagKey == oldKey
        trackTags = TrackTagLog.renaming(oldName, to: newName, in: trackTags)
        renameTagInSmartPlaylists(from: oldName, to: newName)
        if wasSelected, let normalized = TrackTagLog.normalizedName(newName) {
            selectedTrackTagKey = normalized.lowercased()
        }
        trackTagErrorText = nil
        persistTrackTags()
        clearSelectedTrackTagIfMissing()
        touch()
        return true
    }

    @discardableResult
    public func deleteTrackTag(_ name: String) -> Bool {
        guard trackTagExists(name) else { return false }
        trackTags = TrackTagLog.deleting(name, in: trackTags)
        trackTagErrorText = nil
        persistTrackTags()
        clearSelectedTrackTagIfMissing()
        touch()
        return true
    }

    public var canDeleteAllTrackTags: Bool {
        !trackTags.isEmpty
    }

    @discardableResult
    public func deleteAllTrackTags() -> Bool {
        guard !trackTags.isEmpty else { return false }
        trackTags = []
        selectedTrackTagKey = nil
        trackTagErrorText = nil
        persistTrackTags()
        touch()
        return true
    }

    public func trackTagSidebarTitle(_ summary: TrackTagSummary) -> String {
        summary.sidebarTitle
    }

    func clearSelectedTrackTagIfMissing() {
        guard let selectedTrackTagKey else { return }
        if !trackTagSummaries.contains(where: { $0.key == selectedTrackTagKey }) {
            self.selectedTrackTagKey = nil
        }
    }

    private func persistTrackTags() {
        libraryStore?.saveTrackTags(trackTags)
    }

    func dropTrackTagsNoLongerPresent() {
        let kept = TrackTagLog.keeping(trackIDs: presentTrackIDsForTags, in: trackTags)
        if let open = trackTagEditorTrackID, !presentTrackIDsForTags.contains(open) {
            trackTagEditorTrackID = nil
            trackTagDraft = ""
        }
        if kept != trackTags {
            trackTags = kept
            persistTrackTags()
        }
        clearSelectedTrackTagIfMissing()
    }
}

extension PlayerViewModel {
    private func renameTagInSmartPlaylists(from oldName: String, to newName: String) {
        let oldKey = TrackTagLog.key(oldName)
        guard let normalizedNew = TrackTagLog.normalizedName(newName) else { return }
        let newKey = normalizedNew.lowercased()
        let displayName = TrackTagLog.displayName(for: newKey, in: trackTags) ?? normalizedNew
        var changed = false
        for index in smartPlaylists.indices {
            var rules = smartPlaylists[index].rules
            var ruleChanged = false
            for ruleIndex in rules.indices {
                switch rules[ruleIndex] {
                case .tag(let name) where TrackTagLog.key(name) == oldKey && name != displayName:
                    rules[ruleIndex] = .tag(displayName)
                    ruleChanged = true
                case .withoutTag(let name) where TrackTagLog.key(name) == oldKey && name != displayName:
                    rules[ruleIndex] = .withoutTag(displayName)
                    ruleChanged = true
                default:
                    break
                }
            }
            if ruleChanged {
                smartPlaylists[index].rules = rules
                changed = true
            }
        }
        guard changed else { return }
        smartPlaylists = SmartPlaylistCollection.normalized(smartPlaylists)
        libraryStore?.saveSmartPlaylists(smartPlaylists)
    }
}
