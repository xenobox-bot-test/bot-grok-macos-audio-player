import Foundation

public enum ListeningStatus: String, Codable, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case unplayed
    case inProgress
    case played

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .unplayed: return "Unplayed"
        case .inProgress: return "In Progress"
        case .played: return "Played"
        }
    }

    public var badgeSystemImage: String {
        switch self {
        case .unplayed: return "circle.fill"
        case .inProgress: return "circle.lefthalf.filled"
        case .played: return "checkmark.circle"
        }
    }
}

public struct ListeningStatusRecord: Codable, Equatable, Sendable, Identifiable {
    public var trackID: UUID
    public var status: ListeningStatus

    public var id: UUID { trackID }

    public init(trackID: UUID, status: ListeningStatus) {
        self.trackID = trackID
        self.status = status
    }

    private enum CodingKeys: String, CodingKey {
        case trackID
        case status
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        trackID = try container.decode(UUID.self, forKey: .trackID)
        let raw = try container.decodeIfPresent(String.self, forKey: .status) ?? ListeningStatus.unplayed.rawValue
        status = ListeningStatus(rawValue: raw) ?? .unplayed
    }
}

public enum ListeningStatusLog {
    public static func normalized(_ records: [ListeningStatusRecord]) -> [ListeningStatusRecord] {
        var latest: [UUID: ListeningStatus] = [:]
        var order: [UUID] = []
        for record in records {
            if latest[record.trackID] == nil {
                order.append(record.trackID)
            }
            latest[record.trackID] = record.status
        }
        return order.compactMap { id in
            guard let status = latest[id], status != .unplayed else { return nil }
            return ListeningStatusRecord(trackID: id, status: status)
        }
    }

    public static func status(of trackID: UUID, in records: [ListeningStatusRecord]) -> ListeningStatus {
        records.last { $0.trackID == trackID }?.status ?? .unplayed
    }

    public static func setting(_ status: ListeningStatus, for trackID: UUID, in records: [ListeningStatusRecord]) -> [ListeningStatusRecord] {
        var updated = normalized(records)
        updated.removeAll { $0.trackID == trackID }
        if status != .unplayed {
            updated.append(ListeningStatusRecord(trackID: trackID, status: status))
        }
        return updated
    }

    public static func markingStarted(_ trackID: UUID, in records: [ListeningStatusRecord]) -> [ListeningStatusRecord] {
        guard status(of: trackID, in: records) == .unplayed else { return normalized(records) }
        return setting(.inProgress, for: trackID, in: records)
    }

    public static func keeping(trackIDs present: Set<UUID>, in records: [ListeningStatusRecord]) -> [ListeningStatusRecord] {
        normalized(records).filter { present.contains($0.trackID) }
    }
}

public enum ListeningStatusFilter: String, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case all
    case unplayed
    case inProgress
    case played

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All"
        case .unplayed: return "Unplayed"
        case .inProgress: return "In Progress"
        case .played: return "Played"
        }
    }

    public func includes(_ status: ListeningStatus) -> Bool {
        switch self {
        case .all: return true
        case .unplayed: return status == .unplayed
        case .inProgress: return status == .inProgress
        case .played: return status == .played
        }
    }
}

public enum ListeningStatusFormatting {
    public static func remainingText(_ remaining: TimeInterval) -> String? {
        guard remaining.isFinite, remaining >= 1 else { return nil }
        let total = Int(remaining.rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        if hours > 0 {
            return minutes > 0 ? "\(hours) hr \(minutes) min left" : "\(hours) hr left"
        }
        if minutes > 0 {
            return "\(minutes) min left"
        }
        return "\(total) sec left"
    }

    public static func badgeText(for status: ListeningStatus, remaining: TimeInterval?) -> String? {
        switch status {
        case .unplayed:
            return nil
        case .played:
            return "Played"
        case .inProgress:
            guard let remaining, let text = remainingText(remaining) else { return "In Progress" }
            return text
        }
    }
}
