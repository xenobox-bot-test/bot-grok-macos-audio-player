import Foundation

public enum PodcastCutReason: String, Codable, CaseIterable, Identifiable, Sendable {
    case filler
    case mistake
    case repetition
    case offTopic
    case technical

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .filler: return "Filler"
        case .mistake: return "Mistake"
        case .repetition: return "Repetition"
        case .offTopic: return "Off Topic"
        case .technical: return "Technical Problem"
        }
    }
}

public enum PodcastCutStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case proposed
    case approved
    case rejected

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .proposed: return "Proposed"
        case .approved: return "Approved"
        case .rejected: return "Rejected"
        }
    }
}

public enum PodcastCutMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case edited
    case removed
    case proposed

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .edited: return "Edited Episode"
        case .removed: return "Removed Audio"
        case .proposed: return "Proposed Cuts"
        }
    }
}

public struct PodcastCut: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var reason: PodcastCutReason
    public var status: PodcastCutStatus
    public var importance: Int
    public var notes: String

    public init(id: UUID = UUID(), title: String = "", start: TimeInterval = 0,
                end: TimeInterval = 5, reason: PodcastCutReason = .filler,
                status: PodcastCutStatus = .proposed, importance: Int = 3, notes: String = "") {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.reason = reason
        self.status = status
        self.importance = importance
        self.notes = notes
    }

    public var duration: TimeInterval { end - start }

    public func cleaned() -> PodcastCut {
        var value = self
        value.title = AudioToolText.clean(title)
        value.notes = AudioToolText.clean(notes)
        return value
    }

    public func validate(audio: AudioToolSegment) throws {
        try ListenerEntryValidation.range(start: start, end: end, audio: audio)
        try ListenerEntryValidation.text(title, label: "cut title", limit: 200)
        try ListenerEntryValidation.note(notes, limit: 2000)
        guard (1...5).contains(importance) else {
            throw AudioToolError.invalid("Content importance must be between 1 and 5")
        }
    }
}

public struct PodcastProtectedRange: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var start: TimeInterval
    public var end: TimeInterval

    public init(id: UUID = UUID(), title: String, start: TimeInterval, end: TimeInterval) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
    }
}

public struct PodcastEditedRange: Equatable, Identifiable, Sendable {
    public var sourceStart: TimeInterval
    public var sourceEnd: TimeInterval
    public var editedStart: TimeInterval

    public var id: TimeInterval { sourceStart }
    public var duration: TimeInterval { sourceEnd - sourceStart }
    public var editedEnd: TimeInterval { editedStart + duration }
}

public struct PodcastCutDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var targetDuration: TimeInterval
    public var cuts: [PodcastCut]
    public var protectedRanges: [PodcastProtectedRange]
}

public struct PodcastCutPlanProject: AudioProject {
    public static let kindName = "podcast cut plan"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var cuts: [PodcastCut] = []
    public var protectedRanges: [PodcastProtectedRange] = []
    public var targetDuration: TimeInterval
    public var mode = PodcastCutMode.edited
    public var timeline = ListenerTimelinePlayback()

    public var position: TimeInterval { timeline.position }

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        self.targetDuration = track.duration
        try validate()
    }

    private static func union(_ ranges: [ListenerTimeRange]) -> [ListenerTimeRange] {
        let sorted = ranges.filter { $0.end > $0.start }.sorted {
            $0.start == $1.start ? $0.end < $1.end : $0.start < $1.start
        }
        var result: [ListenerTimeRange] = []
        for range in sorted {
            if let last = result.last, range.start <= last.end {
                result[result.count - 1].end = max(last.end, range.end)
            } else {
                result.append(range)
            }
        }
        return result
    }

    private static func length(_ ranges: [ListenerTimeRange]) -> TimeInterval {
        union(ranges).reduce(0) { $0 + $1.end - $1.start }
    }

    private func ranges(_ status: PodcastCutStatus) -> [ListenerTimeRange] {
        cuts.filter { $0.status == status }.map { ListenerTimeRange($0.start, $0.end) }
    }

    public var editedTimeline: [PodcastEditedRange] {
        let removed = Self.union(ranges(.approved))
        var kept: [ListenerTimeRange] = []
        var cursor = audio.start
        for range in removed {
            if range.start > cursor {
                kept.append(ListenerTimeRange(cursor, range.start))
            }
            cursor = max(cursor, range.end)
        }
        if cursor < audio.end {
            kept.append(ListenerTimeRange(cursor, audio.end))
        }
        var result: [PodcastEditedRange] = []
        var offset: TimeInterval = 0
        for range in kept where range.end - range.start >= 0.1 - 0.000001 {
            result.append(PodcastEditedRange(sourceStart: range.start, sourceEnd: range.end,
                                             editedStart: offset))
            offset += range.end - range.start
        }
        return result
    }

    public var editedDuration: TimeInterval {
        editedTimeline.last?.editedEnd ?? 0
    }

    public var removedDuration: TimeInterval {
        max(0, audio.duration - editedDuration)
    }

    public var excessDuration: TimeInterval {
        max(0, editedDuration - targetDuration)
    }

    public func editedTime(for source: TimeInterval) throws -> TimeInterval {
        guard source.isFinite, source >= audio.start, source <= audio.end else {
            throw AudioToolError.invalid("Choose a position inside the original episode")
        }
        for range in editedTimeline {
            if source < range.sourceStart { return range.editedStart }
            if source <= range.sourceEnd {
                return range.editedStart + source - range.sourceStart
            }
        }
        return editedDuration
    }

    public func sourceTime(for edited: TimeInterval) throws -> TimeInterval {
        let timeline = editedTimeline
        guard !timeline.isEmpty else {
            throw AudioToolError.invalid("The edited episode contains no playable audio")
        }
        guard edited.isFinite, edited >= 0, edited <= editedDuration else {
            throw AudioToolError.invalid("Choose a position inside the edited episode")
        }
        for range in timeline where edited < range.editedEnd {
            return range.sourceStart + edited - range.editedStart
        }
        return timeline[timeline.count - 1].sourceEnd
    }

    public var suggestedCuts: [PodcastCut] {
        var removed = ranges(.approved)
        var needed = excessDuration
        var result: [PodcastCut] = []
        let candidates = cuts.enumerated().filter { item in
            item.element.status == .proposed && !protectedRanges.contains {
                Self.overlaps(item.element.start, item.element.end, $0.start, $0.end)
            }
        }
        while needed > 0.000001 {
            var best: (index: Int, cut: PodcastCut, saving: TimeInterval)?
            removed = Self.union(removed)
            let chosenIDs = Set(result.map { $0.id })
            for candidate in candidates where !chosenIDs.contains(candidate.element.id) {
                let cut = candidate.element
                var saving = cut.duration
                for range in removed {
                    saving -= max(0, min(cut.end, range.end) - max(cut.start, range.start))
                }
                guard saving > 0.000001 else { continue }
                if let current = best {
                    if cut.importance < current.cut.importance {
                        best = (candidate.offset, cut, saving)
                    } else if cut.importance == current.cut.importance {
                        let cutFits = saving >= needed - 0.000001
                        let currentFits = current.saving >= needed - 0.000001
                        if cutFits && currentFits {
                            if saving < current.saving {
                                best = (candidate.offset, cut, saving)
                            }
                        } else if cutFits || (!currentFits && saving > current.saving) {
                            best = (candidate.offset, cut, saving)
                        }
                    }
                } else {
                    best = (candidate.offset, cut, saving)
                }
            }
            guard let chosen = best else { break }
            result.append(chosen.cut)
            removed.append(ListenerTimeRange(chosen.cut.start, chosen.cut.end))
            needed -= chosen.saving
        }
        return result
    }

    private static func overlaps(_ a: TimeInterval, _ b: TimeInterval,
                                 _ c: TimeInterval, _ d: TimeInterval) -> Bool {
        a < d && c < b
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        guard targetDuration.isFinite, targetDuration >= 0.1, targetDuration <= 10_000_000 else {
            throw AudioToolError.invalid("The target duration must be at least 0.1 seconds and no more than 10,000,000 seconds")
        }
        guard cuts.count <= 300, Set(cuts.map { $0.id }).count == cuts.count else {
            throw AudioToolError.invalid("Save up to 300 cuts with unique identifiers")
        }
        guard protectedRanges.count <= 100,
              Set(protectedRanges.map { $0.id }).count == protectedRanges.count else {
            throw AudioToolError.invalid("Save up to 100 protected ranges with unique identifiers")
        }
        for (index, cut) in cuts.enumerated() {
            try cut.validate(audio: audio)
            if index > 0 && cuts[index - 1].start > cut.start {
                throw AudioToolError.invalid("Cuts must be in time order")
            }
        }
        for (index, range) in protectedRanges.enumerated() {
            try ListenerEntryValidation.range(start: range.start, end: range.end, audio: audio)
            try ListenerEntryValidation.text(range.title, label: "protected range title", limit: 200)
            if index > 0 && protectedRanges[index - 1].start > range.start {
                throw AudioToolError.invalid("Protected ranges must be in time order")
            }
            if let conflict = cuts.first(where: {
                $0.status == .approved && Self.overlaps($0.start, $0.end, range.start, range.end)
            }) {
                throw AudioToolError.invalid("The approved cut \(conflict.title) overlaps the protected range \(range.title)")
            }
        }
    }

    public var playbackSegments: [AudioToolSegment] {
        switch mode {
        case .edited:
            return editedTimeline.map { range in
                var segment = audio
                segment.start = range.sourceStart
                segment.end = range.sourceEnd
                return segment
            }
        case .removed:
            return ListenerTimelinePlayback.merged(audio: audio, ranges: ranges(.approved))
        case .proposed:
            return ListenerTimelinePlayback.merged(audio: audio, ranges: ranges(.proposed))
        }
    }

    private mutating func change(_ body: (inout PodcastCutPlanProject) throws -> Void) throws {
        var next = self
        let previous = playbackSegments
        let atBeginning = !timeline.finished &&
            (previous.first == nil || timeline.position == previous.first?.start)
        try body(&next)
        next.cuts = next.cuts.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset :
                $0.element.start < $1.element.start
        }.map { $0.element }
        next.protectedRanges = next.protectedRanges.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset :
                $0.element.start < $1.element.start
        }.map { $0.element }
        try next.validate()
        let segments = next.playbackSegments
        if segments.isEmpty {
            next.timeline = ListenerTimelinePlayback()
            next.timeline.position = next.audio.start
        } else if atBeginning && previous.first?.start != segments.first?.start {
            next.restart()
        } else if next.timeline.finished {
            if !segments.contains(where: { $0.end == next.timeline.position }) {
                next.timeline.finished = false
                next.timeline.reconcile(segments, audio: next.audio)
            }
        } else {
            next.timeline.reconcile(segments, audio: next.audio)
        }
        try next.validate()
        self = next
    }

    private func index(of id: UUID) throws -> Int {
        guard let index = cuts.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This cut no longer exists")
        }
        return index
    }

    public mutating func save(_ cut: PodcastCut) throws {
        let value = cut.cleaned()
        try change { next in
            if let index = next.cuts.firstIndex(where: { $0.id == value.id }) {
                var updated = value
                updated.status = next.cuts[index].status
                next.cuts[index] = updated
            } else {
                next.cuts.append(value)
            }
        }
    }

    public mutating func setStatus(_ id: UUID, _ status: PodcastCutStatus) throws {
        let index = try index(of: id)
        try change { $0.cuts[index].status = status }
    }

    public mutating func remove(_ id: UUID) throws {
        let index = try index(of: id)
        try change { $0.cuts.remove(at: index) }
    }

    @discardableResult
    public mutating func split(_ id: UUID, at time: TimeInterval) throws -> UUID {
        let index = try index(of: id)
        let cut = cuts[index]
        guard time.isFinite, time - cut.start >= 0.1 - 0.000001,
              cut.end - time >= 0.1 - 0.000001 else {
            throw AudioToolError.invalid("Split the cut so that both parts last at least 0.1 seconds")
        }
        var second = cut
        second.id = UUID()
        second.start = time
        try change { next in
            next.cuts[index].end = time
            next.cuts.insert(second, at: index + 1)
        }
        return second.id
    }

    @discardableResult
    public mutating func mergeConnectedCuts() throws -> Int {
        var merged: [PodcastCut] = []
        var count = 0
        for cut in cuts {
            if let index = merged.lastIndex(where: {
                $0.status == cut.status && $0.reason == cut.reason &&
                $0.importance == cut.importance && cut.start <= $0.end && cut.end >= $0.start
            }) {
                merged[index].end = max(merged[index].end, cut.end)
                var notes = merged[index].notes
                for addition in [cut.title, cut.notes] where !addition.isEmpty {
                    let combined = notes.isEmpty ? addition : notes + "\n" + addition
                    if combined.count <= 2000 && !notes.components(separatedBy: "\n").contains(addition) {
                        notes = combined
                    }
                }
                merged[index].notes = AudioToolText.clean(notes)
                count += 1
            } else {
                merged.append(cut)
            }
        }
        if count > 0 {
            try change { $0.cuts = merged }
        }
        return count
    }

    public mutating func protect(_ range: PodcastProtectedRange) throws {
        var value = range
        value.title = AudioToolText.clean(value.title)
        try change { next in
            if let index = next.protectedRanges.firstIndex(where: { $0.id == value.id }) {
                next.protectedRanges[index] = value
            } else {
                next.protectedRanges.append(value)
            }
        }
    }

    public mutating func unprotect(_ id: UUID) throws {
        guard protectedRanges.contains(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This protected range no longer exists")
        }
        try change { $0.protectedRanges.removeAll { $0.id == id } }
    }

    public mutating func setTargetDuration(_ duration: TimeInterval) throws {
        try change { $0.targetDuration = duration }
    }

    @discardableResult
    public mutating func applySuggestions() throws -> Int {
        let ids = Set(suggestedCuts.map { $0.id })
        guard !ids.isEmpty else {
            throw AudioToolError.invalid("There are no proposed cuts to apply toward the target duration")
        }
        try change { next in
            for index in next.cuts.indices where ids.contains(next.cuts[index].id) {
                next.cuts[index].status = .approved
            }
        }
        return ids.count
    }

    public mutating func configure(mode: PodcastCutMode) throws {
        try change { next in
            if next.mode != mode {
                next.mode = mode
                next.restart()
            }
        }
    }

    public func playbackStart(for id: UUID) -> TimeInterval? {
        guard let cut = cuts.first(where: { $0.id == id }), mode != .edited else { return nil }
        if mode == .removed && cut.status != .approved { return nil }
        if mode == .proposed && cut.status != .proposed { return nil }
        return playbackSegments.contains(where: { $0.start <= cut.start && $0.end > cut.start })
            ? cut.start : nil
    }

    public mutating func select(_ id: UUID) throws {
        guard let start = playbackStart(for: id) else {
            throw AudioToolError.invalid("Switch to the playback mode that includes this cut")
        }
        try seekPlayback(to: start)
    }

    public mutating func seekEdited(to time: TimeInterval) throws {
        let source = try sourceTime(for: time)
        guard time < editedDuration else {
            throw AudioToolError.invalid("Choose a position before the end of the edited episode")
        }
        var next = self
        next.mode = .edited
        try next.timeline.seek(to: source, segments: next.playbackSegments, audio: next.audio)
        try next.validate()
        self = next
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                next.cuts.removeAll { $0.end > next.audio.end }
                next.protectedRanges.removeAll { $0.end > next.audio.end }
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio,
                             emptyMessage: "There is no audio available in this cut plan mode")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the cut plan")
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

    public func documentData() throws -> Data {
        try validate()
        return try ListenerEntryValidation.encode(PodcastCutDocument(
            format: "audio-player-podcast-cut-plan", version: 1,
            targetDuration: targetDuration, cuts: cuts, protectedRanges: protectedRanges
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(PodcastCutDocument.self, from: data)
        guard document.format == "audio-player-podcast-cut-plan", document.version == 1 else {
            throw AudioToolError.invalid("This cut plan format or version is not supported")
        }
        var imported = self
        imported.cuts = document.cuts.map { $0.cleaned() }
        imported.protectedRanges = document.protectedRanges.map {
            var value = $0
            value.title = AudioToolText.clean(value.title)
            return value
        }
        imported.targetDuration = document.targetDuration
        imported.timeline = ListenerTimelinePlayback()
        imported.timeline.position = audio.start
        try imported.validate()
        let newCuts = imported.cuts.map { cut -> PodcastCut in
            var value = cut
            value.id = UUID()
            return value
        }
        let newProtected = imported.protectedRanges.map { range -> PodcastProtectedRange in
            var value = range
            value.id = UUID()
            return value
        }
        try change { next in
            next.cuts = (replacing ? [] : next.cuts) + newCuts
            next.protectedRanges = (replacing ? [] : next.protectedRanges) + newProtected
            if replacing {
                next.targetDuration = document.targetDuration
                next.restart()
            }
        }
    }

    public func csvData() -> Data {
        var rows = ["type,title,source_start_seconds,source_end_seconds,edited_start_seconds,status,reason,notes"]
        for range in editedTimeline {
            rows.append([
                "kept", "", String(range.sourceStart), String(range.sourceEnd),
                String(range.editedStart), "", "", ""
            ].map { ListenerCSV.field($0) }.joined(separator: ","))
        }
        for cut in cuts {
            rows.append([
                "cut", cut.title, String(cut.start), String(cut.end), "",
                cut.status.title, cut.reason.title, cut.notes
            ].map { ListenerCSV.field($0) }.joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}
