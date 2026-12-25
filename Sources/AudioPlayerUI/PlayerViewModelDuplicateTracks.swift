import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var allDuplicateTrackGroups: [DuplicateTrackGroup] {
        DuplicateTrackLog.groups(in: library)
    }

    public var visibleDuplicateTrackGroups: [DuplicateTrackGroup] {
        let groups = DuplicateTrackLog.visibleGroups(
            in: library,
            ignored: ignoredDuplicateGroupIDs,
            includeIgnored: showsIgnoredDuplicateGroups
        )
        return DuplicateTrackLog.matching(search: duplicateTrackSearchText, in: groups)
    }

    public var duplicateTrackGroupCount: Int {
        DuplicateTrackLog.visibleGroups(in: library, ignored: ignoredDuplicateGroupIDs, includeIgnored: false).count
    }

    public var ignoredDuplicateGroupCount: Int {
        let present = Set(allDuplicateTrackGroups.map(\.id))
        return ignoredDuplicateGroupIDs.filter { present.contains($0) }.count
    }

    public var duplicateTracksButtonTitle: String {
        let count = duplicateTrackGroupCount
        return count == 0 ? "Duplicates" : "Duplicates (\(count))"
    }

    public var duplicateTracksSummaryText: String {
        let groups = visibleDuplicateTrackGroups
        return DuplicateTrackLog.summaryText(groupCount: groups.count, extraCount: DuplicateTrackLog.extraCount(in: groups))
    }

    public var duplicateTracksEmptyText: String {
        if !duplicateTrackSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "No duplicate groups match the search"
        }
        if allDuplicateTrackGroups.isEmpty {
            return "No duplicate tracks. Copies of the same file, or tracks with the same title and length, show up here"
        }
        if !showsIgnoredDuplicateGroups, ignoredDuplicateGroupCount > 0 {
            return "Every duplicate group is ignored. Turn on Show Ignored to see them"
        }
        return "No duplicate groups to show"
    }

    public func isDuplicateGroupIgnored(_ groupID: String) -> Bool {
        ignoredDuplicateGroupIDs.contains(groupID)
    }

    public func duplicateGroupTitle(_ group: DuplicateTrackGroup) -> String {
        let title = group.keeper.map { displayTitle(for: $0) } ?? "Duplicate"
        return "\(title) (\(group.tracks.count) copies)"
    }

    public func duplicateTrackDetailText(_ track: AudioTrack) -> String {
        var parts = [track.url.lastPathComponent, TimeFormatting.clock(track.duration)]
        if let show = ShowIdentity.name(for: track) {
            parts.append(show)
        }
        if isTrackHidden(track.id) {
            parts.append("Hidden")
        }
        return parts.joined(separator: ", ")
    }

    public func unhiddenExtras(in group: DuplicateTrackGroup) -> [AudioTrack] {
        group.extras.filter { !isTrackHidden($0.id) }
    }

    public func hiddenCopies(in group: DuplicateTrackGroup) -> [AudioTrack] {
        group.tracks.filter { isTrackHidden($0.id) }
    }

    private func duplicateGroup(id: String) -> DuplicateTrackGroup? {
        allDuplicateTrackGroups.first { $0.id == id }
    }

    @discardableResult
    public func hideExtraDuplicateCopies(inGroup groupID: String) -> Int {
        guard let group = duplicateGroup(id: groupID) else {
            duplicateTrackErrorText = DuplicateTrackError.groupMissing.message
            touch()
            return 0
        }
        let extras = unhiddenExtras(in: group)
        guard !extras.isEmpty else {
            duplicateTrackErrorText = DuplicateTrackError.nothingToHide.message
            touch()
            return 0
        }
        var hidden = 0
        for track in extras where hideTrack(track.id) {
            hidden += 1
        }
        duplicateTrackErrorText = nil
        duplicateTrackStatusText = hidden == 1 ? "Hid 1 extra copy" : "Hid \(hidden) extra copies"
        touch()
        return hidden
    }

    @discardableResult
    public func hideDuplicateCopy(_ trackID: UUID, inGroup groupID: String) -> Bool {
        guard let group = duplicateGroup(id: groupID) else {
            duplicateTrackErrorText = DuplicateTrackError.groupMissing.message
            touch()
            return false
        }
        guard group.tracks.contains(where: { $0.id == trackID }) else {
            duplicateTrackErrorText = DuplicateTrackError.trackNotInGroup.message
            touch()
            return false
        }
        guard group.keeper?.id != trackID else {
            duplicateTrackErrorText = DuplicateTrackError.keeperCannotBeHidden.message
            touch()
            return false
        }
        duplicateTrackErrorText = nil
        let hidden = hideTrack(trackID)
        if hidden {
            duplicateTrackStatusText = "Hid 1 extra copy"
        }
        touch()
        return hidden
    }

    @discardableResult
    public func keepDuplicateCopy(_ trackID: UUID, inGroup groupID: String) -> Bool {
        guard let group = duplicateGroup(id: groupID) else {
            duplicateTrackErrorText = DuplicateTrackError.groupMissing.message
            touch()
            return false
        }
        guard group.tracks.contains(where: { $0.id == trackID }) else {
            duplicateTrackErrorText = DuplicateTrackError.trackNotInGroup.message
            touch()
            return false
        }
        var hidden = 0
        for track in group.tracks where track.id != trackID && !isTrackHidden(track.id) {
            if hideTrack(track.id) { hidden += 1 }
        }
        if isTrackHidden(trackID) {
            _ = unhideTrack(trackID)
        }
        duplicateTrackErrorText = nil
        duplicateTrackStatusText = hidden == 0 ? "That copy is already the only visible one" : (hidden == 1 ? "Kept this copy and hid 1 other" : "Kept this copy and hid \(hidden) others")
        touch()
        return true
    }

    @discardableResult
    public func unhideDuplicateCopies(inGroup groupID: String) -> Int {
        guard let group = duplicateGroup(id: groupID) else {
            duplicateTrackErrorText = DuplicateTrackError.groupMissing.message
            touch()
            return 0
        }
        let hidden = hiddenCopies(in: group)
        guard !hidden.isEmpty else { return 0 }
        let count = unhideTracks(hidden.map(\.id))
        duplicateTrackErrorText = nil
        duplicateTrackStatusText = count == 1 ? "Unhid 1 copy" : "Unhid \(count) copies"
        touch()
        return count
    }

    @discardableResult
    public func hideAllExtraDuplicateCopies() -> Int {
        let groups = DuplicateTrackLog.visibleGroups(in: library, ignored: ignoredDuplicateGroupIDs, includeIgnored: false)
        var hidden = 0
        for group in groups {
            for track in unhiddenExtras(in: group) where hideTrack(track.id) {
                hidden += 1
            }
        }
        if hidden == 0 {
            duplicateTrackStatusText = "No extra copies to hide"
        } else {
            duplicateTrackStatusText = hidden == 1 ? "Hid 1 extra copy" : "Hid \(hidden) extra copies"
        }
        duplicateTrackErrorText = nil
        touch()
        return hidden
    }

    @discardableResult
    public func ignoreDuplicateGroup(_ groupID: String) -> Bool {
        guard duplicateGroup(id: groupID) != nil else {
            duplicateTrackErrorText = DuplicateTrackError.groupMissing.message
            touch()
            return false
        }
        guard !isDuplicateGroupIgnored(groupID) else { return false }
        ignoredDuplicateGroupIDs = DuplicateTrackLog.normalizedIgnored(ignoredDuplicateGroupIDs + [groupID])
        persistIgnoredDuplicateGroupIDs()
        duplicateTrackErrorText = nil
        duplicateTrackStatusText = "Ignored 1 duplicate group"
        touch()
        return true
    }

    @discardableResult
    public func stopIgnoringDuplicateGroup(_ groupID: String) -> Bool {
        guard isDuplicateGroupIgnored(groupID) else { return false }
        ignoredDuplicateGroupIDs.removeAll { $0 == groupID }
        persistIgnoredDuplicateGroupIDs()
        duplicateTrackStatusText = "Stopped ignoring 1 duplicate group"
        touch()
        return true
    }

    @discardableResult
    public func stopIgnoringAllDuplicateGroups() -> Bool {
        guard !ignoredDuplicateGroupIDs.isEmpty else { return false }
        ignoredDuplicateGroupIDs = []
        persistIgnoredDuplicateGroupIDs()
        duplicateTrackStatusText = "Stopped ignoring duplicate groups"
        touch()
        return true
    }

    @discardableResult
    public func playDuplicateCopy(_ trackID: UUID) -> Bool {
        guard library.contains(where: { $0.id == trackID }) else {
            duplicateTrackErrorText = "That track is no longer in the library"
            touch()
            return false
        }
        return playFromLibrary(trackID: trackID)
    }

    private func persistIgnoredDuplicateGroupIDs() {
        libraryStore?.saveIgnoredDuplicateGroupIDs(ignoredDuplicateGroupIDs)
    }
}
