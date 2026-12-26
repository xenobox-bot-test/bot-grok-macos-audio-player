import Foundation

public enum MiniPlayerUpNextEdit: String, CaseIterable, Equatable, Sendable {
    case playNext
    case moveUp
    case moveDown
    case remove

    public var upNextMove: PlaybackController.UpNextMove? {
        switch self {
        case .playNext: return .top
        case .moveUp: return .up
        case .moveDown: return .down
        case .remove: return nil
        }
    }

    public var symbolName: String {
        switch self {
        case .playNext: return "arrow.up.to.line"
        case .moveUp: return "chevron.up"
        case .moveDown: return "chevron.down"
        case .remove: return "minus.circle"
        }
    }

    public var actionTitle: String {
        switch self {
        case .playNext: return "Play Next"
        case .moveUp: return "Move Up in Up Next"
        case .moveDown: return "Move Down in Up Next"
        case .remove: return "Remove from Up Next"
        }
    }

    public func statusText(trackTitle: String) -> String {
        switch self {
        case .playNext: return "\(trackTitle) plays next"
        case .moveUp: return "Moved \(trackTitle) up in Up Next"
        case .moveDown: return "Moved \(trackTitle) down in Up Next"
        case .remove: return "Removed \(trackTitle) from Up Next"
        }
    }
}
