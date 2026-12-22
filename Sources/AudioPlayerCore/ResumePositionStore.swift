import Foundation

@MainActor
public protocol ResumePositionStore: AnyObject {
    func position(for trackID: UUID) -> TimeInterval?
    func save(position: TimeInterval, duration: TimeInterval, for trackID: UUID)
    func remove(trackID: UUID)
    func removeAll()
    var savedTrackIDs: [UUID] { get }
    var corruptionBackupURL: URL? { get }
}

public extension ResumePositionStore {
    var corruptionBackupURL: URL? { nil }
}

public enum ResumePolicy {
    public static func storablePosition(
        _ position: TimeInterval,
        duration: TimeInterval,
        minimumPosition: TimeInterval,
        completionThreshold: TimeInterval
    ) -> TimeInterval? {
        guard position.isFinite, position >= minimumPosition else { return nil }
        if duration.isFinite, duration > 0, duration - position <= completionThreshold {
            return nil
        }
        return position
    }
}

@MainActor
public final class InMemoryResumePositionStore: ResumePositionStore {
    public let minimumPosition: TimeInterval
    public let completionThreshold: TimeInterval
    private var positions: [UUID: TimeInterval]

    public init(
        positions: [UUID: TimeInterval] = [:],
        minimumPosition: TimeInterval = 5,
        completionThreshold: TimeInterval = 10
    ) {
        self.positions = positions
        self.minimumPosition = minimumPosition
        self.completionThreshold = completionThreshold
    }

    public var savedTrackIDs: [UUID] {
        positions.keys.sorted { $0.uuidString < $1.uuidString }
    }

    public func position(for trackID: UUID) -> TimeInterval? {
        positions[trackID]
    }

    public func save(position: TimeInterval, duration: TimeInterval, for trackID: UUID) {
        if let storable = ResumePolicy.storablePosition(
            position,
            duration: duration,
            minimumPosition: minimumPosition,
            completionThreshold: completionThreshold
        ) {
            positions[trackID] = storable
        } else {
            positions[trackID] = nil
        }
    }

    public func remove(trackID: UUID) {
        positions[trackID] = nil
    }

    public func removeAll() {
        positions.removeAll()
    }

    public func snapshot() -> [UUID: TimeInterval] {
        positions
    }
}

@MainActor
public final class FileResumePositionStore: ResumePositionStore {
    public let fileURL: URL
    private let memory: InMemoryResumePositionStore
    public private(set) var lastError: String?
    public private(set) var recoveredFromCorruption = false
    public private(set) var corruptionBackupURL: URL?

    public init(fileURL: URL, minimumPosition: TimeInterval = 5, completionThreshold: TimeInterval = 10) {
        self.fileURL = fileURL
        var loaded: [UUID: TimeInterval] = [:]
        if let data = try? Data(contentsOf: fileURL) {
            if let decoded = try? JSONDecoder().decode([String: TimeInterval].self, from: data) {
                for (key, value) in decoded {
                    if let id = UUID(uuidString: key), value.isFinite, value >= 0 {
                        loaded[id] = value
                    }
                }
            } else {
                recoveredFromCorruption = true
                corruptionBackupURL = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
            }
        }
        memory = InMemoryResumePositionStore(
            positions: loaded,
            minimumPosition: minimumPosition,
            completionThreshold: completionThreshold
        )
    }

    public var savedTrackIDs: [UUID] { memory.savedTrackIDs }

    public func position(for trackID: UUID) -> TimeInterval? {
        memory.position(for: trackID)
    }

    public func save(position: TimeInterval, duration: TimeInterval, for trackID: UUID) {
        memory.save(position: position, duration: duration, for: trackID)
        persist()
    }

    public func remove(trackID: UUID) {
        memory.remove(trackID: trackID)
        persist()
    }

    public func removeAll() {
        memory.removeAll()
        persist()
    }

    private func persist() {
        let encoded = Dictionary(uniqueKeysWithValues: memory.snapshot().map { ($0.key.uuidString, $0.value) })
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(encoded)
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: fileURL, options: .atomic)
            lastError = nil
        } catch {
            lastError = String(describing: error)
        }
    }
}
