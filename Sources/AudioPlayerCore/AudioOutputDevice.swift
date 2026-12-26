import CoreAudio
import Foundation

public enum AudioOutputTransport: String, Codable, Sendable, CaseIterable {
    case builtIn
    case bluetooth
    case bluetoothLE
    case usb
    case hdmi
    case displayPort
    case airPlay
    case thunderbolt
    case fireWire
    case pci
    case aggregate
    case virtual
    case continuityCapture
    case other

    public init(coreAudioTransportType value: UInt32) {
        switch value {
        case kAudioDeviceTransportTypeBuiltIn: self = .builtIn
        case kAudioDeviceTransportTypeBluetooth: self = .bluetooth
        case kAudioDeviceTransportTypeBluetoothLE: self = .bluetoothLE
        case kAudioDeviceTransportTypeUSB: self = .usb
        case kAudioDeviceTransportTypeHDMI: self = .hdmi
        case kAudioDeviceTransportTypeDisplayPort: self = .displayPort
        case kAudioDeviceTransportTypeAirPlay: self = .airPlay
        case kAudioDeviceTransportTypeThunderbolt: self = .thunderbolt
        case kAudioDeviceTransportTypeFireWire: self = .fireWire
        case kAudioDeviceTransportTypePCI: self = .pci
        case kAudioDeviceTransportTypeAggregate: self = .aggregate
        case kAudioDeviceTransportTypeVirtual: self = .virtual
        default: self = .other
        }
    }

    public var label: String {
        switch self {
        case .builtIn: return "Built-in"
        case .bluetooth: return "Bluetooth"
        case .bluetoothLE: return "Bluetooth LE"
        case .usb: return "USB"
        case .hdmi: return "HDMI"
        case .displayPort: return "DisplayPort"
        case .airPlay: return "AirPlay"
        case .thunderbolt: return "Thunderbolt"
        case .fireWire: return "FireWire"
        case .pci: return "PCI"
        case .aggregate: return "Aggregate"
        case .virtual: return "Virtual"
        case .continuityCapture: return "Continuity"
        case .other: return "Other"
        }
    }

    public var symbolName: String {
        switch self {
        case .builtIn: return "hifispeaker"
        case .bluetooth, .bluetoothLE: return "headphones"
        case .usb: return "cable.connector"
        case .hdmi, .displayPort: return "tv"
        case .airPlay: return "airplayaudio"
        case .aggregate: return "speaker.wave.2.circle"
        case .virtual: return "waveform.circle"
        default: return "speaker.wave.2"
        }
    }
}

public struct AudioOutputDevice: Identifiable, Equatable, Sendable {
    public var id: UInt32
    public var uid: String
    public var name: String
    public var transport: AudioOutputTransport
    public var outputChannelCount: Int
    public var isSystemDefault: Bool

    public init(
        id: UInt32,
        uid: String,
        name: String,
        transport: AudioOutputTransport,
        outputChannelCount: Int,
        isSystemDefault: Bool = false
    ) {
        self.id = id
        self.uid = uid
        self.name = name
        self.transport = transport
        self.outputChannelCount = outputChannelCount
        self.isSystemDefault = isSystemDefault
    }

    public var menuTitle: String {
        let base = "\(name) (\(transport.label))"
        return isSystemDefault ? "\(base), System Default" : base
    }
}

public enum AudioOutputSelection: Equatable, Sendable {
    case systemDefault
    case device(uid: String, name: String)

    public var deviceUID: String? {
        if case .device(let uid, _) = self { return uid }
        return nil
    }

    public var deviceName: String? {
        if case .device(_, let name) = self { return name }
        return nil
    }
}

public struct AudioOutputResolution: Equatable, Sendable {
    public var selection: AudioOutputSelection
    public var activeDevice: AudioOutputDevice?
    public var systemDefaultDevice: AudioOutputDevice?
    public var isFallingBack: Bool
    public var engineDeviceUID: String?

    public init(
        selection: AudioOutputSelection,
        activeDevice: AudioOutputDevice?,
        systemDefaultDevice: AudioOutputDevice?,
        isFallingBack: Bool,
        engineDeviceUID: String?
    ) {
        self.selection = selection
        self.activeDevice = activeDevice
        self.systemDefaultDevice = systemDefaultDevice
        self.isFallingBack = isFallingBack
        self.engineDeviceUID = engineDeviceUID
    }
}

public enum AudioOutputRouter {
    public static func outputDevices(from devices: [AudioOutputDevice]) -> [AudioOutputDevice] {
        var seen: Set<String> = []
        let unique = devices.filter { device in
            guard device.outputChannelCount > 0, !device.uid.isEmpty else { return false }
            return seen.insert(device.uid).inserted
        }
        return unique.sorted { lhs, rhs in
            if lhs.isSystemDefault != rhs.isSystemDefault { return lhs.isSystemDefault }
            let order = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            if order != .orderedSame { return order == .orderedAscending }
            return lhs.uid < rhs.uid
        }
    }

    public static func systemDefaultDevice(in devices: [AudioOutputDevice], defaultUID: String?) -> AudioOutputDevice? {
        if let marked = devices.first(where: { $0.isSystemDefault }) {
            return marked
        }
        if let defaultUID, let match = devices.first(where: { $0.uid == defaultUID }) {
            return match
        }
        return nil
    }

    public static func resolve(
        selection: AudioOutputSelection,
        devices: [AudioOutputDevice],
        defaultUID: String? = nil
    ) -> AudioOutputResolution {
        let outputs = outputDevices(from: devices)
        let fallback = systemDefaultDevice(in: outputs, defaultUID: defaultUID)
        switch selection {
        case .systemDefault:
            return AudioOutputResolution(
                selection: selection,
                activeDevice: fallback,
                systemDefaultDevice: fallback,
                isFallingBack: false,
                engineDeviceUID: nil
            )
        case .device(let uid, _):
            if let match = connectedDevice(forUID: uid, in: outputs) {
                return AudioOutputResolution(
                    selection: selection,
                    activeDevice: match,
                    systemDefaultDevice: fallback,
                    isFallingBack: false,
                    engineDeviceUID: match.uid
                )
            }
            return AudioOutputResolution(
                selection: selection,
                activeDevice: fallback,
                systemDefaultDevice: fallback,
                isFallingBack: true,
                engineDeviceUID: nil
            )
        }
    }

    public static func connectedDevice(forUID uid: String, in outputs: [AudioOutputDevice]) -> AudioOutputDevice? {
        if let exact = outputs.first(where: { $0.uid == uid }) {
            return exact
        }
        guard let identity = usbIdentityIgnoringLocation(uid) else { return nil }
        let candidates = outputs.filter { usbIdentityIgnoringLocation($0.uid) == identity }
        return candidates.count == 1 ? candidates[0] : nil
    }

    public static func usbIdentityIgnoringLocation(_ uid: String) -> String? {
        let parts = uid.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 5, parts[0] == "AppleUSBAudioEngine" else { return nil }
        return [parts[0], parts[1], parts[2], parts[4]].joined(separator: ":")
    }

    public static func statusText(for resolution: AudioOutputResolution) -> String {
        switch resolution.selection {
        case .systemDefault:
            if let device = resolution.activeDevice {
                return "Playing through the system default output, \(device.name)"
            }
            return "Playing through the system default output"
        case .device(_, let savedName):
            if resolution.isFallingBack {
                let missing = savedName.isEmpty ? "The chosen output device" : savedName
                if let device = resolution.activeDevice {
                    return "\(missing) is not connected, playing through \(device.name) until it returns"
                }
                return "\(missing) is not connected, playing through the system default output until it returns"
            }
            if let device = resolution.activeDevice {
                return "Playing through \(device.name)"
            }
            return "Playing through \(savedName)"
        }
    }
}

public struct AudioOutputPreferences: Codable, Equatable, Sendable {
    public var selectedDeviceUID: String?
    public var selectedDeviceName: String?

    public init(selectedDeviceUID: String? = nil, selectedDeviceName: String? = nil) {
        self.selectedDeviceUID = selectedDeviceUID
        self.selectedDeviceName = selectedDeviceName
    }

    public init(selection: AudioOutputSelection) {
        self.selectedDeviceUID = selection.deviceUID
        self.selectedDeviceName = selection.deviceName
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let uid = (try? container.decodeIfPresent(String.self, forKey: .selectedDeviceUID)) ?? nil
        let name = (try? container.decodeIfPresent(String.self, forKey: .selectedDeviceName)) ?? nil
        selectedDeviceUID = (uid?.isEmpty ?? true) ? nil : uid
        selectedDeviceName = name
    }

    public var selection: AudioOutputSelection {
        guard let selectedDeviceUID, !selectedDeviceUID.isEmpty else { return .systemDefault }
        return .device(uid: selectedDeviceUID, name: selectedDeviceName ?? "")
    }
}

@MainActor
public protocol AudioOutputPreferencesStore: AnyObject {
    func loadAudioOutputPreferences() -> AudioOutputPreferences
    func saveAudioOutputPreferences(_ preferences: AudioOutputPreferences)
}

@MainActor
public final class InMemoryAudioOutputPreferencesStore: AudioOutputPreferencesStore {
    private var preferences: AudioOutputPreferences
    public private(set) var saveCount = 0

    public init(preferences: AudioOutputPreferences = AudioOutputPreferences()) {
        self.preferences = preferences
    }

    public func loadAudioOutputPreferences() -> AudioOutputPreferences {
        preferences
    }

    public func saveAudioOutputPreferences(_ preferences: AudioOutputPreferences) {
        self.preferences = preferences
        saveCount += 1
    }
}

@MainActor
public final class FileAudioOutputPreferencesStore: AudioOutputPreferencesStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadAudioOutputPreferences() -> AudioOutputPreferences {
        guard let data = try? Data(contentsOf: fileURL) else { return AudioOutputPreferences() }
        return (try? JSONDecoder().decode(AudioOutputPreferences.self, from: data)) ?? AudioOutputPreferences()
    }

    public func saveAudioOutputPreferences(_ preferences: AudioOutputPreferences) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(preferences) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}

@MainActor
public protocol AudioOutputDeviceListing: AnyObject {
    func outputDevices() -> [AudioOutputDevice]
    func systemDefaultOutputUID() -> String?
}

@MainActor
public protocol AudioOutputDeviceChangeObserving: AnyObject {
    func startObservingOutputDeviceChanges(_ handler: @escaping @MainActor () -> Void)
    func stopObservingOutputDeviceChanges()
}

@MainActor
public final class CoreAudioOutputDeviceLister: AudioOutputDeviceListing, AudioOutputDeviceChangeObserving {
    private var observedSelectors: [AudioObjectPropertySelector] = []
    private var listenerBlock: AudioObjectPropertyListenerBlock?

    public init() {}

    public func outputDevices() -> [AudioOutputDevice] {
        let defaultID = Self.defaultOutputDeviceID()
        let ids = Self.deviceIDs()
        let devices = ids.compactMap { id -> AudioOutputDevice? in
            let channels = Self.outputChannelCount(of: id)
            guard channels > 0 else { return nil }
            guard let uid = Self.stringProperty(of: id, selector: kAudioDevicePropertyDeviceUID), !uid.isEmpty else { return nil }
            let name = Self.stringProperty(of: id, selector: kAudioObjectPropertyName) ?? uid
            let transport = Self.transportType(of: id)
            return AudioOutputDevice(
                id: id,
                uid: uid,
                name: name,
                transport: AudioOutputTransport(coreAudioTransportType: transport),
                outputChannelCount: channels,
                isSystemDefault: id == defaultID
            )
        }
        return AudioOutputRouter.outputDevices(from: devices)
    }

    public func systemDefaultOutputUID() -> String? {
        guard let id = Self.defaultOutputDeviceID() else { return nil }
        return Self.stringProperty(of: id, selector: kAudioDevicePropertyDeviceUID)
    }

    public func startObservingOutputDeviceChanges(_ handler: @escaping @MainActor () -> Void) {
        stopObservingOutputDeviceChanges()
        let block: AudioObjectPropertyListenerBlock = { _, _ in
            Task { @MainActor in
                handler()
            }
        }
        listenerBlock = block
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice] {
            var address = Self.address(selector)
            if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, block) == noErr {
                observedSelectors.append(selector)
            }
        }
    }

    public func stopObservingOutputDeviceChanges() {
        guard let listenerBlock else { return }
        for selector in observedSelectors {
            var address = Self.address(selector)
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, listenerBlock)
        }
        observedSelectors = []
        self.listenerBlock = nil
    }

    private static func address(
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private static func deviceIDs() -> [AudioDeviceID] {
        var address = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return [] }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        guard count > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: count)
        let status = ids.withUnsafeMutableBufferPointer { buffer in
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, buffer.baseAddress!)
        }
        guard status == noErr else { return [] }
        return ids
    }

    private static func defaultOutputDeviceID() -> AudioDeviceID? {
        var address = address(kAudioHardwarePropertyDefaultOutputDevice)
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr else { return nil }
        return id == kAudioObjectUnknown ? nil : id
    }

    private static func stringProperty(of id: AudioObjectID, selector: AudioObjectPropertySelector) -> String? {
        var address = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    private static func transportType(of id: AudioObjectID) -> UInt32 {
        var address = address(kAudioDevicePropertyTransportType)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return 0 }
        return value
    }

    private static func outputChannelCount(of id: AudioObjectID) -> Int {
        var address = address(kAudioDevicePropertyStreamConfiguration, scope: kAudioDevicePropertyScopeOutput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size),
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, raw) == noErr else { return 0 }
        let buffers = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return buffers.reduce(0) { $0 + Int($1.mNumberChannels) }
    }
}
