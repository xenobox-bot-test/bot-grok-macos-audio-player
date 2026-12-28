import Foundation

public enum AudioToolError: Error, Equatable, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        }
    }
}

public enum AudioToolText {
    public static func clean(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func name(_ value: String, label: String = "name", limit: Int = 200) throws -> String {
        let result = clean(value)
        guard !result.isEmpty, result.count <= limit else {
            throw AudioToolError.invalid("Enter a \(label) of 1 to \(limit) characters")
        }
        return result
    }

    public static func validTime(_ value: TimeInterval) -> Bool {
        value.isFinite && value >= 0 && value <= 10_000_000
    }

    public static func parse(_ text: String) throws -> TimeInterval {
        let parts = clean(text).components(separatedBy: ":")
        guard (1...3).contains(parts.count), parts.allSatisfy({ !$0.isEmpty }) else {
            throw AudioToolError.invalid("Enter a time as seconds, minutes:seconds, or hours:minutes:seconds")
        }
        var total = 0.0
        for (index, part) in parts.enumerated() {
            let last = index == parts.count - 1
            guard part.utf8.allSatisfy({ ($0 >= 48 && $0 <= 57) || (last && $0 == 46) }),
                  let number = Double(part), number.isFinite else {
                throw AudioToolError.invalid("Enter a valid non-negative time")
            }
            if index > 0 && number >= 60 {
                throw AudioToolError.invalid("Minutes and seconds after a colon must be less than 60")
            }
            total = total * 60 + number
        }
        guard validTime(total) else {
            throw AudioToolError.invalid("The time is too large")
        }
        return total
    }

    public static func format(_ time: TimeInterval) -> String {
        let safe = time.isFinite ? min(max(0, time), 10_000_000) : 0
        let tenths = Int((safe * 10).rounded())
        let hours = tenths / 36_000
        let minutes = (tenths / 600) % 60
        let seconds = (tenths / 10) % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d.%d", hours, minutes, seconds, tenths % 10)
        }
        return String(format: "%d:%02d.%d", minutes, seconds, tenths % 10)
    }
}

public struct AudioToolSegment: Codable, Equatable, Sendable {
    public var trackID: UUID
    public var sourceTitle: String
    public var start: TimeInterval
    public var end: TimeInterval

    public init(track: AudioTrack, start: TimeInterval = 0, end: TimeInterval? = nil) {
        self.trackID = track.id
        self.sourceTitle = String(track.title.prefix(200))
        self.start = start
        self.end = end ?? track.duration
    }

    public var duration: TimeInterval { end - start }

    public func validate() throws {
        guard AudioToolText.validTime(start), AudioToolText.validTime(end), end - start >= 0.1 - 0.000001 else {
            throw AudioToolError.invalid("Choose an audio segment that lasts at least 0.1 seconds")
        }
    }

    public func validate(in library: [AudioTrack]) throws -> AudioTrack {
        try validate()
        guard let track = library.first(where: { $0.id == trackID }) else {
            throw AudioToolError.invalid("\(sourceTitle) was removed from the library. Choose replacement audio")
        }
        guard track.duration > 0, end <= track.duration + 0.001 else {
            throw AudioToolError.invalid("The segment is outside the duration of \(track.title)")
        }
        return track
    }
}

public struct BranchingStoryChoice: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var label: String
    public var destination: UUID
    public var requiredItem: String
    public var grantsItem: String
    public var consumesItem: Bool

    public init(id: UUID = UUID(), label: String, destination: UUID, requiredItem: String = "", grantsItem: String = "", consumesItem: Bool = false) {
        self.id = id
        self.label = label
        self.destination = destination
        self.requiredItem = requiredItem
        self.grantsItem = grantsItem
        self.consumesItem = consumesItem
    }

    public func available(with inventory: [String]) -> Bool {
        requiredItem.isEmpty || inventory.contains(requiredItem)
    }
}

public struct BranchingStoryScene: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var narration: String
    public var audio: AudioToolSegment
    public var isEnding: Bool
    public var allowsEarlyChoice: Bool
    public var choices: [BranchingStoryChoice]

    public init(id: UUID = UUID(), title: String, narration: String = "", audio: AudioToolSegment, isEnding: Bool = false, allowsEarlyChoice: Bool = false, choices: [BranchingStoryChoice] = []) {
        self.id = id
        self.title = title
        self.narration = narration
        self.audio = audio
        self.isEnding = isEnding
        self.allowsEarlyChoice = allowsEarlyChoice
        self.choices = choices
    }
}

public struct BranchingStoryVisit: Codable, Equatable, Sendable {
    public var sceneID: UUID
    public var position: TimeInterval
    public var completed: Bool
    public var inventory: [String]
    public var arrivedBy: String

    public init(scene: BranchingStoryScene, inventory: [String] = [], arrivedBy: String = "") {
        self.sceneID = scene.id
        self.position = scene.audio.start
        self.completed = false
        self.inventory = inventory
        self.arrivedBy = arrivedBy
    }
}

public struct BranchingStory: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var summary: String
    public var scenes: [BranchingStoryScene]
    public var startSceneID: UUID
    public var path: [BranchingStoryVisit]
    public var discoveredEndings: [UUID]

    public init(name: String, opening: BranchingStoryScene) {
        self.id = UUID()
        self.name = name
        self.summary = ""
        self.scenes = [opening]
        self.startSceneID = opening.id
        self.path = [BranchingStoryVisit(scene: opening)]
        self.discoveredEndings = []
    }

    public var currentVisit: BranchingStoryVisit? { path.last }

    public var currentScene: BranchingStoryScene? {
        guard let visit = path.last else { return nil }
        return scene(visit.sceneID)
    }

    public func scene(_ id: UUID) -> BranchingStoryScene? {
        scenes.first { $0.id == id }
    }

    public var reachableSceneIDs: Set<UUID> {
        var seen: Set<UUID> = [startSceneID]
        var pending = [startSceneID]
        while let id = pending.popLast() {
            guard let current = scene(id) else { continue }
            for choice in current.choices where !seen.contains(choice.destination) {
                seen.insert(choice.destination)
                pending.append(choice.destination)
            }
        }
        return seen
    }

    public var diagnostics: [String] {
        var result: [String] = []
        let reachable = reachableSceneIDs
        var canFinish = Set(scenes.filter(\.isEnding).map(\.id))
        var changed = true
        while changed {
            changed = false
            for current in scenes where !canFinish.contains(current.id) {
                if current.choices.contains(where: { canFinish.contains($0.destination) }) {
                    canFinish.insert(current.id)
                    changed = true
                }
            }
        }
        let granted = Set(scenes.flatMap { $0.choices.map(\.grantsItem) }.filter { !$0.isEmpty })
        for current in scenes {
            if !reachable.contains(current.id) {
                result.append("\(current.title) cannot be reached from the opening scene")
            }
            if !current.isEnding && current.choices.isEmpty {
                result.append("\(current.title) has no choices and is not marked as an ending")
            } else if !canFinish.contains(current.id) {
                result.append("\(current.title) cannot lead to an ending")
            }
            for choice in current.choices where !choice.requiredItem.isEmpty && !granted.contains(choice.requiredItem) {
                result.append("\(choice.label) requires \(choice.requiredItem), which no choice grants")
            }
        }
        return result
    }

    public func validate() throws {
        _ = try AudioToolText.name(name, label: "story name")
        guard summary.count <= 4000 else {
            throw AudioToolError.invalid("The story summary can contain up to 4000 characters")
        }
        guard !scenes.isEmpty, scenes.count <= 300 else {
            throw AudioToolError.invalid("A story must contain 1 to 300 scenes")
        }
        let ids = Set(scenes.map(\.id))
        guard ids.count == scenes.count, ids.contains(startSceneID) else {
            throw AudioToolError.invalid("The story has duplicate scenes or no opening scene")
        }
        var choiceIDs = Set<UUID>()
        for current in scenes {
            _ = try AudioToolText.name(current.title, label: "scene title")
            try current.audio.validate()
            guard current.narration.count <= 4000, current.choices.count <= 12 else {
                throw AudioToolError.invalid("Each scene supports up to 4000 characters of narration and 12 choices")
            }
            if current.isEnding && !current.choices.isEmpty {
                throw AudioToolError.invalid("An ending cannot have outgoing choices")
            }
            for choice in current.choices {
                _ = try AudioToolText.name(choice.label, label: "choice label")
                guard choiceIDs.insert(choice.id).inserted else {
                    throw AudioToolError.invalid("The story contains duplicate choices")
                }
                guard ids.contains(choice.destination) else {
                    throw AudioToolError.invalid("\(choice.label) leads to a scene that does not exist")
                }
                guard choice.requiredItem.count <= 100, choice.grantsItem.count <= 100,
                      choice.requiredItem == AudioToolText.clean(choice.requiredItem),
                      choice.grantsItem == AudioToolText.clean(choice.grantsItem) else {
                    throw AudioToolError.invalid("Item names can contain up to 100 characters without surrounding spaces")
                }
                if choice.consumesItem && choice.requiredItem.isEmpty {
                    throw AudioToolError.invalid("Choose a required item before consuming it")
                }
            }
        }
        guard !path.isEmpty, path.count <= 500, path.first?.sceneID == startSceneID else {
            throw AudioToolError.invalid("The saved story path is invalid or exceeds 500 scenes")
        }
        for visit in path {
            guard let current = scene(visit.sceneID),
                  AudioToolText.validTime(visit.position),
                  visit.position >= current.audio.start,
                  visit.position <= current.audio.end,
                  visit.inventory.count <= 100,
                  Set(visit.inventory).count == visit.inventory.count else {
                throw AudioToolError.invalid("The saved story progress does not match its scenes")
            }
        }
        guard Set(discoveredEndings).count == discoveredEndings.count,
              discoveredEndings.allSatisfy({ scene($0)?.isEnding == true }) else {
            throw AudioToolError.invalid("The discovered endings are invalid")
        }
    }

    public mutating func restart() {
        guard let opening = scene(startSceneID) else { return }
        path = [BranchingStoryVisit(scene: opening)]
        discoveredEndings = discoveredEndings.filter { scene($0)?.isEnding == true }
    }

    public mutating func saveScene(_ value: BranchingStoryScene) throws {
        var cleaned = value
        cleaned.title = try AudioToolText.name(value.title, label: "scene title")
        cleaned.narration = AudioToolText.clean(value.narration)
        if cleaned.isEnding { cleaned.choices = [] }
        if let index = scenes.firstIndex(where: { $0.id == cleaned.id }) {
            scenes[index] = cleaned
        } else {
            scenes.append(cleaned)
        }
        restart()
        try validate()
    }

    public mutating func removeScene(_ id: UUID) throws {
        guard scene(id) != nil else {
            throw AudioToolError.invalid("This scene no longer exists")
        }
        guard scenes.count > 1 else {
            throw AudioToolError.invalid("A story must keep at least one scene")
        }
        scenes.removeAll { $0.id == id }
        for index in scenes.indices {
            scenes[index].choices.removeAll { $0.destination == id }
        }
        if startSceneID == id, let first = scenes.first {
            startSceneID = first.id
        }
        restart()
    }

    public mutating func setOpening(_ id: UUID) throws {
        guard scene(id) != nil else {
            throw AudioToolError.invalid("This scene no longer exists")
        }
        startSceneID = id
        restart()
    }

    public mutating func saveChoice(_ choice: BranchingStoryChoice, in sceneID: UUID) throws {
        guard let index = scenes.firstIndex(where: { $0.id == sceneID }) else {
            throw AudioToolError.invalid("This scene no longer exists")
        }
        guard !scenes[index].isEnding else {
            throw AudioToolError.invalid("Remove the ending status before adding choices")
        }
        var cleaned = choice
        cleaned.label = try AudioToolText.name(choice.label, label: "choice label")
        cleaned.requiredItem = AudioToolText.clean(choice.requiredItem)
        cleaned.grantsItem = AudioToolText.clean(choice.grantsItem)
        if let existing = scenes[index].choices.firstIndex(where: { $0.id == choice.id }) {
            scenes[index].choices[existing] = cleaned
        } else {
            scenes[index].choices.append(cleaned)
        }
        restart()
        try validate()
    }

    public mutating func removeChoice(_ choiceID: UUID, from sceneID: UUID) throws {
        guard let index = scenes.firstIndex(where: { $0.id == sceneID }),
              scenes[index].choices.contains(where: { $0.id == choiceID }) else {
            throw AudioToolError.invalid("This choice no longer exists")
        }
        scenes[index].choices.removeAll { $0.id == choiceID }
        restart()
    }

    public mutating func updatePosition(_ time: TimeInterval) {
        guard let index = path.indices.last, let current = scene(path[index].sceneID), time.isFinite else { return }
        path[index].position = min(current.audio.end, max(current.audio.start, time))
    }

    public mutating func completeCurrentScene() {
        guard let index = path.indices.last, let current = scene(path[index].sceneID) else { return }
        path[index].completed = true
        path[index].position = current.audio.end
        if current.isEnding && !discoveredEndings.contains(current.id) {
            discoveredEndings.append(current.id)
        }
    }

    public mutating func choose(_ choiceID: UUID) throws {
        guard let visit = currentVisit, let current = currentScene,
              let choice = current.choices.first(where: { $0.id == choiceID }),
              let destination = scene(choice.destination) else {
            throw AudioToolError.invalid("This choice is not available in the current scene")
        }
        guard visit.completed || current.allowsEarlyChoice else {
            throw AudioToolError.invalid("Finish listening to this scene before choosing")
        }
        guard choice.available(with: visit.inventory) else {
            throw AudioToolError.invalid("This choice requires \(choice.requiredItem)")
        }
        guard path.count < 500 else {
            throw AudioToolError.invalid("This path has reached 500 scenes. Go back or restart the story")
        }
        var inventory = visit.inventory
        if choice.consumesItem {
            inventory.removeAll { $0 == choice.requiredItem }
        }
        if !choice.grantsItem.isEmpty && !inventory.contains(choice.grantsItem) {
            inventory.append(choice.grantsItem)
        }
        guard inventory.count <= 100 else {
            throw AudioToolError.invalid("You can carry up to 100 items")
        }
        path.append(BranchingStoryVisit(scene: destination, inventory: inventory, arrivedBy: choice.label))
    }

    public mutating func goBack() throws {
        guard path.count > 1 else {
            throw AudioToolError.invalid("You are already at the opening scene")
        }
        path.removeLast()
    }

    public func duplicated(name newName: String) throws -> BranchingStory {
        try validate()
        var copy = self
        copy.id = UUID()
        copy.name = try AudioToolText.name(newName, label: "story name")
        let mapping = Dictionary(uniqueKeysWithValues: scenes.map { ($0.id, UUID()) })
        copy.scenes = scenes.map { original in
            var value = original
            value.id = mapping[original.id] ?? UUID()
            value.choices = original.choices.map { choice in
                var changed = choice
                changed.id = UUID()
                changed.destination = mapping[choice.destination] ?? choice.destination
                return changed
            }
            return value
        }
        copy.startSceneID = mapping[startSceneID] ?? startSceneID
        copy.discoveredEndings = []
        copy.restart()
        return copy
    }

    public func report() -> String {
        var lines = ["# \(name)", ""]
        if !summary.isEmpty { lines.append(contentsOf: [summary, ""]) }
        lines.append(contentsOf: ["## Listening Path", ""])
        for (index, visit) in path.enumerated() {
            let title = scene(visit.sceneID)?.title ?? "Missing scene"
            let via = visit.arrivedBy.isEmpty ? "" : " (\(visit.arrivedBy))"
            lines.append("\(index + 1). \(title)\(via)")
        }
        lines.append(contentsOf: ["", "## Scenes", ""])
        for current in scenes {
            lines.append("### \(current.title)")
            lines.append("")
            lines.append("\(current.audio.sourceTitle), \(AudioToolText.format(current.audio.start)) to \(AudioToolText.format(current.audio.end))")
            if !current.narration.isEmpty { lines.append(current.narration) }
            if current.isEnding {
                lines.append(discoveredEndings.contains(current.id) ? "Ending discovered" : "Ending not yet discovered")
            }
            for choice in current.choices {
                var line = "- \(choice.label) leads to \(scene(choice.destination)?.title ?? "Missing scene")"
                if !choice.requiredItem.isEmpty { line += ". Requires \(choice.requiredItem)" }
                if !choice.grantsItem.isEmpty { line += ". Grants \(choice.grantsItem)" }
                lines.append(line)
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}

public struct BranchingAudioStoryState: StudyPersistedState {
    public var stories: [BranchingStory] = []
    public var selectedID: UUID? = nil

    public init() {}

    public var selected: BranchingStory? {
        stories.first { $0.id == selectedID }
    }

    public func validate() throws {
        guard stories.count <= 100, Set(stories.map(\.id)).count == stories.count else {
            throw AudioToolError.invalid("You can save up to 100 stories with unique identifiers")
        }
        for story in stories { try story.validate() }
        if let selectedID, !stories.contains(where: { $0.id == selectedID }) {
            throw AudioToolError.invalid("The selected story no longer exists")
        }
    }
}
