import Foundation
import AudioPlayerCore

@MainActor
public final class ReviewRelinkingModel: ObservableObject {
    public let replay: ReviewReplayModel
    public weak var library: ReviewNotesLibraryModel?

    @Published public private(set) var sourceID: UUID?
    @Published public private(set) var targetID: UUID?
    @Published public var offsetText = "0" { didSet { preview = nil } }
    @Published public var policy: ReviewRelinkBoundaryPolicy = .stop { didSet { preview = nil } }
    @Published public var includeArchived = true { didSet { preview = nil } }
    @Published public var unavailableOnly = false
    @Published public var targetSearch = ""
    @Published public private(set) var preview: ReviewRelinkPreview?
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?

    public init(replay: ReviewReplayModel, library: ReviewNotesLibraryModel? = nil) {
        self.replay = replay
        self.library = library
        let settings = replay.saved.relinking ?? ReviewRelinkState()
        policy = settings.defaultPolicy
        includeArchived = settings.includeArchived
        if let first = replay.saved.relinkSources(tracks: replay.tracks).first {
            selectSource(first.id)
        }
    }

    public var canModify: Bool {
        !replay.loadFailed && replay.canEdit && replay.annotationDraft == nil
    }

    public var sources: [ReviewRelinkSource] {
        let all = replay.saved.relinkSources(tracks: replay.tracks)
        return unavailableOnly ? all.filter(\.unavailable) : all
    }

    public var source: ReviewRelinkSource? {
        guard let sourceID else { return nil }
        return replay.saved.relinkSources(tracks: replay.tracks).first(where: { $0.id == sourceID })
    }

    public var candidates: [ReviewRelinkCandidate] {
        guard let source else { return [] }
        return replay.saved.relinkCandidates(source: source, tracks: replay.tracks, search: targetSearch)
    }

    public var history: [ReviewRelinkRecord] {
        replay.saved.relinking?.history ?? []
    }

    public func selectSource(_ id: UUID) {
        sourceID = id
        targetID = nil
        offsetText = "0"
        targetSearch = ""
        preview = nil
        errorText = nil
        if let best = candidates.first, best.score >= 50, best.track.id != id {
            targetID = best.track.id
        }
    }

    public func selectTarget(_ id: UUID) {
        targetID = id
        preview = nil
        errorText = nil
    }

    private func checkedTarget(_ id: UUID) throws {
        guard let track = replay.tracks.first(where: { $0.id == id }) else {
            throw ReviewReplayError.invalid("Choose a replacement episode from your library")
        }
        guard track.url.isFileURL else {
            throw ReviewReplayError.invalid("Choose a local audio file for the replacement episode")
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: track.url.path, isDirectory: &isDirectory),
              !isDirectory.boolValue,
              FileManager.default.isReadableFile(atPath: track.url.path) else {
            throw ReviewReplayError.invalid("The replacement audio file is missing or cannot be read")
        }
    }

    @discardableResult
    public func makePreview() -> Bool {
        do {
            guard !replay.loadFailed else {
                throw ReviewReplayError.invalid("Recover the saved review playlists before relinking episodes")
            }
            guard let sourceID else {
                throw ReviewReplayError.invalid("Choose the episode whose clips you want to relink")
            }
            guard let targetID else {
                throw ReviewReplayError.invalid("Choose a replacement episode")
            }
            let text = PodcastGlossaryText.clean(offsetText)
            guard let offset = Double(text), offset.isFinite else {
                throw ReviewReplayError.invalid("Enter the time offset as a number of seconds, such as 15 or -10")
            }
            try checkedTarget(targetID)
            preview = try replay.saved.previewRelink(
                sourceID: sourceID,
                targetID: targetID,
                offset: offset,
                policy: policy,
                includeArchived: includeArchived,
                tracks: replay.tracks
            )
            errorText = nil
            statusText = nil
            return true
        } catch {
            preview = nil
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func apply() -> Bool {
        guard checkEditable() else { return false }
        guard let current = preview else {
            errorText = "Create a preview before relinking"
            return false
        }
        do {
            try checkedTarget(current.target.id)
        } catch {
            errorText = error.localizedDescription
            return false
        }
        let tracks = replay.tracks
        let date = replay.now
        let success = replay.changeNotesLibraryStructure("Relinked review clips to another episode") { state in
            try state.applyRelink(current, tracks: tracks, at: date)
        }
        guard success else {
            errorText = replay.errorText ?? "Could not relink the episode"
            return false
        }
        if let library {
            for id in current.changes.isEmpty ? [] : (replay.saved.relinking?.history.first?.smartCollectionIDs ?? []) {
                if library.activeSmartCollectionID == id, library.query.trackID == current.sourceID {
                    library.query.trackID = current.target.id
                }
            }
        }
        preview = nil
        errorText = nil
        var message = "Relinked \(current.changes.count) \(current.changes.count == 1 ? "clip" : "clips") to \"\(current.target.title)\""
        if !current.issues.isEmpty {
            message += ". Skipped \(current.issues.count) clips"
        }
        statusText = message
        if source == nil {
            sourceID = nil
            targetID = nil
            if let first = sources.first { selectSource(first.id) }
        }
        return success
    }

    @discardableResult
    public func revert(_ id: UUID) -> Bool {
        guard checkEditable() else { return false }
        let record = history.first(where: { $0.id == id })
        let success = replay.changeNotesLibraryStructure("Reverted episode relinking") { state in
            try state.revertRelink(id)
        }
        guard success else {
            errorText = replay.errorText ?? "Could not revert episode relinking"
            return false
        }
        if let library, let record,
           let active = library.activeSmartCollectionID,
           record.smartCollectionIDs.contains(active),
           library.query.trackID == record.targetID {
            library.query.trackID = record.sourceID
        }
        preview = nil
        errorText = nil
        statusText = "Reverted episode relinking"
        if let record { selectSource(record.sourceID) }
        return true
    }

    @discardableResult
    public func savePreferences() -> Bool {
        guard checkEditable() else { return false }
        let policy = self.policy
        let include = includeArchived
        let success = replay.changeNotesLibrary("Saved episode relinking preferences") { state in
            state.saveRelinkPreferences(policy: policy, includeArchived: include)
        }
        if success {
            errorText = nil
            statusText = "Saved relinking preferences"
        } else {
            errorText = replay.errorText ?? "Could not save relinking preferences"
        }
        return success
    }

    @discardableResult
    public func clearHistory() -> Bool {
        guard checkEditable() else { return false }
        let success = replay.changeNotesLibrary("Cleared episode relinking history") { state in
            state.clearRelinkHistory()
        }
        if success {
            errorText = nil
            statusText = "Cleared relinking history"
        } else {
            errorText = replay.errorText ?? "Could not clear relinking history"
        }
        return success
    }

    public func undo() {
        guard checkEditable() else { return }
        if replay.undo() {
            refresh("Undid the last change")
        } else {
            errorText = replay.errorText ?? "There is nothing to undo"
        }
    }

    public func redo() {
        guard checkEditable() else { return }
        if replay.redo() {
            refresh("Redid the last change")
        } else {
            errorText = replay.errorText ?? "There is nothing to redo"
        }
    }

    public func dismissError() {
        errorText = nil
    }

    private func refresh(_ message: String) {
        preview = nil
        if source == nil {
            sourceID = nil
            targetID = nil
            if let first = sources.first { selectSource(first.id) }
        }
        errorText = nil
        statusText = message
    }

    private func checkEditable() -> Bool {
        guard canModify else {
            errorText = replay.loadFailed
                ? "Recover the saved review playlists before making changes"
                : "Save or cancel your current edits before making changes"
            return false
        }
        return true
    }
}
