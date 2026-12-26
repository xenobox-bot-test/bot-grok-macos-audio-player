import AVFoundation
import CoreMedia
import Foundation

public enum TrackAudioAvailability: String, Equatable, Sendable {
    case readable
    case missing
    case unreadable

    public var message: String? {
        switch self {
        case .readable: return nil
        case .missing: return "The file is missing from its original location"
        case .unreadable: return "The file could not be read as audio"
        }
    }
}

public struct TrackAudioDetails: Equatable, Sendable {
    public let trackID: UUID
    public let title: String
    public let artist: String
    public let fileName: String
    public let path: String
    public let folderPath: String
    public let formatName: String
    public let sampleRateHertz: Double?
    public let channelCount: Int?
    public let bitsPerChannel: Int?
    public let bitrateBitsPerSecond: Double?
    public let fileSizeBytes: Int64?
    public let duration: TimeInterval
    public let modifiedAt: Date?
    public let availability: TrackAudioAvailability

    public var sampleRateText: String {
        guard let sampleRateHertz, sampleRateHertz > 0 else { return TrackAudioInspector.unknownText }
        return TrackAudioInspector.sampleRateText(sampleRateHertz)
    }

    public var channelLayoutText: String {
        guard let channelCount, channelCount > 0 else { return TrackAudioInspector.unknownText }
        return TrackAudioInspector.channelLayoutText(channelCount)
    }

    public var bitDepthText: String {
        guard let bitsPerChannel, bitsPerChannel > 0 else { return TrackAudioInspector.unknownText }
        return "\(bitsPerChannel)-bit"
    }

    public var bitrateText: String {
        guard let bitrateBitsPerSecond, bitrateBitsPerSecond > 0 else { return TrackAudioInspector.unknownText }
        return TrackAudioInspector.bitrateText(bitrateBitsPerSecond)
    }

    public var fileSizeText: String {
        guard let fileSizeBytes else { return TrackAudioInspector.unknownText }
        return LibraryStorageAnalyzer.formatBytes(fileSizeBytes)
    }

    public var durationText: String {
        guard duration > 0 else { return TrackAudioInspector.unknownText }
        return BookmarkNavigation.clock(duration)
    }

    public var summaryText: String {
        var lines = [
            "Title: \(title)",
            "Artist: \(artist)",
            "Format: \(formatName)",
            "Sample Rate: \(sampleRateText)",
            "Channels: \(channelLayoutText)",
            "Bit Depth: \(bitDepthText)",
            "Bitrate: \(bitrateText)",
            "Duration: \(durationText)",
            "File Size: \(fileSizeText)",
            "Path: \(path)"
        ]
        if let message = availability.message {
            lines.append("Status: \(message)")
        }
        return lines.joined(separator: "\n")
    }
}

public enum TrackAudioInspector {
    public static let unknownText = "Unknown"

    public static func inspect(_ track: AudioTrack, title: String? = nil, fileManager: FileManager = .default) -> TrackAudioDetails {
        let url = track.url
        let displayTitle = title ?? track.title
        var isDirectory: ObjCBool = false
        let exists = url.isFileURL && fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) && !isDirectory.boolValue
        let attributes = exists ? (try? fileManager.attributesOfItem(atPath: url.path)) : nil
        let size = (attributes?[.size] as? NSNumber)?.int64Value
        let modified = attributes?[.modificationDate] as? Date
        let ext = url.pathExtension

        var availability: TrackAudioAvailability = exists ? .readable : .missing
        var formatID: AudioFormatID?
        var sampleRate: Double?
        var channels: Int?
        var bits: Int?
        var duration = track.duration
        var estimatedRate: Double?

        if exists {
            if let file = try? AVAudioFile(forReading: url), file.length > 0 {
                let format = file.fileFormat
                formatID = format.streamDescription.pointee.mFormatID
                sampleRate = format.sampleRate > 0 ? format.sampleRate : nil
                channels = format.channelCount > 0 ? Int(format.channelCount) : nil
                let fileBits = Int(format.streamDescription.pointee.mBitsPerChannel)
                bits = fileBits > 0 ? fileBits : nil
                if let sampleRate {
                    duration = Double(file.length) / sampleRate
                }
            } else {
                availability = .unreadable
            }

            let asset = AVURLAsset(url: url)
            if let audioTrack = asset.tracks(withMediaType: .audio).first {
                if let description = audioTrack.formatDescriptions.first {
                    let formatDescription = description as! CMAudioFormatDescription
                    if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(formatDescription)?.pointee {
                        if asbd.mFormatID != 0 { formatID = asbd.mFormatID }
                        if sampleRate == nil, asbd.mSampleRate > 0 { sampleRate = asbd.mSampleRate }
                        if channels == nil, asbd.mChannelsPerFrame > 0 { channels = Int(asbd.mChannelsPerFrame) }
                        if bits == nil, asbd.mBitsPerChannel > 0 { bits = Int(asbd.mBitsPerChannel) }
                    }
                }
                let rate = Double(audioTrack.estimatedDataRate)
                if rate > 0 { estimatedRate = rate }
                if availability == .unreadable {
                    availability = .readable
                }
            }
        }

        let isLinearPCM = formatID == kAudioFormatLinearPCM
        var bitrate = estimatedRate
        if isLinearPCM, let sampleRate, let channels, let bits {
            bitrate = sampleRate * Double(channels) * Double(bits)
        } else if bitrate == nil, let size, duration > 0, availability == .readable {
            bitrate = Double(size) * 8 / duration
        }

        return TrackAudioDetails(
            trackID: track.id,
            title: displayTitle,
            artist: track.displayArtist,
            fileName: url.lastPathComponent,
            path: url.isFileURL ? url.path : url.absoluteString,
            folderPath: url.deletingLastPathComponent().path,
            formatName: formatName(formatID: formatID, pathExtension: ext),
            sampleRateHertz: sampleRate,
            channelCount: channels,
            bitsPerChannel: bits,
            bitrateBitsPerSecond: bitrate,
            fileSizeBytes: exists ? size : nil,
            duration: duration.isFinite ? max(0, duration) : 0,
            modifiedAt: modified,
            availability: availability
        )
    }

    public static func formatName(formatID: AudioFormatID?, pathExtension: String) -> String {
        let ext = pathExtension.lowercased()
        let container: String?
        switch ext {
        case "wav", "wave": container = "WAV"
        case "aif", "aiff", "aifc": container = "AIFF"
        case "caf": container = "CAF"
        case "mp3": container = "MP3"
        case "m4a", "m4b", "m4r": container = "M4A"
        case "aac": container = "AAC"
        case "flac": container = "FLAC"
        case "ogg", "oga": container = "Ogg"
        case "opus": container = "Opus"
        default: container = ext.isEmpty ? nil : ext.uppercased()
        }
        let codec = formatID.flatMap(codecName)
        switch (container, codec) {
        case let (container?, codec?) where container != codec:
            return "\(container) (\(codec))"
        case let (container?, _):
            return container
        case let (nil, codec?):
            return codec
        default:
            return unknownText
        }
    }

    static func codecName(_ formatID: AudioFormatID) -> String? {
        switch formatID {
        case kAudioFormatLinearPCM: return "Linear PCM"
        case kAudioFormatMPEG4AAC: return "AAC"
        case kAudioFormatMPEG4AAC_HE: return "HE-AAC"
        case kAudioFormatMPEG4AAC_HE_V2: return "HE-AAC v2"
        case kAudioFormatMPEGLayer3: return "MP3"
        case kAudioFormatAppleLossless: return "Apple Lossless"
        case kAudioFormatFLAC: return "FLAC"
        case kAudioFormatOpus: return "Opus"
        case kAudioFormatAppleIMA4: return "IMA4"
        case kAudioFormatAC3: return "AC-3"
        case kAudioFormatEnhancedAC3: return "E-AC-3"
        default: return nil
        }
    }

    public static func sampleRateText(_ hertz: Double) -> String {
        guard hertz >= 1000 else { return "\(Int(hertz.rounded())) Hz" }
        let kilohertz = hertz / 1000
        let rounded = (kilohertz * 100).rounded() / 100
        if rounded == rounded.rounded() {
            return "\(Int(rounded)) kHz"
        }
        var text = String(format: "%.2f", rounded)
        while text.hasSuffix("0") { text.removeLast() }
        return "\(text) kHz"
    }

    public static func channelLayoutText(_ count: Int) -> String {
        switch count {
        case 1: return "Mono"
        case 2: return "Stereo"
        case 6: return "5.1 Surround"
        case 8: return "7.1 Surround"
        default: return "\(count) Channels"
        }
    }

    public static func bitrateText(_ bitsPerSecond: Double) -> String {
        let kbps = bitsPerSecond / 1000
        if kbps >= 1000 {
            return String(format: "%.2f Mbps", kbps / 1000)
        }
        return "\(Int(kbps.rounded())) kbps"
    }
}
