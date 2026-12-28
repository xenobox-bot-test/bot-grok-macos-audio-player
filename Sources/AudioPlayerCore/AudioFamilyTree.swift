import Foundation

public struct FamilyTreePerson: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var birthYear: Int?
    public var deathYear: Int?
    public var parentIDs: [UUID]
    public var partnerIDs: [UUID]
    public var birthplace: String
    public var notes: String

    public init(id: UUID = UUID(), name: String = "", start: TimeInterval = 0,
                end: TimeInterval = 5, birthYear: Int? = nil, deathYear: Int? = nil,
                parentIDs: [UUID] = [], partnerIDs: [UUID] = [],
                birthplace: String = "", notes: String = "") {
        self.id = id
        self.name = name
        self.start = start
        self.end = end
        self.birthYear = birthYear
        self.deathYear = deathYear
        self.parentIDs = parentIDs
        self.partnerIDs = partnerIDs
        self.birthplace = birthplace
        self.notes = notes
    }

    public var isLiving: Bool { deathYear == nil }

    public var lifespan: String {
        switch (birthYear, deathYear) {
        case let (birth?, death?): return "\(birth)–\(death)"
        case let (birth?, nil): return "Born \(birth)"
        case let (nil, death?): return "Died \(death)"
        case (nil, nil): return "Years unknown"
        }
    }

    public func cleaned() -> FamilyTreePerson {
        var value = self
        value.name = AudioToolText.clean(name)
        value.birthplace = AudioToolText.clean(birthplace)
        value.notes = AudioToolText.clean(notes)
        return value
    }

    public func validate(audio: AudioToolSegment) throws {
        try ListenerEntryValidation.range(start: start, end: end, audio: audio)
        try ListenerEntryValidation.text(name, label: "person name", limit: 200)
        try ListenerEntryValidation.note(birthplace, limit: 200)
        try ListenerEntryValidation.note(notes, limit: 2000)
        if let birthYear, !(1...2200).contains(birthYear) {
            throw AudioToolError.invalid("Birth year must be between 1 and 2200")
        }
        if let deathYear, !(1...2200).contains(deathYear) {
            throw AudioToolError.invalid("Death year must be between 1 and 2200")
        }
        if let birthYear, let deathYear, deathYear < birthYear {
            throw AudioToolError.invalid("\(name) cannot die before being born")
        }
        guard parentIDs.count <= 2, Set(parentIDs).count == parentIDs.count,
              !parentIDs.contains(id) else {
            throw AudioToolError.invalid("\(name) can have up to two different parents and cannot be their own parent")
        }
        guard partnerIDs.count <= 10, Set(partnerIDs).count == partnerIDs.count,
              !partnerIDs.contains(id) else {
            throw AudioToolError.invalid("\(name) can have up to 10 different partners and cannot be their own partner")
        }
    }
}

public enum FamilyTreeMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case all
    case ancestors
    case descendants
    case immediate
    case generation

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "Everyone"
        case .ancestors: return "Ancestors"
        case .descendants: return "Descendants"
        case .immediate: return "Immediate Family"
        case .generation: return "Generation"
        }
    }
}

public struct FamilyTreeDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var people: [FamilyTreePerson]
}

public struct AudioFamilyTreeProject: AudioProject {
    public static let kindName = "audio family tree"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var people: [FamilyTreePerson] = []
    public var mode = FamilyTreeMode.all
    public var focusID: UUID?
    public var generationFilter = 1
    public var protectLiving = true
    public var timeline = ListenerTimelinePlayback()

    public var position: TimeInterval { timeline.position }

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public func person(_ id: UUID?) -> FamilyTreePerson? {
        guard let id else { return nil }
        return people.first { $0.id == id }
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        guard people.count <= 300, Set(people.map { $0.id }).count == people.count else {
            throw AudioToolError.invalid("Save up to 300 people with unique identifiers")
        }
        var lookup: [UUID: FamilyTreePerson] = [:]
        for person in people { lookup[person.id] = person }
        for person in people {
            try person.validate(audio: audio)
            for parentID in person.parentIDs {
                guard let parent = lookup[parentID] else {
                    throw AudioToolError.invalid("\(person.name) refers to a parent who is not in the family tree")
                }
                if let birth = person.birthYear {
                    if let parentBirth = parent.birthYear, parentBirth >= birth {
                        throw AudioToolError.invalid("\(parent.name) must be born before \(person.name)")
                    }
                    if let parentDeath = parent.deathYear, birth > parentDeath + 1 {
                        throw AudioToolError.invalid("\(person.name) was born too long after \(parent.name) died")
                    }
                }
            }
            for partnerID in person.partnerIDs {
                guard let partner = lookup[partnerID] else {
                    throw AudioToolError.invalid("\(person.name) refers to a partner who is not in the family tree")
                }
                guard partner.partnerIDs.contains(person.id) else {
                    throw AudioToolError.invalid("The partnership between \(person.name) and \(partner.name) must be recorded for both people")
                }
            }
        }
        for index in people.indices.dropFirst() {
            guard people[index - 1].start <= people[index].start else {
                throw AudioToolError.invalid("People must be in time order")
            }
        }
        var generations: [UUID: Int] = [:]
        var changed = true
        while changed && generations.count < people.count {
            changed = false
            for person in people where generations[person.id] == nil {
                if person.parentIDs.allSatisfy({ generations[$0] != nil }) {
                    let parentGeneration = person.parentIDs.compactMap { generations[$0] }.max() ?? 0
                    generations[person.id] = parentGeneration + 1
                    changed = true
                }
            }
        }
        guard generations.count == people.count else {
            throw AudioToolError.invalid("The family tree contains a cycle of ancestors")
        }
        for person in people {
            for partnerID in person.partnerIDs {
                guard !ancestors(of: person.id).contains(partnerID),
                      !ancestors(of: partnerID).contains(person.id) else {
                    throw AudioToolError.invalid("A person cannot be a partner of their own ancestor or descendant")
                }
            }
        }
        if let focusID, lookup[focusID] == nil {
            throw AudioToolError.invalid("The selected family member no longer exists")
        }
        guard (1...300).contains(generationFilter) else {
            throw AudioToolError.invalid("Choose a generation between 1 and 300")
        }
    }

    public var generations: [UUID: Int] {
        var result: [UUID: Int] = [:]
        var changed = true
        while changed && result.count < people.count {
            changed = false
            for person in people where result[person.id] == nil {
                if person.parentIDs.allSatisfy({ result[$0] != nil }) {
                    result[person.id] = (person.parentIDs.compactMap { result[$0] }.max() ?? 0) + 1
                    changed = true
                }
            }
        }
        return result
    }

    public var generationCount: Int { generations.values.max() ?? 1 }

    public func children(of id: UUID) -> [FamilyTreePerson] {
        people.filter { $0.parentIDs.contains(id) }
    }

    public func siblings(of id: UUID) -> [FamilyTreePerson] {
        guard let person = person(id), !person.parentIDs.isEmpty else { return [] }
        let parents = Set(person.parentIDs)
        return people.filter { other in
            other.id != id && other.parentIDs.contains(where: { parents.contains($0) })
        }
    }

    public func ancestors(of id: UUID) -> Set<UUID> {
        var result = Set<UUID>()
        var queue = person(id)?.parentIDs ?? []
        while let current = queue.popLast() {
            if result.insert(current).inserted {
                queue.append(contentsOf: person(current)?.parentIDs ?? [])
            }
        }
        return result
    }

    public func descendants(of id: UUID) -> Set<UUID> {
        var result = Set<UUID>()
        var queue = children(of: id).map { $0.id }
        while let current = queue.popLast() {
            if result.insert(current).inserted {
                queue.append(contentsOf: children(of: current).map { $0.id })
            }
        }
        return result
    }

    public func connection(from first: UUID, to second: UUID) throws -> [FamilyTreePerson] {
        guard person(first) != nil, person(second) != nil else {
            throw AudioToolError.invalid("Choose two people from the family tree")
        }
        var previous: [UUID: UUID] = [:]
        var seen: Set<UUID> = [first]
        var queue = [first]
        var cursor = 0
        while cursor < queue.count {
            let current = queue[cursor]
            cursor += 1
            if current == second {
                var path = [second]
                while let last = path.last, let before = previous[last] {
                    path.append(before)
                }
                return path.reversed().compactMap { person($0) }
            }
            guard let currentPerson = person(current) else { continue }
            let neighbors = currentPerson.parentIDs + currentPerson.partnerIDs + children(of: current).map { $0.id }
            for neighbor in neighbors where seen.insert(neighbor).inserted {
                previous[neighbor] = current
                queue.append(neighbor)
            }
        }
        throw AudioToolError.invalid("These people are not connected in the family tree")
    }

    public func isProtected(_ person: FamilyTreePerson) -> Bool {
        protectLiving && person.isLiving
    }

    public func displayName(_ person: FamilyTreePerson) -> String {
        isProtected(person) ? "Living person" : person.name
    }

    public var visiblePeople: [FamilyTreePerson] {
        let generationMap = mode == .generation ? generations : [:]
        var selected = Set<UUID>()
        if let focusID, let focus = person(focusID) {
            switch mode {
            case .ancestors:
                selected = ancestors(of: focusID)
                selected.insert(focusID)
            case .descendants:
                selected = descendants(of: focusID)
                selected.insert(focusID)
            case .immediate:
                selected = Set(focus.parentIDs + focus.partnerIDs)
                selected.formUnion(children(of: focusID).map { $0.id })
                selected.formUnion(siblings(of: focusID).map { $0.id })
                selected.insert(focusID)
            case .all, .generation:
                break
            }
        }
        return people.filter { person in
            switch mode {
            case .all: return true
            case .ancestors, .descendants, .immediate: return selected.contains(person.id)
            case .generation: return generationMap[person.id] == generationFilter
            }
        }
    }

    public var playbackSegments: [AudioToolSegment] {
        let allowed = visiblePeople.filter { !isProtected($0) }
        let ranges = allowed.map { ListenerTimeRange($0.start, $0.end) }
        let protected = people.filter { isProtected($0) }
        if protected.isEmpty {
            return ListenerTimelinePlayback.merged(audio: audio, ranges: ranges)
        }
        var result: [ListenerTimeRange] = []
        for range in ranges {
            var pieces = [range]
            for hidden in protected {
                var next: [ListenerTimeRange] = []
                for piece in pieces {
                    if hidden.end <= piece.start || hidden.start >= piece.end {
                        next.append(piece)
                    } else {
                        if hidden.start > piece.start {
                            next.append(ListenerTimeRange(piece.start, hidden.start))
                        }
                        if hidden.end < piece.end {
                            next.append(ListenerTimeRange(hidden.end, piece.end))
                        }
                    }
                }
                pieces = next
            }
            result.append(contentsOf: pieces)
        }
        return ListenerTimelinePlayback.merged(audio: audio, ranges: result)
    }

    private mutating func change(_ body: (inout AudioFamilyTreeProject) throws -> Void) throws {
        var next = self
        try body(&next)
        next.people = next.people.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
        }.map { $0.element }
        if next.focusID == nil &&
            (next.mode == .ancestors || next.mode == .descendants || next.mode == .immediate) {
            next.mode = .all
        }
        try next.validate()
        if next.generationFilter > next.generationCount {
            next.generationFilter = next.generationCount
        }
        next.timeline.reconcile(next.playbackSegments, audio: next.audio)
        try next.validate()
        self = next
    }

    private func index(of id: UUID) throws -> Int {
        guard let index = people.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This person no longer exists")
        }
        return index
    }

    public mutating func save(_ person: FamilyTreePerson) throws {
        let value = person.cleaned()
        try value.validate(audio: audio)
        try change { next in
            if let index = next.people.firstIndex(where: { $0.id == value.id }) {
                next.people[index] = value
            } else {
                next.people.append(value)
            }
            for index in next.people.indices where next.people[index].id != value.id {
                let otherID = next.people[index].id
                if value.partnerIDs.contains(otherID) {
                    if !next.people[index].partnerIDs.contains(value.id) {
                        next.people[index].partnerIDs.append(value.id)
                    }
                } else {
                    next.people[index].partnerIDs.removeAll { $0 == value.id }
                }
            }
            for partnerID in value.partnerIDs {
                guard next.people.contains(where: { $0.id == partnerID }) else {
                    throw AudioToolError.invalid("Choose partners who are already in the family tree")
                }
            }
            if next.focusID == nil { next.focusID = value.id }
        }
    }

    private mutating func detach(_ removed: Set<UUID>) {
        people.removeAll { removed.contains($0.id) }
        for index in people.indices {
            people[index].parentIDs.removeAll { removed.contains($0) }
            people[index].partnerIDs.removeAll { removed.contains($0) }
        }
        if let focusID, removed.contains(focusID) {
            self.focusID = people.first?.id
        }
    }

    public mutating func remove(_ id: UUID) throws {
        _ = try index(of: id)
        try change { $0.detach([id]) }
    }

    public mutating func merge(_ duplicateID: UUID, into keptID: UUID) throws {
        guard duplicateID != keptID else {
            throw AudioToolError.invalid("Choose two different people to merge")
        }
        let duplicate = people[try index(of: duplicateID)]
        let keptIndex = try index(of: keptID)
        var kept = people[keptIndex]
        if let a = kept.birthYear, let b = duplicate.birthYear, a != b {
            throw AudioToolError.invalid("These people have different birth years")
        }
        if let a = kept.deathYear, let b = duplicate.deathYear, a != b {
            throw AudioToolError.invalid("These people have different death years")
        }
        func replace(_ ids: [UUID]) -> [UUID] {
            var result: [UUID] = []
            for id in ids {
                let mapped = id == duplicateID ? keptID : id
                if !result.contains(mapped) { result.append(mapped) }
            }
            return result
        }
        kept.birthYear = kept.birthYear ?? duplicate.birthYear
        kept.deathYear = kept.deathYear ?? duplicate.deathYear
        kept.parentIDs = replace(kept.parentIDs + duplicate.parentIDs)
        kept.partnerIDs = replace(kept.partnerIDs + duplicate.partnerIDs)
        if kept.birthplace.isEmpty { kept.birthplace = duplicate.birthplace }
        if !duplicate.notes.isEmpty && duplicate.notes != kept.notes {
            kept.notes = kept.notes.isEmpty ? duplicate.notes : kept.notes + "\n" + duplicate.notes
        }
        let merged = kept
        try change { next in
            next.people[keptIndex] = merged
            next.people.removeAll { $0.id == duplicateID }
            for index in next.people.indices where next.people[index].id != keptID {
                next.people[index].parentIDs = replace(next.people[index].parentIDs)
                next.people[index].partnerIDs = replace(next.people[index].partnerIDs)
            }
            if next.focusID == duplicateID { next.focusID = keptID }
        }
    }

    public mutating func configure(mode: FamilyTreeMode, focusID: UUID?, generation: Int) throws {
        if (mode == .ancestors || mode == .descendants || mode == .immediate) && focusID == nil {
            throw AudioToolError.invalid("Choose a person to show their relatives")
        }
        try change { next in
            let changed = next.mode != mode || next.focusID != focusID || next.generationFilter != generation
            next.mode = mode
            next.focusID = focusID
            next.generationFilter = generation
            if changed { next.restart() }
        }
    }

    public mutating func setProtectLiving(_ value: Bool) throws {
        try change { next in
            next.protectLiving = value
            next.restart()
        }
    }

    public mutating func select(_ id: UUID) throws {
        let person = people[try index(of: id)]
        guard visiblePeople.contains(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This person is hidden by the current filter")
        }
        guard !isProtected(person) else {
            throw AudioToolError.invalid("Turn off protection for living people before playing this recording")
        }
        guard let segment = playbackSegments.first(where: {
            $0.end > person.start && $0.start < person.end
        }) else {
            throw AudioToolError.invalid("This recording overlaps audio protected for a living person")
        }
        try seekPlayback(to: max(person.start, segment.start))
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                let removed = Set(next.people.filter { $0.end > next.audio.end }.map { $0.id })
                next.detach(removed)
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio,
                             emptyMessage: "There are no family recordings available with these filters")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the family tree")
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
        return try ListenerEntryValidation.encode(FamilyTreeDocument(
            format: "audio-player-family-tree", version: 1, people: people
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(FamilyTreeDocument.self, from: data)
        guard document.format == "audio-player-family-tree", document.version == 1 else {
            throw AudioToolError.invalid("This family tree format or version is not supported")
        }
        guard document.people.count <= 300,
              Set(document.people.map { $0.id }).count == document.people.count else {
            throw AudioToolError.invalid("Save up to 300 people with unique identifiers")
        }
        var mapping: [UUID: UUID] = [:]
        for person in document.people { mapping[person.id] = UUID() }
        func mapped(_ id: UUID) throws -> UUID {
            guard let value = mapping[id] else {
                throw AudioToolError.invalid("An imported person refers to a missing relative")
            }
            return value
        }
        let imported = try document.people.map { person -> FamilyTreePerson in
            var value = person.cleaned()
            try value.validate(audio: audio)
            value.id = try mapped(person.id)
            value.parentIDs = try person.parentIDs.map { try mapped($0) }
            value.partnerIDs = try person.partnerIDs.map { try mapped($0) }
            return value
        }
        try change { next in
            next.people = (replacing ? [] : next.people) + imported
            if replacing || next.focusID == nil {
                next.focusID = next.people.first?.id
            }
        }
    }

    public func csvData() -> Data {
        var rows = ["name,generation,start_seconds,end_seconds,birth_year,death_year,birthplace,parents,partners,notes"]
        let generationMap = generations
        for person in visiblePeople {
            let hidden = isProtected(person)
            let parents = person.parentIDs.compactMap { self.person($0) }.map { displayName($0) }
            let partners = person.partnerIDs.compactMap { self.person($0) }.map { displayName($0) }
            rows.append([
                ListenerCSV.field(displayName(person)),
                String(generationMap[person.id] ?? 1),
                String(person.start),
                String(person.end),
                hidden ? "" : (person.birthYear.map { String($0) } ?? ""),
                hidden ? "" : (person.deathYear.map { String($0) } ?? ""),
                ListenerCSV.field(hidden ? "" : person.birthplace),
                ListenerCSV.field(hidden ? "" : parents.joined(separator: "; ")),
                ListenerCSV.field(hidden ? "" : partners.joined(separator: "; ")),
                ListenerCSV.field(hidden ? "" : person.notes)
            ].joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}
