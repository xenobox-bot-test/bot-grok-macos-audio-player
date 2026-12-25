import Foundation
@testable import AudioPlayerCore

@MainActor
final class MockAudioEngine: AudioEngine {
    var loadedURLs: [URL] = []
    var errorsByURL: [URL: AudioEngineError] = [:]
    var playResult = true
    var playCallCount = 0
    var pauseCallCount = 0
    var stopCallCount = 0

    private(set) var isLoaded = false
    private(set) var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1.0
    var volume: Float = 1.0
    var pan: Float = 0
    var durationsByURL: [URL: TimeInterval] = [:]

    func load(url: URL) throws {
        loadedURLs.append(url)
        if let error = errorsByURL[url] {
            isLoaded = false
            isPlaying = false
            throw error
        }
        isLoaded = true
        isPlaying = false
        duration = durationsByURL[url] ?? 100
        currentTime = 0
    }

    func play() -> Bool {
        playCallCount += 1
        guard isLoaded, playResult else { return false }
        isPlaying = true
        return true
    }

    func pause() {
        pauseCallCount += 1
        isPlaying = false
    }

    func stop() {
        stopCallCount += 1
        isPlaying = false
        currentTime = 0
    }
}
