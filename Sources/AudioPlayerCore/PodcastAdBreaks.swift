import Foundation

public enum PodcastAdBreakFilter: String, Codable, CaseIterable, Identifiable, Sendable {
    case all
    case empty
    case filled
    case locked

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All Ad Breaks"
        case .empty: return "Empty"
        case .filled: return "With Advertisements"
        case .locked: return "Locked"
        }
    }
}

public struct PodcastAdSpot: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var advertiser: String
    public var category: String
    public var duration: TimeInterval
    public var priority: Int

    public init(id: UUID = UUID(), title: String = "", advertiser: String = "",
                category: String = "General", duration: TimeInterval = 2, priority: Int = 3) {
        self.id = id
        self.title = title
        self.advertiser = advertiser
        self.category = category
        self.duration = duration
        self.priority = priority
    }

    public func cleaned() -> PodcastAdSpot {
        var value = self
        value.title = AudioToolText.clean(title)
        value.advertiser = AudioToolText.clean(advertiser)
        value.category = AudioToolText.clean(category)
        return value
    }

    public func validate() throws {
        try ListenerEntryValidation.text(title, label: "advertisement title", limit: 200)
        try ListenerEntryValidation.text(advertiser, label: "advertiser", limit: 200)
        try ListenerEntryValidation.text(category, label: "category", limit: 100)
        guard AudioToolText.validTime(duration), duration >= 0.1 else {
            throw AudioToolError.invalid("An advertisement must last at least 0.1 seconds")
        }
        guard (1...5).contains(priority) else {
            throw AudioToolError.invalid("Advertisement priority must be between 1 and 5")
        }
    }
}

public struct PodcastAdBreak: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var spotIDs: [UUID]
    public var locked: Bool

    public init(id: UUID = UUID(), title: String = "", start: TimeInterval = 0, end: TimeInterval = 5) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.spotIDs = []
        self.locked = false
    }
}

public struct PodcastAdBreakDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var minimumSeparation: TimeInterval
    public var separateCompetitors: Bool
    public var spots: [PodcastAdSpot]
    public var breaks: [PodcastAdBreak]
}

public struct PodcastAdBreaksProject: AudioProject {
    public static let kindName = "podcast ad breaks"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var spots: [PodcastAdSpot] = []
    public var breaks: [PodcastAdBreak] = []
    public var minimumSeparation: TimeInterval = 0
    public var separateCompetitors = true
    public var filter = PodcastAdBreakFilter.all
    public var timeline = ListenerTimelinePlayback()

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public func spot(_ id: UUID) -> PodcastAdSpot? {
        spots.first { $0.id == id }
    }

    public func assignedSpots(in adBreak: PodcastAdBreak) -> [PodcastAdSpot] {
        adBreak.spotIDs.compactMap { spot($0) }
    }

    public func usedDuration(in adBreak: PodcastAdBreak) -> TimeInterval {
        assignedSpots(in: adBreak).reduce(0) { $0 + $1.duration }
    }

    public func remainingDuration(in adBreak: PodcastAdBreak) -> TimeInterval {
        max(0, adBreak.end - adBreak.start - usedDuration(in: adBreak))
    }

    public var unassignedSpots: [PodcastAdSpot] {
        let assigned = Set(breaks.flatMap { $0.spotIDs })
        return spots.filter { !assigned.contains($0.id) }
    }

    public var visibleBreaks: [PodcastAdBreak] {
        breaks.filter { adBreak in
            switch filter {
            case .all: return true
            case .empty: return adBreak.spotIDs.isEmpty
            case .filled: return !adBreak.spotIDs.isEmpty
            case .locked: return adBreak.locked
            }
        }
    }

    public var playbackSegments: [AudioToolSegment] {
        ListenerTimelinePlayback.merged(
            audio: audio, ranges: visibleBreaks.map { ListenerTimeRange($0.start, $0.end) }
        )
    }

    public var totalAdvertisingDuration: TimeInterval {
        breaks.reduce(0) { $0 + usedDuration(in: $1) }
    }

    public func placementProblem(spot: PodcastAdSpot, in adBreak: PodcastAdBreak) -> String? {
        let assigned = assignedSpots(in: adBreak)
        let used = assigned.reduce(0) { $0 + $1.duration }
        if used + spot.duration > adBreak.end - adBreak.start + 0.000001 {
            return "\(spot.title) does not fit in \(adBreak.title)"
        }
        if assigned.contains(where: { $0.advertiser.lowercased() == spot.advertiser.lowercased() }) {
            return "\(spot.advertiser) already has an advertisement in \(adBreak.title)"
        }
        if separateCompetitors &&
            assigned.contains(where: { $0.category.lowercased() == spot.category.lowercased() }) {
            return "\(adBreak.title) already contains an advertisement in the \(spot.category) category"
        }
        return nil
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        guard AudioToolText.validTime(minimumSeparation) else {
            throw AudioToolError.invalid("Enter a valid minimum separation between ad breaks")
        }
        guard spots.count <= 300, Set(spots.map { $0.id }).count == spots.count else {
            throw AudioToolError.invalid("Save up to 300 advertisements with unique identifiers")
        }
        guard breaks.count <= 300, Set(breaks.map { $0.id }).count == breaks.count else {
            throw AudioToolError.invalid("Save up to 300 ad breaks with unique identifiers")
        }
        for spot in spots { try spot.validate() }
        var assigned = Set<UUID>()
        for (index, adBreak) in breaks.enumerated() {
            try ListenerEntryValidation.range(start: adBreak.start, end: adBreak.end, audio: audio)
            try ListenerEntryValidation.text(adBreak.title, label: "ad break title", limit: 200)
            if index > 0 {
                let previous = breaks[index - 1]
                guard adBreak.start >= previous.end,
                      adBreak.start - previous.end + 0.000001 >= minimumSeparation else {
                    throw AudioToolError.invalid("Ad breaks must be in time order, cannot overlap, and must keep the minimum separation")
                }
            }
            var partial = adBreak
            partial.spotIDs = []
            for spotID in adBreak.spotIDs {
                guard let value = spot(spotID) else {
                    throw AudioToolError.invalid("An ad break refers to an advertisement that no longer exists")
                }
                guard assigned.insert(spotID).inserted else {
                    throw AudioToolError.invalid("Each advertisement can be assigned only once")
                }
                if let problem = placementProblem(spot: value, in: partial) {
                    throw AudioToolError.invalid(problem)
                }
                partial.spotIDs.append(spotID)
            }
            if adBreak.locked && adBreak.spotIDs.isEmpty {
                throw AudioToolError.invalid("Only ad breaks with advertisements can be locked")
            }
        }
    }

    private func breakIndex(_ id: UUID) throws -> Int {
        guard let index = breaks.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This ad break no longer exists")
        }
        return index
    }

    private func editableBreakIndex(_ id: UUID) throws -> Int {
        let index = try breakIndex(id)
        guard !breaks[index].locked else {
            throw AudioToolError.invalid("Unlock this ad break before changing it")
        }
        return index
    }

    private static func sorted(_ values: [PodcastAdBreak]) -> [PodcastAdBreak] {
        values.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset :
                $0.element.start < $1.element.start
        }.map { $0.element }
    }

    public mutating func save(_ adBreak: PodcastAdBreak) throws {
        var value = adBreak
        value.title = try AudioToolText.name(adBreak.title, label: "ad break title", limit: 200)
        try ListenerEntryValidation.range(start: value.start, end: value.end, audio: audio)
        let cleaned = value
        try change { next in
            if let index = next.breaks.firstIndex(where: { $0.id == cleaned.id }) {
                guard !next.breaks[index].locked else {
                    throw AudioToolError.invalid("Unlock this ad break before changing it")
                }
                var updated = cleaned
                updated.spotIDs = next.breaks[index].spotIDs
                updated.locked = false
                next.breaks[index] = updated
            } else {
                var added = cleaned
                added.spotIDs = []
                added.locked = false
                next.breaks.append(added)
            }
            next.breaks = Self.sorted(next.breaks)
        }
    }

    public mutating func remove(_ id: UUID) throws {
        let index = try editableBreakIndex(id)
        try change { $0.breaks.remove(at: index) }
    }

    public mutating func saveSpot(_ spot: PodcastAdSpot) throws {
        let value = spot.cleaned()
        try value.validate()
        guard !breaks.contains(where: { $0.locked && $0.spotIDs.contains(value.id) }) else {
            throw AudioToolError.invalid("Unlock the ad break containing this advertisement before editing it")
        }
        try change { next in
            if let index = next.spots.firstIndex(where: { $0.id == value.id }) {
                next.spots[index] = value
            } else {
                next.spots.append(value)
            }
        }
    }

    public mutating func removeSpot(_ id: UUID) throws {
        guard spots.contains(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This advertisement no longer exists")
        }
        guard !breaks.contains(where: { $0.locked && $0.spotIDs.contains(id) }) else {
            throw AudioToolError.invalid("Unlock the ad break containing this advertisement before deleting it")
        }
        try change { next in
            next.spots.removeAll { $0.id == id }
            for index in next.breaks.indices {
                next.breaks[index].spotIDs.removeAll { $0 == id }
            }
        }
    }

    public mutating func assign(_ spotID: UUID, to breakID: UUID) throws {
        let target = try editableBreakIndex(breakID)
        guard let value = spot(spotID) else {
            throw AudioToolError.invalid("This advertisement no longer exists")
        }
        let source = breaks.firstIndex(where: { $0.spotIDs.contains(spotID) })
        if let source {
            guard source != target else {
                throw AudioToolError.invalid("This advertisement is already in this ad break")
            }
            guard !breaks[source].locked else {
                throw AudioToolError.invalid("Unlock the original ad break before moving this advertisement")
            }
        }
        if let problem = placementProblem(spot: value, in: breaks[target]) {
            throw AudioToolError.invalid(problem)
        }
        try change { next in
            if let source { next.breaks[source].spotIDs.removeAll { $0 == spotID } }
            next.breaks[target].spotIDs.append(spotID)
        }
    }

    public mutating func unassign(_ spotID: UUID) throws {
        guard let index = breaks.firstIndex(where: { $0.spotIDs.contains(spotID) }) else {
            throw AudioToolError.invalid("This advertisement is not assigned to an ad break")
        }
        guard !breaks[index].locked else {
            throw AudioToolError.invalid("Unlock this ad break before removing its advertisements")
        }
        try change { $0.breaks[index].spotIDs.removeAll { $0 == spotID } }
    }

    public mutating func moveSpot(_ spotID: UUID, by offset: Int) throws {
        guard offset == -1 || offset == 1 else {
            throw AudioToolError.invalid("Move an advertisement one position at a time")
        }
        guard let index = breaks.firstIndex(where: { $0.spotIDs.contains(spotID) }),
              let position = breaks[index].spotIDs.firstIndex(of: spotID) else {
            throw AudioToolError.invalid("This advertisement is not assigned to an ad break")
        }
        guard !breaks[index].locked else {
            throw AudioToolError.invalid("Unlock this ad break before reordering its advertisements")
        }
        let destination = position + offset
        guard breaks[index].spotIDs.indices.contains(destination) else {
            throw AudioToolError.invalid("This advertisement cannot move further in that direction")
        }
        try change { $0.breaks[index].spotIDs.swapAt(position, destination) }
    }

    public mutating func setLocked(_ id: UUID, locked: Bool) throws {
        let index = try breakIndex(id)
        if locked && breaks[index].spotIDs.isEmpty {
            throw AudioToolError.invalid("Add an advertisement before locking this ad break")
        }
        try change { $0.breaks[index].locked = locked }
    }

    public mutating func configure(minimumSeparation: TimeInterval, separateCompetitors: Bool) throws {
        guard AudioToolText.validTime(minimumSeparation) else {
            throw AudioToolError.invalid("Enter a valid minimum separation between ad breaks")
        }
        try change {
            $0.minimumSeparation = minimumSeparation
            $0.separateCompetitors = separateCompetitors
        }
    }

    @discardableResult
    public mutating func autoFill() throws -> Int {
        var count = 0
        try change { next in
            let candidates = next.unassignedSpots.enumerated().sorted {
                if $0.element.priority != $1.element.priority {
                    return $0.element.priority > $1.element.priority
                }
                return $0.offset < $1.offset
            }.map { $0.element }
            for candidate in candidates {
                if let index = next.breaks.indices.first(where: {
                    !next.breaks[$0].locked &&
                    next.placementProblem(spot: candidate, in: next.breaks[$0]) == nil
                }) {
                    next.breaks[index].spotIDs.append(candidate.id)
                    count += 1
                }
            }
        }
        return count
    }

    @discardableResult
    public mutating func generateBreaks(count: Int, length: TimeInterval) throws -> Int {
        guard (1...20).contains(count) else {
            throw AudioToolError.invalid("Generate between 1 and 20 ad breaks")
        }
        guard AudioToolText.validTime(length), length >= 0.1 else {
            throw AudioToolError.invalid("An ad break must last at least 0.1 seconds")
        }
        let interval = audio.duration / Double(count)
        guard length <= interval else {
            throw AudioToolError.invalid("The episode is too short for this many ad breaks of that length")
        }
        var addedCount = 0
        try change { next in
            for index in 0..<count {
                let start = next.audio.start + interval * Double(index) + (interval - length) / 2
                let end = min(next.audio.end, start + length)
                let conflict = next.breaks.contains { existing in
                    if end <= existing.start {
                        return existing.start - end + 0.000001 < next.minimumSeparation
                    }
                    if start >= existing.end {
                        return start - existing.end + 0.000001 < next.minimumSeparation
                    }
                    return true
                }
                if !conflict {
                    next.breaks.append(PodcastAdBreak(title: "Generated Ad Break \(index + 1)", start: start, end: end))
                    addedCount += 1
                }
            }
            guard addedCount > 0 else {
                throw AudioToolError.invalid("Every generated ad break conflicts with an existing ad break")
            }
            next.breaks = Self.sorted(next.breaks)
        }
        return addedCount
    }

    public mutating func setFilter(_ value: PodcastAdBreakFilter) throws {
        try change { $0.filter = value }
    }

    public mutating func select(_ id: UUID) throws {
        guard let adBreak = visibleBreaks.first(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This ad break is hidden by the current filter or no longer exists")
        }
        try seekPlayback(to: adBreak.start)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                guard !next.breaks.contains(where: { $0.end > next.audio.end && $0.locked }) else {
                    throw AudioToolError.invalid("Unlock ad breaks beyond the end before removing them")
                }
                next.breaks.removeAll { $0.end > next.audio.end }
            }
            next.restart()
        }
    }

    public func documentData() throws -> Data {
        try validate()
        return try ListenerEntryValidation.encode(PodcastAdBreakDocument(
            format: "audio-player-podcast-ad-breaks", version: 1,
            minimumSeparation: minimumSeparation, separateCompetitors: separateCompetitors,
            spots: spots, breaks: breaks
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(PodcastAdBreakDocument.self, from: data)
        guard document.format == "audio-player-podcast-ad-breaks", document.version == 1 else {
            throw AudioToolError.invalid("This ad break format or version is not supported")
        }
        var imported = self
        imported.spots = document.spots
        imported.breaks = document.breaks
        imported.minimumSeparation = document.minimumSeparation
        imported.separateCompetitors = document.separateCompetitors
        try imported.validate()

        var mapping: [UUID: UUID] = [:]
        var newSpots: [PodcastAdSpot] = []
        for original in document.spots {
            var value = original
            value.id = UUID()
            mapping[original.id] = value.id
            newSpots.append(value)
        }
        var newBreaks: [PodcastAdBreak] = []
        for original in document.breaks {
            var value = original
            value.id = UUID()
            value.spotIDs = try original.spotIDs.map { id in
                guard let mapped = mapping[id] else {
                    throw AudioToolError.invalid("An imported ad break refers to a missing advertisement")
                }
                return mapped
            }
            newBreaks.append(value)
        }
        let finalSpots = newSpots
        let finalBreaks = newBreaks
        try change { next in
            if replacing && next.breaks.contains(where: { $0.locked }) {
                throw AudioToolError.invalid("Unlock all ad breaks before replacing them with an import")
            }
            if !replacing && (!next.breaks.isEmpty || !next.spots.isEmpty) {
                guard next.minimumSeparation == document.minimumSeparation,
                      next.separateCompetitors == document.separateCompetitors else {
                    throw AudioToolError.invalid("The imported ad breaks use different placement rules. Match the rules or replace existing entries")
                }
            }
            next.spots = (replacing ? [] : next.spots) + finalSpots
            next.breaks = Self.sorted((replacing ? [] : next.breaks) + finalBreaks)
            next.minimumSeparation = document.minimumSeparation
            next.separateCompetitors = document.separateCompetitors
            if replacing { next.restart() }
        }
    }

    public func csvData() -> Data {
        var rows = ["ad_break,start_seconds,end_seconds,locked,advertisement,advertiser,category,duration_seconds"]
        for adBreak in visibleBreaks {
            let values = assignedSpots(in: adBreak)
            if values.isEmpty {
                rows.append([
                    adBreak.title, String(adBreak.start), String(adBreak.end),
                    adBreak.locked ? "yes" : "no", "", "", "", ""
                ].map { ListenerCSV.field($0) }.joined(separator: ","))
            } else {
                for value in values {
                    rows.append([
                        adBreak.title, String(adBreak.start), String(adBreak.end),
                        adBreak.locked ? "yes" : "no", value.title, value.advertiser,
                        value.category, String(value.duration)
                    ].map { ListenerCSV.field($0) }.joined(separator: ","))
                }
            }
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}

extension PodcastAdBreaksProject {
    public var position: TimeInterval { timeline.position }

    mutating func change(_ body: (inout PodcastAdBreaksProject) throws -> Void) throws {
        var next = self
        let previous = playbackSegments
        try body(&next)
        try next.validate()
        let segments = next.playbackSegments
        if previous != segments {
            if segments.isEmpty {
                next.timeline = ListenerTimelinePlayback()
            } else if previous.isEmpty || next.timeline.finished || next.timeline.position == previous.first?.start {
                next.timeline.restart(segments, audio: next.audio)
            } else {
                next.timeline.reconcile(segments, audio: next.audio)
            }
        }
        try next.validate()
        self = next
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio, emptyMessage: "There are no ad breaks available with this filter")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the ad breaks")
    }

    public mutating func seekPlayback(to position: TimeInterval) throws {
        try timeline.seek(to: position, segments: playbackSegments, audio: audio)
    }

    public func playbackBoundaryChanged(from segment: AudioToolSegment) -> AudioProjectSeekAction {
        timeline.boundaryChanged(from: segment, segments: playbackSegments, audio: audio)
    }

    public func resolvedSeekPosition(for requested: TimeInterval) throws -> TimeInterval {
        try playbackCursor().position
    }
}
