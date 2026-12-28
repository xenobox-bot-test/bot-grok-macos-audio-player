import Foundation

public enum PodcastShotFraming: String, Codable, CaseIterable, Identifiable, Sendable {
    case wide
    case medium
    case closeUp
    case overShoulder
    case screen

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .wide: return "Wide"
        case .medium: return "Medium"
        case .closeUp: return "Close-Up"
        case .overShoulder: return "Over the Shoulder"
        case .screen: return "Screen Capture"
        }
    }
}

public enum PodcastShotTransition: String, Codable, CaseIterable, Identifiable, Sendable {
    case cut
    case dissolve
    case fade

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .cut: return "Cut"
        case .dissolve: return "Dissolve"
        case .fade: return "Fade"
        }
    }
}

public enum PodcastShotStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case planned
    case filmed
    case approved

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .planned: return "Planned"
        case .filmed: return "Filmed"
        case .approved: return "Approved"
        }
    }
}

public enum PodcastShotFilter: String, Codable, CaseIterable, Identifiable, Sendable {
    case all
    case unassigned
    case issues
    case approved

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All Shots"
        case .unassigned: return "Without Camera"
        case .issues: return "With Issues"
        case .approved: return "Approved"
        }
    }
}

public struct PodcastVideoCamera: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var framings: [PodcastShotFraming]
    public var enabled: Bool

    public init(id: UUID = UUID(), name: String = "",
                framings: [PodcastShotFraming] = PodcastShotFraming.allCases, enabled: Bool = true) {
        self.id = id
        self.name = name
        self.framings = framings
        self.enabled = enabled
    }
}

public struct PodcastVideoShot: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var cameraID: UUID?
    public var framing: PodcastShotFraming
    public var transition: PodcastShotTransition
    public var notes: String
    public var status: PodcastShotStatus

    public init(id: UUID = UUID(), title: String = "", start: TimeInterval = 0, end: TimeInterval = 5,
                cameraID: UUID? = nil, framing: PodcastShotFraming = .wide,
                transition: PodcastShotTransition = .cut, notes: String = "") {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.cameraID = cameraID
        self.framing = framing
        self.transition = transition
        self.notes = notes
        self.status = .planned
    }
}

public struct PodcastVideoShotsDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var maximumShotLength: TimeInterval
    public var cameras: [PodcastVideoCamera]
    public var shots: [PodcastVideoShot]
}

public struct PodcastVideoShotsProject: AudioProject {
    public static let kindName = "podcast video shots"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var cameras: [PodcastVideoCamera] = []
    public var shots: [PodcastVideoShot] = []
    public var maximumShotLength: TimeInterval = 30
    public var filter = PodcastShotFilter.all
    public var timeline = ListenerTimelinePlayback()

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public func camera(_ id: UUID?) -> PodcastVideoCamera? {
        guard let id else { return nil }
        return cameras.first { $0.id == id }
    }

    public func issues(for shot: PodcastVideoShot) -> [String] {
        var result: [String] = []
        if let current = camera(shot.cameraID) {
            if !current.enabled {
                result.append("\(current.name) is unavailable")
            }
            if !current.framings.contains(shot.framing) {
                result.append("\(current.name) does not support \(shot.framing.title.lowercased()) framing")
            }
        } else {
            result.append("No camera assigned")
        }
        if shot.end - shot.start > maximumShotLength + 0.000001 {
            result.append("Longer than the maximum shot length")
        }
        if let index = shots.firstIndex(where: { $0.id == shot.id }), index > 0 {
            let previous = shots[index - 1]
            if abs(previous.end - shot.start) < 0.000001,
               shot.transition == .cut, let cameraID = shot.cameraID,
               previous.cameraID == cameraID, previous.framing == shot.framing {
                result.append("Jump cut from the previous shot")
            }
        }
        return result
    }

    public var gaps: [ListenerTimeRange] {
        var result: [ListenerTimeRange] = []
        var cursor = audio.start
        for shot in shots {
            if shot.start - cursor >= 0.1 - 0.000001 {
                result.append(ListenerTimeRange(cursor, shot.start))
            }
            cursor = shot.end
        }
        if audio.end - cursor >= 0.1 - 0.000001 {
            result.append(ListenerTimeRange(cursor, audio.end))
        }
        return result
    }

    public var visibleShots: [PodcastVideoShot] {
        shots.filter { shot in
            switch filter {
            case .all: return true
            case .unassigned: return shot.cameraID == nil
            case .issues: return !issues(for: shot).isEmpty
            case .approved: return shot.status == .approved
            }
        }
    }

    public var playbackSegments: [AudioToolSegment] {
        ListenerTimelinePlayback.merged(
            audio: audio, ranges: visibleShots.map { ListenerTimeRange($0.start, $0.end) }
        )
    }

    public func usage(of cameraID: UUID) -> TimeInterval {
        shots.filter { $0.cameraID == cameraID }.reduce(0) { $0 + ($1.end - $1.start) }
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        guard AudioToolText.validTime(maximumShotLength), maximumShotLength >= 0.1 else {
            throw AudioToolError.invalid("The maximum shot length must be at least 0.1 seconds")
        }
        guard cameras.count <= 30, Set(cameras.map { $0.id }).count == cameras.count else {
            throw AudioToolError.invalid("Save up to 30 cameras with unique identifiers")
        }
        guard shots.count <= 300, Set(shots.map { $0.id }).count == shots.count else {
            throw AudioToolError.invalid("Save up to 300 shots with unique identifiers")
        }
        var names = Set<String>()
        for value in cameras {
            try ListenerEntryValidation.text(value.name, label: "camera name", limit: 100)
            guard names.insert(value.name.lowercased()).inserted else {
                throw AudioToolError.invalid("Each camera must have a different name")
            }
            guard !value.framings.isEmpty, Set(value.framings).count == value.framings.count else {
                throw AudioToolError.invalid("Choose at least one framing for each camera without repeating framings")
            }
        }
        for (index, shot) in shots.enumerated() {
            try ListenerEntryValidation.text(shot.title, label: "shot title", limit: 200)
            try ListenerEntryValidation.note(shot.notes)
            try ListenerEntryValidation.range(start: shot.start, end: shot.end, audio: audio)
            if let cameraID = shot.cameraID, camera(cameraID) == nil {
                throw AudioToolError.invalid("A shot refers to a camera that no longer exists")
            }
            if index > 0 && shots[index - 1].end > shot.start {
                throw AudioToolError.invalid("Shots must be in time order and cannot overlap")
            }
            if shot.status == .approved {
                guard issues(for: shot).isEmpty else {
                    throw AudioToolError.invalid("Resolve the issues in \(shot.title) before approving it, or reopen the approved shot")
                }
            }
        }
    }

    private func shotIndex(_ id: UUID) throws -> Int {
        guard let index = shots.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This shot no longer exists")
        }
        return index
    }

    private func editableIndex(_ id: UUID) throws -> Int {
        let index = try shotIndex(id)
        guard shots[index].status != .approved else {
            throw AudioToolError.invalid("Reopen this approved shot before changing it")
        }
        return index
    }

    private static func sorted(_ values: [PodcastVideoShot]) -> [PodcastVideoShot] {
        values.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset :
                $0.element.start < $1.element.start
        }.map { $0.element }
    }

    public mutating func save(_ shot: PodcastVideoShot) throws {
        var value = shot
        value.title = try AudioToolText.name(shot.title, label: "shot title", limit: 200)
        value.notes = AudioToolText.clean(shot.notes)
        try ListenerEntryValidation.note(value.notes)
        try ListenerEntryValidation.range(start: value.start, end: value.end, audio: audio)
        if let cameraID = value.cameraID {
            guard let selected = camera(cameraID) else {
                throw AudioToolError.invalid("Choose an existing camera")
            }
            guard selected.enabled else {
                throw AudioToolError.invalid("\(selected.name) is unavailable")
            }
            guard selected.framings.contains(value.framing) else {
                throw AudioToolError.invalid("\(selected.name) does not support this framing")
            }
        }
        let saved = value
        try change { next in
            var updated = saved
            if let index = try next.existingEditableIndex(saved.id) {
                let old = next.shots[index]
                let unchanged = old.start == saved.start && old.end == saved.end &&
                    old.cameraID == saved.cameraID && old.framing == saved.framing &&
                    old.transition == saved.transition
                updated.status = unchanged ? old.status : .planned
                next.shots[index] = updated
            } else {
                updated.status = .planned
                next.shots.append(updated)
            }
            next.shots = Self.sorted(next.shots)
        }
    }

    private func existingEditableIndex(_ id: UUID) throws -> Int? {
        guard shots.contains(where: { $0.id == id }) else { return nil }
        return try editableIndex(id)
    }

    public mutating func remove(_ id: UUID) throws {
        let index = try editableIndex(id)
        try change { $0.shots.remove(at: index) }
    }

    public mutating func saveCamera(_ value: PodcastVideoCamera) throws {
        var cleaned = value
        cleaned.name = try AudioToolText.name(value.name, label: "camera name", limit: 100)
        let saved = cleaned
        try change { next in
            if let index = next.cameras.firstIndex(where: { $0.id == saved.id }) {
                next.cameras[index] = saved
            } else {
                next.cameras.append(saved)
            }
        }
    }

    public mutating func removeCamera(_ id: UUID) throws {
        guard camera(id) != nil else {
            throw AudioToolError.invalid("This camera no longer exists")
        }
        guard !shots.contains(where: { $0.cameraID == id && $0.status == .approved }) else {
            throw AudioToolError.invalid("Reopen approved shots using this camera before deleting it")
        }
        try change { next in
            next.cameras.removeAll { $0.id == id }
            for index in next.shots.indices where next.shots[index].cameraID == id {
                next.shots[index].cameraID = nil
                next.shots[index].status = .planned
            }
        }
    }

    public mutating func setStatus(_ id: UUID, status: PodcastShotStatus) throws {
        let index = try shotIndex(id)
        let current = shots[index]
        switch (current.status, status) {
        case (.planned, .filmed), (.filmed, .approved), (.filmed, .planned), (.approved, .filmed):
            break
        default:
            throw AudioToolError.invalid("Move a shot from planned to filmed and then to approved")
        }
        if status == .filmed && current.status == .planned && current.cameraID == nil {
            throw AudioToolError.invalid("Assign a camera before marking this shot as filmed")
        }
        try change { $0.shots[index].status = status }
    }

    @discardableResult
    public mutating func split(_ id: UUID, at time: TimeInterval) throws -> UUID {
        let index = try editableIndex(id)
        let original = shots[index]
        try ListenerEntryValidation.range(start: original.start, end: time, audio: audio)
        try ListenerEntryValidation.range(start: time, end: original.end, audio: audio)
        var second = original
        second.id = UUID()
        second.start = time
        second.cameraID = nil
        second.status = .planned
        let added = second
        try change { next in
            next.shots[index].end = time
            next.shots[index].status = .planned
            next.shots.insert(added, at: index + 1)
        }
        return added.id
    }

    @discardableResult
    public mutating func fillGaps() throws -> Int {
        let missing = gaps
        guard !missing.isEmpty else {
            throw AudioToolError.invalid("Every part of the episode already has a shot")
        }
        try change { next in
            for (index, gap) in missing.enumerated() {
                next.shots.append(PodcastVideoShot(title: "Coverage \(index + 1)", start: gap.start, end: gap.end))
            }
            next.shots = Self.sorted(next.shots)
        }
        return missing.count
    }

    @discardableResult
    public mutating func autoAssign() throws -> Int {
        var count = 0
        try change { next in
            for index in next.shots.indices {
                let shot = next.shots[index]
                guard shot.status != .approved else { continue }
                let current = next.camera(shot.cameraID)
                if let current, current.enabled, current.framings.contains(shot.framing) { continue }
                let candidates = next.cameras.enumerated().filter {
                    $0.element.enabled && $0.element.framings.contains(shot.framing)
                }
                guard !candidates.isEmpty else { continue }
                let previous: PodcastVideoShot? = index > 0 ? next.shots[index - 1] : nil
                let following: PodcastVideoShot? = index + 1 < next.shots.count ? next.shots[index + 1] : nil
                func penalty(_ camera: PodcastVideoCamera) -> Int {
                    var value = 0
                    if previous?.cameraID == camera.id { value += 1 }
                    if following?.cameraID == camera.id { value += 1 }
                    return value
                }
                let best = candidates.min { left, right in
                    let a = penalty(left.element)
                    let b = penalty(right.element)
                    if a != b { return a < b }
                    let leftUsage = next.usage(of: left.element.id)
                    let rightUsage = next.usage(of: right.element.id)
                    if leftUsage != rightUsage { return leftUsage < rightUsage }
                    return left.offset < right.offset
                }
                if let best {
                    next.shots[index].cameraID = best.element.id
                    next.shots[index].status = .planned
                    count += 1
                }
            }
        }
        guard count > 0 else {
            throw AudioToolError.invalid("No shot could be assigned to an available camera")
        }
        return count
    }

    public mutating func setMaximumShotLength(_ length: TimeInterval) throws {
        try change { $0.maximumShotLength = length }
    }

    public mutating func setFilter(_ value: PodcastShotFilter) throws {
        try change { $0.filter = value }
    }

    public mutating func select(_ id: UUID) throws {
        guard let shot = visibleShots.first(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This shot is hidden by the current filter or no longer exists")
        }
        try seekPlayback(to: shot.start)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                guard !next.shots.contains(where: { $0.end > next.audio.end && $0.status == .approved }) else {
                    throw AudioToolError.invalid("Reopen approved shots beyond the end before removing them")
                }
                next.shots.removeAll { $0.end > next.audio.end }
            }
            next.restart()
        }
    }

    public func documentData() throws -> Data {
        try validate()
        return try ListenerEntryValidation.encode(PodcastVideoShotsDocument(
            format: "audio-player-podcast-video-shots", version: 1,
            maximumShotLength: maximumShotLength, cameras: cameras, shots: shots
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(PodcastVideoShotsDocument.self, from: data)
        guard document.format == "audio-player-podcast-video-shots", document.version == 1 else {
            throw AudioToolError.invalid("This video shot format or version is not supported")
        }
        var imported = self
        imported.maximumShotLength = document.maximumShotLength
        imported.cameras = document.cameras
        imported.shots = document.shots
        try imported.validate()

        try change { next in
            if replacing {
                guard !next.shots.contains(where: { $0.status == .approved }) else {
                    throw AudioToolError.invalid("Reopen all approved shots before replacing them with an import")
                }
                next.cameras = []
                next.shots = []
                next.maximumShotLength = document.maximumShotLength
            } else if next.cameras.isEmpty && next.shots.isEmpty {
                next.maximumShotLength = document.maximumShotLength
            } else if next.maximumShotLength != document.maximumShotLength {
                throw AudioToolError.invalid("The imported shots use a different maximum shot length. Match it or replace existing entries")
            }

            var mapping: [UUID: UUID] = [:]
            for original in document.cameras {
                if let existing = next.cameras.first(where: { $0.name.lowercased() == original.name.lowercased() }) {
                    guard existing.enabled == original.enabled,
                          Set(existing.framings) == Set(original.framings) else {
                        throw AudioToolError.invalid("The imported camera \(original.name) has different settings")
                    }
                    mapping[original.id] = existing.id
                } else {
                    var added = original
                    added.id = UUID()
                    mapping[original.id] = added.id
                    next.cameras.append(added)
                }
            }
            for original in document.shots {
                var added = original
                added.id = UUID()
                if let cameraID = original.cameraID {
                    guard let mapped = mapping[cameraID] else {
                        throw AudioToolError.invalid("An imported shot refers to a missing camera")
                    }
                    added.cameraID = mapped
                }
                next.shots.append(added)
            }
            next.shots = Self.sorted(next.shots)
            if replacing { next.restart() }
        }
    }

    public func csvData() -> Data {
        var rows = ["shot,start_seconds,end_seconds,camera,framing,transition,status,notes,issues"]
        for shot in visibleShots {
            rows.append([
                shot.title, String(shot.start), String(shot.end),
                camera(shot.cameraID)?.name ?? "", shot.framing.title,
                shot.transition.title, shot.status.title, shot.notes,
                issues(for: shot).joined(separator: "; ")
            ].map { ListenerCSV.field($0) }.joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}

extension PodcastVideoShotsProject {
    public var position: TimeInterval { timeline.position }

    mutating func change(_ body: (inout PodcastVideoShotsProject) throws -> Void) throws {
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
        try timeline.prepare(playbackSegments, audio: audio, emptyMessage: "There are no video shots available with this filter")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the video shots")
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
