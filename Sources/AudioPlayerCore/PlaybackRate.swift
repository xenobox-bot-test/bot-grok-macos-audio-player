import Foundation

public struct PlaybackRate: Equatable, Hashable, Sendable, Comparable {
    public static let minimum: Float = 0.5
    public static let maximum: Float = 2.0
    public static let normal = PlaybackRate(1.0)

    public let value: Float

    public init(_ rawValue: Float) {
        if rawValue.isNaN {
            value = 1.0
        } else {
            value = min(max(rawValue, PlaybackRate.minimum), PlaybackRate.maximum)
        }
    }

    public var isClamped: Bool {
        value == PlaybackRate.minimum || value == PlaybackRate.maximum
    }

    public static func < (lhs: PlaybackRate, rhs: PlaybackRate) -> Bool {
        lhs.value < rhs.value
    }
}
