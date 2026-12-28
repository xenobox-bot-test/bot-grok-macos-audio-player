import Foundation

public enum DramaCharacterRole: String, Codable, CaseIterable, Identifiable, Sendable {
    case main
    case supporting
    case narrator
    case minor

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .main: return "Main"
        case .supporting: return "Supporting"
        case .narrator: return "Narrator"
        case .minor: return "Minor"
        }
    }
}

public enum DramaRelationshipKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case family
    case friend
    case ally
    case partner
    case rival
    case enemy
    case unknown

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .family: return "Family"
        case .friend: return "Friends"
        case .ally: return "Allies"
        case .partner: return "Partners"
        case .rival: return "Rivals"
        case .enemy: return "Enemies"
        case .unknown: return "Unknown"
        }
    }
}

public struct DramaCharacter: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var aliases: [String]
    public var role: DramaCharacterRole
    public var introducedAt: TimeInterval
    public var summary: String

    public init(id: UUID = UUID(), name: String, aliases: [String] = [],
                role: DramaCharacterRole = .supporting, introducedAt: TimeInterval = 0,
                summary: String = "") {
        self.id = id
        self.name = name
        self.aliases = aliases
        self.role = role
        self.introducedAt = introducedAt
        self.summary = summary
    }

    public static func key(_ value: String) -> String {
        AudioToolText.clean(value).folding(options: [.caseInsensitive, .diacriticInsensitive],
                                           locale: Locale(identifier: "en_US_POSIX"))
    }

    public func matches(_ value: String) -> Bool {
        let key = Self.key(value)
        return Self.key(name) == key || aliases.contains { Self.key($0) == key }
    }
}

public struct DramaScene: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var characterIDs: [UUID]

    public init(id: UUID = UUID(), title: String, start: TimeInterval, end: TimeInterval,
                characterIDs: [UUID]) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.characterIDs = characterIDs
    }

    public var duration: TimeInterval { end - start }
}

public struct DramaRelationship: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var firstID: UUID
    public var secondID: UUID
    public var kind: DramaRelationshipKind
    public var revealedAt: TimeInterval
    public var note: String

    public init(id: UUID = UUID(), firstID: UUID, secondID: UUID, kind: DramaRelationshipKind,
                revealedAt: TimeInterval, note: String = "") {
        self.id = id
        self.firstID = firstID
        self.secondID = secondID
        self.kind = kind
        self.revealedAt = revealedAt
        self.note = note
    }

    public func connects(_ first: UUID, _ second: UUID) -> Bool {
        (firstID == first && secondID == second) || (firstID == second && secondID == first)
    }

    public func other(than id: UUID) -> UUID? {
        if firstID == id { return secondID }
        if secondID == id { return firstID }
        return nil
    }
}

public enum DramaPlaybackMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case fullEpisode
    case characterScenes

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .fullEpisode: return "Full Episode"
        case .characterScenes: return "Character Scenes"
        }
    }
}

public struct DramaGuideDocument: Codable, Equatable, Sendable {
    public var format = "audio-player-drama-guide"
    public var version = 1
    public var episodeTitle: String
    public var characters: [DramaCharacter]
    public var scenes: [DramaScene]
    public var relationships: [DramaRelationship]
}

public struct DramaGuideProject: AudioProject {
    public static let kindName = "audio drama guide"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var characters: [DramaCharacter] = []
    public var scenes: [DramaScene] = []
    public var relationships: [DramaRelationship] = []
    public var hideSpoilers = true
    public var furthestPosition: TimeInterval = 0
    public var mode = DramaPlaybackMode.fullEpisode
    public var selectedCharacterID: UUID?
    public var companionID: UUID?
    public var currentSceneID: UUID?
    public var position: TimeInterval = 0
    public var pauseAfterScene = false
    public var finished = false

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public func character(_ id: UUID?) -> DramaCharacter? {
        guard let id else { return nil }
        return characters.first { $0.id == id }
    }

    public func findCharacter(_ name: String) -> DramaCharacter? {
        characters.first { $0.matches(name) }
    }

    public func isRevealed(_ time: TimeInterval) -> Bool {
        !hideSpoilers || time <= furthestPosition
    }

    public var visibleCharacters: [DramaCharacter] {
        characters.filter { isRevealed($0.introducedAt) }
    }

    public var visibleScenes: [DramaScene] {
        scenes.filter { isRevealed($0.start) }
    }

    public var visibleRelationships: [DramaRelationship] {
        let ids = Set(visibleCharacters.map(\.id))
        return relationships.filter {
            isRevealed($0.revealedAt) && ids.contains($0.firstID) && ids.contains($0.secondID)
        }
    }

    public var currentScenes: [DramaScene] {
        visibleScenes.filter { position >= $0.start && position < $0.end }
    }

    public var queue: [DramaScene] {
        guard mode == .characterScenes, let selectedCharacterID else { return [] }
        return visibleScenes.filter { scene in
            scene.characterIDs.contains(selectedCharacterID) &&
                (companionID.map { scene.characterIDs.contains($0) } ?? true)
        }
    }

    public var currentScene: DramaScene? {
        scenes.first { $0.id == currentSceneID }
    }

    public func relationshipHistory(between first: UUID, and second: UUID) -> [DramaRelationship] {
        visibleRelationships.filter { $0.connects(first, second) }
            .sorted { $0.revealedAt < $1.revealedAt }
    }

    public var latestRelationships: [DramaRelationship] {
        var result: [DramaRelationship] = []
        let sorted = visibleRelationships.enumerated().sorted {
            if $0.element.revealedAt != $1.element.revealedAt {
                return $0.element.revealedAt < $1.element.revealedAt
            }
            return $0.offset < $1.offset
        }.map(\.element)
        for relationship in sorted {
            result.removeAll { $0.connects(relationship.firstID, relationship.secondID) }
            result.append(relationship)
        }
        return result
    }

    public func screenTime(for characterID: UUID) -> TimeInterval {
        let ranges = visibleScenes.filter { $0.characterIDs.contains(characterID) }
            .sorted { $0.start < $1.start }
        var total: TimeInterval = 0
        var currentStart: TimeInterval?
        var currentEnd: TimeInterval = 0
        for scene in ranges {
            if let start = currentStart {
                if scene.start <= currentEnd {
                    currentEnd = max(currentEnd, scene.end)
                } else {
                    total += currentEnd - start
                    currentStart = scene.start
                    currentEnd = scene.end
                }
            } else {
                currentStart = scene.start
                currentEnd = scene.end
            }
        }
        if let start = currentStart {
            total += currentEnd - start
        }
        return total
    }

    public func connection(from first: UUID, to second: UUID) -> [UUID] {
        let ids = Set(visibleCharacters.map(\.id))
        guard ids.contains(first), ids.contains(second) else { return [] }
        if first == second { return [first] }
        let links = latestRelationships
        var pending: [[UUID]] = [[first]]
        var visited: Set<UUID> = [first]
        var index = 0
        while index < pending.count {
            let path = pending[index]
            index += 1
            guard let last = path.last else { continue }
            for link in links {
                guard let next = link.other(than: last), !visited.contains(next) else { continue }
                let extended = path + [next]
                if next == second { return extended }
                visited.insert(next)
                pending.append(extended)
            }
        }
        return []
    }

    public func search(_ text: String) -> [DramaCharacter] {
        let query = AudioToolText.clean(text)
        guard !query.isEmpty else { return visibleCharacters }
        return visibleCharacters.filter { character in
            ([character.name, character.summary, character.role.title] + character.aliases).contains {
                $0.localizedCaseInsensitiveContains(query)
            }
        }
    }

    public func validate() throws {
        try audio.validate()
        guard characters.count <= 100, scenes.count <= 300, relationships.count <= 300 else {
            throw AudioToolError.invalid("A guide can contain up to 100 characters, 300 scenes, and 300 relationships")
        }
        guard Set(characters.map(\.id)).count == characters.count,
              Set(scenes.map(\.id)).count == scenes.count,
              Set(relationships.map(\.id)).count == relationships.count else {
            throw AudioToolError.invalid("The audio drama guide contains duplicate identifiers")
        }
        var names = Set<String>()
        let byID = Dictionary(uniqueKeysWithValues: characters.map { ($0.id, $0) })
        for character in characters {
            guard try AudioToolText.name(character.name, label: "character name", limit: 100) == character.name,
                  !character.name.contains(";"), !character.name.contains("|"),
                  character.name.rangeOfCharacter(from: .newlines) == nil else {
                throw AudioToolError.invalid("Character names must be a single line without semicolons, vertical bars, or surrounding whitespace")
            }
            guard character.aliases.count <= 10 else {
                throw AudioToolError.invalid("A character can have up to 10 aliases")
            }
            for alias in character.aliases {
                guard try AudioToolText.name(alias, label: "alias", limit: 100) == alias,
                      !alias.contains(";"), !alias.contains("|"),
                      alias.rangeOfCharacter(from: .newlines) == nil else {
                    throw AudioToolError.invalid("Aliases must be a single line without semicolons, vertical bars, or surrounding whitespace")
                }
            }
            for value in [character.name] + character.aliases {
                guard names.insert(DramaCharacter.key(value)).inserted else {
                    throw AudioToolError.invalid("The name or alias \(value) is already used")
                }
            }
            guard AudioToolText.validTime(character.introducedAt),
                  character.introducedAt >= audio.start, character.introducedAt <= audio.end else {
                throw AudioToolError.invalid("Every character must be introduced inside the episode")
            }
            guard character.summary.count <= 1000, AudioToolText.clean(character.summary) == character.summary else {
                throw AudioToolError.invalid("Character summaries can contain up to 1000 characters without surrounding whitespace")
            }
        }
        for (index, scene) in scenes.enumerated() {
            guard try AudioToolText.name(scene.title, label: "scene title", limit: 120) == scene.title else {
                throw AudioToolError.invalid("Scene titles cannot start or end with whitespace")
            }
            guard AudioToolText.validTime(scene.start), AudioToolText.validTime(scene.end),
                  scene.start >= audio.start, scene.end <= audio.end,
                  scene.duration >= 0.1 - 0.000001 else {
                throw AudioToolError.invalid("Each scene must be inside the episode and last at least 0.1 seconds")
            }
            guard !scene.characterIDs.isEmpty, Set(scene.characterIDs).count == scene.characterIDs.count else {
                throw AudioToolError.invalid("Each scene needs at least one character, without duplicates")
            }
            for id in scene.characterIDs {
                guard let character = byID[id] else {
                    throw AudioToolError.invalid("A scene refers to a character that no longer exists")
                }
                guard character.introducedAt <= scene.start else {
                    throw AudioToolError.invalid("\(character.name) is introduced after the start of \(scene.title)")
                }
            }
            if index > 0 && scenes[index - 1].start > scene.start {
                throw AudioToolError.invalid("Scenes must be saved in time order")
            }
        }
        for relationship in relationships {
            guard relationship.firstID != relationship.secondID,
                  let first = byID[relationship.firstID], let second = byID[relationship.secondID] else {
                throw AudioToolError.invalid("A relationship must connect two different existing characters")
            }
            guard AudioToolText.validTime(relationship.revealedAt),
                  relationship.revealedAt >= max(first.introducedAt, second.introducedAt),
                  relationship.revealedAt <= audio.end else {
                throw AudioToolError.invalid("A relationship must be revealed inside the episode after both characters are introduced")
            }
            guard relationship.note.count <= 1000, AudioToolText.clean(relationship.note) == relationship.note else {
                throw AudioToolError.invalid("Relationship notes can contain up to 1000 characters without surrounding whitespace")
            }
        }
        guard position.isFinite, position >= audio.start, position <= audio.end,
              furthestPosition.isFinite, furthestPosition >= position, furthestPosition <= audio.end else {
            throw AudioToolError.invalid("The saved position is outside the episode")
        }
        if mode == .characterScenes {
            guard let selectedCharacterID, byID[selectedCharacterID] != nil else {
                throw AudioToolError.invalid("Select a character before playing character scenes")
            }
            if let companionID {
                guard companionID != selectedCharacterID, byID[companionID] != nil else {
                    throw AudioToolError.invalid("Choose a different companion character")
                }
            }
            if let currentSceneID {
                guard let scene = queue.first(where: { $0.id == currentSceneID }),
                      position >= scene.start, position <= scene.end else {
                    throw AudioToolError.invalid("The saved position does not match the current scene")
                }
            } else if !queue.isEmpty {
                throw AudioToolError.invalid("Select a scene before saving the guide")
            }
        }
    }

    private mutating func sortScenes() {
        scenes = scenes.enumerated().sorted {
            if $0.element.start != $1.element.start { return $0.element.start < $1.element.start }
            return $0.offset < $1.offset
        }.map(\.element)
    }

    private mutating func useFullEpisode() {
        mode = .fullEpisode
        selectedCharacterID = nil
        companionID = nil
        currentSceneID = nil
        finished = false
    }

    private mutating func reconcile() {
        sortScenes()
        guard mode == .characterScenes else { return }
        guard let selected = character(selectedCharacterID), isRevealed(selected.introducedAt) else {
            useFullEpisode()
            return
        }
        if let companionID {
            let companion = character(companionID)
            if companion == nil || companionID == selectedCharacterID ||
                !isRevealed(companion?.introducedAt ?? audio.end) {
                self.companionID = nil
            }
        }
        let list = queue
        if let currentSceneID, let scene = list.first(where: { $0.id == currentSceneID }) {
            if position < scene.start || position > scene.end {
                position = scene.start
            }
        } else if let scene = list.first(where: { $0.end > position }) ?? list.first {
            currentSceneID = scene.id
            position = position >= scene.start && position < scene.end ? position : scene.start
            finished = false
        } else {
            currentSceneID = nil
            finished = false
        }
        furthestPosition = max(furthestPosition, position)
    }

    private mutating func change(_ body: (inout DramaGuideProject) throws -> Void) throws {
        var next = self
        try body(&next)
        next.reconcile()
        try next.validate()
        self = next
    }

    private static func normalized(_ character: DramaCharacter) throws -> DramaCharacter {
        var value = character
        value.name = try AudioToolText.name(character.name, label: "character name", limit: 100)
        value.aliases = character.aliases.map { AudioToolText.clean($0) }.filter { !$0.isEmpty }
        value.summary = AudioToolText.clean(character.summary)
        return value
    }

    public mutating func saveCharacter(_ character: DramaCharacter) throws {
        let value = try Self.normalized(character)
        try change { next in
            if let index = next.characters.firstIndex(where: { $0.id == value.id }) {
                next.characters[index] = value
            } else {
                next.characters.append(value)
            }
        }
    }

    public mutating func removeCharacter(_ characterID: UUID) throws {
        try change { next in
            guard next.character(characterID) != nil else {
                throw AudioToolError.invalid("This character no longer exists")
            }
            next.characters.removeAll { $0.id == characterID }
            for index in next.scenes.indices {
                next.scenes[index].characterIDs.removeAll { $0 == characterID }
            }
            next.scenes.removeAll { $0.characterIDs.isEmpty }
            next.relationships.removeAll { $0.firstID == characterID || $0.secondID == characterID }
        }
    }

    public mutating func mergeCharacter(_ sourceID: UUID, into targetID: UUID) throws {
        try change { next in
            guard sourceID != targetID,
                  let source = next.character(sourceID),
                  let targetIndex = next.characters.firstIndex(where: { $0.id == targetID }) else {
                throw AudioToolError.invalid("Choose two different characters to merge")
            }
            var target = next.characters[targetIndex]
            target.aliases += [source.name] + source.aliases
            target.introducedAt = min(target.introducedAt, source.introducedAt)
            if !source.summary.isEmpty {
                target.summary = target.summary.isEmpty ? source.summary : target.summary + "\n" + source.summary
            }
            next.characters[targetIndex] = target
            next.characters.removeAll { $0.id == sourceID }
            for index in next.scenes.indices {
                var ids: [UUID] = []
                for id in next.scenes[index].characterIDs {
                    let mapped = id == sourceID ? targetID : id
                    if !ids.contains(mapped) { ids.append(mapped) }
                }
                next.scenes[index].characterIDs = ids
            }
            for index in next.relationships.indices {
                if next.relationships[index].firstID == sourceID {
                    next.relationships[index].firstID = targetID
                }
                if next.relationships[index].secondID == sourceID {
                    next.relationships[index].secondID = targetID
                }
            }
            next.relationships.removeAll { $0.firstID == $0.secondID }
            if next.selectedCharacterID == sourceID { next.selectedCharacterID = targetID }
            if next.companionID == sourceID { next.companionID = targetID }
        }
    }

    public mutating func saveScene(_ scene: DramaScene) throws {
        var value = scene
        value.title = try AudioToolText.name(scene.title, label: "scene title", limit: 120)
        try change { next in
            if let index = next.scenes.firstIndex(where: { $0.id == value.id }) {
                next.scenes[index] = value
            } else {
                next.scenes.append(value)
            }
        }
    }

    public mutating func removeScene(_ sceneID: UUID) throws {
        try change { next in
            guard next.scenes.contains(where: { $0.id == sceneID }) else {
                throw AudioToolError.invalid("This scene no longer exists")
            }
            next.scenes.removeAll { $0.id == sceneID }
            if next.currentSceneID == sceneID { next.currentSceneID = nil }
        }
    }

    public mutating func saveRelationship(_ relationship: DramaRelationship) throws {
        var value = relationship
        value.note = AudioToolText.clean(value.note)
        try change { next in
            if let index = next.relationships.firstIndex(where: { $0.id == value.id }) {
                next.relationships[index] = value
            } else {
                next.relationships.append(value)
            }
        }
    }

    public mutating func removeRelationship(_ relationshipID: UUID) throws {
        try change { next in
            guard next.relationships.contains(where: { $0.id == relationshipID }) else {
                throw AudioToolError.invalid("This relationship no longer exists")
            }
            next.relationships.removeAll { $0.id == relationshipID }
        }
    }

    public mutating func setHideSpoilers(_ value: Bool) throws {
        try change { next in
            next.hideSpoilers = value
        }
    }

    public mutating func resetSpoilerProgress() throws {
        try change { next in
            next.useFullEpisode()
            next.position = next.audio.start
            next.furthestPosition = next.audio.start
            next.hideSpoilers = true
        }
    }

    public mutating func setPauseAfterScene(_ value: Bool) {
        pauseAfterScene = value
    }

    public mutating func followCharacter(_ characterID: UUID, companion: UUID? = nil) throws {
        try change { next in
            guard next.visibleCharacters.contains(where: { $0.id == characterID }) else {
                throw AudioToolError.invalid("Choose a character that has been introduced")
            }
            if let companion {
                guard companion != characterID,
                      next.visibleCharacters.contains(where: { $0.id == companion }) else {
                    throw AudioToolError.invalid("Choose a different companion character that has been introduced")
                }
            }
            next.mode = .characterScenes
            next.selectedCharacterID = characterID
            next.companionID = companion
            next.currentSceneID = nil
            next.finished = false
            if let first = next.queue.first {
                next.currentSceneID = first.id
                next.position = first.start
            }
        }
    }

    public mutating func selectScene(_ sceneID: UUID, character characterID: UUID? = nil) throws {
        try change { next in
            guard let scene = next.visibleScenes.first(where: { $0.id == sceneID }) else {
                throw AudioToolError.invalid("This scene is not available")
            }
            if let characterID {
                guard scene.characterIDs.contains(characterID) else {
                    throw AudioToolError.invalid("This character is not in the scene")
                }
                if next.selectedCharacterID != characterID {
                    next.companionID = nil
                }
                next.selectedCharacterID = characterID
            } else if let selected = next.selectedCharacterID, scene.characterIDs.contains(selected) {
                next.selectedCharacterID = selected
            } else {
                next.selectedCharacterID = scene.characterIDs.first
                next.companionID = nil
            }
            if let companion = next.companionID, !scene.characterIDs.contains(companion) {
                next.companionID = nil
            }
            next.mode = .characterScenes
            next.currentSceneID = scene.id
            next.position = scene.start
            next.finished = false
        }
    }

    public mutating func showFullEpisode(from time: TimeInterval? = nil) throws {
        try change { next in
            let target = time ?? next.position
            guard target.isFinite, target >= next.audio.start, target < next.audio.end else {
                throw AudioToolError.invalid("Choose a position inside the episode")
            }
            next.useFullEpisode()
            next.position = target
            next.furthestPosition = max(next.furthestPosition, target)
        }
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                let removed = Set(next.characters.filter { $0.introducedAt > track.duration }.map(\.id))
                next.characters.removeAll { removed.contains($0.id) }
                next.scenes.removeAll { $0.end > track.duration }
                next.relationships.removeAll {
                    $0.revealedAt > track.duration || removed.contains($0.firstID) || removed.contains($0.secondID)
                }
            }
            next.position = 0
            next.furthestPosition = 0
            next.useFullEpisode()
        }
    }

    private mutating func restart() {
        finished = false
        if mode == .fullEpisode {
            position = audio.start
        } else if let first = queue.first {
            currentSceneID = first.id
            position = first.start
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        if finished { restart() }
        if mode == .characterScenes && currentScene == nil {
            throw AudioToolError.invalid("There are no available scenes for the selected characters")
        }
        let cursor = try playbackCursor()
        if position >= cursor.segment.end - 0.001 {
            position = cursor.segment.start
        }
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        if mode == .fullEpisode {
            return AudioProjectCursor(segment: audio, position: position)
        }
        guard let scene = currentScene else {
            if queue.isEmpty {
                return AudioProjectCursor(segment: audio, position: position)
            }
            throw AudioToolError.invalid("Select a scene to play")
        }
        var segment = audio
        segment.start = scene.start
        segment.end = scene.end
        return AudioProjectCursor(segment: segment, position: position)
    }

    public mutating func recordPlayback(_ time: TimeInterval) {
        guard time.isFinite else { return }
        if mode == .fullEpisode {
            position = min(audio.end, max(audio.start, time))
        } else if let scene = currentScene {
            position = min(scene.end, max(scene.start, time))
        }
        furthestPosition = max(furthestPosition, position)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        if mode == .fullEpisode {
            position = audio.end
            furthestPosition = audio.end
            finished = true
            return .stop("Finished the episode")
        }
        let list = queue
        guard let index = list.firstIndex(where: { $0.id == currentSceneID }) else {
            throw AudioToolError.invalid("The current scene no longer exists")
        }
        guard index + 1 < list.count else {
            position = list[index].end
            furthestPosition = max(furthestPosition, position)
            finished = true
            return .stop("Finished the character scenes")
        }
        let next = list[index + 1]
        currentSceneID = next.id
        position = next.start
        furthestPosition = max(furthestPosition, position)
        if pauseAfterScene {
            return .stop("Scene finished. Press Play to hear the next scene")
        }
        return .continuePlaying
    }

    public mutating func seekPlayback(to time: TimeInterval) throws {
        guard time.isFinite, time >= audio.start, time < audio.end else {
            throw AudioToolError.invalid("Choose a position inside the episode")
        }
        var next = self
        if mode == .fullEpisode {
            next.position = time
        } else if let scene = currentScene, time >= scene.start, time < scene.end {
            next.position = time
        } else if let scene = queue.first(where: { time >= $0.start && time < $0.end }) {
            next.currentSceneID = scene.id
            next.position = time
        } else {
            throw AudioToolError.invalid("Choose a time inside an available character scene, or switch to the full episode")
        }
        next.finished = false
        next.furthestPosition = max(next.furthestPosition, time)
        try next.validate()
        self = next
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
        return try encoder.encode(DramaGuideDocument(episodeTitle: audio.sourceTitle,
                                                     characters: characters, scenes: scenes,
                                                     relationships: relationships))
    }

    private mutating func applyImport(_ document: DramaGuideDocument, replacing: Bool) throws {
        guard !document.characters.isEmpty else {
            throw AudioToolError.invalid("The file does not contain any characters")
        }
        var check = self
        check.useFullEpisode()
        check.characters = document.characters
        check.scenes = document.scenes
        check.relationships = document.relationships
        try check.validate()

        if replacing {
            characters = []
            scenes = []
            relationships = []
        }
        var mapping: [UUID: UUID] = [:]
        for character in document.characters {
            if !replacing, let existing = findCharacter(character.name) {
                mapping[character.id] = existing.id
                continue
            }
            var value = character
            value.id = UUID()
            mapping[character.id] = value.id
            characters.append(value)
        }
        for scene in document.scenes {
            var value = scene
            value.id = UUID()
            var ids: [UUID] = []
            for id in scene.characterIDs {
                guard let mapped = mapping[id] else {
                    throw AudioToolError.invalid("A scene refers to a missing character")
                }
                if !ids.contains(mapped) { ids.append(mapped) }
            }
            value.characterIDs = ids
            scenes.append(value)
        }
        for relationship in document.relationships {
            var value = relationship
            value.id = UUID()
            guard let first = mapping[relationship.firstID], let second = mapping[relationship.secondID] else {
                throw AudioToolError.invalid("A relationship refers to a missing character")
            }
            value.firstID = first
            value.secondID = second
            relationships.append(value)
        }
        useFullEpisode()
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document: DramaGuideDocument
        do {
            document = try JSONDecoder().decode(DramaGuideDocument.self, from: data)
        } catch {
            throw AudioToolError.invalid("This file is not a valid audio drama guide document")
        }
        guard document.format == "audio-player-drama-guide", document.version == 1 else {
            throw AudioToolError.invalid("This audio drama guide format or version is not supported")
        }
        try change { next in
            try next.applyImport(document, replacing: replacing)
        }
    }

    public func parseText(_ text: String) throws -> DramaGuideDocument {
        var result = DramaGuideDocument(episodeTitle: audio.sourceTitle, characters: [], scenes: [], relationships: [])
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")

        func find(_ name: String, in values: [DramaCharacter]) throws -> UUID {
            guard let character = values.first(where: { $0.matches(name) }) else {
                throw AudioToolError.invalid("Unknown character: \(name)")
            }
            return character.id
        }

        for (index, raw) in lines.enumerated() {
            let line = AudioToolText.clean(raw.replacingOccurrences(of: "\u{FEFF}", with: ""))
            if line.isEmpty { continue }
            do {
                let fields = line.split(separator: "|", maxSplits: 4, omittingEmptySubsequences: false)
                    .map { AudioToolText.clean(String($0)) }
                guard fields.count == 5 else {
                    throw AudioToolError.invalid("Each line must contain five fields separated by |")
                }
                switch fields[0].lowercased() {
                case "character":
                    guard let role = DramaCharacterRole(rawValue: fields[3].lowercased()) else {
                        throw AudioToolError.invalid("Role must be main, supporting, narrator, or minor")
                    }
                    let character = try Self.normalized(DramaCharacter(
                        name: fields[1],
                        aliases: fields[4].components(separatedBy: ";"),
                        role: role,
                        introducedAt: try AudioToolText.parse(fields[2])
                    ))
                    result.characters.append(character)
                case "scene":
                    let range = fields[2].components(separatedBy: "-").map { AudioToolText.clean($0) }
                    guard range.count == 2 else {
                        throw AudioToolError.invalid("Enter a start and end time separated by -")
                    }
                    let ids = try fields[4].components(separatedBy: ";")
                        .map { AudioToolText.clean($0) }.filter { !$0.isEmpty }
                        .map { try find($0, in: result.characters) }
                    result.scenes.append(DramaScene(
                        title: try AudioToolText.name(fields[1], label: "scene title", limit: 120),
                        start: try AudioToolText.parse(range[0]),
                        end: try AudioToolText.parse(range[1]),
                        characterIDs: ids
                    ))
                case "relationship":
                    let pair = fields[2].components(separatedBy: ";").map { AudioToolText.clean($0) }
                    guard pair.count == 2 else {
                        throw AudioToolError.invalid("Enter two character names separated by ;")
                    }
                    guard let kind = DramaRelationshipKind(rawValue: fields[3].lowercased()) else {
                        throw AudioToolError.invalid("Unknown relationship type")
                    }
                    result.relationships.append(DramaRelationship(
                        firstID: try find(pair[0], in: result.characters),
                        secondID: try find(pair[1], in: result.characters),
                        kind: kind,
                        revealedAt: try AudioToolText.parse(fields[1]),
                        note: fields[4]
                    ))
                default:
                    throw AudioToolError.invalid("Start the line with character, scene, or relationship")
                }
            } catch {
                throw AudioToolError.invalid("Line \(index + 1): \(error.localizedDescription)")
            }
        }
        guard !result.characters.isEmpty else {
            throw AudioToolError.invalid("The text does not contain any characters")
        }
        result.scenes = result.scenes.enumerated().sorted {
            if $0.element.start != $1.element.start { return $0.element.start < $1.element.start }
            return $0.offset < $1.offset
        }.map(\.element)
        return result
    }

    public mutating func importText(_ data: Data, replacing: Bool) throws {
        guard let text = String(data: data, encoding: .utf8) else {
            throw AudioToolError.invalid("The text file must use UTF-8")
        }
        let parsed = try parseText(text)
        try change { next in
            try next.applyImport(parsed, replacing: replacing)
        }
    }

    private func singleLine(_ text: String) -> String {
        text.components(separatedBy: .newlines).joined(separator: " ")
    }

    public func textData() -> Data {
        var lines: [String] = []
        for character in characters {
            lines.append([
                "character", character.name, String(character.introducedAt),
                character.role.rawValue, character.aliases.joined(separator: "; ")
            ].joined(separator: " | "))
        }
        for scene in scenes {
            let names = scene.characterIDs.compactMap { character($0)?.name }.joined(separator: "; ")
            lines.append([
                "scene", singleLine(scene.title).replacingOccurrences(of: "|", with: "/"),
                "\(String(scene.start)) - \(String(scene.end))", "", names
            ].joined(separator: " | "))
        }
        for relationship in relationships {
            guard let first = character(relationship.firstID), let second = character(relationship.secondID) else {
                continue
            }
            lines.append([
                "relationship", String(relationship.revealedAt),
                first.name + "; " + second.name, relationship.kind.rawValue,
                singleLine(relationship.note)
            ].joined(separator: " | "))
        }
        return Data((lines.joined(separator: "\n") + (lines.isEmpty ? "" : "\n")).utf8)
    }

    public func markdownData() -> Data {
        var lines = ["# \(singleLine(name))", "", "Episode: \(singleLine(audio.sourceTitle))", ""]
        lines.append("## Characters")
        lines.append("")
        for character in visibleCharacters {
            var line = "- **\(singleLine(character.name))** (\(character.role.title)), introduced at \(AudioToolText.format(character.introducedAt))"
            if !character.aliases.isEmpty {
                line += ". Also known as \(character.aliases.joined(separator: ", "))"
            }
            if !character.summary.isEmpty {
                line += ". \(singleLine(character.summary))"
            }
            lines.append(line)
        }
        lines.append("")
        lines.append("## Relationships")
        lines.append("")
        for relationship in latestRelationships {
            guard let first = character(relationship.firstID), let second = character(relationship.secondID) else {
                continue
            }
            var line = "- \(first.name) and \(second.name): \(relationship.kind.title), revealed at \(AudioToolText.format(relationship.revealedAt))"
            if !relationship.note.isEmpty {
                line += ". \(singleLine(relationship.note))"
            }
            lines.append(line)
        }
        lines.append("")
        lines.append("## Scenes")
        lines.append("")
        let visible = Set(visibleCharacters.map(\.id))
        for scene in visibleScenes {
            let names = scene.characterIDs.filter { visible.contains($0) }
                .compactMap { character($0)?.name }.joined(separator: ", ")
            lines.append("- \(AudioToolText.format(scene.start)) to \(AudioToolText.format(scene.end)): \(singleLine(scene.title)) (\(names))")
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }
}
