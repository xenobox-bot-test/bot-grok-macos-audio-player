import Foundation

public enum ReviewSegmentMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case single = "Keep as One Clip"
    case equal = "Equal Parts"
    case maximumDuration = "Maximum Duration"
    case custom = "Custom Split Points"

    public var id: String { rawValue }
}

public struct ReviewSegmentPreset: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var mode: ReviewSegmentMode
    public var parts: Int
    public var maximumSeconds: Double
    public var expandBefore: Double
    public var expandAfter: Double
    public var preserveRecall: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        mode: ReviewSegmentMode = .equal,
        parts: Int = 2,
        maximumSeconds: Double = 60,
        expandBefore: Double = 0,
        expandAfter: Double = 0,
        preserveRecall: Bool = false
    ) {
        self.id = id
        self.name = name
        self.mode = mode
        self.parts = parts
        self.maximumSeconds = maximumSeconds
        self.expandBefore = expandBefore
        self.expandAfter = expandAfter
        self.preserveRecall = preserveRecall
    }

    public func validate() throws {
        let cleaned = PodcastGlossaryText.clean(name)
        guard !cleaned.isEmpty, cleaned.count <= 80 else {
            throw ReviewReplayError.invalid("Enter a preset name of 1 to 80 characters")
        }
        guard mode != .custom else {
            throw ReviewReplayError.invalid("Save a preset using equal parts, maximum duration, or a single clip")
        }
        try validateSettings()
    }

    func validateSettings() throws {
        guard (2...20).contains(parts) else {
            throw ReviewReplayError.invalid("Split a clip into 2 to 20 equal parts")
        }
        guard maximumSeconds.isFinite, maximumSeconds >= 1, maximumSeconds <= 3_600 else {
            throw ReviewReplayError.invalid("Choose a maximum segment duration from 1 to 3,600 seconds")
        }
        guard expandBefore.isFinite, expandAfter.isFinite,
              (0...600).contains(expandBefore), (0...600).contains(expandAfter) else {
            throw ReviewReplayError.invalid("Add 0 to 600 seconds before or after the clip")
        }
    }
}

public struct ReviewSegmentRequest: Equatable, Sendable {
    public var start: TimeInterval
    public var end: TimeInterval
    public var mode: ReviewSegmentMode
    public var parts: Int
    public var maximumSeconds: Double
    public var splitPoints: [TimeInterval]
    public var preserveRecall: Bool

    public init(
        start: TimeInterval,
        end: TimeInterval,
        mode: ReviewSegmentMode = .single,
        parts: Int = 2,
        maximumSeconds: Double = 60,
        splitPoints: [TimeInterval] = [],
        preserveRecall: Bool = false
    ) {
        self.start = start
        self.end = end
        self.mode = mode
        self.parts = parts
        self.maximumSeconds = maximumSeconds
        self.splitPoints = splitPoints
        self.preserveRecall = preserveRecall
    }
}

public struct ReviewSegmentChange: Equatable, Identifiable, Sendable {
    public var id: ReviewAnnotationLocation { location }
    public let location: ReviewAnnotationLocation
    public let original: ReviewReplayClip
    public let segments: [ReviewReplayClip]
    public let preserveRecall: Bool
}

public struct ReviewSegmentPreview: Equatable, Sendable {
    public let changes: [ReviewSegmentChange]
    public let unchanged: Int

    public var resultingCount: Int {
        changes.reduce(0) { $0 + $1.segments.count }
    }
}

public extension ReviewReplayState {
    func validateSegmentPresets() throws {
        let presets = segmentPresets ?? []
        guard presets.count <= 30,
              Set(presets.map(\.id)).count == presets.count,
              Set(presets.map { PodcastGlossaryText.key($0.name) }).count == presets.count else {
            throw ReviewReplayError.invalid("Save up to 30 segment presets with different names")
        }
        for preset in presets { try preset.validate() }
    }

    mutating func saveSegmentPreset(_ preset: ReviewSegmentPreset) throws {
        var value = preset
        value.name = PodcastGlossaryText.clean(value.name)
        try value.validate()
        var presets = segmentPresets ?? []
        guard !presets.contains(where: {
            $0.id != value.id && PodcastGlossaryText.key($0.name) == PodcastGlossaryText.key(value.name)
        }) else {
            throw ReviewReplayError.invalid("A segment preset with this name already exists")
        }
        if let index = presets.firstIndex(where: { $0.id == value.id }) {
            presets[index] = value
        } else {
            guard presets.count < 30 else {
                throw ReviewReplayError.invalid("You can save up to 30 segment presets")
            }
            presets.append(value)
        }
        segmentPresets = presets
    }

    mutating func deleteSegmentPreset(_ id: UUID) throws {
        var presets = segmentPresets ?? []
        guard let index = presets.firstIndex(where: { $0.id == id }) else {
            throw ReviewReplayError.invalid("This segment preset no longer exists")
        }
        presets.remove(at: index)
        segmentPresets = presets.isEmpty ? nil : presets
    }

    func segmentClip(at location: ReviewAnnotationLocation) throws -> ReviewReplayClip {
        guard let playlist = playlists.first(where: { $0.id == location.playlistID }),
              let clip = playlist.clips.first(where: { $0.id == location.clipID }) else {
            throw ReviewReplayError.invalid("This clip is no longer in its review playlist")
        }
        return clip
    }

    func previewSegments(
        location: ReviewAnnotationLocation,
        request: ReviewSegmentRequest,
        tracks: [AudioTrack]
    ) throws -> ReviewSegmentPreview {
        let change = try makeSegmentChange(location: location, request: request, tracks: tracks)
        let preview = ReviewSegmentPreview(changes: change.map { [$0] } ?? [], unchanged: change == nil ? 1 : 0)
        try validateSegmentPreview(preview)
        return preview
    }

    func previewSegmentPreset(
        locations: [ReviewAnnotationLocation],
        preset: ReviewSegmentPreset,
        tracks: [AudioTrack]
    ) throws -> ReviewSegmentPreview {
        try preset.validateSettings()
        guard preset.mode != .custom else {
            throw ReviewReplayError.invalid("Custom split points apply to one clip at a time")
        }
        guard !locations.isEmpty else {
            throw ReviewReplayError.invalid("Select at least one clip")
        }
        var changes: [ReviewSegmentChange] = []
        var unchanged = 0
        var seen = Set<ReviewAnnotationLocation>()
        for location in locations where seen.insert(location).inserted {
            let clip = try segmentClip(at: location)
            let track = tracks.first(where: { $0.id == clip.source.trackID })
            let upper = track.map { $0.duration > 0 ? min(1_000_000, $0.duration) : 1_000_000 } ?? 1_000_000
            let start = max(0, clip.start - preset.expandBefore)
            let end = preset.expandAfter > 0 ? max(clip.end, min(upper, clip.end + preset.expandAfter)) : clip.end
            let request = ReviewSegmentRequest(
                start: start,
                end: end,
                mode: preset.mode,
                parts: preset.parts,
                maximumSeconds: preset.maximumSeconds,
                preserveRecall: preset.preserveRecall
            )
            do {
                if let change = try makeSegmentChange(location: location, request: request, tracks: tracks) {
                    changes.append(change)
                } else {
                    unchanged += 1
                }
            } catch {
                throw ReviewReplayError.invalid("\(clip.title): \(error.localizedDescription)")
            }
        }
        let preview = ReviewSegmentPreview(changes: changes, unchanged: unchanged)
        try validateSegmentPreview(preview)
        return preview
    }

    mutating func applySegments(_ preview: ReviewSegmentPreview, tracks: [AudioTrack]) throws {
        guard !preview.changes.isEmpty else {
            throw ReviewReplayError.invalid("There are no segment changes to apply")
        }
        for change in preview.changes {
            var current = try segmentClip(at: change.location)
            var original = change.original
            current.position = original.position
            current.status = original.status
            current.playCount = original.playCount
            original.position = current.position
            guard current == original else {
                throw ReviewReplayError.invalid("A clip changed after the preview. Create a new preview before applying")
            }
            for segment in change.segments {
                try segment.validate()
                if let track = tracks.first(where: { $0.id == segment.source.trackID }),
                   track.duration > 0, segment.end > track.duration {
                    throw ReviewReplayError.invalid("The clip end is beyond the end of this episode")
                }
            }
        }
        try validateSegmentPreview(preview)
        var next = self
        for change in preview.changes {
            guard let p = next.playlists.firstIndex(where: { $0.id == change.location.playlistID }),
                  let c = next.playlists[p].clips.firstIndex(where: { $0.id == change.location.clipID }) else {
                throw ReviewReplayError.invalid("This clip is no longer in its review playlist")
            }
            let current = next.playlists[p].clips[c]
            var segments = change.segments
            for index in segments.indices {
                segments[index].playCount = current.playCount
            }
            next.playlists[p].clips.replaceSubrange(c...c, with: segments)
            if next.playlists[p].currentClipID == current.id {
                let containing = segments.first(where: { current.position >= $0.start && current.position < $0.end })
                next.playlists[p].currentClipID = (containing ?? segments[0]).id
            }
        }
        let changedLocations = Set(preview.changes.map { $0.location })
        var stationary = Set<ReviewRecallKey>()
        for playlist in playlists {
            for clip in playlist.clips {
                let location = ReviewAnnotationLocation(playlistID: playlist.id, clipID: clip.id)
                if !changedLocations.contains(location) {
                    stationary.insert(ReviewRecallKey(clip))
                }
            }
        }
        for change in preview.changes {
            let oldKey = ReviewRecallKey(change.original)
            if change.segments.contains(where: { ReviewRecallKey($0) == oldKey }) {
                stationary.insert(oldKey)
            }
        }
        var transferred = Set<ReviewRecallKey>()
        for change in preview.changes {
            let oldKey = ReviewRecallKey(change.original)
            let cue = memoryCues?.cues.first(where: { $0.key == oldKey })
            let recall = change.preserveRecall ? recallRecords?.first(where: { $0.key == oldKey }) : nil
            for segment in change.segments {
                let key = ReviewRecallKey(segment)
                guard key != oldKey else { continue }
                var copiedCue = cue
                var copiedRecall = recall
                copiedCue?.key = key
                copiedRecall?.key = key
                next.transferRelinkAnnotations(
                    to: key,
                    cue: copiedCue,
                    recall: copiedRecall,
                    stationary: stationary,
                    transferred: &transferred
                )
            }
        }
        try next.validate()
        self = next
    }
}

private extension ReviewReplayState {
    func makeSegmentChange(
        location: ReviewAnnotationLocation,
        request: ReviewSegmentRequest,
        tracks: [AudioTrack]
    ) throws -> ReviewSegmentChange? {
        let clip = try segmentClip(at: location)
        try clip.validate()
        guard request.start.isFinite, request.end.isFinite,
              request.start >= 0, request.end <= 1_000_000,
              request.end > request.start else {
            throw ReviewReplayError.invalid("The clip end must be after its start")
        }
        if let track = tracks.first(where: { $0.id == clip.source.trackID }),
           track.duration > 0, request.end > track.duration {
            throw ReviewReplayError.invalid("The clip end is beyond the end of this episode")
        }
        let duration = request.end - request.start
        var boundaries: [TimeInterval] = [request.start]
        switch request.mode {
        case .single:
            break
        case .equal:
            guard (2...20).contains(request.parts) else {
                throw ReviewReplayError.invalid("Split a clip into 2 to 20 equal parts")
            }
            for index in 1..<request.parts {
                boundaries.append(request.start + duration * Double(index) / Double(request.parts))
            }
        case .maximumDuration:
            guard request.maximumSeconds.isFinite, (1...3_600).contains(request.maximumSeconds) else {
                throw ReviewReplayError.invalid("Choose a maximum segment duration from 1 to 3,600 seconds")
            }
            let count = Int(ceil(duration / request.maximumSeconds))
            guard count <= 50 else {
                throw ReviewReplayError.invalid("A clip can be split into at most 50 segments")
            }
            if count > 1 {
                for index in 1..<count {
                    boundaries.append(request.start + duration * Double(index) / Double(count))
                }
            }
        case .custom:
            guard !request.splitPoints.isEmpty, request.splitPoints.count < 50 else {
                throw ReviewReplayError.invalid("Enter 1 to 49 split points")
            }
            let points = request.splitPoints.sorted()
            for point in points {
                guard point.isFinite, point > request.start, point < request.end else {
                    throw ReviewReplayError.invalid("Every split point must be inside the clip")
                }
            }
            guard Set(points).count == points.count else {
                throw ReviewReplayError.invalid("Split points must be different")
            }
            boundaries.append(contentsOf: points)
        }
        boundaries.append(request.end)
        if boundaries.count == 2, request.start == clip.start, request.end == clip.end {
            return nil
        }
        let count = boundaries.count - 1
        var segments: [ReviewReplayClip] = []
        for index in 0..<count {
            let start = boundaries[index]
            let end = boundaries[index + 1]
            guard end - start >= 0.5 else {
                throw ReviewReplayError.invalid("Each segment must be at least half a second long")
            }
            var source = clip.source
            if index > 0 {
                source = PodcastGlossarySource(
                    trackID: clip.source.trackID,
                    episodeTitle: clip.source.episodeTitle,
                    show: clip.source.show,
                    timestamp: start
                )
            } else if source.timestamp < start || source.timestamp > end {
                source.timestamp = start
            }
            var title = clip.title
            if count > 1 {
                let suffix = " (\(index + 1)/\(count))"
                title = String(clip.title.prefix(300 - suffix.count)) + suffix
            }
            var segment = ReviewReplayClip(
                id: index == 0 ? clip.id : UUID(),
                title: title,
                source: source,
                notes: clip.notes,
                origin: clip.origin,
                impact: clip.impact,
                start: start,
                end: end
            )
            segment.speed = clip.speed
            segment.tags = clip.tags
            segment.playCount = clip.playCount
            try segment.validate()
            segments.append(segment)
        }
        return ReviewSegmentChange(location: location, original: clip, segments: segments, preserveRecall: request.preserveRecall)
    }

    func validateSegmentPreview(_ preview: ReviewSegmentPreview) throws {
        var seen = Set<ReviewAnnotationLocation>()
        var replacements: [ReviewAnnotationLocation: [ReviewReplayClip]] = [:]
        for change in preview.changes {
            guard seen.insert(change.location).inserted, !change.segments.isEmpty,
                  change.segments[0].id == change.location.clipID else {
                throw ReviewReplayError.invalid("The segment preview is invalid")
            }
            replacements[change.location] = change.segments
        }
        let affected = Set(preview.changes.map { $0.location.playlistID })
        for playlist in playlists where affected.contains(playlist.id) {
            var clips: [ReviewReplayClip] = []
            for clip in playlist.clips {
                let location = ReviewAnnotationLocation(playlistID: playlist.id, clipID: clip.id)
                clips.append(contentsOf: replacements[location] ?? [clip])
            }
            guard clips.count <= 500 else {
                throw ReviewReplayError.invalid("Splitting these clips would exceed 500 clips in \"\(playlist.title)\"")
            }
            for change in preview.changes where change.location.playlistID == playlist.id {
                for segment in change.segments {
                    let duplicate = clips.contains {
                        $0.id != segment.id && ReviewRecallKey($0) == ReviewRecallKey(segment)
                    }
                    if duplicate {
                        throw ReviewReplayError.invalid("\"\(playlist.title)\" already contains a clip with the same time range as \"\(segment.title)\"")
                    }
                }
            }
        }
    }
}
