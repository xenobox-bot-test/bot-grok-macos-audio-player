import Foundation

public enum PodcastCrowdfundingError: Error, Equatable, LocalizedError {
    case missing(String)
    case invalid(String)
    case closed
    case capacity(String)
    case transition

    public var errorDescription: String? {
        switch self {
        case .missing(let item): return "This \(item) no longer exists"
        case .invalid(let message): return message
        case .closed: return "Reopen the campaign before changing rewards, goals, or pledges"
        case .capacity(let tier): return "The \(tier) reward has reached its capacity"
        case .transition: return "This pledge cannot move to the selected status"
        }
    }
}

public enum PodcastCrowdfundingMoney {
    public static func parse(_ text: String) throws -> Int {
        let value = AudioToolText.clean(text)
        let parts = value.components(separatedBy: ".")
        guard (1...2).contains(parts.count), !parts[0].isEmpty, parts[0].count <= 7,
              parts.allSatisfy({ $0.utf8.allSatisfy { $0 >= 48 && $0 <= 57 } }) else {
            throw PodcastCrowdfundingError.invalid("Enter an amount such as 10 or 10.50")
        }
        var fraction = 0
        if parts.count == 2 {
            guard (1...2).contains(parts[1].count), let digits = Int(parts[1]) else {
                throw PodcastCrowdfundingError.invalid("Enter at most two digits after the decimal point")
            }
            fraction = parts[1].count == 1 ? digits * 10 : digits
        }
        guard let whole = Int(parts[0]) else {
            throw PodcastCrowdfundingError.invalid("Enter a valid amount")
        }
        let cents = whole * 100 + fraction
        guard cents > 0, cents <= 100_000_000 else {
            throw PodcastCrowdfundingError.invalid("Enter an amount greater than zero and no more than 1,000,000")
        }
        return cents
    }

    public static func format(_ cents: Int) -> String {
        let safe = max(0, cents)
        return String(safe / 100) + "." + String(format: "%02d", safe % 100)
    }
}

public enum PodcastPledgeStatus: String, Codable, CaseIterable, Equatable, Sendable {
    case pledged
    case received
    case refunded
    case cancelled

    public var title: String {
        switch self {
        case .pledged: return "Pledged"
        case .received: return "Received"
        case .refunded: return "Refunded"
        case .cancelled: return "Cancelled"
        }
    }

    public var isActive: Bool { self == .pledged || self == .received }
}

public struct PodcastCrowdfundingTier: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var minimum: Int
    public var capacity: Int
    public var details: String

    public init(id: UUID = UUID(), title: String = "", minimum: Int = 1000, capacity: Int = 0, details: String = "") {
        self.id = id
        self.title = title
        self.minimum = minimum
        self.capacity = capacity
        self.details = details
    }
}

public struct PodcastCrowdfundingPledge: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var supporter: String
    public var amount: Int
    public var tierID: UUID?
    public var status: PodcastPledgeStatus
    public var anonymous: Bool
    public var delivered: Bool

    public init(id: UUID = UUID(), supporter: String = "", amount: Int = 1000, tierID: UUID? = nil,
                status: PodcastPledgeStatus = .pledged, anonymous: Bool = false, delivered: Bool = false) {
        self.id = id
        self.supporter = supporter
        self.amount = amount
        self.tierID = tierID
        self.status = status
        self.anonymous = anonymous
        self.delivered = delivered
    }
}

public struct PodcastCrowdfundingGoal: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var threshold: Int
    public var start: TimeInterval
    public var end: TimeInterval

    public init(id: UUID = UUID(), title: String = "", threshold: Int = 10000,
                start: TimeInterval = 0, end: TimeInterval = 5) {
        self.id = id
        self.title = title
        self.threshold = threshold
        self.start = start
        self.end = end
    }
}

public struct PodcastCrowdfundingDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var currency: String
    public var target: Int
    public var tiers: [PodcastCrowdfundingTier]
    public var pledges: [PodcastCrowdfundingPledge]
    public var goals: [PodcastCrowdfundingGoal]
    public var closed: Bool
}

public struct PodcastCrowdfundingProject: AudioProject {
    public static let kindName = "podcast crowdfunding"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var currency = "USD"
    public var target = 100_000
    public var tiers: [PodcastCrowdfundingTier] = []
    public var pledges: [PodcastCrowdfundingPledge] = []
    public var goals: [PodcastCrowdfundingGoal] = []
    public var closed = false
    public var timeline = ListenerTimelinePlayback()

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public var received: Int {
        pledges.filter { $0.status == .received }.reduce(0) { $0 + $1.amount }
    }

    public var outstanding: Int {
        pledges.filter { $0.status == .pledged }.reduce(0) { $0 + $1.amount }
    }

    public var refunded: Int {
        pledges.filter { $0.status == .refunded }.reduce(0) { $0 + $1.amount }
    }

    public var progress: Double {
        guard target > 0 else { return 0 }
        return Double(received) / Double(target)
    }

    public var supporterCount: Int {
        Set(pledges.filter { $0.status.isActive }.map { $0.supporter.lowercased() }).count
    }

    public var unlockedGoals: [PodcastCrowdfundingGoal] {
        let total = received
        return goals.filter { $0.threshold <= total }.sorted { $0.threshold < $1.threshold }
    }

    public var playbackSegments: [AudioToolSegment] {
        ListenerTimelinePlayback.merged(audio: audio, ranges: unlockedGoals.map { ListenerTimeRange($0.start, $0.end) })
    }

    public var hasEntries: Bool {
        !tiers.isEmpty || !pledges.isEmpty || !goals.isEmpty
    }

    public func tier(_ id: UUID?) -> PodcastCrowdfundingTier? {
        guard let id else { return nil }
        return tiers.first { $0.id == id }
    }

    public func claimed(_ tierID: UUID) -> Int {
        pledges.filter { $0.tierID == tierID && $0.status.isActive }.count
    }

    public func money(_ cents: Int) -> String {
        currency + " " + PodcastCrowdfundingMoney.format(cents)
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        guard currency.utf8.count == 3, currency.utf8.allSatisfy({ $0 >= 65 && $0 <= 90 }) else {
            throw PodcastCrowdfundingError.invalid("Enter a three-letter currency code such as USD")
        }
        guard (1...100_000_000).contains(target) else {
            throw PodcastCrowdfundingError.invalid("The campaign target must be greater than zero and no more than 1,000,000")
        }
        guard tiers.count <= 30, pledges.count <= 1000, goals.count <= 50,
              Set(tiers.map { $0.id }).count == tiers.count,
              Set(pledges.map { $0.id }).count == pledges.count,
              Set(goals.map { $0.id }).count == goals.count else {
            throw PodcastCrowdfundingError.invalid("Save up to 30 rewards, 1,000 pledges, and 50 bonus goals with unique identifiers")
        }
        var tierNames = Set<String>()
        for value in tiers {
            try ListenerEntryValidation.text(value.title, label: "reward title")
            try ListenerEntryValidation.note(value.details, limit: 1000)
            guard (1...100_000_000).contains(value.minimum), (0...1000).contains(value.capacity) else {
                throw PodcastCrowdfundingError.invalid("Rewards need a positive minimum amount and a capacity from 0 to 1,000")
            }
            guard tierNames.insert(value.title.lowercased()).inserted else {
                throw PodcastCrowdfundingError.invalid("Each reward must have a different title")
            }
            if value.capacity > 0 && claimed(value.id) > value.capacity {
                throw PodcastCrowdfundingError.capacity(value.title)
            }
        }
        for pledge in pledges {
            try ListenerEntryValidation.text(pledge.supporter, label: "supporter name", limit: 100)
            guard (1...100_000_000).contains(pledge.amount) else {
                throw PodcastCrowdfundingError.invalid("Each pledge must be greater than zero and no more than 1,000,000")
            }
            if let tierID = pledge.tierID {
                guard let reward = tier(tierID) else { throw PodcastCrowdfundingError.missing("reward") }
                if pledge.status.isActive && pledge.amount < reward.minimum {
                    throw PodcastCrowdfundingError.invalid("The pledge is below the minimum amount for \(reward.title)")
                }
            }
            if pledge.delivered {
                guard pledge.status == .received, pledge.tierID != nil else {
                    throw PodcastCrowdfundingError.invalid("Only a received pledge with a reward can be marked as delivered")
                }
            }
        }
        var goalNames = Set<String>()
        for goal in goals {
            try ListenerEntryValidation.text(goal.title, label: "bonus goal title")
            try ListenerEntryValidation.range(start: goal.start, end: goal.end, audio: audio)
            guard (1...100_000_000).contains(goal.threshold) else {
                throw PodcastCrowdfundingError.invalid("Each bonus goal needs a positive funding threshold")
            }
            guard goalNames.insert(goal.title.lowercased()).inserted else {
                throw PodcastCrowdfundingError.invalid("Each bonus goal must have a different title")
            }
        }
    }

    private func requireOpen() throws {
        guard !closed else { throw PodcastCrowdfundingError.closed }
    }

    public mutating func configure(currency: String, target: Int) throws {
        try requireOpen()
        let code = AudioToolText.clean(currency).uppercased()
        try change { next in
            if next.currency != code && !next.pledges.isEmpty {
                throw PodcastCrowdfundingError.invalid("Remove existing pledges before changing the currency")
            }
            next.currency = code
            next.target = target
        }
    }

    public mutating func saveTier(_ value: PodcastCrowdfundingTier) throws {
        try requireOpen()
        var saved = value
        saved.title = try AudioToolText.name(value.title, label: "reward title")
        saved.details = AudioToolText.clean(value.details)
        let item = saved
        try change { next in
            if let index = next.tiers.firstIndex(where: { $0.id == item.id }) {
                next.tiers[index] = item
            } else {
                next.tiers.append(item)
            }
        }
    }

    public mutating func removeTier(_ id: UUID) throws {
        try requireOpen()
        guard tier(id) != nil else { throw PodcastCrowdfundingError.missing("reward") }
        guard !pledges.contains(where: { $0.tierID == id }) else {
            throw PodcastCrowdfundingError.invalid("This reward is used by saved pledges")
        }
        try change { $0.tiers.removeAll { $0.id == id } }
    }

    public mutating func savePledge(_ value: PodcastCrowdfundingPledge) throws {
        try requireOpen()
        var saved = value
        saved.supporter = try AudioToolText.name(value.supporter, label: "supporter name", limit: 100)
        let item = saved
        try change { next in
            if let index = next.pledges.firstIndex(where: { $0.id == item.id }) {
                let old = next.pledges[index]
                guard old.status == .pledged else {
                    throw PodcastCrowdfundingError.invalid("Only pledges that have not been received can be edited")
                }
                var updated = item
                updated.status = old.status
                updated.delivered = old.delivered
                next.pledges[index] = updated
            } else {
                var added = item
                added.status = .pledged
                added.delivered = false
                next.pledges.append(added)
            }
        }
    }

    public mutating func setStatus(_ id: UUID, to status: PodcastPledgeStatus) throws {
        guard let index = pledges.firstIndex(where: { $0.id == id }) else {
            throw PodcastCrowdfundingError.missing("pledge")
        }
        let current = pledges[index].status
        let allowed = (current == .pledged && (status == .received || status == .cancelled))
            || (current == .received && status == .refunded)
        guard allowed else { throw PodcastCrowdfundingError.transition }
        try change { next in
            next.pledges[index].status = status
            if status == .refunded { next.pledges[index].delivered = false }
        }
    }

    public mutating func setDelivered(_ id: UUID, delivered: Bool) throws {
        guard let index = pledges.firstIndex(where: { $0.id == id }) else {
            throw PodcastCrowdfundingError.missing("pledge")
        }
        try change { $0.pledges[index].delivered = delivered }
    }

    public mutating func removePledge(_ id: UUID) throws {
        try requireOpen()
        guard let pledge = pledges.first(where: { $0.id == id }) else {
            throw PodcastCrowdfundingError.missing("pledge")
        }
        guard pledge.status != .received else {
            throw PodcastCrowdfundingError.invalid("Refund a received pledge before deleting it")
        }
        try change { $0.pledges.removeAll { $0.id == id } }
    }

    public mutating func saveGoal(_ value: PodcastCrowdfundingGoal) throws {
        try requireOpen()
        var saved = value
        saved.title = try AudioToolText.name(value.title, label: "bonus goal title")
        let item = saved
        try change { next in
            if let index = next.goals.firstIndex(where: { $0.id == item.id }) {
                next.goals[index] = item
            } else {
                next.goals.append(item)
            }
            next.goals.sort { $0.threshold < $1.threshold }
        }
    }

    public mutating func removeGoal(_ id: UUID) throws {
        try requireOpen()
        guard goals.contains(where: { $0.id == id }) else {
            throw PodcastCrowdfundingError.missing("bonus goal")
        }
        try change { $0.goals.removeAll { $0.id == id } }
    }

    public mutating func setClosed(_ value: Bool) throws {
        guard closed != value else {
            throw PodcastCrowdfundingError.invalid(value ? "The campaign is already closed" : "The campaign is already open")
        }
        if value && pledges.isEmpty {
            throw PodcastCrowdfundingError.invalid("Add at least one pledge before closing the campaign")
        }
        try change { $0.closed = value }
    }

    public mutating func selectGoal(_ id: UUID) throws {
        guard let goal = goals.first(where: { $0.id == id }) else {
            throw PodcastCrowdfundingError.missing("bonus goal")
        }
        guard received >= goal.threshold else {
            throw PodcastCrowdfundingError.invalid("This bonus is still locked")
        }
        try seekPlayback(to: goal.start)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try requireOpen()
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                let end = next.audio.end
                next.goals.removeAll { $0.end > end }
            }
            next.restart()
        }
    }

    public func documentData() throws -> Data {
        try validate()
        return try ListenerEntryValidation.encode(PodcastCrowdfundingDocument(
            format: "audio-player-podcast-crowdfunding", version: 1, currency: currency,
            target: target, tiers: tiers, pledges: pledges, goals: goals, closed: closed
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(PodcastCrowdfundingDocument.self, from: data)
        guard document.format == "audio-player-podcast-crowdfunding", document.version == 1 else {
            throw PodcastCrowdfundingError.invalid("This crowdfunding format or version is not supported")
        }
        var checked = self
        checked.currency = document.currency
        checked.target = document.target
        checked.tiers = document.tiers
        checked.pledges = document.pledges
        checked.goals = document.goals
        checked.closed = document.closed
        try checked.validate()
        if !replacing {
            try requireOpen()
            guard document.currency == currency else {
                throw PodcastCrowdfundingError.invalid("Only campaigns in the same currency can be merged")
            }
        }
        var mapping: [UUID: UUID] = [:]
        let importedTiers = document.tiers.map { original -> PodcastCrowdfundingTier in
            var value = original
            value.id = UUID()
            mapping[original.id] = value.id
            return value
        }
        let ids = mapping
        let importedPledges = try document.pledges.map { original -> PodcastCrowdfundingPledge in
            var value = original
            value.id = UUID()
            if let old = original.tierID {
                guard let mapped = ids[old] else { throw PodcastCrowdfundingError.missing("reward") }
                value.tierID = mapped
            }
            return value
        }
        let importedGoals = document.goals.map { original -> PodcastCrowdfundingGoal in
            var value = original
            value.id = UUID()
            return value
        }
        try change { next in
            if replacing {
                next.currency = document.currency
                next.target = document.target
                next.tiers = importedTiers
                next.pledges = importedPledges
                next.goals = importedGoals
                next.closed = document.closed
                next.restart()
            } else {
                next.tiers.append(contentsOf: importedTiers)
                next.pledges.append(contentsOf: importedPledges)
                next.goals.append(contentsOf: importedGoals)
            }
            next.goals.sort { $0.threshold < $1.threshold }
        }
    }

    public func publicCredits() -> String {
        var seen = Set<String>()
        var lines: [String] = []
        var includedAnonymous = false
        for pledge in pledges where pledge.status == .received {
            if pledge.anonymous {
                if !includedAnonymous {
                    includedAnonymous = true
                    lines.append("Anonymous supporter")
                }
            } else if seen.insert(pledge.supporter.lowercased()).inserted {
                lines.append(pledge.supporter)
            }
        }
        return lines.joined(separator: "\n")
    }

    public func csvData() -> Data {
        var rows = ["supporter,currency,amount,reward,status,anonymous,delivered"]
        for pledge in pledges {
            rows.append([
                pledge.supporter, currency, PodcastCrowdfundingMoney.format(pledge.amount),
                tier(pledge.tierID)?.title ?? "", pledge.status.rawValue,
                pledge.anonymous ? "yes" : "no", pledge.delivered ? "yes" : "no"
            ].map { ListenerCSV.field($0) }.joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}

extension PodcastCrowdfundingProject {
    public var position: TimeInterval { timeline.position }

    mutating func change(_ body: (inout PodcastCrowdfundingProject) throws -> Void) throws {
        var next = self
        let previous = playbackSegments
        try body(&next)
        try next.validate()
        let segments = next.playbackSegments
        if previous != segments {
            if segments.isEmpty {
                next.timeline = ListenerTimelinePlayback()
            } else if previous.isEmpty || next.timeline.finished || next.timeline.position == previous.first?.start {
                next.timeline.restart(segments, audio: next.audio)
            } else {
                next.timeline.reconcile(segments, audio: next.audio)
            }
        }
        try next.validate()
        self = next
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio, emptyMessage: "No bonus segments are unlocked yet")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the available segments")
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
}
