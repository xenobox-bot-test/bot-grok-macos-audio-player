import Foundation

public struct TutorialStep: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var instructions: String
    public var handsOnMinutes: Int
    public var prerequisites: [UUID]
    public var materials: [String]
    public var completed: Bool
    public var result: String

    public init(id: UUID = UUID(), title: String, start: TimeInterval, end: TimeInterval,
                instructions: String = "", handsOnMinutes: Int = 5,
                prerequisites: [UUID] = [], materials: [String] = [],
                completed: Bool = false, result: String = "") {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.instructions = instructions
        self.handsOnMinutes = handsOnMinutes
        self.prerequisites = prerequisites
        self.materials = materials
        self.completed = completed
        self.result = result
    }

    public func cleaned() throws -> TutorialStep {
        var value = self
        value.title = try AudioToolText.name(title, label: "step title")
        value.instructions = AudioToolText.clean(instructions)
        value.result = AudioToolText.clean(result)
        var seen = Set<String>()
        value.materials = []
        for material in materials {
            let text = try AudioToolText.name(material, label: "material", limit: 100)
            if seen.insert(PodcastTutorialProject.materialKey(text)).inserted {
                value.materials.append(text)
            }
        }
        return value
    }
}

public struct TutorialMaterial: Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var prepared: Bool
    public var remainingUses: Int
}

public struct PodcastTutorialDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var steps: [TutorialStep]
    public var preparedMaterials: [String]
}

public struct PodcastTutorialProject: AudioProject {
    public static let kindName = "podcast tutorial"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var steps: [TutorialStep] = []
    public var preparedMaterials: [String] = []
    public var pauseAfterStep = true
    public var skipCompleted = true
    public var currentStepID: UUID?
    public var position: TimeInterval = 0
    public var finished = false

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public static func materialKey(_ value: String) -> String {
        AudioToolText.clean(value).folding(options: [.caseInsensitive, .diacriticInsensitive],
                                          locale: Locale(identifier: "en_US_POSIX"))
    }

    public var currentStep: TutorialStep? {
        steps.first { $0.id == currentStepID }
    }

    public var completedCount: Int {
        steps.filter(\.completed).count
    }

    public var progress: Double {
        steps.isEmpty ? 0 : Double(completedCount) / Double(steps.count)
    }

    public var remainingMinutes: Double {
        steps.filter { !$0.completed }.reduce(0) {
            $0 + Double($1.handsOnMinutes) + ($1.end - $1.start) / 60
        }
    }

    public var materials: [TutorialMaterial] {
        var result: [TutorialMaterial] = []
        for step in steps {
            for material in step.materials {
                let key = Self.materialKey(material)
                if let index = result.firstIndex(where: { $0.id == key }) {
                    if !step.completed { result[index].remainingUses += 1 }
                } else {
                    result.append(TutorialMaterial(id: key, name: material,
                                                   prepared: preparedMaterials.contains(key),
                                                   remainingUses: step.completed ? 0 : 1))
                }
            }
        }
        return result
    }

    public func blockers(for step: TutorialStep) -> [String] {
        var result: [String] = []
        for prerequisite in step.prerequisites {
            if let required = steps.first(where: { $0.id == prerequisite }) {
                if !required.completed { result.append("Complete \(required.title)") }
            } else {
                result.append("A prerequisite is missing")
            }
        }
        for material in step.materials where !preparedMaterials.contains(Self.materialKey(material)) {
            result.append("Prepare \(material)")
        }
        return result
    }

    public var readySteps: [TutorialStep] {
        steps.filter { !$0.completed && blockers(for: $0).isEmpty }
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        guard steps.count <= 100, Set(steps.map(\.id)).count == steps.count else {
            throw AudioToolError.invalid("Save up to 100 tutorial steps with unique identifiers")
        }
        var earlier: [UUID: TutorialStep] = [:]
        var used = Set<String>()
        for step in steps {
            try ListenerEntryValidation.text(step.title, label: "step title")
            try ListenerEntryValidation.range(start: step.start, end: step.end, audio: audio)
            try ListenerEntryValidation.note(step.instructions, limit: 4000)
            try ListenerEntryValidation.note(step.result, limit: 2000)
            guard (0...1440).contains(step.handsOnMinutes) else {
                throw AudioToolError.invalid("Hands-on time must be between 0 and 1440 minutes")
            }
            guard Set(step.prerequisites).count == step.prerequisites.count else {
                throw AudioToolError.invalid("A step cannot list the same prerequisite twice")
            }
            for prerequisite in step.prerequisites {
                guard let required = earlier[prerequisite] else {
                    throw AudioToolError.invalid("Prerequisites for \(step.title) must appear before that step")
                }
                if step.completed && !required.completed {
                    throw AudioToolError.invalid("\(step.title) is completed, but its prerequisite \(required.title) is not")
                }
            }
            guard step.materials.count <= 20 else {
                throw AudioToolError.invalid("Each step can use up to 20 materials")
            }
            var local = Set<String>()
            for material in step.materials {
                try ListenerEntryValidation.text(material, label: "material", limit: 100)
                let key = Self.materialKey(material)
                guard local.insert(key).inserted else {
                    throw AudioToolError.invalid("A step contains the same material twice")
                }
                used.insert(key)
            }
            if !step.completed && !step.result.isEmpty {
                throw AudioToolError.invalid("Only completed steps can have a recorded result")
            }
            earlier[step.id] = step
        }
        guard Set(preparedMaterials).count == preparedMaterials.count,
              Set(preparedMaterials).isSubset(of: used) else {
            throw AudioToolError.invalid("The materials checklist does not match the tutorial")
        }
        if steps.isEmpty {
            guard currentStepID == nil, position == 0, !finished else {
                throw AudioToolError.invalid("The saved playback position does not match the tutorial")
            }
        } else {
            guard let current = currentStep else {
                throw AudioToolError.invalid("The current tutorial step is missing")
            }
            guard position.isFinite, position >= current.start, position <= current.end else {
                throw AudioToolError.invalid("The saved position is outside the current tutorial step")
            }
        }
    }

    private mutating func change(_ body: (inout PodcastTutorialProject) throws -> Void) throws {
        var next = self
        try body(&next)
        let used = Set(next.steps.flatMap(\.materials).map(Self.materialKey))
        next.preparedMaterials.removeAll { !used.contains($0) }
        if next.steps.isEmpty {
            next.currentStepID = nil
            next.position = 0
            next.finished = false
        } else if let current = next.currentStep {
            next.position = min(current.end, max(current.start, next.position))
            if !next.finished && next.position >= current.end {
                next.position = current.start
            }
        } else {
            let oldIndex = steps.firstIndex { $0.id == currentStepID } ?? 0
            let replacement = next.steps[min(oldIndex, next.steps.count - 1)]
            next.currentStepID = replacement.id
            next.position = replacement.start
            next.finished = false
        }
        try next.validate()
        self = next
    }

    private func index(of stepID: UUID) throws -> Int {
        guard let index = steps.firstIndex(where: { $0.id == stepID }) else {
            throw AudioToolError.invalid("This tutorial step no longer exists")
        }
        return index
    }

    public mutating func save(_ step: TutorialStep) throws {
        let value = try step.cleaned()
        try change { next in
            if let index = next.steps.firstIndex(where: { $0.id == value.id }) {
                next.steps[index] = value
            } else {
                next.steps.append(value)
            }
        }
    }

    public mutating func remove(_ stepID: UUID) throws {
        let index = try index(of: stepID)
        let dependents = steps.filter { $0.prerequisites.contains(stepID) }
        guard dependents.isEmpty else {
            throw AudioToolError.invalid("Remove this prerequisite from \(dependents.map(\.title).joined(separator: ", ")) before deleting the step")
        }
        try change { $0.steps.remove(at: index) }
    }

    public mutating func move(_ stepID: UUID, by offset: Int) throws {
        let index = try index(of: stepID)
        guard offset == -1 || offset == 1, steps.indices.contains(index + offset) else {
            throw AudioToolError.invalid("This step cannot move further in that direction")
        }
        try change { $0.steps.swapAt(index, index + offset) }
    }

    public mutating func sortByTime() throws {
        try change { next in
            next.steps = next.steps.enumerated().sorted {
                $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
            }.map(\.element)
        }
    }

    public mutating func setMaterial(_ key: String, prepared: Bool) throws {
        guard materials.contains(where: { $0.id == key }) else {
            throw AudioToolError.invalid("This material is no longer used by the tutorial")
        }
        try change { next in
            next.preparedMaterials.removeAll { $0 == key }
            if prepared {
                next.preparedMaterials.append(key)
                next.preparedMaterials.sort()
            }
        }
    }

    public mutating func prepareAllMaterials() throws {
        try change { next in
            next.preparedMaterials = next.materials.map(\.id).sorted()
        }
    }

    public mutating func complete(_ stepID: UUID, result: String = "") throws {
        let index = try index(of: stepID)
        let step = steps[index]
        let blocked = blockers(for: step)
        guard blocked.isEmpty else {
            throw AudioToolError.invalid(blocked.joined(separator: ". "))
        }
        let text = AudioToolText.clean(result)
        try ListenerEntryValidation.note(text)
        try change { next in
            next.steps[index].completed = true
            next.steps[index].result = text
            if next.currentStepID == stepID {
                if let ready = next.readySteps.first(where: { candidate in
                    (next.steps.firstIndex(where: { $0.id == candidate.id }) ?? -1) > index
                }) ?? next.readySteps.first {
                    next.currentStepID = ready.id
                    next.position = ready.start
                    next.finished = false
                } else if next.steps.allSatisfy(\.completed) {
                    next.position = step.end
                    next.finished = true
                } else if let following = next.steps.dropFirst(index + 1).first(where: { !$0.completed })
                    ?? next.steps.first(where: { !$0.completed }) {
                    next.currentStepID = following.id
                    next.position = following.start
                    next.finished = false
                }
            } else if next.steps.allSatisfy(\.completed) {
                next.currentStepID = stepID
                next.position = step.end
                next.finished = true
            }
        }
    }

    public func dependents(of stepID: UUID) -> Set<UUID> {
        var result = Set<UUID>()
        for step in steps {
            if step.prerequisites.contains(where: { $0 == stepID || result.contains($0) }) {
                result.insert(step.id)
            }
        }
        return result
    }

    public mutating func reopen(_ stepID: UUID) throws {
        let index = try index(of: stepID)
        guard steps[index].completed else {
            throw AudioToolError.invalid("This tutorial step is not completed")
        }
        let affected = dependents(of: stepID).union([stepID])
        try change { next in
            for i in next.steps.indices where affected.contains(next.steps[i].id) {
                next.steps[i].completed = false
                next.steps[i].result = ""
            }
            next.currentStepID = stepID
            next.position = next.steps[index].start
            next.finished = false
        }
    }

    public mutating func resetProgress() throws {
        try change { next in
            for i in next.steps.indices {
                next.steps[i].completed = false
                next.steps[i].result = ""
            }
            next.preparedMaterials = []
            next.restart()
        }
    }

    public mutating func configure(pauseAfterStep: Bool, skipCompleted: Bool) throws {
        try change { next in
            next.pauseAfterStep = pauseAfterStep
            next.skipCompleted = skipCompleted
        }
    }

    public mutating func select(_ stepID: UUID) throws {
        let step = steps[try index(of: stepID)]
        let blocked = blockers(for: step)
        if !step.completed && !blocked.isEmpty {
            throw AudioToolError.invalid(blocked.joined(separator: ". "))
        }
        currentStepID = step.id
        position = step.start
        finished = false
    }

    public mutating func restart() {
        let first = (skipCompleted ? steps.first(where: { !$0.completed }) : steps.first) ?? steps.first
        currentStepID = first?.id
        position = first?.start ?? 0
        finished = false
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                let removed = Set(next.steps.filter { $0.end > track.duration }.map(\.id))
                if let dependent = next.steps.first(where: {
                    !removed.contains($0.id) && $0.prerequisites.contains(where: { removed.contains($0) })
                }) {
                    throw AudioToolError.invalid("\(dependent.title) depends on a step beyond the end of the replacement audio")
                }
                next.steps.removeAll { removed.contains($0.id) }
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        guard !steps.isEmpty else {
            throw AudioToolError.invalid("Add a tutorial step before playing")
        }
        if finished { restart() }
        guard let current = currentStep else {
            throw AudioToolError.invalid("Choose a tutorial step")
        }
        if !current.completed {
            let blocked = blockers(for: current)
            guard blocked.isEmpty else {
                throw AudioToolError.invalid(blocked.joined(separator: ". "))
            }
        }
        if position >= current.end { position = current.start }
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        guard let current = currentStep else {
            throw AudioToolError.invalid("Add a tutorial step to start listening")
        }
        var segment = audio
        segment.start = current.start
        segment.end = current.end
        return AudioProjectCursor(segment: segment, position: position)
    }

    public mutating func recordPlayback(_ time: TimeInterval) {
        guard time.isFinite, let current = currentStep else { return }
        position = min(current.end, max(current.start, time))
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        guard let index = steps.firstIndex(where: { $0.id == currentStepID }) else {
            throw AudioToolError.invalid("The current tutorial step is missing")
        }
        let completed = steps[index]
        if let next = steps.dropFirst(index + 1).first(where: { !skipCompleted || !$0.completed }) {
            currentStepID = next.id
            position = next.start
            finished = false
            let blocked = next.completed ? [] : blockers(for: next)
            if !blocked.isEmpty {
                return .stop("Next step: \(next.title). " + blocked.joined(separator: ". "))
            }
            if pauseAfterStep {
                return .stop("Finished listening to \(completed.title). Try the step, then continue with \(next.title)")
            }
            return .continuePlaying
        }
        position = completed.end
        finished = true
        return .stop("Finished the tutorial audio. Mark any remaining steps as completed")
    }

    public mutating func seekPlayback(to time: TimeInterval) throws {
        guard let current = currentStep else {
            throw AudioToolError.invalid("Choose a tutorial step before changing the playback position")
        }
        guard time.isFinite, time >= current.start, time < current.end else {
            throw AudioToolError.invalid("Choose a position inside the current tutorial step")
        }
        position = time
        finished = false
    }

    public func playbackBoundaryChanged(from segment: AudioToolSegment) -> AudioProjectSeekAction {
        guard let cursor = try? playbackCursor() else { return .stop }
        return cursor.segment == segment ? .keep : .restart
    }

    public func documentData() throws -> Data {
        try validate()
        return try ListenerEntryValidation.encode(PodcastTutorialDocument(
            format: "audio-player-podcast-tutorial", version: 1,
            steps: steps, preparedMaterials: preparedMaterials
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(PodcastTutorialDocument.self, from: data)
        guard document.format == "audio-player-podcast-tutorial", document.version == 1 else {
            throw AudioToolError.invalid("This tutorial format or version is not supported")
        }
        guard !document.steps.isEmpty else {
            throw AudioToolError.invalid("The file does not contain any tutorial steps")
        }
        var identifiers: [UUID: UUID] = [:]
        for step in document.steps {
            guard identifiers[step.id] == nil else {
                throw AudioToolError.invalid("The imported tutorial contains duplicate step identifiers")
            }
            identifiers[step.id] = UUID()
        }
        let imported = try document.steps.map { step -> TutorialStep in
            var value = try step.cleaned()
            guard let newID = identifiers[step.id] else {
                throw AudioToolError.invalid("The imported tutorial contains an invalid step")
            }
            value.id = newID
            value.prerequisites = try step.prerequisites.map { prerequisite in
                guard let mapped = identifiers[prerequisite] else {
                    throw AudioToolError.invalid("An imported step refers to a missing prerequisite")
                }
                return mapped
            }
            return value
        }
        let importedMaterials = Set(imported.flatMap(\.materials).map(Self.materialKey))
        guard Set(document.preparedMaterials).count == document.preparedMaterials.count,
              Set(document.preparedMaterials).isSubset(of: importedMaterials) else {
            throw AudioToolError.invalid("The imported materials checklist is invalid")
        }
        try change { next in
            next.steps = (replacing ? [] : next.steps) + imported
            next.preparedMaterials = Array(Set((replacing ? [] : next.preparedMaterials) + document.preparedMaterials)).sorted()
            if replacing { next.restart() }
        }
    }

    public func csvData() -> Data {
        var lines = ["order,title,start_seconds,end_seconds,hands_on_minutes,prerequisites,materials,status,instructions,result"]
        for (index, step) in steps.enumerated() {
            let prerequisites = step.prerequisites.compactMap { id in steps.first(where: { $0.id == id })?.title }
            lines.append([
                String(index + 1),
                ListenerCSV.field(step.title),
                String(step.start),
                String(step.end),
                String(step.handsOnMinutes),
                ListenerCSV.field(prerequisites.joined(separator: "; ")),
                ListenerCSV.field(step.materials.joined(separator: "; ")),
                step.completed ? "completed" : "pending",
                ListenerCSV.field(step.instructions),
                ListenerCSV.field(step.result)
            ].joined(separator: ","))
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    public func guideData() throws -> Data {
        try validate()
        guard !steps.isEmpty else {
            throw AudioToolError.invalid("Add a tutorial step before exporting a guide")
        }
        var lines = ["# \(name)", "", audio.sourceTitle, ""]
        if !materials.isEmpty {
            lines.append("## Materials")
            lines.append("")
            for material in materials {
                lines.append("- [\(material.prepared ? "x" : " ")] \(material.name)")
            }
            lines.append("")
        }
        for (index, step) in steps.enumerated() {
            lines.append("## \(index + 1). \(step.title)")
            lines.append("")
            lines.append("\(AudioToolText.format(step.start)) to \(AudioToolText.format(step.end)), \(step.handsOnMinutes) minutes of hands-on work")
            if !step.instructions.isEmpty {
                lines.append("")
                lines.append(step.instructions)
            }
            let prerequisites = step.prerequisites.compactMap { id in steps.first(where: { $0.id == id })?.title }
            if !prerequisites.isEmpty {
                lines.append("")
                lines.append("Requires: " + prerequisites.joined(separator: ", "))
            }
            lines.append("")
            lines.append(step.completed ? "Status: Completed" : "Status: Pending")
            if !step.result.isEmpty { lines.append("Result: " + step.result) }
            lines.append("")
        }
        return Data(lines.joined(separator: "\n").utf8)
    }
}
