import Foundation
import AudioPlayerCore

@MainActor
public final class ReviewClipSegmentsModel: ObservableObject {
    public let replay: ReviewReplayModel
    public weak var library: ReviewNotesLibraryModel?

    @Published public private(set) var location: ReviewAnnotationLocation?
    @Published public var startText = "" { didSet { invalidate() } }
    @Published public var endText = "" { didSet { invalidate() } }
    @Published public var mode: ReviewSegmentMode = .equal { didSet { invalidate() } }
    @Published public var parts = 2 { didSet { invalidate() } }
    @Published public var maximumSeconds = 60.0 { didSet { invalidate() } }
    @Published public var splitText = "" { didSet { invalidate() } }
    @Published public var expandBefore = 0.0 { didSet { invalidate() } }
    @Published public var expandAfter = 0.0 { didSet { invalidate() } }
    @Published public var preserveRecall = false { didSet { invalidate() } }
    @Published public var batch = false { didSet { invalidate() } }
    @Published public var presetName = ""
    @Published public var selectedPresetID: UUID?
    @Published public var search = ""
    @Published public private(set) var preview: ReviewSegmentPreview?
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?

    public init(replay: ReviewReplayModel, library: ReviewNotesLibraryModel? = nil) {
        self.replay = replay
        self.library = library
        let initial = library?.selectedResults.first ?? replay.saved.notesLibraryEntries().first
        if let initial { select(initial.id) }
    }

    public var entries: [ReviewNotesLibraryEntry] {
        let all = replay.saved.notesLibraryEntries()
        let term = ReviewNotesText.fold(PodcastGlossaryText.clean(search))
        guard !term.isEmpty else { return all }
        return all.filter {
            ReviewNotesText.fold($0.clip.title + " " + $0.clip.source.episodeTitle + " " + $0.playlistTitle).contains(term)
        }
    }

    public var presets: [ReviewSegmentPreset] { replay.saved.segmentPresets ?? [] }

    public var clip: ReviewReplayClip? {
        guard let location else { return nil }
        return try? replay.saved.segmentClip(at: location)
    }

    public var canModify: Bool {
        !replay.loadFailed && replay.canEdit && replay.annotationDraft == nil
    }

    public var batchEntries: [ReviewNotesLibraryEntry] {
        library?.actionEntries ?? replay.saved.notesLibraryEntries()
    }

    public func select(_ id: ReviewAnnotationLocation) {
        do {
            let value = try replay.saved.segmentClip(at: id)
            location = id
            startText = ReviewReplayTime.format(value.start)
            endText = ReviewReplayTime.format(value.end)
            splitText = ""
            preview = nil
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func invalidate() {
        preview = nil
    }

    private func draftPreset(name: String, id: UUID = UUID()) -> ReviewSegmentPreset {
        ReviewSegmentPreset(
            id: id,
            name: name,
            mode: mode,
            parts: parts,
            maximumSeconds: maximumSeconds,
            expandBefore: expandBefore,
            expandAfter: expandAfter,
            preserveRecall: preserveRecall
        )
    }

    @discardableResult
    public func makePreview() -> Bool {
        do {
            guard !replay.loadFailed else {
                throw ReviewReplayError.invalid("Recover the saved review playlists before editing clips")
            }
            if batch {
                let preset = draftPreset(name: "Batch Edit")
                preview = try replay.saved.previewSegmentPreset(
                    locations: batchEntries.map(\.id),
                    preset: preset,
                    tracks: replay.tracks
                )
            } else {
                guard let location else {
                    throw ReviewReplayError.invalid("Choose a clip to edit")
                }
                let original = try replay.saved.segmentClip(at: location)
                let start = startText == ReviewReplayTime.format(original.start)
                    ? original.start : try PodcastGlossaryText.parseTimestamp(startText)
                let end = endText == ReviewReplayTime.format(original.end)
                    ? original.end : try PodcastGlossaryText.parseTimestamp(endText)
                var points: [TimeInterval] = []
                if mode == .custom {
                    let separators = CharacterSet(charactersIn: ",").union(.newlines)
                    points = try splitText.components(separatedBy: separators)
                        .map { PodcastGlossaryText.clean($0) }
                        .filter { !$0.isEmpty }
                        .map { try PodcastGlossaryText.parseTimestamp($0) }
                }
                let request = ReviewSegmentRequest(
                    start: start,
                    end: end,
                    mode: mode,
                    parts: parts,
                    maximumSeconds: maximumSeconds,
                    splitPoints: points,
                    preserveRecall: preserveRecall
                )
                preview = try replay.saved.previewSegments(location: location, request: request, tracks: replay.tracks)
            }
            errorText = nil
            if preview?.changes.isEmpty == true {
                statusText = "These settings do not change any clips"
            } else {
                statusText = nil
            }
            return true
        } catch {
            preview = nil
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func apply() -> Bool {
        guard let current = preview, !current.changes.isEmpty else {
            errorText = "Create a preview with changes before applying"
            return false
        }
        guard checkEditable() else { return false }
        let tracks = replay.tracks
        let success = replay.changeNotesLibraryStructure("Edited and split review clips") { state in
            try state.applySegments(current, tracks: tracks)
        }
        guard success else {
            errorText = replay.errorText ?? "Could not save the clip segments"
            return false
        }
        preview = nil
        errorText = nil
        if let location, (try? replay.saved.segmentClip(at: location)) != nil {
            select(location)
        }
        statusText = "Saved \(current.resultingCount) \(current.resultingCount == 1 ? "clip" : "clips"). Use Undo to restore the previous clips."
        return true
    }

    @discardableResult
    public func savePreset(updateExisting: Bool = false) -> Bool {
        guard checkEditable() else { return false }
        var id = UUID()
        if updateExisting {
            guard let selectedPresetID, presets.contains(where: { $0.id == selectedPresetID }) else {
                errorText = "Choose a saved preset to update"
                return false
            }
            id = selectedPresetID
        }
        let preset = draftPreset(name: presetName, id: id)
        let success = replay.changeNotesLibrary("Saved segment preset") { state in
            try state.saveSegmentPreset(preset)
        }
        guard success else {
            errorText = replay.errorText ?? "Could not save the segment preset"
            return false
        }
        selectedPresetID = id
        presetName = PodcastGlossaryText.clean(preset.name)
        errorText = nil
        statusText = "Saved preset \"\(presetName)\""
        return true
    }

    @discardableResult
    public func loadPreset(_ id: UUID) -> Bool {
        guard let preset = presets.first(where: { $0.id == id }) else {
            errorText = "This segment preset no longer exists"
            return false
        }
        selectedPresetID = id
        presetName = preset.name
        mode = preset.mode
        parts = preset.parts
        maximumSeconds = preset.maximumSeconds
        expandBefore = preset.expandBefore
        expandAfter = preset.expandAfter
        preserveRecall = preset.preserveRecall
        if let clip {
            let track = replay.tracks.first(where: { $0.id == clip.source.trackID })
            let upper = track.map { $0.duration > 0 ? min(1_000_000, $0.duration) : 1_000_000 } ?? 1_000_000
            startText = ReviewReplayTime.format(max(0, clip.start - preset.expandBefore))
            let end = preset.expandAfter > 0 ? max(clip.end, min(upper, clip.end + preset.expandAfter)) : clip.end
            endText = ReviewReplayTime.format(end)
        }
        preview = nil
        errorText = nil
        statusText = "Loaded preset \"\(preset.name)\""
        return true
    }

    @discardableResult
    public func deletePreset(_ id: UUID) -> Bool {
        guard checkEditable() else { return false }
        let success = replay.changeNotesLibrary("Deleted segment preset") { state in
            try state.deleteSegmentPreset(id)
        }
        guard success else {
            errorText = replay.errorText ?? "Could not delete the segment preset"
            return false
        }
        if selectedPresetID == id { selectedPresetID = nil }
        errorText = nil
        statusText = "Deleted segment preset"
        return true
    }

    public func useCurrentPosition(asStart: Bool) {
        guard let clip else { return }
        guard let position = replay.mainPlayerPosition(for: clip.source.trackID), position.isFinite else {
            errorText = "Open this episode in the main player to use its current position"
            return
        }
        if asStart {
            startText = ReviewReplayTime.format(position)
        } else {
            endText = ReviewReplayTime.format(position)
        }
        errorText = nil
    }

    public func playSelected() {
        guard let location,
              let entry = replay.saved.notesLibraryEntries().first(where: { $0.id == location }) else {
            errorText = "This clip is no longer in its review playlist"
            return
        }
        if replay.toggleNotesLibraryPlayback(entry) {
            errorText = nil
        } else {
            errorText = replay.errorText ?? "Could not play this clip"
        }
    }

    public func undo() {
        guard checkEditable() else { return }
        if replay.undo() {
            refreshAfterHistory("Undid the last change")
        } else {
            errorText = replay.errorText ?? "There is nothing to undo"
        }
    }

    public func redo() {
        guard checkEditable() else { return }
        if replay.redo() {
            refreshAfterHistory("Redid the last change")
        } else {
            errorText = replay.errorText ?? "There is nothing to redo"
        }
    }

    private func refreshAfterHistory(_ message: String) {
        preview = nil
        if let location, (try? replay.saved.segmentClip(at: location)) != nil {
            select(location)
        } else if let first = replay.saved.notesLibraryEntries().first {
            select(first.id)
        } else {
            location = nil
        }
        if let selectedPresetID, !presets.contains(where: { $0.id == selectedPresetID }) {
            self.selectedPresetID = nil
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

    public func dismissError() {
        errorText = nil
    }
}
