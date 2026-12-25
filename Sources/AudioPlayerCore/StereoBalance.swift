import Foundation

public enum StereoBalance {
    public static let minimum: Float = -1
    public static let maximum: Float = 1
    public static let center: Float = 0
    public static let step: Float = 0.1
    public static let centeringTolerance: Float = 0.005

    public static func clamped(_ value: Float) -> Float {
        guard value.isFinite else { return center }
        return min(max(value, minimum), maximum)
    }

    public static func isCentered(_ value: Float) -> Bool {
        abs(clamped(value)) < centeringTolerance
    }

    public static func percent(_ value: Float) -> Int {
        Int((abs(clamped(value)) * 100).rounded())
    }

    public static func label(_ value: Float) -> String {
        let balance = clamped(value)
        if isCentered(balance) { return "Center" }
        return balance < 0 ? "Left \(percent(balance))%" : "Right \(percent(balance))%"
    }
}

public enum StereoBalancePreset: Int, CaseIterable, Sendable, Equatable {
    case leftOnly = -100
    case left = -50
    case center = 0
    case right = 50
    case rightOnly = 100

    public var value: Float { Float(rawValue) / 100 }

    public var title: String {
        switch self {
        case .leftOnly: return "Left Only"
        case .left: return "Left"
        case .center: return "Center"
        case .right: return "Right"
        case .rightOnly: return "Right Only"
        }
    }

    public func matches(_ balance: Float) -> Bool {
        abs(StereoBalance.clamped(balance) - value) < StereoBalance.centeringTolerance
    }
}
