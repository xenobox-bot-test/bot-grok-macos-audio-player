import AVFoundation
import Foundation

@MainActor
public final class AVFoundationAudioEngine: NSObject, AudioEngine, AVAudioPlayerDelegate {
    public static let supportedExtensions: Set<String> = ["wav", "mp3", "m4a", "aac", "aif", "aiff", "caf", "flac"]

    private var player: AVAudioPlayer?
    private var selectedRate = PlaybackRate.normal
    private var selectedVolume = PlaybackVolume.default
    private var selectedPan = StereoBalance.center
    private var selectedOutputDeviceUID: String?
    public private(set) var didFinishPlaying = false
    public var onFinish: (@MainActor () -> Void)?

    public override init() {
        super.init()
    }

    public var isLoaded: Bool { player != nil }

    public var isPlaying: Bool { player?.isPlaying ?? false }

    public var duration: TimeInterval { player?.duration ?? 0 }

    public var currentTime: TimeInterval {
        get { player?.currentTime ?? 0 }
        set {
            guard let player else { return }
            player.currentTime = PlaybackTime.clamped(newValue, duration: player.duration)
        }
    }

    public var rate: Float {
        get { player?.rate ?? selectedRate.value }
        set {
            selectedRate = PlaybackRate(newValue)
            player?.rate = selectedRate.value
        }
    }

    public var volume: Float {
        get { player?.volume ?? selectedVolume }
        set {
            selectedVolume = PlaybackVolume.clamped(newValue)
            player?.volume = selectedVolume
        }
    }

    public var pan: Float {
        get { player?.pan ?? selectedPan }
        set {
            selectedPan = StereoBalance.clamped(newValue)
            player?.pan = selectedPan
        }
    }

    public var outputDeviceUID: String? {
        get { selectedOutputDeviceUID }
        set {
            selectedOutputDeviceUID = newValue
            player?.currentDevice = newValue
        }
    }

    public func load(url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw AudioEngineError.fileNotFound
        }
        guard AVFoundationAudioEngine.supportedExtensions.contains(url.pathExtension.lowercased()) else {
            throw AudioEngineError.unsupportedFormat
        }
        let loaded: AVAudioPlayer
        do {
            loaded = try AVAudioPlayer(contentsOf: url)
        } catch {
            throw AudioEngineError.cannotDecode
        }
        loaded.enableRate = true
        guard loaded.duration > 0, loaded.duration.isFinite else {
            throw AudioEngineError.cannotDecode
        }
        loaded.prepareToPlay()
        loaded.delegate = self
        loaded.rate = selectedRate.value
        loaded.volume = selectedVolume
        loaded.pan = selectedPan
        loaded.currentDevice = selectedOutputDeviceUID
        player?.stop()
        player = loaded
        didFinishPlaying = false
    }

    @discardableResult
    public func play() -> Bool {
        guard let player else { return false }
        didFinishPlaying = false
        player.rate = selectedRate.value
        return player.play()
    }

    public func setOutputVolume(_ volume: Float) {
        player?.volume = PlaybackVolume.clamped(volume)
    }

    public func pause() {
        player?.pause()
    }

    public func stop() {
        guard let player else { return }
        player.stop()
        player.currentTime = 0
    }

    public func unload() {
        player?.stop()
        player = nil
        didFinishPlaying = false
    }

    public nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.didFinishPlaying = true
            self.onFinish?()
        }
    }
}
