import Foundation

public enum MysteryPlaybackMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case clues
    case unverified
    case entireEpisode

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .clues: return "Selected Clues"
        case .unverified: return "Unverified Clues"
        case .entireEpisode: return "Entire Episode"
        }
    }
}

public enum MysteryClueKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case testimony
    case physical
    case backgroundSound
    case document

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .testimony: return "Testimony"
        case .physical: return "Physical Evidence"
        case .backgroundSound: return "Background Sound"
        case .document: return "Document"
        }
    }
}

public enum MysteryEvidenceEffect: String, Codable, CaseIterable, Identifiable, Sendable {
    case implicates
    case exonerates
    case neutral

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .implicates: return "Implicates"
        case .exonerates: return "Exonerates"
        case .neutral: return "Neutral"
        }
    }
}

public enum MysteryAlibiStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case unchecked
    case confirmed
    case contradicted

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .unchecked: return "Unchecked"
        case .confirmed: return "Confirmed"
        case .contradicted: return "Contradicted"
        }
    }
}

public struct MysterySuspect: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var motive: String
    public var alibi: String
    public var alibiStatus: MysteryAlibiStatus
    public var dismissed: Bool

    public init(id: UUID = UUID(), name: String = "", motive: String = "", alibi: String = "",
                alibiStatus: MysteryAlibiStatus = .unchecked, dismissed: Bool = false) {
        self.id = id
        self.name = name
        self.motive = motive
        self.alibi = alibi
        self.alibiStatus = alibiStatus
        self.dismissed = dismissed
    }

    public func cleaned() -> MysterySuspect {
        var value = self
        value.name = AudioToolText.clean(name)
        value.motive = AudioToolText.clean(motive)
        value.alibi = AudioToolText.clean(alibi)
        return value
    }

    public func validate() throws {
        try ListenerEntryValidation.text(name, label: "suspect name", limit: 100)
        try ListenerEntryValidation.note(motive, limit: 1000)
        try ListenerEntryValidation.note(alibi, limit: 1000)
        if alibiStatus != .unchecked && alibi.isEmpty {
            throw AudioToolError.invalid("Write the suspect's alibi before marking it as checked")
        }
    }
}

public struct MysteryClue: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var detail: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var kind: MysteryClueKind
    public var suspectID: UUID?
    public var effect: MysteryEvidenceEffect
    public var reliability: Int
    public var verified: Bool
    public var contradictsID: UUID?

    public init(id: UUID = UUID(), title: String = "", detail: String = "",
                start: TimeInterval = 0, end: TimeInterval = 5,
                kind: MysteryClueKind = .testimony, suspectID: UUID? = nil,
                effect: MysteryEvidenceEffect = .neutral, reliability: Int = 2,
                verified: Bool = false, contradictsID: UUID? = nil) {
        self.id = id
        self.title = title
        self.detail = detail
        self.start = start
        self.end = end
        self.kind = kind
        self.suspectID = suspectID
        self.effect = effect
        self.reliability = reliability
        self.verified = verified
        self.contradictsID = contradictsID
    }

    public func cleaned() -> MysteryClue {
        var value = self
        value.title = AudioToolText.clean(title)
        value.detail = AudioToolText.clean(detail)
        if value.suspectID == nil { value.effect = .neutral }
        return value
    }
}

public struct MysteryAccusation: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var suspectID: UUID
    public var clueIDs: [UUID]
    public var reasoning: String
    public var outcome: MysteryOutcome

    public init(id: UUID = UUID(), suspectID: UUID, clueIDs: [UUID],
                reasoning: String, outcome: MysteryOutcome = .pending) {
        self.id = id
        self.suspectID = suspectID
        self.clueIDs = clueIDs
        self.reasoning = reasoning
        self.outcome = outcome
    }
}

public enum MysteryOutcome: String, Codable, CaseIterable, Identifiable, Sendable {
    case pending
    case correct
    case incorrect

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pending: return "Awaiting Reveal"
        case .correct: return "Correct"
        case .incorrect: return "Incorrect"
        }
    }
}

public struct MysteryDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var suspects: [MysterySuspect]
    public var clues: [MysteryClue]
}

public struct AudioMysteryProject: AudioProject {
    public static let kindName = "audio mystery"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var suspects: [MysterySuspect] = []
    public var clues: [MysteryClue] = []
    public var accusations: [MysteryAccusation] = []
    public var mode = MysteryPlaybackMode.clues
    public var suspectFilter: UUID?
    public var timeline = ListenerTimelinePlayback()

    public var position: TimeInterval { timeline.position }

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        guard suspects.count <= 30, Set(suspects.map { $0.id }).count == suspects.count else {
            throw AudioToolError.invalid("Save up to 30 suspects with unique identifiers")
        }
        var names = Set<String>()
        for suspect in suspects {
            try suspect.validate()
            guard names.insert(suspect.name.lowercased()).inserted else {
                throw AudioToolError.invalid("Two suspects cannot have the same name")
            }
        }
        guard clues.count <= 200, Set(clues.map { $0.id }).count == clues.count else {
            throw AudioToolError.invalid("Save up to 200 clues with unique identifiers")
        }
        let suspectIDs = Set(suspects.map { $0.id })
        let clueIDs = Set(clues.map { $0.id })
        for clue in clues {
            try ListenerEntryValidation.range(start: clue.start, end: clue.end, audio: audio)
            try ListenerEntryValidation.text(clue.title, label: "clue title", limit: 200)
            try ListenerEntryValidation.note(clue.detail)
            guard (1...3).contains(clue.reliability) else {
                throw AudioToolError.invalid("Clue reliability must be between 1 and 3")
            }
            if let suspectID = clue.suspectID {
                guard suspectIDs.contains(suspectID) else {
                    throw AudioToolError.invalid("A clue refers to a suspect who no longer exists")
                }
            } else if clue.effect != .neutral {
                throw AudioToolError.invalid("Choose a suspect for evidence that implicates or exonerates")
            }
            if let other = clue.contradictsID {
                guard other != clue.id, clueIDs.contains(other) else {
                    throw AudioToolError.invalid("A contradiction must refer to a different existing clue")
                }
            }
        }
        for index in clues.indices.dropFirst() {
            guard clues[index - 1].start <= clues[index].start else {
                throw AudioToolError.invalid("Clues must be in time order")
            }
        }
        if let suspectFilter, !suspectIDs.contains(suspectFilter) {
            throw AudioToolError.invalid("The selected suspect no longer exists")
        }
        guard accusations.count <= 50, Set(accusations.map { $0.id }).count == accusations.count else {
            throw AudioToolError.invalid("Save up to 50 accusations with unique identifiers")
        }
        for accusation in accusations {
            guard suspectIDs.contains(accusation.suspectID),
                  !accusation.clueIDs.isEmpty,
                  Set(accusation.clueIDs).count == accusation.clueIDs.count,
                  Set(accusation.clueIDs).isSubset(of: clueIDs) else {
                throw AudioToolError.invalid("An accusation refers to missing or invalid evidence")
            }
            try ListenerEntryValidation.text(accusation.reasoning, label: "accusation reasoning", limit: 2000)
        }
        guard accusations.filter({ $0.outcome == .pending }).count <= 1 else {
            throw AudioToolError.invalid("Only one accusation can await the reveal")
        }
        if let solved = accusations.firstIndex(where: { $0.outcome == .correct }),
           solved != accusations.count - 1 {
            throw AudioToolError.invalid("A solved case cannot contain later accusations")
        }
    }

    public var isSolved: Bool { accusations.last?.outcome == .correct }
    public var pendingAccusation: MysteryAccusation? { accusations.first { $0.outcome == .pending } }

    public func suspectName(_ suspectID: UUID?) -> String {
        guard let suspectID else { return "Unassigned" }
        return suspects.first(where: { $0.id == suspectID })?.name ?? "Unknown Suspect"
    }

    public func score(for suspectID: UUID) -> Int {
        var result = 0
        for clue in clues where clue.suspectID == suspectID && clue.verified {
            switch clue.effect {
            case .implicates: result += clue.reliability
            case .exonerates: result -= clue.reliability
            case .neutral: break
            }
        }
        if let suspect = suspects.first(where: { $0.id == suspectID }) {
            switch suspect.alibiStatus {
            case .confirmed: result -= 3
            case .contradicted: result += 2
            case .unchecked: break
            }
        }
        return result
    }

    public var rankedSuspects: [MysterySuspect] {
        suspects.enumerated().sorted { left, right in
            if left.element.dismissed != right.element.dismissed {
                return !left.element.dismissed
            }
            let a = score(for: left.element.id)
            let b = score(for: right.element.id)
            return a == b ? left.offset < right.offset : a > b
        }.map { $0.element }
    }

    public func contradictions(of clueID: UUID) -> [MysteryClue] {
        let target = clues.first(where: { $0.id == clueID })?.contradictsID
        return clues.filter { $0.id == target || $0.contradictsID == clueID }
    }

    public var visibleClues: [MysteryClue] {
        guard let suspectFilter else { return clues }
        return clues.filter { $0.suspectID == suspectFilter }
    }

    public var playbackSegments: [AudioToolSegment] {
        if mode == .entireEpisode { return [audio] }
        let selected = visibleClues.filter { mode != .unverified || !$0.verified }
        return ListenerTimelinePlayback.merged(
            audio: audio, ranges: selected.map { ListenerTimeRange($0.start, $0.end) }
        )
    }

    private mutating func change(_ body: (inout AudioMysteryProject) throws -> Void) throws {
        var next = self
        try body(&next)
        next.clues = next.clues.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
        }.map { $0.element }
        try next.validate()
        next.timeline.reconcile(next.playbackSegments, audio: next.audio)
        try next.validate()
        self = next
    }

    private func requireOpen() throws {
        if isSolved {
            throw AudioToolError.invalid("This case is solved. Reopen it before changing the investigation")
        }
    }

    private mutating func invalidatePendingAccusation() {
        accusations.removeAll { $0.outcome == .pending }
    }

    private mutating func removeClues(_ ids: Set<UUID>) {
        clues.removeAll { ids.contains($0.id) }
        for index in clues.indices {
            if let other = clues[index].contradictsID, ids.contains(other) {
                clues[index].contradictsID = nil
            }
        }
        for index in accusations.indices {
            accusations[index].clueIDs.removeAll { ids.contains($0) }
        }
        accusations.removeAll { $0.clueIDs.isEmpty }
    }

    public mutating func saveSuspect(_ suspect: MysterySuspect) throws {
        try requireOpen()
        let value = suspect.cleaned()
        try change { next in
            if let index = next.suspects.firstIndex(where: { $0.id == value.id }) {
                if next.suspects[index] != value { next.invalidatePendingAccusation() }
                next.suspects[index] = value
            } else {
                next.suspects.append(value)
            }
        }
    }

    public mutating func removeSuspect(_ suspectID: UUID) throws {
        try requireOpen()
        guard suspects.contains(where: { $0.id == suspectID }) else {
            throw AudioToolError.invalid("This suspect no longer exists")
        }
        try change { next in
            next.suspects.removeAll { $0.id == suspectID }
            next.accusations.removeAll { $0.suspectID == suspectID }
            next.invalidatePendingAccusation()
            for index in next.clues.indices where next.clues[index].suspectID == suspectID {
                next.clues[index].suspectID = nil
                next.clues[index].effect = .neutral
            }
            if next.suspectFilter == suspectID { next.suspectFilter = nil }
        }
    }

    public mutating func setDismissed(_ dismissed: Bool, suspect suspectID: UUID) throws {
        try requireOpen()
        guard let index = suspects.firstIndex(where: { $0.id == suspectID }) else {
            throw AudioToolError.invalid("This suspect no longer exists")
        }
        try change { next in
            next.suspects[index].dismissed = dismissed
            if dismissed && next.pendingAccusation?.suspectID == suspectID {
                next.invalidatePendingAccusation()
            }
        }
    }

    public mutating func save(_ clue: MysteryClue) throws {
        try requireOpen()
        let value = clue.cleaned()
        try change { next in
            if let index = next.clues.firstIndex(where: { $0.id == value.id }) {
                if next.clues[index] != value { next.invalidatePendingAccusation() }
                next.clues[index] = value
            } else {
                next.clues.append(value)
                next.invalidatePendingAccusation()
            }
        }
    }

    public mutating func setVerified(_ verified: Bool, clue clueID: UUID) throws {
        try requireOpen()
        guard let index = clues.firstIndex(where: { $0.id == clueID }) else {
            throw AudioToolError.invalid("This clue no longer exists")
        }
        guard clues[index].verified != verified else { return }
        try change { next in
            next.clues[index].verified = verified
            next.invalidatePendingAccusation()
        }
    }

    public mutating func remove(_ clueID: UUID) throws {
        try requireOpen()
        guard clues.contains(where: { $0.id == clueID }) else {
            throw AudioToolError.invalid("This clue no longer exists")
        }
        try change { next in
            next.removeClues([clueID])
            next.invalidatePendingAccusation()
        }
    }

    public func supportingClues(for suspectID: UUID) -> [MysteryClue] {
        clues.filter { $0.suspectID == suspectID && $0.verified && $0.effect == .implicates }
    }

    public mutating func accuse(_ suspectID: UUID, reasoning: String) throws {
        try requireOpen()
        guard pendingAccusation == nil else {
            throw AudioToolError.invalid("Record the outcome of the pending accusation first")
        }
        guard let suspect = suspects.first(where: { $0.id == suspectID }) else {
            throw AudioToolError.invalid("Choose a suspect to accuse")
        }
        guard !suspect.dismissed else {
            throw AudioToolError.invalid("Restore this dismissed suspect before accusing them")
        }
        let evidence = supportingClues(for: suspectID)
        guard !evidence.isEmpty else {
            throw AudioToolError.invalid("Verify at least one clue that implicates this suspect")
        }
        let text = try AudioToolText.name(reasoning, label: "accusation reasoning", limit: 2000)
        try change { next in
            next.accusations.append(MysteryAccusation(
                suspectID: suspectID, clueIDs: evidence.map { $0.id }, reasoning: text
            ))
        }
    }

    public mutating func resolveAccusation(correct: Bool) throws {
        guard let index = accusations.firstIndex(where: { $0.outcome == .pending }) else {
            throw AudioToolError.invalid("There is no accusation awaiting the reveal")
        }
        try change { next in
            next.accusations[index].outcome = correct ? .correct : .incorrect
        }
    }

    public mutating func withdrawAccusation() throws {
        guard pendingAccusation != nil else {
            throw AudioToolError.invalid("There is no accusation to withdraw")
        }
        try change { $0.invalidatePendingAccusation() }
    }

    public mutating func reopen() throws {
        guard isSolved else {
            throw AudioToolError.invalid("This case is already open")
        }
        try change { $0.accusations.removeAll() }
    }

    public mutating func configure(mode: MysteryPlaybackMode, suspect: UUID?) throws {
        guard mode != self.mode || suspect != suspectFilter else { return }
        try change { next in
            next.mode = mode
            next.suspectFilter = suspect
            next.restart()
        }
    }

    public mutating func select(_ clueID: UUID) throws {
        guard let clue = clues.first(where: { $0.id == clueID }) else {
            throw AudioToolError.invalid("This clue no longer exists")
        }
        if mode != .entireEpisode {
            if let suspectFilter, clue.suspectID != suspectFilter {
                throw AudioToolError.invalid("This clue is hidden by the suspect filter")
            }
            if mode == .unverified && clue.verified {
                throw AudioToolError.invalid("This clue is verified. Choose Selected Clues to play it")
            }
        }
        try seekPlayback(to: clue.start)
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try requireOpen()
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                let ids = Set(next.clues.filter { $0.end > next.audio.end }.map { $0.id })
                next.removeClues(ids)
            }
            next.invalidatePendingAccusation()
            for index in next.clues.indices {
                next.clues[index].verified = false
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio,
                             emptyMessage: "There are no mystery clues available in this playback mode")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the mystery clues")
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
        return try ListenerEntryValidation.encode(MysteryDocument(
            format: "audio-player-mystery-casebook", version: 1, suspects: suspects, clues: clues
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        try requireOpen()
        let document = try ListenerEntryValidation.decode(MysteryDocument.self, from: data)
        guard document.format == "audio-player-mystery-casebook", document.version == 1 else {
            throw AudioToolError.invalid("This mystery casebook format or version is not supported")
        }
        guard !document.clues.isEmpty || !document.suspects.isEmpty else {
            throw AudioToolError.invalid("The file does not contain any suspects or clues")
        }
        var source = self
        source.suspects = document.suspects.map { $0.cleaned() }
        source.clues = document.clues.map { $0.cleaned() }.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
        }.map { $0.element }
        source.accusations = []
        source.suspectFilter = nil
        try source.validate()

        try change { next in
            if replacing {
                next.suspects = []
                next.clues = []
                next.accusations = []
                next.suspectFilter = nil
            }
            var suspectMap: [UUID: UUID] = [:]
            for var suspect in source.suspects {
                let original = suspect.id
                if let existing = next.suspects.first(where: {
                    $0.name.lowercased() == suspect.name.lowercased()
                }) {
                    guard existing.motive == suspect.motive, existing.alibi == suspect.alibi,
                          existing.alibiStatus == suspect.alibiStatus,
                          existing.dismissed == suspect.dismissed else {
                        throw AudioToolError.invalid("The imported suspect \(suspect.name) conflicts with the saved suspect. Replace the existing entries or edit the suspect first")
                    }
                    suspectMap[original] = existing.id
                } else {
                    suspect.id = UUID()
                    suspectMap[original] = suspect.id
                    next.suspects.append(suspect)
                }
            }
            var clueMap: [UUID: UUID] = [:]
            for clue in source.clues { clueMap[clue.id] = UUID() }
            for var clue in source.clues {
                clue.id = clueMap[clue.id] ?? UUID()
                if let suspectID = clue.suspectID { clue.suspectID = suspectMap[suspectID] }
                if let other = clue.contradictsID { clue.contradictsID = clueMap[other] }
                clue.verified = false
                next.clues.append(clue)
            }
            next.invalidatePendingAccusation()
        }
    }

    public func csvData() -> Data {
        var rows = ["title,kind,start_seconds,end_seconds,suspect,effect,reliability,verified,detail"]
        for clue in clues {
            rows.append([
                ListenerCSV.field(clue.title),
                ListenerCSV.field(clue.kind.title),
                String(clue.start),
                String(clue.end),
                ListenerCSV.field(suspectName(clue.suspectID)),
                ListenerCSV.field(clue.effect.title),
                String(clue.reliability),
                clue.verified ? "yes" : "no",
                ListenerCSV.field(clue.detail)
            ].joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}
