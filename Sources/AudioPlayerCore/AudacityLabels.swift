import Foundation

public enum AudacityLabelCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case general
    case speech
    case music
    case noise
    case edit

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .general: return "General"
        case .speech: return "Speech"
        case .music: return "Music"
        case .noise: return "Noise"
        case .edit: return "Needs Editing"
        }
    }
}

public struct AudacityLabel: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var start: TimeInterval
    public var end: TimeInterval
    public var text: String
    public var category: AudacityLabelCategory
    public var heard: Bool

    public init(id: UUID = UUID(), start: TimeInterval, end: TimeInterval, text: String,
                category: AudacityLabelCategory = .general, heard: Bool = false) {
        self.id = id
        self.start = start
        self.end = end
        self.text = text
        self.category = category
        self.heard = heard
    }

    public var isPoint: Bool { start == end }
}

public struct AudacityLabelImport: Equatable, Sendable {
    public var labels: [AudacityLabel]
    public var ignoredSpectralLines: Int
}

public enum AudacityLabelCodec {
    public static func parse(_ data: Data, duration: TimeInterval) throws -> AudacityLabelImport {
        guard AudioToolText.validTime(duration), duration >= 0.1 else {
            throw AudioToolError.invalid("The audio duration is invalid")
        }
        guard var text = String(data: data, encoding: .utf8) else {
            throw AudioToolError.invalid("Audacity labels must be saved as UTF-8 text")
        }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var labels: [AudacityLabel] = []
        var ignored = 0
        var previousWasLabel = false
        for (index, line) in text.components(separatedBy: "\n").enumerated() {
            if line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            let number = index + 1
            let fields = line.components(separatedBy: "\t")
            if fields.first == "\\" {
                guard previousWasLabel, fields.count == 3,
                      let low = Double(fields[1]), let high = Double(fields[2]),
                      low.isFinite, high.isFinite, low >= 0, high >= low else {
                    throw AudioToolError.invalid("Line \(number) is not a valid spectral selection")
                }
                ignored += 1
                previousWasLabel = false
                continue
            }
            guard fields.count == 3 else {
                throw AudioToolError.invalid("Line \(number) must contain a start, an end, and a label separated by tabs")
            }
            guard let start = parseNumber(fields[0]), let end = parseNumber(fields[1]) else {
                throw AudioToolError.invalid("Line \(number) contains an invalid time")
            }
            guard start <= end, end <= duration + 0.001 else {
                throw AudioToolError.invalid("Line \(number) is outside the audio or ends before it starts")
            }
            let safeEnd = min(end, duration)
            let safeStart = min(start, safeEnd)
            let cleaned = AudioToolText.clean(fields[2])
            let label = AudacityLabel(start: safeStart, end: safeEnd,
                                      text: cleaned.isEmpty ? "Untitled Label" : cleaned)
            labels.append(label)
            previousWasLabel = true
            guard labels.count <= 500 else {
                throw AudioToolError.invalid("A label track can contain up to 500 labels")
            }
        }
        guard !labels.isEmpty else {
            throw AudioToolError.invalid("The file does not contain any Audacity labels")
        }
        return AudacityLabelImport(labels: AudacityLabelProject.sorted(labels), ignoredSpectralLines: ignored)
    }

    private static func parseNumber(_ value: String) -> TimeInterval? {
        let text = value.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, text.utf8.allSatisfy({ ($0 >= 48 && $0 <= 57) || $0 == 46 }),
              let number = Double(text), AudioToolText.validTime(number) else { return nil }
        return number
    }

    public static func export(_ labels: [AudacityLabel], includeCategories: Bool) -> Data {
        let lines = AudacityLabelProject.sorted(labels).map { label -> String in
            let text = includeCategories && label.category != .general
                ? "[\(label.category.title)] \(label.text)" : label.text
            return String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), label.start) + "\t" +
                String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), label.end) + "\t" + text
        }
        return Data((lines.isEmpty ? "" : lines.joined(separator: "\n") + "\n").utf8)
    }
}

public struct AudacityLabelProject: AudioProject {
    public static let kindName = "Audacity label"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var labels: [AudacityLabel] = []
    public var currentLabelID: UUID?
    public var position: TimeInterval = 0
    public var autoAdvance = true
    public var playbackCategory: AudacityLabelCategory?
    public var finished = false

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public static func sorted(_ values: [AudacityLabel]) -> [AudacityLabel] {
        values.enumerated().sorted { left, right in
            if left.element.start != right.element.start { return left.element.start < right.element.start }
            if left.element.end != right.element.end { return left.element.end < right.element.end }
            return left.offset < right.offset
        }.map(\.element)
    }

    public var currentLabel: AudacityLabel? {
        labels.first { $0.id == currentLabelID }
    }

    public var playlist: [AudacityLabel] {
        labels.filter { playbackCategory == nil || $0.category == playbackCategory }
    }

    public var overlappingLabelIDs: Set<UUID> {
        var result: Set<UUID> = []
        let ordered = Self.sorted(labels)
        for i in ordered.indices {
            for j in ordered.indices where j > i {
                let a = ordered[i]
                let b = ordered[j]
                if b.start > a.end { break }
                if b.start < a.end || (b.start == a.start && (a.isPoint || b.isPoint)) {
                    result.insert(a.id)
                    result.insert(b.id)
                }
            }
        }
        return result
    }

    public var labeledDuration: TimeInterval {
        let regions = labels.filter { !$0.isPoint }.sorted { $0.start < $1.start }
        var total = 0.0
        var coveredEnd = audio.start
        for region in regions {
            let start = max(region.start, coveredEnd)
            if region.end > start { total += region.end - start }
            coveredEnd = max(coveredEnd, region.end)
        }
        return total
    }

    public func segment(for label: AudacityLabel) -> AudioToolSegment {
        var result = audio
        result.start = label.start
        if label.isPoint {
            result.end = min(audio.end, label.start + 5)
        } else {
            result.end = label.end
        }
        return result
    }

    private func check(_ label: AudacityLabel) throws {
        guard AudioToolText.validTime(label.start), AudioToolText.validTime(label.end),
              label.start >= audio.start, label.end <= audio.end, label.start <= label.end else {
            throw AudioToolError.invalid("The label must be inside the audio")
        }
        guard label.isPoint || label.end - label.start >= 0.1 else {
            throw AudioToolError.invalid("A region label must last at least 0.1 seconds, or be a single point")
        }
        guard label.start <= audio.end - 0.1 else {
            throw AudioToolError.invalid("Place the label at least 0.1 seconds before the end of the audio")
        }
        let text = try AudioToolText.name(label.text, label: "label", limit: 200)
        guard text == label.text, !label.text.contains(where: { $0 == "\t" || $0.isNewline }) else {
            throw AudioToolError.invalid("Labels must be a single line without tabs or surrounding whitespace")
        }
    }

    public func validate() throws {
        try audio.validate()
        guard labels.count <= 500, Set(labels.map(\.id)).count == labels.count else {
            throw AudioToolError.invalid("The label track has too many labels or duplicate identifiers")
        }
        for label in labels { try check(label) }
        guard labels.map(\.id) == Self.sorted(labels).map(\.id) else {
            throw AudioToolError.invalid("Labels must be in time order")
        }
        if let currentLabelID {
            guard let label = labels.first(where: { $0.id == currentLabelID }) else {
                throw AudioToolError.invalid("The current label no longer exists")
            }
            let range = segment(for: label)
            guard position.isFinite, position >= range.start, position <= range.end else {
                throw AudioToolError.invalid("The saved position is outside the current label")
            }
        } else if position != 0 {
            throw AudioToolError.invalid("A saved position requires a current label")
        }
    }

    private mutating func resetCursor() {
        currentLabelID = playlist.first?.id
        position = playlist.first?.start ?? 0
        finished = false
    }

    public mutating func saveLabel(_ label: AudacityLabel) throws {
        var value = label
        value.text = try AudioToolText.name(label.text, label: "label", limit: 200)
        try check(value)
        var next = self
        if let index = next.labels.firstIndex(where: { $0.id == value.id }) {
            let old = next.labels[index]
            if old.start != value.start || old.end != value.end { value.heard = false }
            next.labels[index] = value
        } else {
            guard next.labels.count < 500 else {
                throw AudioToolError.invalid("A label track can contain up to 500 labels")
            }
            next.labels.append(value)
        }
        next.labels = Self.sorted(next.labels)
        try next.select(value.id)
        next.finished = false
        self = next
    }

    public mutating func importLabels(_ imported: [AudacityLabel], replacing: Bool) throws {
        var next = self
        let combined = replacing ? imported : labels + imported
        guard combined.count <= 500 else {
            throw AudioToolError.invalid("A label track can contain up to 500 labels")
        }
        next.labels = Self.sorted(combined)
        next.resetCursor()
        try next.validate()
        self = next
    }

    public mutating func removeLabel(_ id: UUID) throws {
        guard let index = labels.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This label no longer exists")
        }
        labels.remove(at: index)
        if currentLabelID == id {
            let remaining = playlist
            if let following = remaining.first(where: { candidate in
                guard let original = labels.firstIndex(where: { $0.id == candidate.id }) else { return false }
                return original >= index
            }) ?? remaining.first {
                try select(following.id)
            } else {
                currentLabelID = nil
                position = 0
                finished = false
            }
        }
    }

    public mutating func split(_ id: UUID, at time: TimeInterval) throws {
        guard let index = labels.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This label no longer exists")
        }
        let label = labels[index]
        guard time.isFinite, time - label.start >= 0.1, label.end - time >= 0.1 else {
            throw AudioToolError.invalid("Split the region so that both parts last at least 0.1 seconds")
        }
        guard labels.count < 500 else {
            throw AudioToolError.invalid("A label track can contain up to 500 labels")
        }
        var second = label
        second.id = UUID()
        second.start = time
        second.text = String(label.text.prefix(193)).trimmingCharacters(in: .whitespacesAndNewlines) + " (2)"
        second.heard = false
        labels[index].end = time
        labels[index].heard = false
        labels.append(second)
        labels = Self.sorted(labels)
        try select(id)
    }

    public mutating func mergeWithNext(_ id: UUID) throws {
        guard let index = labels.firstIndex(where: { $0.id == id }), index + 1 < labels.count else {
            throw AudioToolError.invalid("There is no following label to merge")
        }
        var merged = labels[index]
        let next = labels[index + 1]
        merged.end = max(merged.end, next.end)
        merged.text = String((merged.text + " + " + next.text).prefix(200))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if merged.category != next.category { merged.category = .general }
        merged.heard = false
        try check(merged)
        labels[index] = merged
        labels.remove(at: index + 1)
        labels = Self.sorted(labels)
        try select(merged.id)
    }

    public mutating func shift(by offset: TimeInterval) throws {
        guard offset.isFinite else {
            throw AudioToolError.invalid("Enter a valid time offset")
        }
        var next = self
        for i in next.labels.indices {
            next.labels[i].start += offset
            next.labels[i].end += offset
            next.labels[i].heard = false
            try next.check(next.labels[i])
        }
        if currentLabelID != nil { next.position += offset }
        try next.validate()
        self = next
    }

    public mutating func fillGaps(minimum: TimeInterval) throws -> Int {
        guard minimum.isFinite, minimum >= 0.1 else {
            throw AudioToolError.invalid("The minimum gap must be at least 0.1 seconds")
        }
        var gaps: [AudacityLabel] = []
        var cursor = audio.start
        for label in labels where !label.isPoint {
            if label.start - cursor >= minimum {
                gaps.append(AudacityLabel(start: cursor, end: label.start, text: "Unlabeled \(gaps.count + 1)"))
            }
            cursor = max(cursor, label.end)
        }
        if audio.end - cursor >= minimum {
            gaps.append(AudacityLabel(start: cursor, end: audio.end, text: "Unlabeled \(gaps.count + 1)"))
        }
        guard labels.count + gaps.count <= 500 else {
            throw AudioToolError.invalid("Filling these gaps would exceed 500 labels")
        }
        labels = Self.sorted(labels + gaps)
        if currentLabelID == nil { resetCursor() }
        return gaps.count
    }

    public mutating func replaceAudio(with track: AudioTrack, trim: Bool) throws {
        var next = self
        next.audio = AudioToolSegment(track: track)
        try next.audio.validate()
        if trim {
            next.labels = next.labels.compactMap { label in
                var value = label
                guard value.start <= track.duration - 0.1 else { return nil }
                value.end = min(value.end, track.duration)
                if !value.isPoint && value.end - value.start < 0.1 { return nil }
                return value
            }
        }
        next.resetCursor()
        try next.validate()
        self = next
    }

    public mutating func setCategoryFilter(_ category: AudacityLabelCategory?) {
        playbackCategory = category
        resetCursor()
    }

    public mutating func select(_ id: UUID) throws {
        guard let label = labels.first(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This label no longer exists")
        }
        if let category = playbackCategory, label.category != category {
            playbackCategory = nil
        }
        currentLabelID = id
        position = label.start
        finished = false
    }

    public mutating func resetHeard() {
        for i in labels.indices { labels[i].heard = false }
        resetCursor()
    }

    public mutating func preparePlayback() throws {
        guard !playlist.isEmpty else {
            throw AudioToolError.invalid("Add or import labels for the selected category before playing")
        }
        if finished || currentLabel == nil || !playlist.contains(where: { $0.id == currentLabelID }) {
            resetCursor()
        } else if let label = currentLabel, position >= segment(for: label).end - 0.001 {
            position = label.start
        }
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        guard let label = currentLabel else {
            throw AudioToolError.invalid("Choose a label to play")
        }
        return AudioProjectCursor(segment: segment(for: label), position: position)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        guard let label = currentLabel, position.isFinite else { return }
        let range = segment(for: label)
        self.position = min(range.end, max(range.start, position))
    }

    public mutating func seekPlayback(to position: TimeInterval) throws {
        guard let label = currentLabel else { throw AudioToolError.invalid("Choose a label first") }
        let range = segment(for: label)
        guard position.isFinite, position >= range.start, position < range.end else {
            throw AudioToolError.invalid("Choose a position inside the current label")
        }
        self.position = position
        finished = false
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        guard let id = currentLabelID, let index = labels.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("The current label no longer exists")
        }
        labels[index].heard = true
        let queue = playlist
        if let current = queue.firstIndex(where: { $0.id == id }), current + 1 < queue.count {
            try select(queue[current + 1].id)
            return autoAdvance ? .continuePlaying : .stop("Finished the label. Play to continue with the next label")
        }
        finished = true
        position = segment(for: labels[index]).end
        return .stop("Finished all labels")
    }

    public mutating func skip(forward: Bool) throws {
        let queue = playlist
        guard let index = queue.firstIndex(where: { $0.id == currentLabelID }) else {
            throw AudioToolError.invalid("Choose a label first")
        }
        let target = index + (forward ? 1 : -1)
        guard queue.indices.contains(target) else {
            throw AudioToolError.invalid(forward ? "This is the last label" : "This is the first label")
        }
        try select(queue[target].id)
    }
}
