import AVFoundation
import AudioToolbox
import CoreAudio
import Foundation

@MainActor
protocol ChapterAudioProcessingEngine: AnyObject {
    func setChapterAudioProcessing(_ processing: ChapterAudioProcessing?, level: ChapterAudioLevel?) throws
}

@MainActor
final class ChapterProcessedAudioPlayback {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let equalizer = AVAudioUnitEQ(numberOfBands: 5)
    private let timePitch = AVAudioUnitTimePitch()
    private let file: AVAudioFile
    private var startFrame: AVAudioFramePosition = 0
    private var generation = 0
    private var playing = false
    private var finished = false
    private var closed = false
    private var startedSegment = false
    var onFinish: (() -> Void)?

    init(url: URL, processing: ChapterAudioProcessing, level: ChapterAudioLevel?, rate: Float, volume: Float, pan: Float, deviceUID: String?) throws {
        file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        guard file.length > 0, format.sampleRate > 0, format.channelCount > 0 else {
            throw AudioEngineError.cannotDecode
        }
        engine.attach(node)
        engine.attach(equalizer)
        engine.attach(timePitch)
        engine.connect(node, to: equalizer, format: format)
        engine.connect(equalizer, to: timePitch, format: format)
        engine.connect(timePitch, to: engine.mainMixerNode, format: format)
        let frequencies: [Float] = [60, 230, 910, 3600, 14000]
        for (index, band) in equalizer.bands.enumerated() {
            band.filterType = .parametric
            band.frequency = min(frequencies[index], Float(file.processingFormat.sampleRate * 0.45))
            band.bandwidth = 1.5
            band.bypass = false
        }
        update(processing, level: level)
        timePitch.rate = rate
        engine.mainMixerNode.outputVolume = volume
        node.pan = pan
        if let deviceUID {
            try setDevice(deviceUID)
        }
        engine.prepare()
        try engine.start()
        schedule()
    }

    var duration: TimeInterval {
        Double(file.length) / file.processingFormat.sampleRate
    }

    var isPlaying: Bool { playing && !finished }

    var currentTime: TimeInterval {
        get {
            if finished { return duration }
            var frame = Double(startFrame)
            if startedSegment, let renderTime = node.lastRenderTime,
               let playerTime = node.playerTime(forNodeTime: renderTime),
               playerTime.sampleRate > 0 {
                frame += max(0, Double(playerTime.sampleTime)) * file.processingFormat.sampleRate / playerTime.sampleRate
            }
            return min(duration, max(0, frame / file.processingFormat.sampleRate))
        }
        set {
            guard !closed else { return }
            let value = PlaybackTime.clamped(newValue, duration: duration)
            startFrame = min(file.length, AVAudioFramePosition(value * file.processingFormat.sampleRate))
            finished = false
            schedule()
            if playing && !finished {
                node.play()
                startedSegment = true
            }
        }
    }

    var rate: Float {
        get { timePitch.rate }
        set { timePitch.rate = newValue }
    }

    var volume: Float {
        get { engine.mainMixerNode.outputVolume }
        set { engine.mainMixerNode.outputVolume = newValue }
    }

    var pan: Float {
        get { node.pan }
        set { node.pan = newValue }
    }

    func update(_ processing: ChapterAudioProcessing, level: ChapterAudioLevel?) {
        let gains = processing.bands
        for (index, band) in equalizer.bands.enumerated() where gains.indices.contains(index) {
            band.gain = Float(gains[index])
        }
        equalizer.globalGain = Float(processing.outputGain(rms: level?.rms ?? 0, peak: level?.peak ?? 0))
    }

    func setDevice(_ uid: String?) throws {
        let lister = CoreAudioOutputDeviceLister()
        var device: AudioDeviceID
        if let uid {
            guard let found = lister.outputDevices().first(where: { $0.uid == uid }) else {
                throw ChapterPlaylistError.invalid("The selected audio output device is not connected")
            }
            device = found.id
        } else {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            var value = AudioDeviceID(0)
            var size = UInt32(MemoryLayout<AudioDeviceID>.size)
            let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &value)
            guard status == noErr else {
                throw ChapterPlaylistError.invalid("Could not find the default audio output device")
            }
            device = value
        }
        guard let unit = engine.outputNode.audioUnit else {
            throw ChapterPlaylistError.invalid("Could not configure the audio output device")
        }
        let wasPlaying = playing
        let position = currentTime
        let hadStarted = engine.isRunning
        if hadStarted {
            pause()
            engine.stop()
        }
        let status = AudioUnitSetProperty(
            unit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &device,
            UInt32(MemoryLayout<AudioDeviceID>.size)
        )
        if hadStarted {
            try engine.start()
            if !finished {
                startFrame = min(file.length, AVAudioFramePosition(position * file.processingFormat.sampleRate))
                schedule()
            }
            if wasPlaying { _ = play() }
        }
        guard status == noErr else {
            throw ChapterPlaylistError.invalid("Could not switch the processed audio to the selected output device")
        }
    }

    @discardableResult
    func play() -> Bool {
        guard !closed else { return false }
        if finished || startFrame >= file.length {
            startFrame = 0
            finished = false
            schedule()
        }
        do {
            if !engine.isRunning {
                try engine.start()
            }
        } catch {
            playing = false
            return false
        }
        node.play()
        startedSegment = true
        playing = true
        return true
    }

    func pause() {
        guard playing else { return }
        node.pause()
        playing = false
    }

    func stop() {
        guard !closed else { return }
        playing = false
        finished = false
        startFrame = 0
        schedule()
    }

    func close() {
        guard !closed else { return }
        closed = true
        generation += 1
        playing = false
        node.stop()
        engine.stop()
        onFinish = nil
    }

    private func schedule() {
        generation += 1
        node.stop()
        startedSegment = false
        let token = generation
        guard startFrame < file.length else {
            finished = true
            playing = false
            return
        }
        var cursor = startFrame
        let chunk = AVAudioFramePosition(UInt32.max)
        while cursor < file.length {
            let count = min(chunk, file.length - cursor)
            let last = cursor + count >= file.length
            if last {
                node.scheduleSegment(
                    file,
                    startingFrame: cursor,
                    frameCount: AVAudioFrameCount(count),
                    at: nil,
                    completionCallbackType: .dataPlayedBack
                ) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self, !self.closed, self.generation == token else { return }
                        self.finished = true
                        self.playing = false
                        self.onFinish?()
                    }
                }
            } else {
                node.scheduleSegment(file, startingFrame: cursor, frameCount: AVAudioFrameCount(count), at: nil, completionHandler: nil)
            }
            cursor += count
        }
    }
}
