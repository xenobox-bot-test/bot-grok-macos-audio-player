import Foundation

public enum ContentWarningCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case violence
    case grief
    case medical
    case language
    case loudSound
    case spoiler
    case other

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .violence: return "Violence"
        case .grief: return "Grief and Loss"
        case .medical: return "Medical Details"
        case .language: return "Strong Language"
        case .loudSound: return "Loud Sounds"
        case .spoiler: return "Spoilers"
        case .other: return "Other"
        }
    }
}

public enum ContentWarningAction: String, Codable, CaseIterable, Identifiable, Sendable {
    case allow
    case warn
    case skip

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .allow: return "Play Normally"
        case .warn: return "Pause and Warn"
        case .skip: return "Skip Automatically"
        }
    }
}

public struct ContentWarningSection: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var start: TimeInterval
    public var end: TimeInterval
    public var category: ContentWarningCategory
    public var detail: String
    public var override: ContentWarningAction?

    public init(id: UUID = UUID(), start: TimeInterval, end: TimeInterval,
                category: ContentWarningCategory = .other, detail: String = "",
                override: ContentWarningAction? = nil) {
        self.id = id
        self.start = start
        self.end = end
        self.category = category
        self.detail = detail
        self.override = override
    }
}

public struct ContentWarningInterval: Equatable, Sendable {
    public var start: TimeInterval
    public var end: TimeInterval
    public var action: ContentWarningAction
    public var sections: [ContentWarningSection]
}

public struct ContentWarningDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var episodeTitle: String
    public var policies: [String: ContentWarningAction]
    public var sections: [ContentWarningSection]

    public init(episodeTitle: String, policies: [String: ContentWarningAction], sections: [ContentWarningSection]) {
        self.format = "audio-player-content-warnings"
        self.version = 1
        self.episodeTitle = episodeTitle
        self.policies = policies
        self.sections = sections
    }
}

public struct ContentWarningProject: AudioProject {
    public static let kindName = "content warnings"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var sections: [ContentWarningSection] = []
    public var policies: [String: ContentWarningAction] = [:]
    public var acknowledged: [UUID] = []
    public var position: TimeInterval = 0
    public var finished = false

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public func policy(for category: ContentWarningCategory) -> ContentWarningAction {
        policies[category.rawValue] ?? .warn
    }

    public func action(for section: ContentWarningSection) -> ContentWarningAction {
        section.override ?? policy(for: section.category)
    }

    public var intervals: [ContentWarningInterval] {
        var points = Set<TimeInterval>([audio.start, audio.end])
        for section in sections {
            points.insert(section.start)
            points.insert(section.end)
        }
        let sorted = points.filter { $0 >= audio.start && $0 <= audio.end }.sorted()
        var result: [ContentWarningInterval] = []
        for index in 0..<max(0, sorted.count - 1) {
            let start = sorted[index]
            let end = sorted[index + 1]
            let active = sections.filter { $0.start <= start && $0.end >= end }
            let action: ContentWarningAction
            if active.contains(where: { self.action(for: $0) == .skip }) {
                action = .skip
            } else if active.contains(where: { self.action(for: $0) == .warn }) {
                action = .warn
            } else {
                action = .allow
            }
            let relevant = active.filter { self.action(for: $0) == action }
            if let last = result.last, last.action == action,
               (action != .warn || last.sections.map(\.id) == relevant.map(\.id)) {
                result[result.count - 1].end = end
            } else {
                result.append(ContentWarningInterval(start: start, end: end, action: action, sections: relevant))
            }
        }
        return result
    }

    public var skippedDuration: TimeInterval {
        intervals.filter { $0.action == .skip }.reduce(0) { $0 + $1.end - $1.start }
    }

    public var listeningDuration: TimeInterval {
        audio.duration - skippedDuration
    }

    private func interval(at time: TimeInterval) -> ContentWarningInterval? {
        intervals.first { time >= $0.start && time < $0.end }
    }

    public var pendingWarnings: [ContentWarningSection] {
        guard !finished, let current = interval(at: position), current.action == .warn else { return [] }
        return current.sections.filter { !acknowledged.contains($0.id) }
    }

    public func validate() throws {
        try audio.validate()
        guard sections.count <= 300, Set(sections.map(\.id)).count == sections.count else {
            throw AudioToolError.invalid("An episode can contain up to 300 content warnings with unique identifiers")
        }
        for key in policies.keys where ContentWarningCategory(rawValue: key) == nil {
            throw AudioToolError.invalid("Unknown content warning category: \(key)")
        }
        for (index, section) in sections.enumerated() {
            guard AudioToolText.validTime(section.start), AudioToolText.validTime(section.end),
                  section.start >= audio.start, section.end <= audio.end,
                  section.end - section.start >= 0.1 else {
                throw AudioToolError.invalid("Each warning must be inside the episode and last at least 0.1 seconds")
            }
            guard try AudioToolText.name(section.detail, label: "warning description", limit: 1000) == section.detail else {
                throw AudioToolError.invalid("Remove surrounding whitespace from the warning description")
            }
            if index > 0 && sections[index - 1].start > section.start {
                throw AudioToolError.invalid("Content warnings must be in time order")
            }
        }
        for part in intervals where part.end - part.start < 0.1 {
            throw AudioToolError.invalid("Warning boundaries must be at least 0.1 seconds apart, including the beginning and end of the episode")
        }
        let ids = Set(sections.map(\.id))
        guard Set(acknowledged).count == acknowledged.count, acknowledged.allSatisfy({ ids.contains($0) }) else {
            throw AudioToolError.invalid("Saved warning acknowledgements do not match the warnings")
        }
        guard position.isFinite, position >= audio.start, position <= audio.end else {
            throw AudioToolError.invalid("The saved position is outside the episode")
        }
        if finished && position != audio.end {
            throw AudioToolError.invalid("A finished episode must end at the end of the audio")
        }
    }

    private mutating func change(_ body: (inout ContentWarningProject) throws -> Void) throws {
        var next = self
        try body(&next)
        next.sections = next.sections.enumerated().sorted {
            if $0.element.start == $1.element.start { return $0.offset < $1.offset }
            return $0.element.start < $1.element.start
        }.map(\.element)
        try next.validate()
        self = next
    }

    public mutating func save(_ section: ContentWarningSection) throws {
        var value = section
        value.detail = AudioToolText.clean(value.detail)
        try change { next in
            if let index = next.sections.firstIndex(where: { $0.id == value.id }) {
                next.sections[index] = value
            } else {
                next.sections.append(value)
            }
            next.acknowledged.removeAll { $0 == value.id }
        }
    }

    public mutating func remove(_ id: UUID) throws {
        try change { next in
            guard next.sections.contains(where: { $0.id == id }) else {
                throw AudioToolError.invalid("This content warning no longer exists")
            }
            next.sections.removeAll { $0.id == id }
            next.acknowledged.removeAll { $0 == id }
        }
    }

    public mutating func setPolicy(_ action: ContentWarningAction, for category: ContentWarningCategory) throws {
        try change { next in
            next.policies[category.rawValue] = action
            let affected = Set(next.sections.filter { $0.category == category }.map(\.id))
            next.acknowledged.removeAll { affected.contains($0) }
        }
    }

    public mutating func acknowledgePending() throws {
        let pending = pendingWarnings
        guard !pending.isEmpty else {
            throw AudioToolError.invalid("There is no content warning waiting for a decision")
        }
        acknowledged.append(contentsOf: pending.map(\.id))
    }

    public mutating func skipPending() throws {
        guard !pendingWarnings.isEmpty, let current = interval(at: position) else {
            throw AudioToolError.invalid("There is no content warning waiting for a decision")
        }
        let ids = Set(current.sections.map(\.id))
        var end = current.end
        for section in sections where ids.contains(section.id) {
            end = max(end, section.end)
        }
        position = end
        settle()
    }

    public mutating func restart() {
        position = audio.start
        finished = false
        acknowledged = []
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                next.sections.removeAll { $0.end > track.duration }
            }
            let ids = Set(next.sections.map(\.id))
            next.acknowledged.removeAll { !ids.contains($0) }
            next.position = 0
            next.finished = false
            next.acknowledged = []
        }
    }

    public mutating func shift(by offset: TimeInterval) throws {
        guard offset.isFinite else {
            throw AudioToolError.invalid("Enter a valid time offset")
        }
        try change { next in
            for index in next.sections.indices {
                next.sections[index].start += offset
                next.sections[index].end += offset
            }
            next.acknowledged = []
        }
    }

    private mutating func settle() {
        let parts = intervals
        while position < audio.end - 0.001 {
            guard let current = parts.first(where: { position >= $0.start && position < $0.end }) else {
                position = audio.end
                break
            }
            if current.action == .skip {
                position = current.end
                continue
            }
            if position > current.end - 0.001 {
                position = current.end
                continue
            }
            finished = false
            return
        }
        position = audio.end
        finished = true
    }

    public mutating func preparePlayback() throws {
        if finished { restart() }
        settle()
        if finished {
            throw AudioToolError.invalid("The remaining audio is skipped by your content warning settings")
        }
        if let warning = pendingWarnings.first {
            throw AudioToolError.invalid("Content warning at \(AudioToolText.format(warning.start)): \(warning.detail). Choose whether to listen or skip")
        }
    }

    public func blockedPlaybackState() -> ContentWarningProject? {
        var next = self
        if next.finished { next.restart() }
        next.settle()
        return next
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        if finished {
            return AudioProjectCursor(segment: audio, position: audio.end)
        }
        let parts = intervals
        guard let startIndex = parts.firstIndex(where: { position >= $0.start && position < $0.end }) else {
            throw AudioToolError.invalid("The saved position is outside the episode")
        }
        var endIndex = startIndex
        while endIndex + 1 < parts.count {
            let next = parts[endIndex + 1]
            if next.action == .skip { break }
            if next.action == .warn && next.sections.contains(where: { !acknowledged.contains($0.id) }) { break }
            endIndex += 1
        }
        var segment = audio
        segment.start = parts[startIndex].start
        segment.end = parts[endIndex].end
        return AudioProjectCursor(segment: segment, position: position)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        guard position.isFinite else { return }
        self.position = min(audio.end, max(audio.start, position))
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        settle()
        if finished { return .stop("Finished the episode") }
        if let warning = pendingWarnings.first {
            return .stop("Paused for a content warning: \(warning.category.title)")
        }
        return .continuePlaying
    }

    public mutating func seekPlayback(to position: TimeInterval) throws {
        guard position.isFinite, position >= audio.start, position < audio.end else {
            throw AudioToolError.invalid("Choose a position inside the episode")
        }
        if position < self.position {
            let reset = Set(sections.filter { $0.end > position }.map(\.id))
            acknowledged.removeAll { reset.contains($0) }
        }
        self.position = position
        finished = false
        settle()
    }

    public func playbackBoundaryChanged(from segment: AudioToolSegment) -> AudioProjectSeekAction {
        if finished || !pendingWarnings.isEmpty { return .stop }
        guard let cursor = try? playbackCursor() else { return .stop }
        if cursor.segment != segment || position < segment.start || position >= segment.end {
            return .restart
        }
        return .keep
    }

    public func documentData() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(ContentWarningDocument(episodeTitle: audio.sourceTitle, policies: policies, sections: sections))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document: ContentWarningDocument
        do {
            document = try JSONDecoder().decode(ContentWarningDocument.self, from: data)
        } catch {
            throw AudioToolError.invalid("This file is not a valid content warnings document")
        }
        guard document.format == "audio-player-content-warnings", document.version == 1 else {
            throw AudioToolError.invalid("This content warnings format or version is not supported")
        }
        guard !document.sections.isEmpty else {
            throw AudioToolError.invalid("The document does not contain any content warnings")
        }
        try change { next in
            var imported = document.sections
            for index in imported.indices {
                imported[index].id = UUID()
                imported[index].detail = AudioToolText.clean(imported[index].detail)
            }
            let combined = try Self.combinedSections(next.sections, imported, replacing: replacing)
            next.sections = combined
            if replacing {
                next.policies = document.policies
                next.acknowledged = []
            }
        }
    }

    public static func parseSections(_ text: String) throws -> [ContentWarningSection] {
        var result: [ContentWarningSection] = []
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        for (index, raw) in lines.enumerated() {
            let line = AudioToolText.clean(raw.replacingOccurrences(of: "\u{FEFF}", with: ""))
            if line.isEmpty { continue }
            let fields = line.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false)
                .map { AudioToolText.clean(String($0)) }
            do {
                guard fields.count == 3 else {
                    throw AudioToolError.invalid("Use start - end | category | description")
                }
                let range = fields[0].components(separatedBy: "-").map { AudioToolText.clean($0) }
                guard range.count == 2 else {
                    throw AudioToolError.invalid("Enter a start and end time separated by -")
                }
                let start = try AudioToolText.parse(range[0])
                let end = try AudioToolText.parse(range[1])
                guard end - start >= 0.1 else {
                    throw AudioToolError.invalid("The end must be at least 0.1 seconds after the start")
                }
                let categoryName = fields[1].lowercased()
                guard let category = ContentWarningCategory.allCases.first(where: {
                    $0.rawValue.lowercased() == categoryName || $0.title.lowercased() == categoryName
                }) else {
                    throw AudioToolError.invalid("Unknown category \(fields[1])")
                }
                let detail = try AudioToolText.name(fields[2], label: "warning description", limit: 1000)
                result.append(ContentWarningSection(start: start, end: end, category: category, detail: detail))
            } catch {
                throw AudioToolError.invalid("Line \(index + 1): \(error.localizedDescription)")
            }
        }
        guard !result.isEmpty else {
            throw AudioToolError.invalid("The text does not contain any content warnings")
        }
        return result
    }

    public mutating func importText(_ data: Data, replacing: Bool) throws {
        guard let text = String(data: data, encoding: .utf8) else {
            throw AudioToolError.invalid("The text file must use UTF-8")
        }
        let parsed = try Self.parseSections(text)
        try change { next in
            let combined = try Self.combinedSections(next.sections, parsed, replacing: replacing)
            next.sections = combined
            if replacing { next.acknowledged = [] }
        }
    }

    private static func combinedSections(_ existing: [ContentWarningSection],
                                         _ imported: [ContentWarningSection],
                                         replacing: Bool) throws -> [ContentWarningSection] {
        if replacing { return imported }
        var result = existing
        for section in imported {
            let duplicate = result.contains {
                $0.start == section.start && $0.end == section.end &&
                $0.category == section.category && $0.detail == section.detail &&
                $0.override == section.override
            }
            if !duplicate { result.append(section) }
        }
        guard result.count > existing.count else {
            throw AudioToolError.invalid("All imported content warnings already exist")
        }
        return result
    }

    public func textData() -> Data {
        let lines = sections.map { section in
            let detail = section.detail.components(separatedBy: .newlines).joined(separator: " ")
            return "\(String(section.start)) - \(String(section.end)) | \(section.category.rawValue) | \(detail)"
        }
        return Data((lines.joined(separator: "\n") + (lines.isEmpty ? "" : "\n")).utf8)
    }
}
