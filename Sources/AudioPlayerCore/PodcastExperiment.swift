import Foundation

public enum PodcastExperimentStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case active
    case adopted
    case rejected
    case inconclusive

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .active: return "In Progress"
        case .adopted: return "Adopted"
        case .rejected: return "Rejected"
        case .inconclusive: return "Inconclusive"
        }
    }
}

public enum PodcastExperimentMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case active
    case all
    case concluded
    case fullEpisode

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .active: return "In Progress"
        case .all: return "All Experiments"
        case .concluded: return "Concluded"
        case .fullEpisode: return "Entire Episode"
        }
    }
}

public struct PodcastExperimentTrial: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var date: Date
    public var value: Double
    public var note: String

    public init(id: UUID = UUID(), date: Date = Date(), value: Double, note: String = "") {
        self.id = id
        self.date = date
        self.value = value
        self.note = note
    }
}

public struct PodcastExperiment: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var hypothesis: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var metric: String
    public var unit: String
    public var baseline: Double
    public var target: Double
    public var trials: [PodcastExperimentTrial]
    public var status: PodcastExperimentStatus
    public var conclusion: String

    public init(id: UUID = UUID(), title: String, hypothesis: String = "",
                start: TimeInterval, end: TimeInterval, metric: String, unit: String = "",
                baseline: Double = 0, target: Double = 1,
                trials: [PodcastExperimentTrial] = [], status: PodcastExperimentStatus = .active,
                conclusion: String = "") {
        self.id = id
        self.title = title
        self.hypothesis = hypothesis
        self.start = start
        self.end = end
        self.metric = metric
        self.unit = unit
        self.baseline = baseline
        self.target = target
        self.trials = trials
        self.status = status
        self.conclusion = conclusion
    }

    public var average: Double? {
        guard !trials.isEmpty else { return nil }
        return trials.reduce(0) { $0 + $1.value } / Double(trials.count)
    }

    public var latest: PodcastExperimentTrial? { trials.last }

    public var progress: Double? {
        guard let latest, target != baseline else { return nil }
        return min(1, max(0, (latest.value - baseline) / (target - baseline)))
    }

    public var reachedTarget: Bool {
        guard let latest else { return false }
        if target > baseline { return latest.value >= target }
        if target < baseline { return latest.value <= target }
        return latest.value == target
    }
}

public struct PodcastExperimentDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var episodeTitle: String
    public var experiments: [PodcastExperiment]
}

public struct PodcastExperimentProject: AudioProject {
    public static let kindName = "podcast experiment"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var experiments: [PodcastExperiment] = []
    public var mode = PodcastExperimentMode.active
    public var currentExperimentID: UUID?
    public var position: TimeInterval = 0
    public var finished = false
    public var pauseAfterExperiment = true

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public var queue: [PodcastExperiment] {
        switch mode {
        case .active: return experiments.filter { $0.status == .active }
        case .all: return experiments
        case .concluded: return experiments.filter { $0.status != .active }
        case .fullEpisode: return []
        }
    }

    public var currentExperiment: PodcastExperiment? {
        queue.first { $0.id == currentExperimentID }
    }

    public static func parseNumber(_ text: String) throws -> Double {
        let value = AudioToolText.clean(text)
        guard !value.isEmpty, let number = Double(value), validNumber(number) else {
            throw AudioToolError.invalid("Enter a number between -1000000000 and 1000000000")
        }
        return number
    }

    private static func validNumber(_ value: Double) -> Bool {
        value.isFinite && abs(value) <= 1_000_000_000
    }

    private static func validNote(_ value: String, limit: Int = 2000) -> Bool {
        value.count <= limit && AudioToolText.clean(value) == value
    }

    public func validate() throws {
        try audio.validate()
        guard audio.start == 0 else {
            throw AudioToolError.invalid("An experiment log must start at the beginning of the episode")
        }
        guard experiments.count <= 100, Set(experiments.map(\.id)).count == experiments.count else {
            throw AudioToolError.invalid("Save up to 100 experiments with unique identifiers")
        }
        var trialIDs = Set<UUID>()
        for experiment in experiments {
            guard try AudioToolText.name(experiment.title, label: "experiment title") == experiment.title,
                  try AudioToolText.name(experiment.metric, label: "metric") == experiment.metric else {
                throw AudioToolError.invalid("Experiment titles and metrics cannot start or end with whitespace")
            }
            guard AudioToolText.validTime(experiment.start), AudioToolText.validTime(experiment.end),
                  experiment.start >= audio.start, experiment.end <= audio.end,
                  experiment.end - experiment.start >= 0.1 - 0.000001 else {
                throw AudioToolError.invalid("Each experiment must refer to at least 0.1 seconds inside the episode")
            }
            guard Self.validNumber(experiment.baseline), Self.validNumber(experiment.target),
                  Self.validNote(experiment.unit, limit: 30),
                  Self.validNote(experiment.hypothesis), Self.validNote(experiment.conclusion) else {
                throw AudioToolError.invalid("Check the experiment measurements, unit, and notes")
            }
            guard experiment.trials.count <= 200 else {
                throw AudioToolError.invalid("Each experiment can contain up to 200 trials")
            }
            for (index, trial) in experiment.trials.enumerated() {
                guard trialIDs.insert(trial.id).inserted else {
                    throw AudioToolError.invalid("Experiment trials contain duplicate identifiers")
                }
                guard Self.validNumber(trial.value), trial.date.timeIntervalSinceReferenceDate.isFinite,
                      Self.validNote(trial.note) else {
                    throw AudioToolError.invalid("Each trial needs a valid measurement, date, and note")
                }
                if index > 0 && experiment.trials[index - 1].date > trial.date {
                    throw AudioToolError.invalid("Trials must be saved in date order")
                }
            }
            if experiment.status != .active && experiment.conclusion.isEmpty {
                throw AudioToolError.invalid("Write a conclusion before closing an experiment")
            }
        }
        guard position.isFinite, position >= audio.start, position <= audio.end else {
            throw AudioToolError.invalid("The saved position is outside the episode")
        }
        if mode != .fullEpisode {
            if let currentExperimentID {
                guard let current = queue.first(where: { $0.id == currentExperimentID }),
                      position >= current.start, position <= current.end else {
                    throw AudioToolError.invalid("The saved position does not match the current experiment")
                }
            } else if !queue.isEmpty {
                throw AudioToolError.invalid("Select an experiment before saving")
            }
        }
    }

    private mutating func change(_ body: (inout PodcastExperimentProject) throws -> Void) throws {
        var next = self
        try body(&next)
        next.experiments = next.experiments.enumerated().sorted {
            if $0.element.start == $1.element.start { return $0.offset < $1.offset }
            return $0.element.start < $1.element.start
        }.map(\.element)
        next.reconcile()
        try next.validate()
        self = next
    }

    private mutating func reconcile() {
        guard mode != .fullEpisode else { return }
        if let current = currentExperiment {
            if position < current.start || position > current.end {
                position = current.start
                finished = false
            }
            return
        }
        currentExperimentID = queue.first?.id
        position = queue.first?.start ?? audio.start
        finished = false
    }

    public mutating func save(_ experiment: PodcastExperiment) throws {
        var value = experiment
        value.title = try AudioToolText.name(value.title, label: "experiment title")
        value.metric = try AudioToolText.name(value.metric, label: "metric")
        value.unit = AudioToolText.clean(value.unit)
        value.hypothesis = AudioToolText.clean(value.hypothesis)
        value.conclusion = AudioToolText.clean(value.conclusion)
        try change { next in
            if let index = next.experiments.firstIndex(where: { $0.id == value.id }) {
                let previous = next.experiments[index]
                if previous.metric != value.metric || previous.unit != value.unit {
                    guard previous.trials.isEmpty else {
                        throw AudioToolError.invalid("Remove existing trials before changing the metric or unit")
                    }
                }
                value.trials = previous.trials
                value.status = previous.status
                value.conclusion = previous.conclusion
                next.experiments[index] = value
            } else {
                next.experiments.append(value)
            }
        }
    }

    public mutating func remove(_ experimentID: UUID) throws {
        try change { next in
            guard next.experiments.contains(where: { $0.id == experimentID }) else {
                throw AudioToolError.invalid("This experiment no longer exists")
            }
            next.experiments.removeAll { $0.id == experimentID }
        }
    }

    public mutating func saveTrial(_ trial: PodcastExperimentTrial, experimentID: UUID) throws {
        var value = trial
        value.note = AudioToolText.clean(value.note)
        try change { next in
            guard let index = next.experiments.firstIndex(where: { $0.id == experimentID }) else {
                throw AudioToolError.invalid("This experiment no longer exists")
            }
            guard next.experiments[index].status == .active else {
                throw AudioToolError.invalid("Reopen this experiment before changing its trials")
            }
            if let trialIndex = next.experiments[index].trials.firstIndex(where: { $0.id == value.id }) {
                next.experiments[index].trials[trialIndex] = value
            } else {
                next.experiments[index].trials.append(value)
            }
            next.experiments[index].trials = next.experiments[index].trials.enumerated().sorted {
                if $0.element.date == $1.element.date { return $0.offset < $1.offset }
                return $0.element.date < $1.element.date
            }.map(\.element)
        }
    }

    public mutating func removeTrial(_ trialID: UUID, experimentID: UUID) throws {
        try change { next in
            guard let index = next.experiments.firstIndex(where: { $0.id == experimentID }),
                  next.experiments[index].trials.contains(where: { $0.id == trialID }) else {
                throw AudioToolError.invalid("This trial no longer exists")
            }
            guard next.experiments[index].status == .active else {
                throw AudioToolError.invalid("Reopen this experiment before changing its trials")
            }
            next.experiments[index].trials.removeAll { $0.id == trialID }
        }
    }

    public mutating func conclude(_ experimentID: UUID, status: PodcastExperimentStatus, conclusion: String) throws {
        let text = AudioToolText.clean(conclusion)
        guard text.count <= 2000 else {
            throw AudioToolError.invalid("A conclusion can contain up to 2000 characters")
        }
        if status != .active && text.isEmpty {
            throw AudioToolError.invalid("Write a conclusion before closing an experiment")
        }
        try change { next in
            guard let index = next.experiments.firstIndex(where: { $0.id == experimentID }) else {
                throw AudioToolError.invalid("This experiment no longer exists")
            }
            if (status == .adopted || status == .rejected) && next.experiments[index].trials.isEmpty {
                throw AudioToolError.invalid("Record a trial before adopting or rejecting an experiment")
            }
            next.experiments[index].status = status
            next.experiments[index].conclusion = text
        }
    }

    public mutating func setMode(_ value: PodcastExperimentMode) throws {
        try change { next in
            next.mode = value
            next.restart()
        }
    }

    public mutating func restart() {
        finished = false
        if mode == .fullEpisode {
            currentExperimentID = nil
            position = audio.start
        } else {
            currentExperimentID = queue.first?.id
            position = queue.first?.start ?? audio.start
        }
    }

    public mutating func select(_ experimentID: UUID) throws {
        guard let experiment = experiments.first(where: { $0.id == experimentID }) else {
            throw AudioToolError.invalid("This experiment no longer exists")
        }
        if !queue.contains(where: { $0.id == experimentID }) {
            mode = .all
        }
        currentExperimentID = experiment.id
        position = experiment.start
        finished = false
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                next.experiments.removeAll { $0.end > track.duration }
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        if finished { restart() }
        if mode == .fullEpisode {
            if position >= audio.end { position = audio.start }
            return
        }
        guard !queue.isEmpty else {
            throw AudioToolError.invalid("There are no experiments in this playback mode. Add an experiment or choose another mode")
        }
        reconcile()
        if let current = currentExperiment, position >= current.end {
            position = current.start
        }
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        if mode == .fullEpisode {
            return AudioProjectCursor(segment: audio, position: position)
        }
        guard let current = currentExperiment else {
            return AudioProjectCursor(segment: audio, position: position)
        }
        var segment = audio
        segment.start = current.start
        segment.end = current.end
        return AudioProjectCursor(segment: segment, position: position)
    }

    public mutating func recordPlayback(_ time: TimeInterval) {
        guard time.isFinite else { return }
        if mode != .fullEpisode, let current = currentExperiment {
            position = min(current.end, max(current.start, time))
        } else {
            position = min(audio.end, max(audio.start, time))
        }
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        if mode == .fullEpisode {
            position = audio.end
            finished = true
            return .stop("Finished the episode")
        }
        let items = queue
        guard let index = items.firstIndex(where: { $0.id == currentExperimentID }) else {
            throw AudioToolError.invalid("The current experiment no longer exists")
        }
        guard index + 1 < items.count else {
            position = items[index].end
            finished = true
            return .stop("Finished the experiment audio")
        }
        currentExperimentID = items[index + 1].id
        position = items[index + 1].start
        if pauseAfterExperiment {
            return .stop("Experiment audio finished. Record a trial or press Play for the next experiment")
        }
        return .continuePlaying
    }

    public mutating func seekPlayback(to time: TimeInterval) throws {
        guard time.isFinite, time >= audio.start, time < audio.end else {
            throw AudioToolError.invalid("Choose a position inside the episode")
        }
        if mode != .fullEpisode {
            if let current = currentExperiment, time >= current.start, time < current.end {
                position = time
                finished = false
                return
            }
            guard let match = queue.first(where: { time >= $0.start && time < $0.end }) else {
                throw AudioToolError.invalid("Choose a time inside an experiment, or switch to the entire episode")
            }
            currentExperimentID = match.id
        }
        position = time
        finished = false
    }

    public func playbackBoundaryChanged(from segment: AudioToolSegment) -> AudioProjectSeekAction {
        if finished { return .stop }
        guard let cursor = try? playbackCursor() else { return .stop }
        return cursor.segment == segment ? .keep : .restart
    }

    public func documentData() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(PodcastExperimentDocument(
            format: "audio-player-podcast-experiments", version: 1,
            episodeTitle: audio.sourceTitle, experiments: experiments
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        guard !data.isEmpty, data.count <= 10_000_000 else {
            throw AudioToolError.invalid("Choose an experiment document smaller than 10 MB")
        }
        let document: PodcastExperimentDocument
        do {
            document = try JSONDecoder().decode(PodcastExperimentDocument.self, from: data)
        } catch {
            throw AudioToolError.invalid("This file is not a valid podcast experiment document")
        }
        guard document.format == "audio-player-podcast-experiments", document.version == 1 else {
            throw AudioToolError.invalid("This podcast experiment format or version is not supported")
        }
        guard !document.experiments.isEmpty else {
            throw AudioToolError.invalid("The file does not contain any experiments")
        }
        var imported = document.experiments
        for index in imported.indices {
            imported[index].id = UUID()
            imported[index].title = try AudioToolText.name(imported[index].title, label: "experiment title")
            imported[index].metric = try AudioToolText.name(imported[index].metric, label: "metric")
            imported[index].unit = AudioToolText.clean(imported[index].unit)
            imported[index].hypothesis = AudioToolText.clean(imported[index].hypothesis)
            imported[index].conclusion = AudioToolText.clean(imported[index].conclusion)
            for trial in imported[index].trials.indices {
                imported[index].trials[trial].id = UUID()
                imported[index].trials[trial].note = AudioToolText.clean(imported[index].trials[trial].note)
            }
        }
        try change { next in
            next.experiments = (replacing ? [] : next.experiments) + imported
            next.restart()
        }
    }

    public static func numberText(_ value: Double) -> String {
        guard value.isFinite else { return "" }
        return String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    public func markdownData() -> Data {
        func line(_ text: String) -> String {
            text.components(separatedBy: .newlines).joined(separator: " ")
        }
        var lines = ["# " + line(name), "", "Episode: " + line(audio.sourceTitle), ""]
        for experiment in experiments {
            let unit = experiment.unit.isEmpty ? "" : " " + line(experiment.unit)
            lines.append("## " + line(experiment.title))
            lines.append("")
            lines.append("- Audio: " + AudioToolText.format(experiment.start) + " to " + AudioToolText.format(experiment.end))
            lines.append("- Status: " + experiment.status.title)
            lines.append("- Metric: " + line(experiment.metric))
            lines.append("- Baseline: " + Self.numberText(experiment.baseline) + unit)
            lines.append("- Target: " + Self.numberText(experiment.target) + unit)
            if !experiment.hypothesis.isEmpty {
                lines.append("- Hypothesis: " + line(experiment.hypothesis))
            }
            if let average = experiment.average {
                lines.append("- Average: " + Self.numberText(average) + unit)
            }
            lines.append("")
            for trial in experiment.trials {
                let date = ISO8601DateFormatter().string(from: trial.date)
                lines.append("- " + date + ": " + Self.numberText(trial.value) + unit +
                             (trial.note.isEmpty ? "" : " — " + line(trial.note)))
            }
            if !experiment.conclusion.isEmpty {
                lines.append("")
                lines.append("Conclusion: " + line(experiment.conclusion))
            }
            lines.append("")
        }
        return Data(lines.joined(separator: "\n").utf8)
    }
}
