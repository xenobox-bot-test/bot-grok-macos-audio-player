import Foundation

public enum ReviewRelinkLocation: Codable, Equatable, Hashable, Sendable {
    case active(ReviewAnnotationLocation)
    case archived(UUID)
}

public enum ReviewRelinkBoundaryPolicy: String, Codable, CaseIterable, Identifiable, Sendable {
    case stop = "Stop and Show Errors"
    case trim = "Trim Overlapping Clips and Skip Others"
    case skip = "Skip Clips Outside the Episode"

    public var id: String { rawValue }
}

public struct ReviewRelinkSource: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let show: String
    public var activeCount: Int
    public var archivedCount: Int
    public var unavailable: Bool
}

public struct ReviewRelinkCandidate: Identifiable, Equatable, Sendable {
    public var id: UUID { track.id }
    public let track: AudioTrack
    public let score: Int
}

public struct ReviewRelinkChange: Codable, Equatable, Identifiable, Sendable {
    public var id: ReviewRelinkLocation { location }
    public let location: ReviewRelinkLocation
    public let before: ReviewReplayClip
    public let after: ReviewReplayClip
    public let trimmed: Bool
}

public struct ReviewRelinkIssue: Equatable, Identifiable, Sendable {
    public var id: ReviewRelinkLocation { location }
    public let location: ReviewRelinkLocation
    public let title: String
    public let message: String
}

public struct ReviewRelinkPreview: Equatable, Sendable {
    public let sourceID: UUID
    public let sourceTitle: String
    public let target: AudioTrack
    public let offset: Double
    public let policy: ReviewRelinkBoundaryPolicy
    public let includeArchived: Bool
    public let changes: [ReviewRelinkChange]
    public let issues: [ReviewRelinkIssue]
    public let sourceClips: [ReviewRelinkLocation: ReviewReplayClip]

    public var canApply: Bool {
        !changes.isEmpty && (policy != .stop || issues.isEmpty)
    }
}

public struct ReviewRelinkRecord: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let date: Date
    public let sourceID: UUID
    public let sourceTitle: String
    public let targetID: UUID
    public let targetTitle: String
    public let offset: Double
    public let changes: [ReviewRelinkChange]
    public let skipped: Int
    public var reverted: Bool
    public var smartCollectionIDs: [UUID]
}

public struct ReviewRelinkState: Codable, Equatable, Sendable {
    public static let maximumHistory = 30
    public var history: [ReviewRelinkRecord] = []
    public var defaultPolicy: ReviewRelinkBoundaryPolicy = .stop
    public var includeArchived = true

    public init() {}

    public func validate() throws {
        guard history.count <= Self.maximumHistory,
              Set(history.map(\.id)).count == history.count else {
            throw ReviewReplayError.invalid("The saved episode relinking history is invalid")
        }
        for record in history {
            guard record.date.timeIntervalSince1970.isFinite, record.offset.isFinite,
                  abs(record.offset) <= 1_000_000, record.skipped >= 0,
                  !record.changes.isEmpty,
                  Set(record.changes.map(\.location)).count == record.changes.count else {
                throw ReviewReplayError.invalid("A saved episode relinking record is invalid")
            }
            for change in record.changes {
                try change.before.validate()
                try change.after.validate()
                guard change.before.source.trackID == record.sourceID,
                      change.after.source.trackID == record.targetID else {
                    throw ReviewReplayError.invalid("A saved episode relinking record refers to the wrong episode")
                }
            }
        }
    }
}

public extension ReviewReplayState {
    func validateRelinking() throws {
        try relinking?.validate()
    }

    mutating func saveRelinkPreferences(policy: ReviewRelinkBoundaryPolicy, includeArchived: Bool) {
        var value = relinking ?? ReviewRelinkState()
        value.defaultPolicy = policy
        value.includeArchived = includeArchived
        relinking = value
    }

    func relinkSources(tracks: [AudioTrack]) -> [ReviewRelinkSource] {
        var library: [UUID: AudioTrack] = [:]
        for track in tracks where library[track.id] == nil { library[track.id] = track }
        var result: [ReviewRelinkSource] = []
        var indices: [UUID: Int] = [:]
        func add(_ clip: ReviewReplayClip, archived: Bool) {
            let id = clip.source.trackID
            let track = library[id]
            let unavailable = track == nil || ((track?.duration ?? 0) > 0 && clip.end > (track?.duration ?? 0))
            if indices[id] == nil {
                indices[id] = result.count
                result.append(ReviewRelinkSource(
                    id: id,
                    title: clip.source.episodeTitle,
                    show: clip.source.show,
                    activeCount: 0,
                    archivedCount: 0,
                    unavailable: false
                ))
            }
            guard let index = indices[id] else { return }
            if archived {
                result[index].archivedCount += 1
            } else {
                result[index].activeCount += 1
            }
            if unavailable { result[index].unavailable = true }
        }
        for playlist in playlists {
            for clip in playlist.clips { add(clip, archived: false) }
        }
        for item in clipArchive?.clips ?? [] { add(item.clip, archived: true) }
        return result.sorted {
            if $0.unavailable != $1.unavailable { return $0.unavailable }
            let order = $0.title.localizedStandardCompare($1.title)
            if order != .orderedSame { return order == .orderedAscending }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    func relinkCandidates(source: ReviewRelinkSource, tracks: [AudioTrack], search: String = "") -> [ReviewRelinkCandidate] {
        let title = PodcastGlossaryText.key(source.title)
        let show = PodcastGlossaryText.key(source.show)
        let term = PodcastGlossaryText.key(search)
        let words = Set(title.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
        var seen = Set<UUID>()
        return tracks.filter { seen.insert($0.id).inserted }.compactMap { track -> ReviewRelinkCandidate? in
            let candidateTitle = PodcastGlossaryText.key(track.title)
            let candidateShow = PodcastGlossaryText.key(PodcastGlossaryText.show(for: track))
            if !term.isEmpty && !candidateTitle.contains(term) && !candidateShow.contains(term) {
                return nil
            }
            var score = 0
            if candidateTitle == title {
                score += 100
            } else if !title.isEmpty && !candidateTitle.isEmpty &&
                        (candidateTitle.contains(title) || title.contains(candidateTitle)) {
                score += 50
            }
            let candidateWords = Set(candidateTitle.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
            score += min(30, words.intersection(candidateWords).count * 5)
            if !show.isEmpty && show == candidateShow { score += 20 }
            return ReviewRelinkCandidate(track: track, score: score)
        }.sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            let order = $0.track.title.localizedStandardCompare($1.track.title)
            if order != .orderedSame { return order == .orderedAscending }
            return $0.track.id.uuidString < $1.track.id.uuidString
        }
    }

    func previewRelink(
        sourceID: UUID,
        targetID: UUID,
        offset: Double,
        policy: ReviewRelinkBoundaryPolicy,
        includeArchived: Bool,
        tracks: [AudioTrack]
    ) throws -> ReviewRelinkPreview {
        guard offset.isFinite, abs(offset) <= 1_000_000 else {
            throw ReviewReplayError.invalid("Enter a valid time offset in seconds")
        }
        guard sourceID != targetID || offset != 0 else {
            throw ReviewReplayError.invalid("Choose another episode or enter a nonzero time offset")
        }
        guard let target = tracks.first(where: { $0.id == targetID }) else {
            throw ReviewReplayError.invalid("The replacement episode is no longer in your library")
        }
        var items: [(ReviewRelinkLocation, ReviewReplayClip)] = []
        for playlist in playlists {
            for clip in playlist.clips where clip.source.trackID == sourceID {
                items.append((.active(ReviewAnnotationLocation(playlistID: playlist.id, clipID: clip.id)), clip))
            }
        }
        if includeArchived {
            for item in clipArchive?.clips ?? [] where item.clip.source.trackID == sourceID {
                items.append((.archived(item.id), item.clip))
            }
        }
        guard let first = items.first else {
            throw ReviewReplayError.invalid("There are no clips for this episode")
        }
        let upper = target.duration > 0 ? min(1_000_000, target.duration) : 1_000_000
        var changes: [ReviewRelinkChange] = []
        var issues: [ReviewRelinkIssue] = []
        var snapshot: [ReviewRelinkLocation: ReviewReplayClip] = [:]

        for (location, clip) in items {
            snapshot[location] = ReviewRelinkTools.stable(clip)
            let shiftedStart = clip.start + offset
            let shiftedEnd = clip.end + offset
            let outside = shiftedStart < 0 || shiftedEnd > upper
            var start = shiftedStart
            var end = shiftedEnd
            if outside {
                if policy == .trim {
                    start = max(0, shiftedStart)
                    end = min(upper, shiftedEnd)
                }
                if policy != .trim || end - start < 0.5 {
                    issues.append(ReviewRelinkIssue(
                        location: location,
                        title: clip.title,
                        message: "The shifted time range is outside the replacement episode"
                    ))
                    continue
                }
            }
            var updated = clip
            updated.source = PodcastGlossarySource(
                id: clip.source.id,
                trackID: target.id,
                episodeTitle: target.title,
                show: PodcastGlossaryText.show(for: target),
                timestamp: min(end, max(start, clip.source.timestamp + offset))
            )
            updated.start = start
            updated.end = end
            updated.position = min(end, max(start, clip.position + offset))
            do {
                try updated.validate()
            } catch {
                issues.append(ReviewRelinkIssue(location: location, title: clip.title, message: error.localizedDescription))
                continue
            }
            if case .active(let active) = location,
               let playlist = playlists.first(where: { $0.id == active.playlistID }) {
                let key = ReviewRecallKey(updated)
                let existingConflict = playlist.clips.contains {
                    $0.id != clip.id && $0.source.trackID != sourceID && ReviewRecallKey($0) == key
                }
                let pendingConflict = changes.contains {
                    if case .active(let other) = $0.location {
                        return other.playlistID == active.playlistID && ReviewRecallKey($0.after) == key
                    }
                    return false
                }
                if existingConflict || pendingConflict {
                    issues.append(ReviewRelinkIssue(
                        location: location,
                        title: clip.title,
                        message: "\"\(playlist.title)\" already contains this replacement time range"
                    ))
                    continue
                }
            }
            changes.append(ReviewRelinkChange(location: location, before: clip, after: updated, trimmed: outside))
        }
        if sourceID == targetID && !issues.isEmpty {
            let skipped = Set(issues.map(\.location))
            var retained: [ReviewRelinkChange] = []
            for change in changes {
                var conflict = false
                if case .active(let active) = change.location,
                   let playlist = playlists.first(where: { $0.id == active.playlistID }) {
                    conflict = playlist.clips.contains { clip in
                        skipped.contains(.active(ReviewAnnotationLocation(playlistID: playlist.id, clipID: clip.id))) &&
                        ReviewRecallKey(clip) == ReviewRecallKey(change.after)
                    }
                }
                if conflict {
                    issues.append(ReviewRelinkIssue(
                        location: change.location,
                        title: change.before.title,
                        message: "The shifted time range matches a clip that will remain unchanged"
                    ))
                } else {
                    retained.append(change)
                }
            }
            changes = retained
        }
        return ReviewRelinkPreview(
            sourceID: sourceID,
            sourceTitle: first.1.source.episodeTitle,
            target: target,
            offset: offset,
            policy: policy,
            includeArchived: includeArchived,
            changes: changes,
            issues: issues,
            sourceClips: snapshot
        )
    }

    @discardableResult
    mutating func applyRelink(_ preview: ReviewRelinkPreview, tracks: [AudioTrack], at date: Date) throws -> UUID {
        guard preview.canApply else {
            throw ReviewReplayError.invalid("Resolve the preview errors before relinking this episode")
        }
        guard let target = tracks.first(where: { $0.id == preview.target.id }), target == preview.target else {
            throw ReviewReplayError.invalid("The replacement episode changed. Create a new preview")
        }
        let fresh = try previewRelink(
            sourceID: preview.sourceID,
            targetID: preview.target.id,
            offset: preview.offset,
            policy: preview.policy,
            includeArchived: preview.includeArchived,
            tracks: tracks
        )
        guard fresh.sourceClips == preview.sourceClips,
              fresh.issues == preview.issues,
              fresh.changes.map(\.location) == preview.changes.map(\.location) else {
            throw ReviewReplayError.invalid("The clips changed after the preview. Create a new preview before relinking")
        }

        var next = self
        var applied: [ReviewRelinkChange] = []
        let stationary = stationaryRelinkKeys(fresh.changes)
        var transferred = Set<ReviewRecallKey>()
        for change in fresh.changes {
            let oldKey = ReviewRecallKey(change.before)
            let newKey = ReviewRecallKey(change.after)
            var archivedCue: ReviewMemoryCue?
            var archivedRecall: ReviewRecallRecord?
            if case .archived(let id) = change.location,
               let item = clipArchive?.clips.first(where: { $0.id == id }) {
                archivedCue = item.cue
                archivedRecall = item.recall
            }
            var cue = archivedCue ?? memoryCues?.cues.first(where: { $0.key == oldKey })
            var recall = archivedRecall ?? recallRecords?.first(where: { $0.key == oldKey })
            cue?.key = newKey
            recall?.key = newKey
            try next.setRelinkClip(change.after, at: change.location, cue: cue, recall: recall)
            if case .active = change.location {
                next.transferRelinkAnnotations(to: newKey, cue: cue, recall: recall,
                                               stationary: stationary, transferred: &transferred)
            }
            applied.append(change)
        }

        var collectionIDs: [UUID] = []
        let remaining = next.playlists.contains { $0.clips.contains { $0.source.trackID == preview.sourceID } }
        if !remaining, preview.sourceID != preview.target.id, var collections = next.smartCollections {
            for index in collections.indices where collections[index].query.trackID == preview.sourceID {
                collections[index].query.trackID = preview.target.id
                collectionIDs.append(collections[index].id)
            }
            next.smartCollections = collections
        }
        let record = ReviewRelinkRecord(
            id: UUID(),
            date: date,
            sourceID: preview.sourceID,
            sourceTitle: preview.sourceTitle,
            targetID: preview.target.id,
            targetTitle: preview.target.title,
            offset: preview.offset,
            changes: applied,
            skipped: preview.issues.count,
            reverted: false,
            smartCollectionIDs: collectionIDs
        )
        var history = next.relinking ?? ReviewRelinkState()
        history.history.insert(record, at: 0)
        if history.history.count > ReviewRelinkState.maximumHistory {
            history.history.removeLast(history.history.count - ReviewRelinkState.maximumHistory)
        }
        next.relinking = history
        try next.validate()
        self = next
        return record.id
    }

    mutating func revertRelink(_ id: UUID) throws {
        guard var history = relinking,
              let index = history.history.firstIndex(where: { $0.id == id }) else {
            throw ReviewReplayError.invalid("This relinking record is no longer available")
        }
        let record = history.history[index]
        guard !record.reverted else {
            throw ReviewReplayError.invalid("This relinking has already been reverted")
        }
        var next = self
        let stationary = stationaryRelinkKeys(record.changes)
        var transferred = Set<ReviewRecallKey>()
        for change in record.changes {
            guard let current = relinkClip(at: change.location) else {
                throw ReviewReplayError.invalid("\"\(change.after.title)\" was moved or removed. Restore it to its previous playlist before reverting")
            }
            guard current.id == change.after.id,
                  current.source == change.after.source,
                  current.start == change.after.start,
                  current.end == change.after.end else {
                throw ReviewReplayError.invalid("\"\(current.title)\" changed after relinking. Revert later changes first")
            }
            var restored = current
            restored.source = change.before.source
            restored.start = change.before.start
            restored.end = change.before.end
            restored.position = min(restored.end, max(restored.start, current.position - record.offset))

            let currentKey = ReviewRecallKey(current)
            let originalKey = ReviewRecallKey(restored)
            var cue = memoryCues?.cues.first(where: { $0.key == currentKey })
            var recall = recallRecords?.first(where: { $0.key == currentKey })
            if case .archived(let archiveID) = change.location,
               let item = clipArchive?.clips.first(where: { $0.id == archiveID }) {
                cue = item.cue
                recall = item.recall
            }
            cue?.key = originalKey
            recall?.key = originalKey
            try next.setRelinkClip(restored, at: change.location, cue: cue, recall: recall)
            if case .active = change.location {
                next.transferRelinkAnnotations(to: originalKey, cue: cue, recall: recall,
                                               stationary: stationary, transferred: &transferred)
            }
        }
        if var collections = next.smartCollections {
            for i in collections.indices where record.smartCollectionIDs.contains(collections[i].id) {
                if collections[i].query.trackID == record.targetID {
                    collections[i].query.trackID = record.sourceID
                }
            }
            next.smartCollections = collections
        }
        history.history[index].reverted = true
        next.relinking = history
        try next.validate()
        self = next
    }

    mutating func clearRelinkHistory() {
        guard var value = relinking else { return }
        value.history = []
        relinking = value
    }
}

enum ReviewRelinkTools {
    static func stable(_ clip: ReviewReplayClip) -> ReviewReplayClip {
        var value = clip
        value.position = value.start
        value.status = .pending
        value.playCount = 0
        return value
    }
}

private extension ReviewReplayState {
    func relinkClip(at location: ReviewRelinkLocation) -> ReviewReplayClip? {
        switch location {
        case .active(let active):
            return playlists.first(where: { $0.id == active.playlistID })?.clips.first(where: { $0.id == active.clipID })
        case .archived(let id):
            return clipArchive?.clips.first(where: { $0.id == id })?.clip
        }
    }

    func stationaryRelinkKeys(_ changes: [ReviewRelinkChange]) -> Set<ReviewRecallKey> {
        var moved = Set<ReviewAnnotationLocation>()
        for change in changes {
            if case .active(let location) = change.location {
                moved.insert(location)
            }
        }
        var result = Set<ReviewRecallKey>()
        for playlist in playlists {
            for clip in playlist.clips {
                let location = ReviewAnnotationLocation(playlistID: playlist.id, clipID: clip.id)
                if !moved.contains(location) {
                    result.insert(ReviewRecallKey(clip))
                }
            }
        }
        return result
    }

    mutating func setRelinkClip(
        _ clip: ReviewReplayClip,
        at location: ReviewRelinkLocation,
        cue: ReviewMemoryCue?,
        recall: ReviewRecallRecord?
    ) throws {
        switch location {
        case .active(let active):
            guard let p = playlists.firstIndex(where: { $0.id == active.playlistID }),
                  let c = playlists[p].clips.firstIndex(where: { $0.id == active.clipID }) else {
                throw ReviewReplayError.invalid("This clip is no longer in its review playlist")
            }
            playlists[p].clips[c] = clip
        case .archived(let id):
            guard let index = clipArchive?.clips.firstIndex(where: { $0.id == id }) else {
                throw ReviewReplayError.invalid("This archived clip is no longer available")
            }
            clipArchive?.clips[index].clip = clip
            clipArchive?.clips[index].cue = cue
            clipArchive?.clips[index].recall = recall
        }
    }
}

extension ReviewReplayState {
    mutating func transferRelinkAnnotations(
        to key: ReviewRecallKey,
        cue: ReviewMemoryCue?,
        recall: ReviewRecallRecord?,
        stationary: Set<ReviewRecallKey>,
        transferred: inout Set<ReviewRecallKey>
    ) {
        guard transferred.insert(key).inserted else { return }
        let shared = stationary.contains(key)
        if !shared || memoryCues?.cues.contains(where: { $0.key == key }) != true {
            if cue != nil || memoryCues != nil {
                memoryCues = memoryCues ?? ReviewMemoryCueState()
                memoryCues?.cues.removeAll { $0.key == key }
                if let cue { memoryCues?.cues.append(cue) }
            }
        }
        if !shared || recallRecords?.contains(where: { $0.key == key }) != true {
            if recall != nil || recallRecords != nil {
                var records = recallRecords ?? []
                records.removeAll { $0.key == key }
                if let recall { records.append(recall) }
                recallRecords = records
            }
        }
    }
}
