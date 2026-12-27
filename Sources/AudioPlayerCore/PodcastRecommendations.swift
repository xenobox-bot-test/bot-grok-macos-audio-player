import Foundation

public enum PodcastRecommendationError: Error, Equatable, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        }
    }
}

public struct PodcastRecommendationContact: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var name: String
    public var interests: [String]
    public var notes: String

    public init(id: UUID = UUID(), name: String = "", interests: [String] = [], notes: String = "") {
        self.id = id
        self.name = name
        self.interests = interests
        self.notes = notes
    }

    public func validate() throws {
        guard !PodcastGlossaryText.clean(name).isEmpty, name.count <= 120 else {
            throw PodcastRecommendationError.invalid("Enter a person's name of up to 120 characters")
        }
        guard interests.count <= 30, interests.allSatisfy({ !PodcastGlossaryText.clean($0).isEmpty && $0.count <= 100 }),
              notes.count <= 3_000 else {
            throw PodcastRecommendationError.invalid("Enter up to 30 interests and keep notes under 3,000 characters")
        }
    }
}

public enum PodcastRecommendationDirection: String, Codable, CaseIterable, Sendable, Identifiable {
    case outgoing
    case incoming

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .outgoing: return "Recommended by Me"
        case .incoming: return "Recommended to Me"
        }
    }
}

public enum PodcastRecommendationStatus: String, Codable, CaseIterable, Sendable, Identifiable {
    case planned
    case exchanged
    case discussed
    case declined

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .planned: return "Planned"
        case .exchanged: return "Exchanged"
        case .discussed: return "Discussed"
        case .declined: return "Declined"
        }
    }
}

public struct PodcastRecommendation: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var contactID: UUID
    public var source: PodcastGlossarySource
    public var direction: PodcastRecommendationDirection
    public var message: String
    public var status: PodcastRecommendationStatus
    public var followUp: Date?
    public var rating: Int?
    public var feedback: String
    public let createdAt: Date
    public var exchangedAt: Date?
    public var discussedAt: Date?

    public init(
        id: UUID = UUID(),
        contactID: UUID,
        source: PodcastGlossarySource,
        direction: PodcastRecommendationDirection = .outgoing,
        message: String = "",
        status: PodcastRecommendationStatus = .planned,
        followUp: Date? = nil,
        rating: Int? = nil,
        feedback: String = "",
        createdAt: Date = Date(),
        exchangedAt: Date? = nil,
        discussedAt: Date? = nil
    ) {
        self.id = id
        self.contactID = contactID
        self.source = source
        self.direction = direction
        self.message = message
        self.status = status
        self.followUp = followUp
        self.rating = rating
        self.feedback = feedback
        self.createdAt = createdAt
        self.exchangedAt = exchangedAt
        self.discussedAt = discussedAt
    }

    public func isDue(at now: Date) -> Bool {
        guard status == .planned || status == .exchanged, let followUp else { return false }
        return followUp <= now
    }

    public func validate() throws {
        try source.validate()
        guard !PodcastGlossaryText.clean(message).isEmpty, message.count <= 3_000 else {
            throw PodcastRecommendationError.invalid("Write why you are recommending this episode, using up to 3,000 characters")
        }
        guard feedback.count <= 5_000 else {
            throw PodcastRecommendationError.invalid("Feedback can contain up to 5,000 characters")
        }
        if let rating, !(1...5).contains(rating) {
            throw PodcastRecommendationError.invalid("Choose a rating from 1 to 5")
        }
        for date in [createdAt, followUp, exchangedAt, discussedAt].compactMap({ $0 }) {
            guard date.timeIntervalSinceReferenceDate.isFinite else {
                throw PodcastRecommendationError.invalid("The recommendation contains an invalid date")
            }
        }
        switch status {
        case .planned:
            guard exchangedAt == nil, discussedAt == nil else {
                throw PodcastRecommendationError.invalid("A planned recommendation cannot have exchange dates")
            }
        case .exchanged:
            guard exchangedAt != nil, discussedAt == nil else {
                throw PodcastRecommendationError.invalid("An exchanged recommendation needs an exchange date")
            }
        case .discussed:
            guard exchangedAt != nil, discussedAt != nil else {
                throw PodcastRecommendationError.invalid("A discussed recommendation needs exchange and discussion dates")
            }
        case .declined:
            break
        }
        if status == .planned || status == .exchanged {
            guard rating == nil else {
                throw PodcastRecommendationError.invalid("Record a rating when saving feedback")
            }
        }
    }
}

public enum PodcastRecommendationFilter: String, CaseIterable, Sendable, Identifiable {
    case all
    case planned
    case exchanged
    case due
    case discussed
    case declined

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .all: return "All"
        case .planned: return "Planned"
        case .exchanged: return "Awaiting Feedback"
        case .due: return "Follow-up Due"
        case .discussed: return "Discussed"
        case .declined: return "Declined"
        }
    }
}

public struct PodcastRecommendationSuggestion: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let matchedInterests: [String]

    public init(id: UUID, title: String, matchedInterests: [String]) {
        self.id = id
        self.title = title
        self.matchedInterests = matchedInterests
    }
}

public struct PodcastRecommendationState: StudyPersistedState {
    public var version: Int
    public var contacts: [PodcastRecommendationContact]
    public var recommendations: [PodcastRecommendation]

    public init() {
        version = 1
        contacts = []
        recommendations = []
    }

    public func validate() throws {
        guard version == 1 else {
            throw PodcastRecommendationError.invalid("This recommendations file version is not supported")
        }
        guard contacts.count <= 1_000, recommendations.count <= 10_000,
              Set(contacts.map(\.id)).count == contacts.count,
              Set(recommendations.map(\.id)).count == recommendations.count else {
            throw PodcastRecommendationError.invalid("The recommendations contain duplicates or too many items")
        }
        var names: Set<String> = []
        for contact in contacts {
            try contact.validate()
            guard names.insert(PodcastGlossaryText.key(contact.name)).inserted else {
                throw PodcastRecommendationError.invalid("A person with this name already exists")
            }
        }
        let ids = Set(contacts.map(\.id))
        var pairs: Set<String> = []
        for recommendation in recommendations {
            try recommendation.validate()
            guard ids.contains(recommendation.contactID) else {
                throw PodcastRecommendationError.invalid("The person for this recommendation no longer exists")
            }
            let pair = recommendation.contactID.uuidString + "|" + recommendation.source.trackID.uuidString + "|" + recommendation.direction.rawValue
            guard pairs.insert(pair).inserted else {
                throw PodcastRecommendationError.invalid("This episode has already been recorded for this person in the same direction")
            }
        }
    }

    public func contact(_ id: UUID) -> PodcastRecommendationContact? {
        contacts.first { $0.id == id }
    }

    public mutating func saveContact(_ contact: PodcastRecommendationContact) throws {
        var value = contact
        value.name = PodcastGlossaryText.clean(value.name)
        value.interests = PodcastGlossaryText.unique(value.interests)
        value.notes = PodcastGlossaryText.clean(value.notes)
        var next = self
        if let index = next.contacts.firstIndex(where: { $0.id == value.id }) {
            next.contacts[index] = value
        } else {
            next.contacts.append(value)
        }
        try next.validate()
        self = next
    }

    public mutating func removeContact(_ id: UUID) throws {
        guard contacts.contains(where: { $0.id == id }) else {
            throw PodcastRecommendationError.invalid("This person no longer exists")
        }
        contacts.removeAll { $0.id == id }
        recommendations.removeAll { $0.contactID == id }
    }

    public mutating func save(_ recommendation: PodcastRecommendation) throws {
        var value = recommendation
        value.message = PodcastGlossaryText.clean(value.message)
        value.feedback = PodcastGlossaryText.clean(value.feedback)
        var next = self
        if let index = next.recommendations.firstIndex(where: { $0.id == value.id }) {
            next.recommendations[index] = value
        } else {
            next.recommendations.append(value)
        }
        try next.validate()
        self = next
    }

    public mutating func remove(_ id: UUID) throws {
        guard let index = recommendations.firstIndex(where: { $0.id == id }) else {
            throw PodcastRecommendationError.invalid("This recommendation no longer exists")
        }
        recommendations.remove(at: index)
    }

    private func index(of id: UUID) throws -> Int {
        guard let index = recommendations.firstIndex(where: { $0.id == id }) else {
            throw PodcastRecommendationError.invalid("This recommendation no longer exists")
        }
        return index
    }

    public mutating func markExchanged(_ id: UUID, now: Date, followUpDays: Int) throws {
        let index = try index(of: id)
        guard recommendations[index].status == .planned else {
            throw PodcastRecommendationError.invalid("Only a planned recommendation can be marked as exchanged")
        }
        guard (0...365).contains(followUpDays) else {
            throw PodcastRecommendationError.invalid("Choose a follow-up between 0 and 365 days")
        }
        var value = recommendations[index]
        value.status = .exchanged
        value.exchangedAt = now
        if value.followUp == nil {
            value.followUp = followUpDays == 0 ? nil : now.addingTimeInterval(Double(followUpDays) * 86_400)
        }
        try save(value)
    }

    public mutating func recordFeedback(_ id: UUID, rating: Int, feedback: String, now: Date) throws {
        let index = try index(of: id)
        guard recommendations[index].status == .exchanged || recommendations[index].status == .discussed else {
            throw PodcastRecommendationError.invalid("Mark the recommendation as exchanged before recording feedback")
        }
        var value = recommendations[index]
        value.status = .discussed
        value.rating = rating
        value.feedback = feedback
        value.followUp = nil
        value.discussedAt = value.discussedAt ?? now
        try save(value)
    }

    public mutating func snooze(_ id: UUID, days: Int, now: Date) throws {
        let index = try index(of: id)
        guard recommendations[index].status == .planned || recommendations[index].status == .exchanged else {
            throw PodcastRecommendationError.invalid("Only active recommendations can be snoozed")
        }
        guard (1...365).contains(days) else {
            throw PodcastRecommendationError.invalid("Choose between 1 and 365 days")
        }
        var value = recommendations[index]
        value.followUp = max(now, value.followUp ?? now).addingTimeInterval(Double(days) * 86_400)
        try save(value)
    }

    public mutating func decline(_ id: UUID, reason: String) throws {
        let index = try index(of: id)
        guard recommendations[index].status == .planned || recommendations[index].status == .exchanged else {
            throw PodcastRecommendationError.invalid("Only active recommendations can be declined")
        }
        var value = recommendations[index]
        value.status = .declined
        value.followUp = nil
        value.feedback = reason
        try save(value)
    }

    public mutating func reopen(_ id: UUID) throws {
        let index = try index(of: id)
        guard recommendations[index].status != .planned else {
            throw PodcastRecommendationError.invalid("This recommendation is already planned")
        }
        var value = recommendations[index]
        value.status = .planned
        value.exchangedAt = nil
        value.discussedAt = nil
        value.followUp = nil
        value.rating = nil
        value.feedback = ""
        try save(value)
    }

    public func filtered(query: String, contactID: UUID?, direction: PodcastRecommendationDirection?, filter: PodcastRecommendationFilter, now: Date) -> [PodcastRecommendation] {
        let words = PodcastGlossaryText.key(query).split(whereSeparator: { $0.isWhitespace }).map(String.init)
        return recommendations.filter { item in
            if let contactID, item.contactID != contactID { return false }
            if let direction, item.direction != direction { return false }
            switch filter {
            case .all: break
            case .planned: if item.status != .planned { return false }
            case .exchanged: if item.status != .exchanged { return false }
            case .due: if !item.isDue(at: now) { return false }
            case .discussed: if item.status != .discussed { return false }
            case .declined: if item.status != .declined { return false }
            }
            let text = PodcastGlossaryText.key([
                contact(item.contactID)?.name ?? "", item.source.episodeTitle,
                item.source.show, item.message, item.feedback
            ].joined(separator: "\n"))
            return words.allSatisfy { text.contains($0) }
        }.sorted { left, right in
            let leftDue = left.isDue(at: now)
            let rightDue = right.isDue(at: now)
            if leftDue != rightDue { return leftDue }
            if left.createdAt != right.createdAt { return left.createdAt > right.createdAt }
            return left.id.uuidString < right.id.uuidString
        }
    }

    public func suggestions(for contactID: UUID, tracks: [AudioTrack], limit: Int = 10) -> [PodcastRecommendationSuggestion] {
        guard let contact = contact(contactID), limit > 0 else { return [] }
        let used = Set(recommendations.filter { $0.contactID == contactID }.map { $0.source.trackID })
        var seen: Set<UUID> = []
        var result: [PodcastRecommendationSuggestion] = []
        for track in tracks where !used.contains(track.id) && seen.insert(track.id).inserted {
            let text = PodcastGlossaryText.key([track.title, track.album ?? "", track.artist ?? ""].joined(separator: " "))
            let matches = contact.interests.filter { interest in
                let key = PodcastGlossaryText.key(interest)
                return !key.isEmpty && text.contains(key)
            }
            if !matches.isEmpty {
                result.append(PodcastRecommendationSuggestion(id: track.id, title: track.title, matchedInterests: matches))
            }
        }
        result.sort {
            if $0.matchedInterests.count != $1.matchedInterests.count {
                return $0.matchedInterests.count > $1.matchedInterests.count
            }
            let order = $0.title.localizedCaseInsensitiveCompare($1.title)
            if order != .orderedSame { return order == .orderedAscending }
            return $0.id.uuidString < $1.id.uuidString
        }
        return Array(result.prefix(limit))
    }

    public func message(for recommendation: PodcastRecommendation) -> String {
        let name = contact(recommendation.contactID)?.name ?? "there"
        var lines: [String] = []
        if recommendation.direction == .outgoing {
            lines.append("Hi " + name + ",")
            lines.append("")
            lines.append("I recommend " + recommendation.source.episodeTitle + " from " + recommendation.source.show + ".")
        } else {
            lines.append(name + " recommended " + recommendation.source.episodeTitle + " from " + recommendation.source.show + ".")
        }
        if recommendation.source.timestamp > 0 {
            lines.append("Start at " + PodcastGlossaryText.timestamp(recommendation.source.timestamp) + ".")
        }
        lines.append("")
        lines.append(recommendation.message)
        return lines.joined(separator: "\n")
    }

    public func report(_ items: [PodcastRecommendation]) -> String {
        var lines = ["# Podcast Recommendations", ""]
        for item in items {
            lines.append("## " + PodcastGlossaryText.markdown(item.source.episodeTitle.components(separatedBy: .newlines).joined(separator: " ")))
            lines.append("")
            lines.append("- Person: " + PodcastGlossaryText.markdown(contact(item.contactID)?.name ?? "Unknown"))
            lines.append("- Direction: " + item.direction.title)
            lines.append("- Status: " + item.status.title)
            lines.append("- Start: " + PodcastGlossaryText.timestamp(item.source.timestamp))
            if let rating = item.rating {
                lines.append("- Rating: \(rating)/5")
            }
            lines.append("")
            lines.append(PodcastGlossaryText.markdown(item.message))
            if !item.feedback.isEmpty {
                lines.append("")
                lines.append("Feedback: " + PodcastGlossaryText.markdown(item.feedback))
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}
