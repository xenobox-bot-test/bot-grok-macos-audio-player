import AVFoundation
import Foundation

@MainActor
public final class AVFoundationAudioEngine: NSObject, AudioEngine, AVAudioPlayerDelegate, ChapterAudioProcessingEngine {
    public static let supportedExtensions: Set<String> = ["wav", "mp3", "m4a", "aac", "aif", "aiff", "caf", "flac"]

    private(set) var player: AVAudioPlayer?
    private var processed: ChapterProcessedAudioPlayback?
    private var loadedURL: URL?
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

    public var isPlaying: Bool {
        if let processed { return processed.isPlaying }
        return player?.isPlaying ?? false
    }

    public var duration: TimeInterval { player?.duration ?? 0 }

    public var currentTime: TimeInterval {
        get {
            if let processed { return processed.currentTime }
            return player?.currentTime ?? 0
        }
        set {
            guard let player else { return }
            let value = PlaybackTime.clamped(newValue, duration: player.duration)
            if let processed {
                processed.currentTime = value
            } else {
                player.currentTime = value
            }
        }
    }

    public var rate: Float {
        get {
            if let processed { return processed.rate }
            return player?.rate ?? selectedRate.value
        }
        set {
            selectedRate = PlaybackRate(newValue)
            player?.rate = selectedRate.value
            processed?.rate = selectedRate.value
        }
    }

    public var volume: Float {
        get {
            if let processed { return processed.volume }
            return player?.volume ?? selectedVolume
        }
        set {
            selectedVolume = PlaybackVolume.clamped(newValue)
            player?.volume = selectedVolume
            processed?.volume = selectedVolume
        }
    }

    public var pan: Float {
        get { player?.pan ?? selectedPan }
        set {
            selectedPan = StereoBalance.clamped(newValue)
            player?.pan = selectedPan
            processed?.pan = selectedPan
        }
    }

    public var outputDeviceUID: String? {
        get { selectedOutputDeviceUID }
        set {
            let changed = selectedOutputDeviceUID != newValue
            selectedOutputDeviceUID = newValue
            player?.currentDevice = newValue
            if changed, let processed {
                do {
                    try processed.setDevice(newValue)
                } catch {
                    restoreOriginalPlayback()
                }
            }
        }
    }

    func setChapterAudioProcessing(_ processing: ChapterAudioProcessing?, level: ChapterAudioLevel?) throws {
        guard let processing, !processing.isNeutral else {
            restoreOriginalPlayback()
            return
        }
        guard let player, let loadedURL else {
            throw AudioEngineError.nothingLoaded
        }
        if let processed {
            processed.update(processing, level: level)
            return
        }
        let position = player.currentTime
        let wasPlaying = player.isPlaying
        let outputVolume = player.volume
        let replacement = try ChapterProcessedAudioPlayback(
            url: loadedURL,
            processing: processing,
            level: level,
            rate: selectedRate.value,
            volume: outputVolume,
            pan: selectedPan,
            deviceUID: selectedOutputDeviceUID
        )
        replacement.currentTime = position
        replacement.onFinish = { [weak self, weak replacement] in
            guard let self, let replacement, self.processed === replacement else { return }
            self.didFinishPlaying = true
            self.onFinish?()
        }
        player.pause()
        if wasPlaying && !replacement.play() {
            replacement.close()
            player.currentTime = position
            _ = player.play()
            throw ChapterPlaylistError.invalid("Could not start processed audio playback")
        }
        processed = replacement
    }

    private func restoreOriginalPlayback() {
        guard let processed else { return }
        let position = processed.currentTime
        let wasPlaying = processed.isPlaying
        self.processed = nil
        processed.close()
        guard let player else { return }
        player.currentTime = PlaybackTime.clamped(position, duration: player.duration)
        player.rate = selectedRate.value
        if wasPlaying {
            _ = player.play()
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
        processed?.close()
        processed = nil
        player?.stop()
        player = loaded
        loadedURL = url
        didFinishPlaying = false
    }

    @discardableResult
    public func play() -> Bool {
        guard let player else { return false }
        didFinishPlaying = false
        if let processed {
            processed.rate = selectedRate.value
            return processed.play()
        }
        player.rate = selectedRate.value
        return player.play()
    }

    public func setOutputVolume(_ volume: Float) {
        let value = PlaybackVolume.clamped(volume)
        player?.volume = value
        processed?.volume = value
    }

    public func pause() {
        if let processed {
            processed.pause()
        } else {
            player?.pause()
        }
    }

    public func stop() {
        guard let player else { return }
        if let processed {
            processed.stop()
        } else {
            player.stop()
            player.currentTime = 0
        }
    }

    public func unload() {
        processed?.close()
        processed = nil
        player?.stop()
        player = nil
        loadedURL = nil
        didFinishPlaying = false
    }

    public nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            guard self.player === player, self.processed == nil else { return }
            self.didFinishPlaying = true
            self.onFinish?()
        }
    }
}
