import Foundation

public enum LectureUnderstanding: String, Codable, CaseIterable, Identifiable, Sendable {
    case unreviewed
    case needsReview
    case understood

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .unreviewed: return "Not Reviewed"
        case .needsReview: return "Needs Review"
        case .understood: return "Understood"
        }
    }
}

public enum LecturePlaybackMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case entireEpisode
    case focusedBranch
    case needsReview

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .entireEpisode: return "Entire Episode"
        case .focusedBranch: return "Focused Section"
        case .needsReview: return "Needs Review"
        }
    }
}

public struct LectureOutlineNode: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var parentID: UUID?
    public var title: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var summary: String
    public var understanding: LectureUnderstanding
    public var collapsed: Bool

    public init(id: UUID = UUID(), parentID: UUID? = nil, title: String,
                start: TimeInterval, end: TimeInterval, summary: String = "",
                understanding: LectureUnderstanding = .unreviewed, collapsed: Bool = false) {
        self.id = id
        self.parentID = parentID
        self.title = title
        self.start = start
        self.end = end
        self.summary = summary
        self.understanding = understanding
        self.collapsed = collapsed
    }

    public func cleaned() throws -> LectureOutlineNode {
        var value = self
        value.title = try AudioToolText.name(title, label: "section title")
        value.summary = AudioToolText.clean(summary)
        return value
    }
}

public struct LectureOutlineRow: Equatable, Identifiable, Sendable {
    public var node: LectureOutlineNode
    public var depth: Int
    public var number: String
    public var hasChildren: Bool

    public var id: UUID { node.id }
}

public struct PodcastLectureDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var nodes: [LectureOutlineNode]
}

public struct PodcastLectureOutlineProject: AudioProject {
    public static let kindName = "podcast lecture outline"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var nodes: [LectureOutlineNode] = []
    public var mode = LecturePlaybackMode.entireEpisode
    public var focusedID: UUID?
    public var timeline = ListenerTimelinePlayback()

    public var position: TimeInterval { timeline.position }

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public func children(of parentID: UUID?) -> [LectureOutlineNode] {
        nodes.enumerated().filter { $0.element.parentID == parentID }.sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
        }.map(\.element)
    }

    public var rows: [LectureOutlineRow] {
        var result: [LectureOutlineRow] = []
        var visited = Set<UUID>()
        func visit(_ parent: UUID?, depth: Int, prefix: String) {
            guard depth < 8 else { return }
            for (index, node) in children(of: parent).enumerated() {
                guard visited.insert(node.id).inserted else { continue }
                let number = prefix.isEmpty ? String(index + 1) : prefix + "." + String(index + 1)
                let hasChildren = nodes.contains { $0.parentID == node.id }
                result.append(LectureOutlineRow(node: node, depth: depth, number: number, hasChildren: hasChildren))
                visit(node.id, depth: depth + 1, prefix: number)
            }
        }
        visit(nil, depth: 0, prefix: "")
        return result
    }

    public var visibleRows: [LectureOutlineRow] {
        var result: [LectureOutlineRow] = []
        var hiddenBelow: Int?
        for row in rows {
            if let depth = hiddenBelow {
                if row.depth > depth { continue }
                hiddenBelow = nil
            }
            result.append(row)
            if row.node.collapsed && row.hasChildren {
                hiddenBelow = row.depth
            }
        }
        return result
    }

    public func descendants(of nodeID: UUID) -> Set<UUID> {
        var result = Set<UUID>()
        var pending = [nodeID]
        while let current = pending.popLast() {
            for node in nodes where node.parentID == current {
                if result.insert(node.id).inserted {
                    pending.append(node.id)
                }
            }
        }
        return result
    }

    public func path(to nodeID: UUID) -> [LectureOutlineNode] {
        var result: [LectureOutlineNode] = []
        var current: UUID? = nodeID
        var seen = Set<UUID>()
        while let id = current, seen.insert(id).inserted,
              let node = nodes.first(where: { $0.id == id }) {
            result.insert(node, at: 0)
            current = node.parentID
        }
        return result
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        guard nodes.count <= 200, Set(nodes.map(\.id)).count == nodes.count else {
            throw AudioToolError.invalid("Save up to 200 outline sections with unique identifiers")
        }
        let lookup = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })
        for node in nodes {
            try ListenerEntryValidation.text(node.title, label: "section title")
            try ListenerEntryValidation.range(start: node.start, end: node.end, audio: audio)
            try ListenerEntryValidation.note(node.summary, limit: 4000)
            if let parentID = node.parentID {
                guard let parent = lookup[parentID], parentID != node.id else {
                    throw AudioToolError.invalid("\(node.title) has a missing or invalid parent section")
                }
                guard node.start >= parent.start, node.end <= parent.end else {
                    throw AudioToolError.invalid("\(node.title) must be inside its parent section \(parent.title)")
                }
            }
        }
        guard rows.count == nodes.count else {
            throw AudioToolError.invalid("The outline contains a cycle or more than 8 levels")
        }
        if let focusedID, lookup[focusedID] == nil {
            throw AudioToolError.invalid("The focused outline section no longer exists")
        }
        if mode == .focusedBranch && focusedID == nil {
            throw AudioToolError.invalid("Choose a section to focus on")
        }
    }

    private mutating func change(_ body: (inout PodcastLectureOutlineProject) throws -> Void) throws {
        var next = self
        try body(&next)
        try next.validate()
        next.timeline.reconcile(next.playbackSegments, audio: next.audio)
        try next.validate()
        self = next
    }

    private func index(of nodeID: UUID) throws -> Int {
        guard let index = nodes.firstIndex(where: { $0.id == nodeID }) else {
            throw AudioToolError.invalid("This outline section no longer exists")
        }
        return index
    }

    public mutating func save(_ node: LectureOutlineNode) throws {
        let value = try node.cleaned()
        try change { next in
            if let index = next.nodes.firstIndex(where: { $0.id == value.id }) {
                next.nodes[index] = value
            } else {
                next.nodes.append(value)
            }
            if let parentID = value.parentID,
               let parent = next.nodes.firstIndex(where: { $0.id == parentID }) {
                next.nodes[parent].collapsed = false
            }
        }
    }

    public mutating func remove(_ nodeID: UUID, keepChildren: Bool = false) throws {
        let index = try index(of: nodeID)
        let node = nodes[index]
        try change { next in
            var removed: Set<UUID> = [nodeID]
            if keepChildren {
                for i in next.nodes.indices where next.nodes[i].parentID == nodeID {
                    next.nodes[i].parentID = node.parentID
                }
            } else {
                removed.formUnion(next.descendants(of: nodeID))
            }
            next.nodes.removeAll { removed.contains($0.id) }
            if let focused = next.focusedID, removed.contains(focused) {
                next.focusedID = nil
                if next.mode == .focusedBranch {
                    next.mode = .entireEpisode
                    next.restart()
                }
            }
        }
    }

    public mutating func split(_ nodeID: UUID, at time: TimeInterval, secondTitle: String) throws {
        let index = try index(of: nodeID)
        let node = nodes[index]
        let title = try AudioToolText.name(secondTitle, label: "section title")
        guard time.isFinite, time - node.start >= 0.1, node.end - time >= 0.1 else {
            throw AudioToolError.invalid("Split the section so that both parts last at least 0.1 seconds")
        }
        let children = nodes.filter { $0.parentID == nodeID }
        if let crossing = children.first(where: { $0.start < time && $0.end > time }) {
            throw AudioToolError.invalid("The split crosses the subsection \(crossing.title)")
        }
        try change { next in
            var second = node
            second.id = UUID()
            second.title = title
            second.start = time
            second.summary = ""
            second.understanding = .unreviewed
            next.nodes[index].end = time
            for i in next.nodes.indices where next.nodes[i].parentID == nodeID && next.nodes[i].start >= time {
                next.nodes[i].parentID = second.id
            }
            next.nodes.insert(second, at: index + 1)
        }
    }

    public mutating func indent(_ nodeID: UUID) throws {
        let index = try index(of: nodeID)
        let node = nodes[index]
        let siblings = children(of: node.parentID)
        guard let position = siblings.firstIndex(where: { $0.id == nodeID }), position > 0 else {
            throw AudioToolError.invalid("There is no previous section to contain this section")
        }
        let parent = siblings[position - 1]
        guard node.start >= parent.start, node.end <= parent.end else {
            throw AudioToolError.invalid("This section must be inside \(parent.title) before it can become a subsection")
        }
        try change { next in
            next.nodes[index].parentID = parent.id
            if let parentIndex = next.nodes.firstIndex(where: { $0.id == parent.id }) {
                next.nodes[parentIndex].collapsed = false
            }
        }
    }

    public mutating func promote(_ nodeID: UUID) throws {
        let index = try index(of: nodeID)
        guard let parentID = nodes[index].parentID else {
            throw AudioToolError.invalid("This section is already at the top level")
        }
        let grandparent = nodes[try self.index(of: parentID)].parentID
        try change { $0.nodes[index].parentID = grandparent }
    }

    public mutating func setCollapsed(_ nodeID: UUID, collapsed: Bool) throws {
        let index = try index(of: nodeID)
        try change { $0.nodes[index].collapsed = collapsed }
    }

    public mutating func setAllCollapsed(_ collapsed: Bool) throws {
        try change { next in
            for i in next.nodes.indices {
                next.nodes[i].collapsed = collapsed
            }
        }
    }

    public mutating func markBranch(_ nodeID: UUID, as understanding: LectureUnderstanding) throws {
        _ = try index(of: nodeID)
        let affected = descendants(of: nodeID).union([nodeID])
        try change { next in
            for i in next.nodes.indices where affected.contains(next.nodes[i].id) {
                next.nodes[i].understanding = understanding
            }
        }
    }

    public mutating func divideEpisode(into count: Int) throws {
        guard nodes.isEmpty else {
            throw AudioToolError.invalid("Divide the episode before adding other outline sections")
        }
        guard (2...20).contains(count) else {
            throw AudioToolError.invalid("Divide the episode into 2 to 20 sections")
        }
        let length = audio.duration / Double(count)
        guard length >= 0.1 else {
            throw AudioToolError.invalid("The episode is too short for this many sections")
        }
        try change { next in
            for i in 0..<count {
                let start = next.audio.start + Double(i) * length
                let end = i == count - 1 ? next.audio.end : next.audio.start + Double(i + 1) * length
                next.nodes.append(LectureOutlineNode(title: "Section \(i + 1)", start: start, end: end))
            }
        }
    }

    public var uncoveredRanges: [ListenerTimeRange] {
        ListenerTimelinePlayback.complement(
            audio: audio, excluding: children(of: nil).map { ListenerTimeRange($0.start, $0.end) }
        ).map { ListenerTimeRange($0.start, $0.end) }
    }

    public var understoodFraction: Double {
        nodes.isEmpty ? 0 : Double(nodes.filter { $0.understanding == .understood }.count) / Double(nodes.count)
    }

    public var playbackSegments: [AudioToolSegment] {
        switch mode {
        case .entireEpisode:
            return [audio]
        case .focusedBranch:
            guard let focused = nodes.first(where: { $0.id == focusedID }) else { return [] }
            return ListenerTimelinePlayback.merged(audio: audio, ranges: [ListenerTimeRange(focused.start, focused.end)])
        case .needsReview:
            return ListenerTimelinePlayback.merged(
                audio: audio,
                ranges: nodes.filter { $0.understanding == .needsReview }.map { ListenerTimeRange($0.start, $0.end) }
            )
        }
    }

    public mutating func setMode(_ mode: LecturePlaybackMode) throws {
        try change { next in
            next.mode = mode
            if mode == .focusedBranch && next.focusedID == nil {
                next.focusedID = next.children(of: nil).first?.id
            }
            next.restart()
        }
    }

    public mutating func focus(_ nodeID: UUID) throws {
        _ = try index(of: nodeID)
        try change { next in
            next.focusedID = nodeID
            next.mode = .focusedBranch
            next.restart()
        }
    }

    public mutating func select(_ nodeID: UUID) throws {
        let node = nodes[try index(of: nodeID)]
        guard playbackSegments.contains(where: { node.start >= $0.start && node.start < $0.end }) else {
            throw AudioToolError.invalid("This section is excluded by the current playback mode")
        }
        try seekPlayback(to: node.start)
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                var removed = Set(next.nodes.filter { $0.end > track.duration }.map(\.id))
                for id in Array(removed) {
                    removed.formUnion(next.descendants(of: id))
                }
                next.nodes.removeAll { removed.contains($0.id) }
                if let focused = next.focusedID, removed.contains(focused) {
                    next.focusedID = nil
                    if next.mode == .focusedBranch { next.mode = .entireEpisode }
                }
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio,
                             emptyMessage: "No outline sections match this playback mode")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ time: TimeInterval) {
        timeline.record(time, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the lecture outline")
    }

    public mutating func seekPlayback(to time: TimeInterval) throws {
        try timeline.seek(to: time, segments: playbackSegments, audio: audio)
    }

    public func playbackBoundaryChanged(from segment: AudioToolSegment) -> AudioProjectSeekAction {
        timeline.boundaryChanged(from: segment, segments: playbackSegments, audio: audio)
    }

    public func resolvedSeekPosition(for requested: TimeInterval) throws -> TimeInterval {
        try playbackCursor().position
    }

    public func documentData() throws -> Data {
        try validate()
        return try ListenerEntryValidation.encode(PodcastLectureDocument(
            format: "audio-player-lecture-outline", version: 1, nodes: nodes
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(PodcastLectureDocument.self, from: data)
        guard document.format == "audio-player-lecture-outline", document.version == 1 else {
            throw AudioToolError.invalid("This lecture outline format or version is not supported")
        }
        guard !document.nodes.isEmpty else {
            throw AudioToolError.invalid("The file does not contain any outline sections")
        }
        var identifiers: [UUID: UUID] = [:]
        for node in document.nodes {
            guard identifiers[node.id] == nil else {
                throw AudioToolError.invalid("The imported outline contains duplicate section identifiers")
            }
            identifiers[node.id] = UUID()
        }
        let imported = try document.nodes.map { node -> LectureOutlineNode in
            var value = try node.cleaned()
            guard let mapped = identifiers[node.id] else {
                throw AudioToolError.invalid("The imported outline contains an invalid section")
            }
            value.id = mapped
            if let parent = node.parentID {
                guard let mappedParent = identifiers[parent] else {
                    throw AudioToolError.invalid("An imported section refers to a missing parent")
                }
                value.parentID = mappedParent
            }
            return value
        }
        try change { next in
            next.nodes = (replacing ? [] : next.nodes) + imported
            if replacing {
                next.focusedID = nil
                if next.mode == .focusedBranch { next.mode = .entireEpisode }
                next.restart()
            }
        }
    }

    public func csvData() -> Data {
        var lines = ["number,title,parent,start_seconds,end_seconds,understanding,summary"]
        for row in rows {
            let node = row.node
            let parent = node.parentID.flatMap { id in nodes.first(where: { $0.id == id })?.title } ?? ""
            lines.append([
                row.number,
                ListenerCSV.field(node.title),
                ListenerCSV.field(parent),
                String(node.start),
                String(node.end),
                ListenerCSV.field(node.understanding.title),
                ListenerCSV.field(node.summary)
            ].joined(separator: ","))
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    public func outlineData() throws -> Data {
        try validate()
        guard !nodes.isEmpty else {
            throw AudioToolError.invalid("Add an outline section before exporting")
        }
        var lines = ["# \(name)", "", audio.sourceTitle, ""]
        for row in rows {
            let indent = String(repeating: "    ", count: row.depth)
            let node = row.node
            lines.append("\(indent)- \(row.number) \(node.title) (\(AudioToolText.format(node.start)) to \(AudioToolText.format(node.end))) - \(node.understanding.title)")
            if !node.summary.isEmpty {
                for line in node.summary.components(separatedBy: .newlines) {
                    lines.append(indent + "    " + line)
                }
            }
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }
}
