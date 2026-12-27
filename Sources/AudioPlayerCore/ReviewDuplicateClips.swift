import Foundation

public enum ReviewDuplicateMatchKind: String, CaseIterable, Identifiable, Sendable {
    case exact = "Exact Match"
    case overlapping = "Overlapping"
    case nearby = "Nearby"

    public var id: String { rawValue }
}

public enum ReviewDuplicateScope: String, CaseIterable, Identifiable, Sendable {
    case all = "All Playlists"
    case samePlaylist = "Same Playlist Only"
    case crossPlaylist = "Across Playlists"

    public var id: String { rawValue }
}

public struct ReviewDuplicateScanOptions: Equatable, Sendable {
    public var gapTolerance: TimeInterval = 5
    public var scope: ReviewDuplicateScope = .all
    public var includeExact = true
    public var includeOverlapping = true
    public var includeNearby = false

    public init(
        gapTolerance: TimeInterval = 5,
        scope: ReviewDuplicateScope = .all,
        includeExact: Bool = true,
        includeOverlapping: Bool = true,
        includeNearby: Bool = false
    ) {
        self.gapTolerance = gapTolerance
        self.scope = scope
        self.includeExact = includeExact
        self.includeOverlapping = includeOverlapping
        self.includeNearby = includeNearby
    }

    public func validate() throws {
        guard gapTolerance.isFinite, gapTolerance >= 0, gapTolerance <= 300 else {
            throw ReviewReplayError.invalid("Choose a nearby gap tolerance between 0 and 300 seconds")
        }
        guard includeExact || includeOverlapping || includeNearby else {
            throw ReviewReplayError.invalid("Enable at least one duplicate match type")
        }
    }
}

public struct ReviewDuplicateCluster: Identifiable, Equatable, Sendable {
    public let id: String
    public let trackID: UUID
    public let episodeTitle: String
    public let show: String
    public let kind: ReviewDuplicateMatchKind
    public let entries: [ReviewNotesLibraryEntry]
    public let recommendedPrimaryID: ReviewAnnotationLocation
    public let overlapSeconds: TimeInterval
    public let combinedStart: TimeInterval
    public let combinedEnd: TimeInterval
    public let spansMultiplePlaylists: Bool
    public let combinedTags: [String]
    public let hasConflictingNotes: Bool
    public let hasConflictingCues: Bool

    public var clipCount: Int { entries.count }
    public var playlistCount: Int { Set(entries.map { $0.location.playlistID }).count }
}

public struct ReviewDuplicateMergeOptions: Equatable, Sendable {
    public var primaryLocation: ReviewAnnotationLocation
    public var expandTimeRange: Bool
    public var combineNotes: Bool
    public var combineTags: Bool
    public var adoptMemoryCue: Bool
    public var keepHighestImpact: Bool

    public init(
        primaryLocation: ReviewAnnotationLocation,
        expandTimeRange: Bool = true,
        combineNotes: Bool = true,
        combineTags: Bool = true,
        adoptMemoryCue: Bool = true,
        keepHighestImpact: Bool = true
    ) {
        self.primaryLocation = primaryLocation
        self.expandTimeRange = expandTimeRange
        self.combineNotes = combineNotes
        self.combineTags = combineTags
        self.adoptMemoryCue = adoptMemoryCue
        self.keepHighestImpact = keepHighestImpact
    }
}

public struct ReviewDuplicateMergePreview: Equatable, Sendable {
    public let clusterID: String
    public let primaryLocation: ReviewAnnotationLocation
    public let removedLocations: [ReviewAnnotationLocation]
    public let mergedTitle: String
    public let mergedStart: TimeInterval
    public let mergedEnd: TimeInterval
    public let mergedNotes: String
    public let mergedTags: [String]
    public let mergedCue: String
    public let mergedImpact: Int?
    public let truncatedTagCount: Int
    public let notesTruncated: Bool
    public let affectedPlaylistCount: Int
}

public struct ReviewDuplicateResolutionResult: Equatable, Sendable {
    public let removedCount: Int
    public let updatedPrimary: ReviewAnnotationLocation
    public let affectedPlaylistCount: Int
}

public extension ReviewReplayState {
    func scanDuplicateClips(
        options: ReviewDuplicateScanOptions = ReviewDuplicateScanOptions()
    ) throws -> [ReviewDuplicateCluster] {
        try options.validate()
        let entries = notesLibraryEntries()
        struct GroupKey: Hashable {
            let trackID: UUID
            let playlistID: UUID?
        }
        let grouped = Dictionary(grouping: entries, by: {
            GroupKey(
                trackID: $0.clip.source.trackID,
                playlistID: options.scope == .samePlaylist ? $0.location.playlistID : nil
            )
        })
        let effectiveGap: TimeInterval = options.includeNearby ? options.gapTolerance : 0

        var clusters: [ReviewDuplicateCluster] = []
        for (groupKey, trackEntries) in grouped {
            let trackID = groupKey.trackID
            guard trackEntries.count >= 2 else { continue }
            let sorted = trackEntries.sorted { lhs, rhs in
                if lhs.clip.start != rhs.clip.start { return lhs.clip.start < rhs.clip.start }
                if lhs.clip.end != rhs.clip.end { return lhs.clip.end < rhs.clip.end }
                if lhs.playlistTitle != rhs.playlistTitle {
                    return lhs.playlistTitle.localizedCaseInsensitiveCompare(rhs.playlistTitle) == .orderedAscending
                }
                return lhs.location.clipID.uuidString < rhs.location.clipID.uuidString
            }

            var current: [ReviewNotesLibraryEntry] = [sorted[0]]
            var currentEnd = sorted[0].clip.end

            func finalizeGroup(_ group: [ReviewNotesLibraryEntry]) {
                guard group.count >= 2 else { return }
                let playlistIDs = Set(group.map { $0.location.playlistID })
                let spansMultiple = playlistIDs.count > 1
                switch options.scope {
                case .all:
                    break
                case .samePlaylist:
                    if spansMultiple { return }
                case .crossPlaylist:
                    if !spansMultiple { return }
                }

                let kind = Self.classifyDuplicateGroup(group)
                switch kind {
                case .exact:
                    guard options.includeExact else { return }
                case .overlapping:
                    guard options.includeOverlapping else { return }
                case .nearby:
                    guard options.includeNearby else { return }
                }

                let recommended = Self.recommendedPrimaryLocation(in: group)
                let combinedStart = group.map { $0.clip.start }.min() ?? group[0].clip.start
                let combinedEnd = group.map { $0.clip.end }.max() ?? group[0].clip.end
                let overlap = Self.maximumPairwiseOverlap(in: group)
                let tags = Self.combinedNormalizedTags(from: group)
                let distinctNotes = Set(group.map { $0.clip.notes.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
                let distinctCues = Set(group.map { $0.cue.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
                let clusterID = trackID.uuidString + ":" + group.map { $0.location.clipID.uuidString }.sorted().joined(separator: ",")

                clusters.append(ReviewDuplicateCluster(
                    id: clusterID,
                    trackID: trackID,
                    episodeTitle: group[0].clip.source.episodeTitle,
                    show: group[0].clip.source.show,
                    kind: kind,
                    entries: group,
                    recommendedPrimaryID: recommended,
                    overlapSeconds: overlap,
                    combinedStart: combinedStart,
                    combinedEnd: combinedEnd,
                    spansMultiplePlaylists: spansMultiple,
                    combinedTags: tags,
                    hasConflictingNotes: distinctNotes.count > 1,
                    hasConflictingCues: distinctCues.count > 1
                ))
            }

            for entry in sorted.dropFirst() {
                if entry.clip.start <= currentEnd + effectiveGap {
                    current.append(entry)
                    currentEnd = max(currentEnd, entry.clip.end)
                } else {
                    finalizeGroup(current)
                    current = [entry]
                    currentEnd = entry.clip.end
                }
            }
            finalizeGroup(current)
        }

        return clusters.sorted { lhs, rhs in
            if lhs.kind != rhs.kind {
                return Self.kindPriority(lhs.kind) < Self.kindPriority(rhs.kind)
            }
            if lhs.entries.count != rhs.entries.count {
                return lhs.entries.count > rhs.entries.count
            }
            let titleOrder = lhs.episodeTitle.localizedCaseInsensitiveCompare(rhs.episodeTitle)
            if titleOrder != .orderedSame { return titleOrder == .orderedAscending }
            if lhs.combinedStart != rhs.combinedStart { return lhs.combinedStart < rhs.combinedStart }
            return lhs.id < rhs.id
        }
    }

    func previewDuplicateMerge(
        cluster: ReviewDuplicateCluster,
        options: ReviewDuplicateMergeOptions
    ) throws -> ReviewDuplicateMergePreview {
        let liveEntries = try resolvedClusterEntries(cluster)
        guard let primary = liveEntries.first(where: { $0.location == options.primaryLocation }) else {
            throw ReviewReplayError.invalid("The selected primary clip is no longer in this duplicate group")
        }
        let duplicates = liveEntries.filter { $0.location != options.primaryLocation }
        guard !duplicates.isEmpty else {
            throw ReviewReplayError.invalid("There are no duplicate clips left to resolve")
        }

        let mergedStart = options.expandTimeRange
            ? (liveEntries.map { $0.clip.start }.min() ?? primary.clip.start)
            : primary.clip.start
        let mergedEnd = options.expandTimeRange
            ? (liveEntries.map { $0.clip.end }.max() ?? primary.clip.end)
            : primary.clip.end

        let notesResult = Self.mergeNotes(primary: primary, others: duplicates, combine: options.combineNotes)
        let tagsResult = Self.mergeTags(primary: primary, others: duplicates, combine: options.combineTags)
        let mergedCue = Self.mergeCue(primary: primary, others: duplicates, adopt: options.adoptMemoryCue)
        let mergedImpact: Int? = options.keepHighestImpact
            ? liveEntries.compactMap { $0.clip.impact }.max()
            : primary.clip.impact

        let affectedPlaylists = Set(liveEntries.map { $0.location.playlistID }).count
        return ReviewDuplicateMergePreview(
            clusterID: cluster.id,
            primaryLocation: primary.location,
            removedLocations: duplicates.map(\.location),
            mergedTitle: primary.clip.title,
            mergedStart: mergedStart,
            mergedEnd: mergedEnd,
            mergedNotes: notesResult.text,
            mergedTags: tagsResult.tags,
            mergedCue: mergedCue,
            mergedImpact: mergedImpact,
            truncatedTagCount: tagsResult.droppedCount,
            notesTruncated: notesResult.truncated,
            affectedPlaylistCount: affectedPlaylists
        )
    }

    @discardableResult
    mutating func applyDuplicateMerge(
        cluster: ReviewDuplicateCluster,
        options: ReviewDuplicateMergeOptions,
        at date: Date = Date()
    ) throws -> ReviewDuplicateResolutionResult {
        let preview = try previewDuplicateMerge(cluster: cluster, options: options)
        var next = self

        guard let primaryPlaylistIndex = next.playlists.firstIndex(where: { $0.id == preview.primaryLocation.playlistID }),
              let primaryClipIndex = next.playlists[primaryPlaylistIndex].clips.firstIndex(where: { $0.id == preview.primaryLocation.clipID }) else {
            throw ReviewReplayError.invalid("The primary clip could not be found")
        }

        var updatedClip = next.playlists[primaryPlaylistIndex].clips[primaryClipIndex]
        let originalKey = ReviewRecallKey(updatedClip)
        let liveEntries = try resolvedClusterEntries(cluster)
        updatedClip.start = preview.mergedStart
        updatedClip.end = preview.mergedEnd
        updatedClip.position = min(updatedClip.end, max(updatedClip.start, updatedClip.position))
        updatedClip.notes = try ReviewAnnotationText.notes(preview.mergedNotes)
        updatedClip.impact = preview.mergedImpact
        if preview.mergedTags.isEmpty {
            updatedClip.tags = nil
        } else {
            updatedClip.tags = try ReviewClipTags.normalized(preview.mergedTags)
        }
        next.playlists[primaryPlaylistIndex].clips[primaryClipIndex] = updatedClip

        let updatedKey = ReviewRecallKey(updatedClip)
        let removedLocations = Set(preview.removedLocations)
        let destinationShared = playlists.contains { playlist in
            playlist.clips.contains { clip in
                let location = ReviewAnnotationLocation(playlistID: playlist.id, clipID: clip.id)
                return location != preview.primaryLocation && !removedLocations.contains(location)
                    && ReviewRecallKey(clip) == updatedKey
            }
        }
        let orderedEntries = liveEntries.filter { $0.location == preview.primaryLocation }
            + liveEntries.filter { $0.location != preview.primaryLocation }

        if originalKey != updatedKey && !destinationShared {
            let schedule = orderedEntries.compactMap { recallSchedule(for: $0.clip) }.first
            if next.recallRecords != nil || schedule != nil {
                var records = next.recallRecords ?? []
                records.removeAll { $0.key == updatedKey }
                if let schedule {
                    records.append(ReviewRecallRecord(key: updatedKey, schedule: schedule))
                }
                next.recallRecords = records
            }
            if preview.mergedCue.isEmpty {
                next.memoryCues?.cues.removeAll { $0.key == updatedKey }
            }
        }

        if !preview.mergedCue.isEmpty {
            let normalizedCue = try ReviewAnnotationText.cue(preview.mergedCue)
            let preserveSharedCue = originalKey != updatedKey && destinationShared
                && memoryCue(for: updatedKey) != nil
            if !normalizedCue.isEmpty && !preserveSharedCue {
                var cueState = next.memoryCues ?? ReviewMemoryCueState()
                cueState.cues.removeAll { $0.key == updatedKey }
                cueState.cues.append(ReviewMemoryCue(key: updatedKey, text: normalizedCue, updatedAt: date))
                next.memoryCues = cueState
            }
        }

        let removedSet = Set(preview.removedLocations)
        var touchedPlaylists = Set<UUID>([preview.primaryLocation.playlistID])
        for playlistIndex in next.playlists.indices {
            let playlistID = next.playlists[playlistIndex].id
            let beforeCount = next.playlists[playlistIndex].clips.count
            next.playlists[playlistIndex].clips.removeAll { clip in
                removedSet.contains(ReviewAnnotationLocation(playlistID: playlistID, clipID: clip.id))
            }
            if next.playlists[playlistIndex].clips.count != beforeCount {
                touchedPlaylists.insert(playlistID)
                if let currentID = next.playlists[playlistIndex].currentClipID,
                   !next.playlists[playlistIndex].clips.contains(where: { $0.id == currentID }) {
                    next.playlists[playlistIndex].currentClipID = next.playlists[playlistIndex].clips.first?.id
                }
            }
        }

        try next.validate()
        self = next
        return ReviewDuplicateResolutionResult(
            removedCount: preview.removedLocations.count,
            updatedPrimary: preview.primaryLocation,
            affectedPlaylistCount: touchedPlaylists.count
        )
    }

    @discardableResult
    mutating func keepPrimaryOnly(
        cluster: ReviewDuplicateCluster,
        primaryLocation: ReviewAnnotationLocation
    ) throws -> ReviewDuplicateResolutionResult {
        let liveEntries = try resolvedClusterEntries(cluster)
        guard liveEntries.contains(where: { $0.location == primaryLocation }) else {
            throw ReviewReplayError.invalid("The selected primary clip is no longer in this duplicate group")
        }
        let removedLocations = liveEntries.map(\.location).filter { $0 != primaryLocation }
        guard !removedLocations.isEmpty else {
            throw ReviewReplayError.invalid("There are no duplicate clips left to remove")
        }

        var next = self
        let removedSet = Set(removedLocations)
        var touchedPlaylists = Set<UUID>()
        for playlistIndex in next.playlists.indices {
            let playlistID = next.playlists[playlistIndex].id
            let beforeCount = next.playlists[playlistIndex].clips.count
            next.playlists[playlistIndex].clips.removeAll { clip in
                removedSet.contains(ReviewAnnotationLocation(playlistID: playlistID, clipID: clip.id))
            }
            if next.playlists[playlistIndex].clips.count != beforeCount {
                touchedPlaylists.insert(playlistID)
                if let currentID = next.playlists[playlistIndex].currentClipID,
                   !next.playlists[playlistIndex].clips.contains(where: { $0.id == currentID }) {
                    next.playlists[playlistIndex].currentClipID = next.playlists[playlistIndex].clips.first?.id
                }
            }
        }

        try next.validate()
        self = next
        return ReviewDuplicateResolutionResult(
            removedCount: removedLocations.count,
            updatedPrimary: primaryLocation,
            affectedPlaylistCount: touchedPlaylists.count
        )
    }

    private func resolvedClusterEntries(_ cluster: ReviewDuplicateCluster) throws -> [ReviewNotesLibraryEntry] {
        let lookup = Dictionary(uniqueKeysWithValues: notesLibraryEntries().map { ($0.location, $0) })
        var live: [ReviewNotesLibraryEntry] = []
        var seen = Set<ReviewAnnotationLocation>()
        for original in cluster.entries {
            guard seen.insert(original.location).inserted, let current = lookup[original.location] else {
                throw ReviewReplayError.invalid("This duplicate group has changed. Scan for duplicates again before resolving it.")
            }
            let before = original.clip
            let after = current.clip
            guard before.title == after.title, before.source == after.source,
                  before.notes == after.notes, before.origin == after.origin,
                  before.impact == after.impact, before.start == after.start,
                  before.end == after.end, before.speed == after.speed,
                  before.tags == after.tags, original.cue == current.cue else {
                throw ReviewReplayError.invalid("This duplicate group has changed. Scan for duplicates again before resolving it.")
            }
            live.append(current)
        }
        guard live.count >= 2 else {
            throw ReviewReplayError.invalid("This duplicate group has changed and no longer has multiple clips")
        }
        return live
    }

    private static func classifyDuplicateGroup(_ group: [ReviewNotesLibraryEntry]) -> ReviewDuplicateMatchKind {
        let firstStart = group[0].clip.start
        let firstEnd = group[0].clip.end
        if group.allSatisfy({ abs($0.clip.start - firstStart) < 0.001 && abs($0.clip.end - firstEnd) < 0.001 }) {
            return .exact
        }
        if maximumPairwiseOverlap(in: group) > 0 {
            return .overlapping
        }
        return .nearby
    }

    private static func maximumPairwiseOverlap(in group: [ReviewNotesLibraryEntry]) -> TimeInterval {
        var best: TimeInterval = 0
        for i in group.indices {
            for j in (i + 1)..<group.count {
                let start = max(group[i].clip.start, group[j].clip.start)
                let end = min(group[i].clip.end, group[j].clip.end)
                if end > start {
                    best = max(best, end - start)
                }
            }
        }
        return best
    }

    private static func kindPriority(_ kind: ReviewDuplicateMatchKind) -> Int {
        switch kind {
        case .exact: return 0
        case .overlapping: return 1
        case .nearby: return 2
        }
    }

    private static func recommendedPrimaryLocation(in group: [ReviewNotesLibraryEntry]) -> ReviewAnnotationLocation {
        let scored = group.sorted { lhs, rhs in
            let leftScore = primaryScore(lhs)
            let rightScore = primaryScore(rhs)
            if leftScore != rightScore { return leftScore > rightScore }
            if lhs.clip.duration != rhs.clip.duration { return lhs.clip.duration > rhs.clip.duration }
            return lhs.location.clipID.uuidString < rhs.location.clipID.uuidString
        }
        return scored[0].location
    }

    private static func primaryScore(_ entry: ReviewNotesLibraryEntry) -> Int {
        var score = 0
        let trimmedNotes = entry.clip.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNotes.isEmpty { score += 40 + min(30, trimmedNotes.count / 10) }
        if !entry.cue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { score += 35 }
        score += entry.clip.clipTags.count * 8
        score += (entry.clip.impact ?? 0) * 5
        score += min(15, entry.clip.playCount * 3)
        return score
    }

    private static func combinedNormalizedTags(from group: [ReviewNotesLibraryEntry]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for entry in group {
            for tag in entry.clip.clipTags {
                if seen.insert(tag).inserted {
                    result.append(tag)
                }
            }
        }
        return result
    }

    private static func mergeNotes(
        primary: ReviewNotesLibraryEntry,
        others: [ReviewNotesLibraryEntry],
        combine: Bool
    ) -> (text: String, truncated: Bool) {
        let base = primary.clip.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard combine else { return (base, false) }
        var pieces: [String] = []
        var seen = Set<String>()
        for entry in [primary] + others {
            let trimmed = entry.clip.notes.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let folded = ReviewNotesText.fold(trimmed)
            if seen.insert(folded).inserted {
                pieces.append(trimmed)
            }
        }
        let joined = pieces.joined(separator: "\n\n")
        if joined.count <= ReviewAnnotationText.maximumNotes {
            return (joined, false)
        }
        return (String(joined.prefix(ReviewAnnotationText.maximumNotes)), true)
    }

    private static func mergeTags(
        primary: ReviewNotesLibraryEntry,
        others: [ReviewNotesLibraryEntry],
        combine: Bool
    ) -> (tags: [String], droppedCount: Int) {
        guard combine else { return (primary.clip.clipTags, 0) }
        let combined = combinedNormalizedTags(from: [primary] + others)
        if combined.count <= ReviewClipTags.maximumPerClip {
            return (combined, 0)
        }
        return (
            Array(combined.prefix(ReviewClipTags.maximumPerClip)),
            combined.count - ReviewClipTags.maximumPerClip
        )
    }

    private static func mergeCue(
        primary: ReviewNotesLibraryEntry,
        others: [ReviewNotesLibraryEntry],
        adopt: Bool
    ) -> String {
        let existing = primary.cue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !existing.isEmpty || !adopt {
            return existing
        }
        for entry in others {
            let candidate = entry.cue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !candidate.isEmpty {
                return candidate
            }
        }
        return ""
    }
}
