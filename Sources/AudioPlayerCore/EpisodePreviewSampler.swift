import Foundation

public enum EpisodePreviewMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case allSamples
    case favorites
    case fullEpisode

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .allSamples: return "All Samples"
        case .favorites: return "Favorite Samples"
        case .fullEpisode: return "Full Episode"
        }
    }
}

public enum EpisodePreviewDecision: String, Codable, CaseIterable, Identifiable, Sendable {
    case undecided
    case listen
    case later
    case discard

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .undecided: return "Undecided"
        case .listen: return "Listen Now"
        case .later: return "Listen Later"
        case .discard: return "Not Interested"
        }
    }
}

public struct EpisodePreviewSample: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var start: TimeInterval
    public var end: TimeInterval
    public var rating: Int?
    public var note: String
    public var heard: Bool

    public init(id: UUID = UUID(), start: TimeInterval, end: TimeInterval,
                rating: Int? = nil, note: String = "", heard: Bool = false) {
        self.id = id
        self.start = start
        self.end = end
        self.rating = rating
        self.note = note
        self.heard = heard
    }

    public var duration: TimeInterval { end - start }
    public var isFavorite: Bool { (rating ?? 0) >= 4 }
}

public struct EpisodePreviewDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var episodeTitle: String
    public var samples: [EpisodePreviewSample]
    public var pauseAfterSample: Bool
    public var decision: EpisodePreviewDecision
    public var decisionNote: String

    public init(episodeTitle: String, samples: [EpisodePreviewSample], pauseAfterSample: Bool,
                decision: EpisodePreviewDecision, decisionNote: String) {
        self.format = "audio-player-episode-preview"
        self.version = 1
        self.episodeTitle = episodeTitle
        self.samples = samples
        self.pauseAfterSample = pauseAfterSample
        self.decision = decision
        self.decisionNote = decisionNote
    }
}

public struct EpisodePreviewProject: AudioProject {
    public static let kindName = "episode preview"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var samples: [EpisodePreviewSample] = []
    public var mode = EpisodePreviewMode.allSamples
    public var currentSampleID: UUID?
    public var position: TimeInterval = 0
    public var finished = false
    public var pauseAfterSample = false
    public var decision = EpisodePreviewDecision.undecided
    public var decisionNote = ""

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try audio.validate()
        let count = audio.duration >= 5 ? 5 : 1
        let length = min(10, audio.duration / Double(count))
        samples = try Self.generate(audio: audio, count: count, length: length,
                                    from: audio.start, to: audio.end)
        restart()
        try validate()
    }

    public static func generate(audio: AudioToolSegment, count: Int, length: TimeInterval,
                                from lower: TimeInterval, to upper: TimeInterval) throws -> [EpisodePreviewSample] {
        try audio.validate()
        guard (1...30).contains(count) else {
            throw AudioToolError.invalid("Choose between 1 and 30 samples")
        }
        guard length.isFinite, length >= 0.1 else {
            throw AudioToolError.invalid("Each sample must last at least 0.1 seconds")
        }
        guard lower.isFinite, upper.isFinite, lower >= audio.start, upper <= audio.end, upper > lower else {
            throw AudioToolError.invalid("Choose a sampling range inside the episode")
        }
        let available = upper - lower
        guard Double(count) * length <= available + 0.000001 else {
            throw AudioToolError.invalid("These samples do not fit in the selected range. Use fewer or shorter samples")
        }
        var result: [EpisodePreviewSample] = []
        let gap = count > 1 ? max(0, (available - Double(count) * length) / Double(count - 1)) : 0
        for index in 0..<count {
            var start = count == 1 ? lower + (available - length) / 2 : lower + Double(index) * (length + gap)
            start = max(lower, start)
            if let previous = result.last {
                start = max(start, previous.end)
            }
            let end = min(upper, start + length)
            guard end - start >= 0.1 - 0.000001 else {
                throw AudioToolError.invalid("These samples do not fit in the selected range")
            }
            result.append(EpisodePreviewSample(start: start, end: end))
        }
        return result
    }

    public var queue: [EpisodePreviewSample] {
        mode == .favorites ? samples.filter(\.isFavorite) : samples
    }

    public var currentSample: EpisodePreviewSample? {
        samples.first { $0.id == currentSampleID }
    }

    public var sampleDuration: TimeInterval {
        queue.reduce(0) { $0 + $1.duration }
    }

    public var averageRating: Double? {
        let ratings = samples.compactMap(\.rating)
        guard !ratings.isEmpty else { return nil }
        return Double(ratings.reduce(0, +)) / Double(ratings.count)
    }

    public var bestSample: EpisodePreviewSample? {
        var best: EpisodePreviewSample?
        for sample in samples {
            guard let rating = sample.rating else { continue }
            if best == nil || rating > (best?.rating ?? 0) {
                best = sample
            }
        }
        return best
    }

    public var suggestedDecision: EpisodePreviewDecision? {
        guard let average = averageRating else { return nil }
        if average >= 4 { return .listen }
        if average >= 2.5 { return .later }
        return .discard
    }

    public func validate() throws {
        try audio.validate()
        guard samples.count <= 100, Set(samples.map(\.id)).count == samples.count else {
            throw AudioToolError.invalid("An episode preview can contain up to 100 samples with unique identifiers")
        }
        for (index, sample) in samples.enumerated() {
            guard AudioToolText.validTime(sample.start), AudioToolText.validTime(sample.end),
                  sample.start >= audio.start, sample.end <= audio.end,
                  sample.duration >= 0.1 - 0.000001 else {
                throw AudioToolError.invalid("Each sample must be inside the episode and last at least 0.1 seconds")
            }
            if index > 0 && samples[index - 1].end > sample.start {
                throw AudioToolError.invalid("Samples must be in time order and cannot overlap")
            }
            if let rating = sample.rating, !(1...5).contains(rating) {
                throw AudioToolError.invalid("Sample ratings must be between 1 and 5")
            }
            guard sample.note.count <= 1000, AudioToolText.clean(sample.note) == sample.note else {
                throw AudioToolError.invalid("Sample notes can contain up to 1000 characters without surrounding whitespace")
            }
        }
        guard decisionNote.count <= 1000, AudioToolText.clean(decisionNote) == decisionNote else {
            throw AudioToolError.invalid("The decision note can contain up to 1000 characters without surrounding whitespace")
        }
        guard position.isFinite, position >= audio.start, position <= audio.end else {
            throw AudioToolError.invalid("The saved position is outside the episode")
        }
        if mode != .fullEpisode {
            if let currentSampleID {
                guard let sample = queue.first(where: { $0.id == currentSampleID }),
                      position >= sample.start, position <= sample.end else {
                    throw AudioToolError.invalid("The saved position does not match the current sample")
                }
            } else if !queue.isEmpty {
                throw AudioToolError.invalid("Select a sample before saving the preview")
            }
        }
    }

    private mutating func change(_ body: (inout EpisodePreviewProject) throws -> Void) throws {
        var next = self
        try body(&next)
        next.samples.sort { $0.start < $1.start }
        try next.validate()
        self = next
    }

    private mutating func reconcile(preferring time: TimeInterval? = nil) {
        if mode == .fullEpisode { return }
        let items = queue
        if time == nil, let current = currentSample,
           items.contains(where: { $0.id == current.id }),
           position >= current.start, position <= current.end {
            return
        }
        let target = time ?? position
        if let match = items.first(where: { target >= $0.start && target < $0.end }) {
            currentSampleID = match.id
            position = target
        } else if let next = items.first(where: { $0.start >= target }) {
            currentSampleID = next.id
            position = next.start
        } else if let first = items.first {
            currentSampleID = first.id
            position = first.start
        } else {
            currentSampleID = nil
            position = min(audio.end, max(audio.start, target))
        }
        finished = false
    }

    public mutating func restart() {
        finished = false
        if mode == .fullEpisode {
            position = audio.start
        } else if let first = queue.first {
            currentSampleID = first.id
            position = first.start
        } else {
            currentSampleID = nil
            position = audio.start
        }
    }

    public mutating func regenerate(count: Int, length: TimeInterval,
                                    from lower: TimeInterval, to upper: TimeInterval) throws {
        try change { next in
            next.samples = try Self.generate(audio: next.audio, count: count, length: length,
                                             from: lower, to: upper)
            next.mode = .allSamples
            next.restart()
        }
    }

    public mutating func save(_ sample: EpisodePreviewSample) throws {
        var value = sample
        value.note = AudioToolText.clean(value.note)
        try change { next in
            if let index = next.samples.firstIndex(where: { $0.id == value.id }) {
                let old = next.samples[index]
                if old.start != value.start || old.end != value.end {
                    value.heard = false
                    if next.mode != .fullEpisode && next.currentSampleID == value.id {
                        next.position = value.start
                    }
                }
                next.samples[index] = value
            } else {
                next.samples.append(value)
            }
            next.samples.sort { $0.start < $1.start }
            next.reconcile()
        }
    }

    public mutating func rate(_ id: UUID, rating: Int?) throws {
        guard var sample = samples.first(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This sample no longer exists")
        }
        sample.rating = rating
        try save(sample)
    }

    public mutating func remove(_ id: UUID) throws {
        try change { next in
            guard let index = next.samples.firstIndex(where: { $0.id == id }) else {
                throw AudioToolError.invalid("This sample no longer exists")
            }
            let removed = next.samples.remove(at: index)
            if next.mode != .fullEpisode && next.currentSampleID == id {
                next.currentSampleID = nil
                next.reconcile(preferring: removed.end)
            }
        }
    }

    public mutating func setMode(_ mode: EpisodePreviewMode) throws {
        try change { next in
            guard next.mode != mode else { return }
            next.mode = mode
            next.finished = false
            if mode == .fullEpisode {
                if next.position >= next.audio.end { next.position = next.audio.start }
            } else {
                next.currentSampleID = nil
                next.reconcile(preferring: next.position)
            }
        }
    }

    public mutating func setPauseAfterSample(_ value: Bool) {
        pauseAfterSample = value
    }

    public mutating func decide(_ decision: EpisodePreviewDecision, note: String) throws {
        try change { next in
            next.decision = decision
            next.decisionNote = AudioToolText.clean(note)
        }
    }

    public mutating func selectSample(_ id: UUID) throws {
        try change { next in
            guard let sample = next.samples.first(where: { $0.id == id }) else {
                throw AudioToolError.invalid("This sample no longer exists")
            }
            if next.mode == .fullEpisode || (next.mode == .favorites && !sample.isFavorite) {
                next.mode = .allSamples
            }
            next.currentSampleID = id
            next.position = sample.start
            next.finished = false
        }
    }

    public mutating func continueEpisode(from id: UUID) throws {
        try change { next in
            guard let sample = next.samples.first(where: { $0.id == id }) else {
                throw AudioToolError.invalid("This sample no longer exists")
            }
            next.mode = .fullEpisode
            next.position = sample.start
            next.finished = false
            next.decision = .listen
        }
    }

    public mutating func moveSample(by offset: Int) throws {
        try change { next in
            guard next.mode != .fullEpisode else {
                throw AudioToolError.invalid("Switch to samples to move between samples")
            }
            let items = next.queue
            guard let index = items.firstIndex(where: { $0.id == next.currentSampleID }),
                  items.indices.contains(index + offset) else {
                throw AudioToolError.invalid("There is no sample in that direction")
            }
            let sample = items[index + offset]
            next.currentSampleID = sample.id
            next.position = sample.start
            next.finished = false
        }
    }

    public mutating func resetProgress() {
        for index in samples.indices {
            samples[index].heard = false
        }
        restart()
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                next.samples.removeAll { $0.end > track.duration }
            }
            for index in next.samples.indices {
                next.samples[index].heard = false
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        if finished { restart() }
        if mode == .fullEpisode {
            if position >= audio.end - 0.001 { position = audio.start }
            return
        }
        guard !queue.isEmpty else {
            if mode == .favorites {
                throw AudioToolError.invalid("Rate a sample 4 or 5 to listen to favorite samples")
            }
            throw AudioToolError.invalid("Add or generate samples before playing")
        }
        reconcile()
        if let sample = currentSample, position >= sample.end - 0.001 {
            position = sample.start
        }
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        if mode == .fullEpisode {
            return AudioProjectCursor(segment: audio, position: position)
        }
        guard let sample = currentSample else {
            if queue.isEmpty {
                return AudioProjectCursor(segment: audio, position: position)
            }
            throw AudioToolError.invalid("Select a sample to play")
        }
        var segment = audio
        segment.start = sample.start
        segment.end = sample.end
        return AudioProjectCursor(segment: segment, position: position)
    }

    public mutating func recordPlayback(_ time: TimeInterval) {
        guard time.isFinite else { return }
        if mode == .fullEpisode {
            position = min(audio.end, max(audio.start, time))
        } else if let sample = currentSample {
            position = min(sample.end, max(sample.start, time))
        }
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        if mode == .fullEpisode {
            position = audio.end
            finished = true
            return .stop("Finished the episode")
        }
        let items = queue
        guard let index = items.firstIndex(where: { $0.id == currentSampleID }) else {
            throw AudioToolError.invalid("The current sample no longer exists")
        }
        if let stored = samples.firstIndex(where: { $0.id == items[index].id }) {
            samples[stored].heard = true
        }
        guard index + 1 < items.count else {
            position = items[index].end
            finished = true
            return .stop("Finished the preview samples")
        }
        let next = items[index + 1]
        currentSampleID = next.id
        position = next.start
        if pauseAfterSample {
            return .stop("Sample finished. Rate it or press Play to hear the next sample")
        }
        return .continuePlaying
    }

    public mutating func seekPlayback(to time: TimeInterval) throws {
        guard time.isFinite, time >= audio.start, time < audio.end else {
            throw AudioToolError.invalid("Choose a position inside the episode")
        }
        if mode == .fullEpisode {
            position = time
            finished = false
            return
        }
        guard let sample = queue.first(where: { time >= $0.start && time < $0.end }) else {
            throw AudioToolError.invalid("Choose a time inside one of the preview samples, or switch to the full episode")
        }
        currentSampleID = sample.id
        position = time
        finished = false
    }

    public func playbackBoundaryChanged(from segment: AudioToolSegment) -> AudioProjectSeekAction {
        if finished { return .stop }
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
        return try encoder.encode(EpisodePreviewDocument(
            episodeTitle: audio.sourceTitle, samples: samples, pauseAfterSample: pauseAfterSample,
            decision: decision, decisionNote: decisionNote
        ))
    }

    private mutating func applyImport(_ imported: [EpisodePreviewSample], replacing: Bool) throws {
        guard !imported.isEmpty else {
            throw AudioToolError.invalid("The file does not contain any preview samples")
        }
        var values = imported
        for index in values.indices {
            values[index].id = UUID()
            values[index].note = AudioToolText.clean(values[index].note)
            values[index].heard = false
        }
        samples = (replacing ? [] : samples) + values
        samples.sort { $0.start < $1.start }
        if mode != .fullEpisode {
            currentSampleID = nil
            reconcile(preferring: audio.start)
        }
        finished = false
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document: EpisodePreviewDocument
        do {
            document = try JSONDecoder().decode(EpisodePreviewDocument.self, from: data)
        } catch {
            throw AudioToolError.invalid("This file is not a valid episode preview document")
        }
        guard document.format == "audio-player-episode-preview", document.version == 1 else {
            throw AudioToolError.invalid("This episode preview format or version is not supported")
        }
        try change { next in
            try next.applyImport(document.samples, replacing: replacing)
            if replacing {
                next.pauseAfterSample = document.pauseAfterSample
                next.decision = document.decision
                next.decisionNote = AudioToolText.clean(document.decisionNote)
            }
        }
    }

    public static func parseText(_ text: String) throws -> [EpisodePreviewSample] {
        var result: [EpisodePreviewSample] = []
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        for (index, raw) in lines.enumerated() {
            let line = AudioToolText.clean(raw.replacingOccurrences(of: "\u{FEFF}", with: ""))
            if line.isEmpty { continue }
            do {
                let fields = line.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false)
                    .map { AudioToolText.clean(String($0)) }
                guard fields.count == 3 else {
                    throw AudioToolError.invalid("Use start - end | rating | note")
                }
                let range = fields[0].components(separatedBy: "-").map { AudioToolText.clean($0) }
                guard range.count == 2 else {
                    throw AudioToolError.invalid("Enter a start and end time separated by -")
                }
                let start = try AudioToolText.parse(range[0])
                let end = try AudioToolText.parse(range[1])
                guard end - start >= 0.1 - 0.000001 else {
                    throw AudioToolError.invalid("Each sample must last at least 0.1 seconds")
                }
                var rating: Int?
                if !fields[1].isEmpty {
                    guard let value = Int(fields[1]), (1...5).contains(value) else {
                        throw AudioToolError.invalid("Rating must be empty or between 1 and 5")
                    }
                    rating = value
                }
                guard fields[2].count <= 1000 else {
                    throw AudioToolError.invalid("Sample notes can contain up to 1000 characters")
                }
                result.append(EpisodePreviewSample(start: start, end: end, rating: rating, note: fields[2]))
            } catch {
                throw AudioToolError.invalid("Line \(index + 1): \(error.localizedDescription)")
            }
        }
        guard !result.isEmpty else {
            throw AudioToolError.invalid("The text does not contain any preview samples")
        }
        return result
    }

    public mutating func importText(_ data: Data, replacing: Bool) throws {
        guard let text = String(data: data, encoding: .utf8) else {
            throw AudioToolError.invalid("The text file must use UTF-8")
        }
        let parsed = try Self.parseText(text)
        try change { next in
            try next.applyImport(parsed, replacing: replacing)
        }
    }

    public func textData() -> Data {
        let lines = samples.map { sample in
            let note = sample.note.components(separatedBy: .newlines).joined(separator: " ")
            return "\(String(sample.start)) - \(String(sample.end)) | \(sample.rating.map(String.init) ?? "") | \(note)"
        }
        return Data((lines.joined(separator: "\n") + (lines.isEmpty ? "" : "\n")).utf8)
    }

    public func csvData() -> Data {
        var lines = ["episode,start_seconds,end_seconds,rating,heard,note"]
        for sample in samples {
            lines.append([
                ListenerCSV.field(audio.sourceTitle),
                String(sample.start),
                String(sample.end),
                sample.rating.map(String.init) ?? "",
                sample.heard ? "yes" : "no",
                ListenerCSV.field(sample.note)
            ].joined(separator: ","))
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }
}
