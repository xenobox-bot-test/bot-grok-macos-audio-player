import Foundation

public enum LibraryBulkAction: String, Codable, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case markPlayed
    case markUnplayed
    case addToQueue
    case playNext
    case addToListenLater
    case addFavorite
    case removeFavorite
    case hide

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .markPlayed: return "Mark Played"
        case .markUnplayed: return "Mark Unplayed"
        case .addToQueue: return "Add to Queue"
        case .playNext: return "Play Next"
        case .addToListenLater: return "Add to Listen Later"
        case .addFavorite: return "Add to Favorites"
        case .removeFavorite: return "Remove from Favorites"
        case .hide: return "Hide"
        }
    }

    public var pastTense: String {
        switch self {
        case .markPlayed: return "Marked played"
        case .markUnplayed: return "Marked unplayed"
        case .addToQueue: return "Added to queue"
        case .playNext: return "Placed next"
        case .addToListenLater: return "Added to Listen Later"
        case .addFavorite: return "Added to favorites"
        case .removeFavorite: return "Removed from favorites"
        case .hide: return "Hid"
        }
    }
}

public struct LibraryBulkTrackSnapshot: Codable, Equatable, Hashable, Sendable {
    public var trackID: UUID
    public var listeningStatus: ListeningStatus
    public var wasFavorite: Bool
    public var wasHidden: Bool
    public var wasInListenLater: Bool
    public var wasInQueue: Bool
    public var changed: Bool

    public init(
        trackID: UUID,
        listeningStatus: ListeningStatus,
        wasFavorite: Bool,
        wasHidden: Bool,
        wasInListenLater: Bool,
        wasInQueue: Bool,
        changed: Bool = false
    ) {
        self.trackID = trackID
        self.listeningStatus = listeningStatus
        self.wasFavorite = wasFavorite
        self.wasHidden = wasHidden
        self.wasInListenLater = wasInListenLater
        self.wasInQueue = wasInQueue
        self.changed = changed
    }

    private enum CodingKeys: String, CodingKey {
        case trackID
        case listeningStatus
        case wasFavorite
        case wasHidden
        case wasInListenLater
        case wasInQueue
        case changed
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        trackID = try container.decode(UUID.self, forKey: .trackID)
        listeningStatus = (try? container.decodeIfPresent(ListeningStatus.self, forKey: .listeningStatus)) ?? .unplayed
        wasFavorite = (try? container.decodeIfPresent(Bool.self, forKey: .wasFavorite)) ?? false
        wasHidden = (try? container.decodeIfPresent(Bool.self, forKey: .wasHidden)) ?? false
        wasInListenLater = (try? container.decodeIfPresent(Bool.self, forKey: .wasInListenLater)) ?? false
        wasInQueue = (try? container.decodeIfPresent(Bool.self, forKey: .wasInQueue)) ?? false
        changed = (try? container.decodeIfPresent(Bool.self, forKey: .changed)) ?? false
    }
}

public struct LibraryBulkUndoRecord: Codable, Equatable, Sendable {
    public var action: LibraryBulkAction
    public var performedAt: Date
    public var snapshots: [LibraryBulkTrackSnapshot]

    public init(action: LibraryBulkAction, performedAt: Date = Date(), snapshots: [LibraryBulkTrackSnapshot]) {
        self.action = action
        self.performedAt = performedAt
        self.snapshots = snapshots
    }

    public var changedTrackIDs: [UUID] {
        snapshots.filter(\.changed).map(\.trackID)
    }

    public var changedCount: Int {
        changedTrackIDs.count
    }

    private enum CodingKeys: String, CodingKey {
        case action
        case performedAt
        case snapshots
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        action = try container.decode(LibraryBulkAction.self, forKey: .action)
        performedAt = (try? container.decodeIfPresent(Date.self, forKey: .performedAt)) ?? Date(timeIntervalSince1970: 0)
        snapshots = (try? container.decodeIfPresent([LibraryBulkTrackSnapshot].self, forKey: .snapshots)) ?? []
    }
}

public struct LibraryBulkSelectionState: Codable, Equatable, Sendable {
    public static let standard = LibraryBulkSelectionState()
    public static let maximumSelection = 500
    public static let maximumRecentActions = 20

    public var isSelecting: Bool
    public var selectedTrackIDs: [UUID]
    public var undoRecord: LibraryBulkUndoRecord?
    public var recentActions: [String]

    public init(
        isSelecting: Bool = false,
        selectedTrackIDs: [UUID] = [],
        undoRecord: LibraryBulkUndoRecord? = nil,
        recentActions: [String] = []
    ) {
        self.isSelecting = isSelecting
        self.selectedTrackIDs = Self.deduplicated(selectedTrackIDs)
        self.undoRecord = undoRecord
        self.recentActions = Array(recentActions.filter { !$0.isEmpty }.suffix(Self.maximumRecentActions))
    }

    public static func deduplicated(_ ids: [UUID]) -> [UUID] {
        var seen: Set<UUID> = []
        var result: [UUID] = []
        for id in ids where !seen.contains(id) {
            seen.insert(id)
            result.append(id)
            if result.count >= maximumSelection {
                break
            }
        }
        return result
    }

    public var selectedCount: Int {
        selectedTrackIDs.count
    }

    private enum CodingKeys: String, CodingKey {
        case isSelecting
        case selectedTrackIDs
        case undoRecord
        case recentActions
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let selecting = (try? container.decodeIfPresent(Bool.self, forKey: .isSelecting)) ?? false
        let ids = (try? container.decodeIfPresent([UUID].self, forKey: .selectedTrackIDs)) ?? []
        let undo = try? container.decodeIfPresent(LibraryBulkUndoRecord.self, forKey: .undoRecord)
        let recent = (try? container.decodeIfPresent([String].self, forKey: .recentActions)) ?? []
        self.init(isSelecting: selecting, selectedTrackIDs: ids, undoRecord: undo, recentActions: recent)
    }
}

public enum LibraryBulkSelectionError: Error, Equatable, Sendable {
    case nothingSelected
    case selectionFull
    case trackNotSelectable
    case nothingToUndo
    case noTracksChanged(LibraryBulkAction)

    public var message: String {
        switch self {
        case .nothingSelected:
            return "Select at least one track first"
        case .selectionFull:
            return "You can select up to \(LibraryBulkSelectionState.maximumSelection) tracks at once"
        case .trackNotSelectable:
            return "That track is not in the current library list"
        case .nothingToUndo:
            return "There is no bulk action to undo"
        case .noTracksChanged(let action):
            return "\(action.title) did not change any of the selected tracks"
        }
    }
}

public enum LibraryBulkSelectionEngine {
    public static func toggling(_ trackID: UUID, in state: LibraryBulkSelectionState) -> Result<LibraryBulkSelectionState, LibraryBulkSelectionError> {
        var updated = state
        if let index = updated.selectedTrackIDs.firstIndex(of: trackID) {
            updated.selectedTrackIDs.remove(at: index)
            return .success(updated)
        }
        guard updated.selectedTrackIDs.count < LibraryBulkSelectionState.maximumSelection else {
            return .failure(.selectionFull)
        }
        updated.selectedTrackIDs.append(trackID)
        return .success(updated)
    }

    public static func selecting(_ ids: [UUID], in state: LibraryBulkSelectionState) -> LibraryBulkSelectionState {
        var updated = state
        updated.selectedTrackIDs = LibraryBulkSelectionState.deduplicated(updated.selectedTrackIDs + ids)
        return updated
    }

    public static func keeping(trackIDs present: Set<UUID>, in state: LibraryBulkSelectionState) -> LibraryBulkSelectionState {
        var updated = state
        updated.selectedTrackIDs.removeAll { !present.contains($0) }
        if var undo = updated.undoRecord {
            undo.snapshots.removeAll { !present.contains($0.trackID) }
            updated.undoRecord = undo.changedCount == 0 ? nil : undo
        }
        return updated
    }

    public static func orderedSelection(_ state: LibraryBulkSelectionState, visibleOrder: [UUID]) -> [UUID] {
        let selected = Set(state.selectedTrackIDs)
        var ordered = visibleOrder.filter { selected.contains($0) }
        let placed = Set(ordered)
        ordered.append(contentsOf: state.selectedTrackIDs.filter { !placed.contains($0) })
        return ordered
    }

    public static func recordingRecentAction(_ text: String, in state: LibraryBulkSelectionState) -> LibraryBulkSelectionState {
        var updated = state
        updated.recentActions.append(text)
        if updated.recentActions.count > LibraryBulkSelectionState.maximumRecentActions {
            updated.recentActions.removeFirst(updated.recentActions.count - LibraryBulkSelectionState.maximumRecentActions)
        }
        return updated
    }

    public static func resultText(action: LibraryBulkAction, changed: Int, skipped: Int) -> String {
        let noun = changed == 1 ? "track" : "tracks"
        var text = "\(action.pastTense) \(changed) \(noun)"
        if skipped > 0 {
            text += ", skipped \(skipped)"
        }
        return text
    }

    public static func selectionSummary(selected: Int, totalSeconds: TimeInterval) -> String {
        guard selected > 0 else { return "No tracks selected" }
        let noun = selected == 1 ? "track" : "tracks"
        let seconds = max(0, Int(totalSeconds.isFinite ? totalSeconds.rounded() : 0))
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let duration: String
        if hours > 0 {
            duration = minutes > 0 ? "\(hours) hr \(minutes) min" : "\(hours) hr"
        } else if minutes > 0 {
            duration = "\(minutes) min"
        } else {
            duration = "under 1 min"
        }
        return "\(selected) \(noun) selected, \(duration)"
    }
}

public struct LibraryBulkSelectionLoadResult: Equatable, Sendable {
    public var state: LibraryBulkSelectionState
    public var recoveryWarning: String?

    public init(state: LibraryBulkSelectionState, recoveryWarning: String? = nil) {
        self.state = state
        self.recoveryWarning = recoveryWarning
    }
}

public protocol LibraryBulkSelectionStore: AnyObject {
    func loadLibraryBulkSelectionWithRecovery() -> LibraryBulkSelectionLoadResult
    func saveLibraryBulkSelection(_ state: LibraryBulkSelectionState)
}

public final class InMemoryLibraryBulkSelectionStore: LibraryBulkSelectionStore {
    private var state: LibraryBulkSelectionState
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(state: LibraryBulkSelectionState = .standard, simulatedRecoveryWarning: String? = nil) {
        self.state = state
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public func loadLibraryBulkSelectionWithRecovery() -> LibraryBulkSelectionLoadResult {
        LibraryBulkSelectionLoadResult(state: state, recoveryWarning: simulatedRecoveryWarning)
    }

    public func saveLibraryBulkSelection(_ state: LibraryBulkSelectionState) {
        self.state = state
        saveCount += 1
    }
}

public final class FileLibraryBulkSelectionStore: LibraryBulkSelectionStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadLibraryBulkSelectionWithRecovery() -> LibraryBulkSelectionLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return LibraryBulkSelectionLoadResult(state: .standard)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return LibraryBulkSelectionLoadResult(
                state: .standard,
                recoveryWarning: "Could not read bulk selection. Starting with an empty selection."
            )
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode(LibraryBulkSelectionState.self, from: data) {
            return LibraryBulkSelectionLoadResult(state: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Bulk selection file was corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Bulk selection file was corrupted and reset."
        }
        return LibraryBulkSelectionLoadResult(state: .standard, recoveryWarning: warning)
    }

    public func saveLibraryBulkSelection(_ state: LibraryBulkSelectionState) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(state) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
