import Foundation

public struct PodcastVersionAnchor: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var label: String
    public var original: TimeInterval
    public var revised: TimeInterval

    public init(id: UUID = UUID(), label: String, original: TimeInterval, revised: TimeInterval) {
        self.id = id
        self.label = label
        self.original = original
        self.revised = revised
    }
}

public struct PodcastVersionCut: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var label: String
    public var start: TimeInterval
    public var end: TimeInterval

    public init(id: UUID = UUID(), label: String, start: TimeInterval, end: TimeInterval) {
        self.id = id
        self.label = label
        self.start = start
        self.end = end
    }
}

public struct PodcastVersionMarker: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var position: TimeInterval

    public init(id: UUID = UUID(), title: String, position: TimeInterval) {
        self.id = id
        self.title = title
        self.position = position
    }
}

public struct PodcastVersionInterval: Equatable, Identifiable, Sendable {
    public var first: PodcastVersionAnchor
    public var second: PodcastVersionAnchor
    public var retainedDuration: TimeInterval

    public var id: UUID { first.id }

    public var rate: Double {
        (second.revised - first.revised) / retainedDuration
    }
}

public struct PodcastVersionDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var revisedTitle: String
    public var revisedDuration: TimeInterval
    public var anchors: [PodcastVersionAnchor]
    public var cuts: [PodcastVersionCut]
    public var markers: [PodcastVersionMarker]
}

public struct PodcastVersionAlignmentProject: AudioProject {
    public static let kindName = "podcast version alignment"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var revisedTitle = "Revised episode"
    public var revisedDuration: TimeInterval
    public var anchors: [PodcastVersionAnchor] = []
    public var cuts: [PodcastVersionCut] = []
    public var markers: [PodcastVersionMarker] = []
    public var timeline = ListenerTimelinePlayback()

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        self.revisedDuration = track.duration
        try validate()
    }

    public var hasEntries: Bool {
        !anchors.isEmpty || !cuts.isEmpty || !markers.isEmpty
    }

    public var playbackSegments: [AudioToolSegment] {
        let retained = ListenerTimelinePlayback.complement(
            audio: audio, excluding: cuts.map { ListenerTimeRange($0.start, $0.end) }
        )
        if markers.isEmpty { return retained }
        var ranges: [ListenerTimeRange] = []
        for marker in markers {
            let end = min(audio.end, marker.position + 10)
            let start = max(audio.start, min(marker.position, end - 0.1))
            for segment in retained {
                let a = max(start, segment.start)
                let b = min(end, segment.end)
                if b > a { ranges.append(ListenerTimeRange(a, b)) }
            }
        }
        return ListenerTimelinePlayback.merged(audio: audio, ranges: ranges)
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        try ListenerEntryValidation.text(revisedTitle, label: "revised episode title", limit: 200)
        guard AudioToolText.validTime(revisedDuration), revisedDuration >= 0.1 else {
            throw AudioToolError.invalid("Enter a revised episode duration of at least 0.1 seconds")
        }
        guard anchors.count <= 100, cuts.count <= 100, markers.count <= 200 else {
            throw AudioToolError.invalid("Save up to 100 anchors, 100 removed sections, and 200 markers")
        }
        guard Set(anchors.map { $0.id }).count == anchors.count,
              Set(cuts.map { $0.id }).count == cuts.count,
              Set(markers.map { $0.id }).count == markers.count else {
            throw AudioToolError.invalid("Alignment entries must have unique identifiers")
        }
        for (index, cut) in cuts.enumerated() {
            try ListenerEntryValidation.text(cut.label, label: "removed section name")
            try ListenerEntryValidation.range(start: cut.start, end: cut.end, audio: audio)
            if index > 0 && cuts[index - 1].end > cut.start {
                throw AudioToolError.invalid("Removed sections must be in time order and cannot overlap")
            }
        }
        for (index, anchor) in anchors.enumerated() {
            try ListenerEntryValidation.text(anchor.label, label: "anchor name")
            guard anchor.original.isFinite, anchor.original >= audio.start, anchor.original <= audio.end,
                  anchor.revised.isFinite, anchor.revised >= 0, anchor.revised <= revisedDuration else {
                throw AudioToolError.invalid("Each anchor must be inside both versions of the episode")
            }
            guard !cuts.contains(where: { anchor.original >= $0.start && anchor.original < $0.end }) else {
                throw AudioToolError.invalid("An anchor cannot be inside a removed section")
            }
            if index > 0 {
                let previous = anchors[index - 1]
                guard anchor.original > previous.original, anchor.revised > previous.revised else {
                    throw AudioToolError.invalid("Anchors must move forward in both versions of the episode")
                }
            }
        }
        for (index, marker) in markers.enumerated() {
            try ListenerEntryValidation.text(marker.title, label: "marker title")
            guard marker.position.isFinite, marker.position >= audio.start, marker.position < audio.end else {
                throw AudioToolError.invalid("Each marker must be inside the original episode")
            }
            if index > 0 && markers[index - 1].position > marker.position {
                throw AudioToolError.invalid("Markers must be in time order")
            }
        }
    }

    private func retainedLength(from start: TimeInterval, to end: TimeInterval) -> TimeInterval {
        guard end > start else { return 0 }
        var length = end - start
        for cut in cuts {
            let overlap = min(end, cut.end) - max(start, cut.start)
            if overlap > 0 { length -= overlap }
        }
        return max(0, length)
    }

    public var intervals: [PodcastVersionInterval] {
        guard anchors.count >= 2 else { return [] }
        return (0..<(anchors.count - 1)).map { index in
            let a = anchors[index]
            let b = anchors[index + 1]
            return PodcastVersionInterval(
                first: a, second: b,
                retainedDuration: retainedLength(from: a.original, to: b.original)
            )
        }
    }

    public func cut(at position: TimeInterval) -> PodcastVersionCut? {
        cuts.first { position >= $0.start && position < $0.end }
    }

    public func revisedTime(for original: TimeInterval) throws -> TimeInterval {
        guard original.isFinite, original >= audio.start, original <= audio.end else {
            throw AudioToolError.invalid("Choose a position inside the original episode")
        }
        if let removed = cut(at: original) {
            throw AudioToolError.invalid("This position was removed in the revised episode: \(removed.label)")
        }
        if let exact = anchors.first(where: { $0.original == original }) {
            return exact.revised
        }
        guard let interval = intervals.first(where: {
            original > $0.first.original && original < $0.second.original
        }) else {
            throw AudioToolError.invalid("Add anchors before and after this position")
        }
        let fraction = retainedLength(from: interval.first.original, to: original) / interval.retainedDuration
        return interval.first.revised + fraction * (interval.second.revised - interval.first.revised)
    }

    public func originalTime(for revised: TimeInterval) throws -> TimeInterval {
        guard revised.isFinite, revised >= 0, revised <= revisedDuration else {
            throw AudioToolError.invalid("Choose a position inside the revised episode")
        }
        if let exact = anchors.first(where: { $0.revised == revised }) {
            return exact.original
        }
        guard let interval = intervals.first(where: {
            revised > $0.first.revised && revised < $0.second.revised
        }) else {
            throw AudioToolError.invalid("Add anchors before and after this position")
        }
        let fraction = (revised - interval.first.revised) / (interval.second.revised - interval.first.revised)
        var remaining = fraction * interval.retainedDuration
        var cursor = interval.first.original
        for removed in cuts where removed.end > cursor && removed.start < interval.second.original {
            let available = max(0, removed.start - cursor)
            if remaining < available { return cursor + remaining }
            remaining -= available
            cursor = max(cursor, removed.end)
        }
        return min(interval.second.original, cursor + remaining)
    }

    public func unusualIntervals(tolerance: Double = 0.1) -> [PodcastVersionInterval] {
        guard tolerance.isFinite, tolerance >= 0 else { return [] }
        return intervals.filter { abs($0.rate - 1) > tolerance }
    }

    public mutating func configureRevised(title: String, duration: TimeInterval) throws {
        let cleaned = try AudioToolText.name(title, label: "revised episode title")
        try change { next in
            next.revisedTitle = cleaned
            next.revisedDuration = duration
        }
    }

    public mutating func useLibraryVersion(_ track: AudioTrack) throws {
        let segment = AudioToolSegment(track: track)
        try segment.validate()
        let title = AudioToolText.clean(segment.sourceTitle)
        try configureRevised(title: title.isEmpty ? "Revised episode" : title, duration: track.duration)
    }

    public mutating func addEndpointAnchors() throws {
        guard anchors.isEmpty else {
            throw AudioToolError.invalid("Add endpoint anchors only when there are no anchors")
        }
        guard !cuts.contains(where: { $0.start == audio.start }) else {
            throw AudioToolError.invalid("The beginning of the episode is inside a removed section")
        }
        try change { next in
            next.anchors = [
                PodcastVersionAnchor(label: "Beginning", original: next.audio.start, revised: 0),
                PodcastVersionAnchor(label: "End", original: next.audio.end, revised: next.revisedDuration)
            ]
        }
    }

    public mutating func saveAnchor(_ value: PodcastVersionAnchor) throws {
        var cleaned = value
        cleaned.label = try AudioToolText.name(value.label, label: "anchor name")
        let saved = cleaned
        try change { next in
            if let index = next.anchors.firstIndex(where: { $0.id == saved.id }) {
                next.anchors[index] = saved
            } else {
                next.anchors.append(saved)
            }
            next.anchors.sort { $0.original < $1.original }
        }
    }

    public mutating func saveCut(_ value: PodcastVersionCut) throws {
        var cleaned = value
        cleaned.label = try AudioToolText.name(value.label, label: "removed section name")
        let saved = cleaned
        try change { next in
            if let index = next.cuts.firstIndex(where: { $0.id == saved.id }) {
                next.cuts[index] = saved
            } else {
                next.cuts.append(saved)
            }
            next.cuts.sort { $0.start < $1.start }
        }
    }

    public mutating func saveMarker(_ value: PodcastVersionMarker) throws {
        var cleaned = value
        cleaned.title = try AudioToolText.name(value.title, label: "marker title")
        let saved = cleaned
        try change { next in
            if let index = next.markers.firstIndex(where: { $0.id == saved.id }) {
                next.markers[index] = saved
            } else {
                next.markers.append(saved)
            }
            next.markers = Self.sortedMarkers(next.markers)
        }
    }

    private static func sortedMarkers(_ values: [PodcastVersionMarker]) -> [PodcastVersionMarker] {
        values.enumerated().sorted {
            $0.element.position == $1.element.position ? $0.offset < $1.offset :
                $0.element.position < $1.element.position
        }.map { $0.element }
    }

    public mutating func addMarkers(from text: String) throws {
        let rows = text.components(separatedBy: .newlines)
            .map { AudioToolText.clean($0) }.filter { !$0.isEmpty }
        guard !rows.isEmpty, rows.count <= 200 else {
            throw AudioToolError.invalid("Enter between 1 and 200 marker lines")
        }
        var added: [PodcastVersionMarker] = []
        for (index, row) in rows.enumerated() {
            guard let separator = row.firstIndex(of: "|") else {
                throw AudioToolError.invalid("Line \(index + 1) must use the format time | title")
            }
            let time = try AudioToolText.parse(String(row[..<separator]))
            let title = try AudioToolText.name(String(row[row.index(after: separator)...]), label: "marker title")
            added.append(PodcastVersionMarker(title: title, position: time))
        }
        let saved = added
        try change { next in
            next.markers = Self.sortedMarkers(next.markers + saved)
        }
    }

    public mutating func removeAnchor(_ id: UUID) throws {
        guard anchors.contains(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This anchor no longer exists")
        }
        try change { $0.anchors.removeAll { $0.id == id } }
    }

    public mutating func removeCut(_ id: UUID) throws {
        guard cuts.contains(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This removed section no longer exists")
        }
        try change { $0.cuts.removeAll { $0.id == id } }
    }

    public mutating func removeMarker(_ id: UUID) throws {
        guard markers.contains(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This marker no longer exists")
        }
        try change { $0.markers.removeAll { $0.id == id } }
    }

    public mutating func shiftRevisedAnchors(by offset: TimeInterval) throws {
        guard offset.isFinite, !anchors.isEmpty else {
            throw AudioToolError.invalid("Enter a valid offset and add at least one anchor")
        }
        try change { next in
            for index in next.anchors.indices {
                next.anchors[index].revised += offset
            }
        }
    }

    public mutating func select(_ id: UUID) throws {
        guard let marker = markers.first(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This marker no longer exists")
        }
        try seekPlayback(to: marker.position)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                next.anchors.removeAll { $0.original > next.audio.end }
                next.cuts.removeAll { $0.end > next.audio.end }
                next.markers.removeAll { $0.position >= next.audio.end }
            }
            next.restart()
        }
    }

    public func documentData() throws -> Data {
        try validate()
        return try ListenerEntryValidation.encode(PodcastVersionDocument(
            format: "audio-player-podcast-version-alignment", version: 1,
            revisedTitle: revisedTitle, revisedDuration: revisedDuration,
            anchors: anchors, cuts: cuts, markers: markers
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        var document = try ListenerEntryValidation.decode(PodcastVersionDocument.self, from: data)
        guard document.format == "audio-player-podcast-version-alignment", document.version == 1 else {
            throw AudioToolError.invalid("This version alignment format or version is not supported")
        }
        var checked = self
        checked.revisedTitle = document.revisedTitle
        checked.revisedDuration = document.revisedDuration
        checked.anchors = document.anchors
        checked.cuts = document.cuts
        checked.markers = document.markers
        try checked.validate()
        if !replacing && hasEntries && document.revisedDuration != revisedDuration {
            throw AudioToolError.invalid("The imported alignment uses a different revised duration. Replace existing entries or match the duration first")
        }
        document.anchors = document.anchors.map { var value = $0; value.id = UUID(); return value }
        document.cuts = document.cuts.map { var value = $0; value.id = UUID(); return value }
        document.markers = document.markers.map { var value = $0; value.id = UUID(); return value }
        let imported = document
        let overwrite = replacing || !hasEntries
        try change { next in
            if overwrite {
                next.revisedTitle = imported.revisedTitle
                next.revisedDuration = imported.revisedDuration
                next.anchors = imported.anchors
                next.cuts = imported.cuts
                next.markers = imported.markers
                next.restart()
            } else {
                next.anchors = (next.anchors + imported.anchors).sorted { $0.original < $1.original }
                next.cuts = (next.cuts + imported.cuts).sorted { $0.start < $1.start }
                next.markers = Self.sortedMarkers(next.markers + imported.markers)
            }
        }
    }

    public func csvData() -> Data {
        var rows = ["marker,original_seconds,revised_seconds,status"]
        for marker in markers {
            var mapped = ""
            var status = "mapped"
            do {
                mapped = String(try revisedTime(for: marker.position))
            } catch {
                status = error.localizedDescription
            }
            rows.append([marker.title, String(marker.position), mapped, status]
                .map { ListenerCSV.field($0) }.joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}

extension PodcastVersionAlignmentProject {
    public var position: TimeInterval { timeline.position }

    mutating func change(_ body: (inout PodcastVersionAlignmentProject) throws -> Void) throws {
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
        try timeline.prepare(playbackSegments, audio: audio, emptyMessage: "There is no retained audio available")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the alignment markers")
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
