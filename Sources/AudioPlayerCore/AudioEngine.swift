import Foundation

public enum AudioEngineError: Error, Equatable, Sendable {
    case fileNotFound
    case unsupportedFormat
    case cannotDecode
    case nothingLoaded
}

@MainActor
public protocol AudioEngine: AnyObject {
    var isLoaded: Bool { get }
    var isPlaying: Bool { get }
    var duration: TimeInterval { get }
    var currentTime: TimeInterval { get set }
    var rate: Float { get set }
    var volume: Float { get set }

    func load(url: URL) throws
    @discardableResult func play() -> Bool
    func pause()
    func stop()
    func setOutputVolume(_ volume: Float)
    var pan: Float { get set }
    var outputDeviceUID: String? { get set }
}

public extension AudioEngine {
    func setOutputVolume(_ volume: Float) {
        self.volume = volume
    }

    var volume: Float {
        get { PlaybackVolume.default }
        set {}
    }

    var pan: Float {
        get { StereoBalance.center }
        set {}
    }

    var outputDeviceUID: String? {
        get { nil }
        set {}
    }
}

public enum PlaybackTime {
    public static func clamped(_ time: TimeInterval, duration: TimeInterval) -> TimeInterval {
        guard time.isFinite else { return time > 0 ? max(0, duration) : 0 }
        return min(max(0, time), max(0, duration))
    }
}
