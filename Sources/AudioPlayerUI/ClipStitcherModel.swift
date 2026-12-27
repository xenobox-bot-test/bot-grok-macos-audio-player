import Combine
import Foundation
import AudioPlayerCore

public struct StitchCandidate: Identifiable, Equatable, Sendable {
    public let id: String
    public let clip: StitchClip

    public init(clip: StitchClip) {
        self.id = clip.sourceKey
        self.clip = clip
    }
}

@MainActor
public final class ClipStitcherModel: ObservableObject {
    @Published public private(set) var saved = ClipStitchState()
    @Published public private(set) var candidates: [StitchCandidate] = []
    @Published public var selectedCandidates: Set<String> = []
    @Published public var search = ""
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var isRendering = false
    @Published public private(set) var previewClipID: UUID?
    @Published public private(set) var undoStack: [StitchProject] = []

    private var store: StudyFileStore<ClipStitchState>?
    private weak var player: PlayerViewModel?
    private var renderTask: Task<Void, Never>?
    private var monitor: Task<Void, Never>?
    private var previewQueue: [StitchClip] = []
    private var previewTrackID: UUID?

    public init() {}

    public var project: StitchProject? { saved.selected }
    private var now: Date { player?.currentDate() ?? Date() }

    public var sources: [StitchSource] {
        (player?.portableToolTracks ?? []).map { StitchSource(track: $0) }
    }

    public var issues: [StitchIssue] {
        guard let project else { return [] }
        return ClipStitchPlanner.issues(for: project, sources: sources)
    }

    public var visibleCandidates: [StitchCandidate] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let existing = Set(project?.clips.map(\.sourceKey) ?? [])
        return candidates.filter { candidate in
            guard !existing.contains(candidate.id) else { return false }
            if query.isEmpty { return true }
            let text = [candidate.clip.title, candidate.clip.quote, candidate.clip.trackTitle].joined(separator: " ")
            return text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    public var manifest: StitchManifest? {
        guard let project else { return nil }
        return try? ClipStitchPlanner.plan(project: project, sources: sources, checkFiles: false)
    }

    public var planningError: String? {
        guard let project, !project.clips.isEmpty else { return nil }
        do {
            _ = try ClipStitchPlanner.plan(project: project, sources: sources, checkFiles: false)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    public func attach(_ store: StudyFileStore<ClipStitchState>) {
        stopPreview()
        self.store = store
        undoStack = []
        do {
            saved = try store.load() ?? ClipStitchState()
            loadFailed = false
            errorText = nil
        } catch {
            saved = ClipStitchState()
            loadFailed = true
            errorText = "Could not read saved clip reels: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recover() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let loaded: ClipStitchState
            do {
                loaded = try store.load() ?? ClipStitchState()
            } catch is DecodingError {
                loaded = ClipStitchState()
            } catch is ClipStitchError {
                loaded = ClipStitchState()
            }
            try store.save(loaded)
            saved = loaded
            loadFailed = false
            errorText = nil
            undoStack = []
            statusText = "Clip stitcher is available again"
            return true
        } catch {
            errorText = "Could not recover clip reels: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    private func change(_ body: (inout ClipStitchState) throws -> Void) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved clip reels before making changes"
            return false
        }
        do {
            var next = saved
            try body(&next)
            try next.validate()
            try store?.save(next)
            saved = next
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    private func edit(_ body: (inout StitchProject) throws -> Void) -> Bool {
        guard let previous = project else {
            errorText = "Create or choose a reel first"
            return false
        }
        let date = now
        let success = change { state in
            var value = previous
            try body(&value)
            value.updatedAt = date
            try state.set(value)
        }
        if success {
            undoStack.append(previous)
            if undoStack.count > 30 {
                undoStack.removeFirst(undoStack.count - 30)
            }
        }
        return success
    }

    public func open(player: PlayerViewModel) {
        if self.player !== player {
            stopPreview()
            self.player = player
        }
        reloadCandidates()
    }

    public func reloadCandidates() {
        guard let player else {
            candidates = []
            return
        }
        var result: [StitchCandidate] = []
        var unreadable: [String] = []
        let tracks = player.portableToolTracks
        let bookmarks = player.bookmarkStore.bookmarks
        for track in tracks {
            let title = player.displayTitle(for: track)
            let document = player.currentTrack?.id == track.id
                ? player.currentTrackTranscript
                : TranscriptSidecarLoader.load(beside: track.url)
            if document.status == .unreadable {
                unreadable.append(title)
            }
            let offset = TranscriptTimingOffset.offset(for: track.url, in: player.transcriptTimingOffsetSettings)
            for bookmark in bookmarks where bookmark.trackID == track.id {
                var start = bookmark.time
                var end = start + 15
                var quote = bookmark.note ?? ""
                if let cue = document.cues.first(where: {
                    $0.contains(TranscriptTimingOffset.transcriptTime(playbackTime: bookmark.time, offset: offset))
                }) {
                    let cueStart = TranscriptTimingOffset.playbackTime(forCueTime: cue.startTime, offset: offset)
                    let cueEnd = TranscriptTimingOffset.playbackTime(forCueTime: cue.endTime, offset: offset)
                    if cueEnd > cueStart {
                        start = cueStart
                        end = cueEnd
                    }
                    if quote.isEmpty { quote = cue.text }
                }
                if track.duration > 0 {
                    end = min(end, track.duration)
                }
                guard start.isFinite, end.isFinite, start >= 0, end > start else { continue }
                let clip = StitchClip(
                    trackID: track.id,
                    trackTitle: title,
                    sourceKey: "bookmark:\(bookmark.id.uuidString)",
                    kind: .bookmark,
                    title: String(bookmark.title.prefix(300)),
                    quote: String(quote.prefix(10_000)),
                    start: start,
                    end: end
                )
                result.append(StitchCandidate(clip: clip))
            }
            for line in DictationPractice.lines(from: document.cues) {
                let start = TranscriptTimingOffset.playbackTime(forCueTime: line.startTime, offset: offset)
                var end = TranscriptTimingOffset.playbackTime(forCueTime: line.endTime, offset: offset)
                if track.duration > 0 { end = min(end, track.duration) }
                guard start.isFinite, end.isFinite, end > start else { continue }
                let clip = StitchClip(
                    trackID: track.id,
                    trackTitle: title,
                    sourceKey: "transcript:\(track.id.uuidString)|\(line.id)",
                    kind: .transcript,
                    title: String(line.text.prefix(80)),
                    quote: String(line.text.prefix(10_000)),
                    start: start,
                    end: end
                )
                result.append(StitchCandidate(clip: clip))
            }
        }
        candidates = result
        selectedCandidates.formIntersection(Set(result.map(\.id)))
        if !unreadable.isEmpty {
            statusText = "Could not read transcripts for: \(unreadable.joined(separator: ", "))"
        }
    }

    public func toggleCandidate(_ id: String) {
        if selectedCandidates.contains(id) {
            selectedCandidates.remove(id)
        } else if candidates.contains(where: { $0.id == id }) {
            selectedCandidates.insert(id)
        }
    }

    @discardableResult
    public func createProject(_ title: String) -> Bool {
        let date = now
        let success = change { state in
            _ = try state.create(title: title, now: date)
        }
        if success {
            stopPreview()
            undoStack = []
            statusText = "Created reel"
        }
        return success
    }

    @discardableResult
    public func selectProject(_ id: UUID) -> Bool {
        guard saved.projects.contains(where: { $0.id == id }) else {
            errorText = "This reel no longer exists"
            return false
        }
        if saved.selectedProjectID == id { return true }
        let success = change { $0.selectedProjectID = id }
        if success {
            stopPreview()
            undoStack = []
            statusText = nil
        }
        return success
    }

    @discardableResult
    public func deleteProject() -> Bool {
        guard let project else { return false }
        let success = change { try $0.delete(project.id) }
        if success {
            stopPreview()
            undoStack = []
            statusText = "Deleted reel"
        }
        return success
    }

    @discardableResult
    public func duplicateProject() -> Bool {
        guard let project else { return false }
        let date = now
        var copy = StitchProject(title: String(project.title.prefix(190)) + " Copy", now: date)
        copy.clips = project.clips
        copy.transition = project.transition
        copy.transitionSeconds = project.transitionSeconds
        copy.maximumDuration = project.maximumDuration
        let value = copy
        let success = change { state in
            state.projects.append(value)
            state.selectedProjectID = value.id
        }
        if success {
            stopPreview()
            undoStack = []
            statusText = "Duplicated reel"
        }
        return success
    }

    @discardableResult
    public func addSelected() -> Bool {
        let selected = candidates.filter { selectedCandidates.contains($0.id) }
        guard !selected.isEmpty else {
            errorText = "Select bookmarks or transcript quotes to add"
            return false
        }
        let success = edit { project in
            for candidate in selected {
                try project.add(candidate.clip)
            }
        }
        if success {
            selectedCandidates = []
            statusText = "Added \(selected.count) clips"
        }
        return success
    }

    @discardableResult
    public func addCustom(trackID: UUID, title: String, start: String, end: String) -> Bool {
        guard let player, let track = player.portableToolTracks.first(where: { $0.id == trackID }) else {
            errorText = "Choose an available episode"
            return false
        }
        do {
            let from = try ClipStitchPlanner.parseTime(start)
            let to = try ClipStitchPlanner.parseTime(end)
            if track.duration > 0 && to > track.duration {
                throw ClipStitchError.invalid("The clip extends beyond the end of the episode")
            }
            let clip = StitchClip(
                trackID: track.id,
                trackTitle: player.displayTitle(for: track),
                sourceKey: "manual:\(UUID().uuidString)",
                kind: .manual,
                title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                start: from,
                end: to
            )
            return edit { try $0.add(clip) }
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func updateClip(_ id: UUID, title: String, start: String, end: String, gain: Double, transition: String) -> Bool {
        guard var clip = project?.clips.first(where: { $0.id == id }) else {
            errorText = "This clip no longer exists"
            return false
        }
        do {
            clip.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            clip.start = try ClipStitchPlanner.parseTime(start)
            clip.end = try ClipStitchPlanner.parseTime(end)
            clip.gain = gain
            let custom = transition.trimmingCharacters(in: .whitespacesAndNewlines)
            clip.incomingTransition = custom.isEmpty ? nil : try ClipStitchPlanner.parseTime(custom)
            if let source = sources.first(where: { $0.trackID == clip.trackID }),
               source.duration > 0, clip.end > source.duration {
                throw ClipStitchError.invalid("The clip extends beyond the end of the episode")
            }
            try clip.validate()
            let value = clip
            return edit { try $0.update(value) }
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func moveClip(_ id: UUID, by offset: Int) -> Bool {
        guard let index = project?.clips.firstIndex(where: { $0.id == id }) else {
            errorText = "This clip no longer exists"
            return false
        }
        return edit { try $0.move(id, to: index + offset) }
    }

    @discardableResult
    public func removeClip(_ id: UUID) -> Bool {
        let success = edit { try $0.remove(id) }
        if success && previewClipID == id { stopPreview() }
        return success
    }

    @discardableResult
    public func splitClip(_ id: UUID, at time: String) -> Bool {
        do {
            let value = try ClipStitchPlanner.parseTime(time)
            return edit { try $0.split(id, at: value) }
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func mergeAdjacent() -> Bool {
        var count = 0
        var copy = project
        if var value = copy {
            count = value.mergeAdjacent()
            copy = value
        }
        guard count > 0, let updated = copy else {
            statusText = "No adjacent clips from the same episode overlap or touch"
            return false
        }
        let success = edit { $0.clips = updated.clips }
        if success { statusText = "Merged \(count) adjacent clips" }
        return success
    }

    @discardableResult
    public func updateSettings(title: String, transition: StitchTransition, seconds: TimeInterval, maximumMinutes: Double) -> Bool {
        edit { project in
            project.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            project.transition = transition
            project.transitionSeconds = seconds
            project.maximumDuration = maximumMinutes * 60
        }
    }

    @discardableResult
    public func repair(removeUnavailable: Bool) -> Bool {
        guard var value = project else { return false }
        let count = ClipStitchPlanner.repair(&value, sources: sources, removeUnavailable: removeUnavailable)
        guard count > 0 else {
            statusText = "No clips could be repaired this way"
            return false
        }
        let clips = value.clips
        let success = edit { $0.clips = clips }
        if success { statusText = "Repaired \(count) clips" }
        return success
    }

    @discardableResult
    public func relinkClip(_ id: UUID, to trackID: UUID) -> Bool {
        guard let player,
              let track = player.portableToolTracks.first(where: { $0.id == trackID }),
              var clip = project?.clips.first(where: { $0.id == id }) else {
            errorText = "Choose an available episode for this clip"
            return false
        }
        guard track.duration <= 0 || clip.end <= track.duration else {
            errorText = "This clip is longer than the selected episode. Trim it first"
            return false
        }
        clip.trackID = track.id
        clip.trackTitle = player.displayTitle(for: track)
        clip.sourceKey = "relinked:\(clip.id.uuidString)"
        let value = clip
        let success = edit { try $0.update(value) }
        if success { statusText = "Linked clip to \(value.trackTitle)" }
        return success
    }

    @discardableResult
    public func undo() -> Bool {
        guard let previous = undoStack.last else { return false }
        let success = change { try $0.set(previous) }
        if success {
            undoStack.removeLast()
            stopPreview()
            statusText = "Undid the last change"
        }
        return success
    }

    @discardableResult
    public func importManifest(from url: URL) -> Bool {
        do {
            guard url.isFileURL else {
                throw ClipStitchError.invalid("Choose a local manifest file")
            }
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 10_000_000 else {
                throw ClipStitchError.invalid("The manifest is too large to import")
            }
            let imported = try ClipStitchPlanner.importedProject(from: Data(contentsOf: url), now: now)
            let success = change { state in
                state.projects.append(imported)
                state.selectedProjectID = imported.id
            }
            if success {
                stopPreview()
                undoStack = []
                statusText = "Imported reel"
            }
            return success
        } catch {
            errorText = "Could not import manifest: \(error.localizedDescription)"
            return false
        }
    }

    private func recordExport(_ url: URL, projectID: UUID) {
        let date = now
        let success = change { state in
            guard let index = state.projects.firstIndex(where: { $0.id == projectID }) else { return }
            state.projects[index].lastExportPath = url.path
            state.projects[index].lastExportDate = date
        }
        if success {
            statusText = "Exported \(url.lastPathComponent)"
        } else {
            statusText = "Exported \(url.lastPathComponent), but the export history could not be saved"
        }
    }

    @discardableResult
    public func export(to url: URL, format: StitchExportFormat) -> Bool {
        guard let project else {
            errorText = "Create or choose a reel first"
            return false
        }
        do {
            let available = sources
            try ClipStitchPlanner.validateDestination(url, format: format, sources: available)
            let manifest = try ClipStitchPlanner.plan(project: project, sources: available)
            if format == .audio {
                guard !isRendering else {
                    throw ClipStitchError.invalid("An audio export is already running")
                }
                isRendering = true
                errorText = nil
                statusText = "Rendering audio"
                let projectID = project.id
                renderTask = Task { [weak self] in
                    let worker = Task.detached(priority: .userInitiated) {
                        try ClipStitchAudioRenderer.render(
                            manifest: manifest,
                            to: url,
                            isCancelled: { Task.isCancelled }
                        )
                    }
                    do {
                        try await withTaskCancellationHandler {
                            try await worker.value
                        } onCancel: {
                            worker.cancel()
                        }
                        guard let self else { return }
                        self.isRendering = false
                        self.renderTask = nil
                        self.recordExport(url, projectID: projectID)
                    } catch {
                        guard let self else { return }
                        self.isRendering = false
                        self.renderTask = nil
                        if error is CancellationError {
                            self.statusText = "Audio export cancelled"
                        } else {
                            self.statusText = nil
                            self.errorText = "Could not export audio: \(error.localizedDescription)"
                        }
                    }
                }
                return true
            }
            let data = try ClipStitchPlanner.text(for: manifest, format: format)
            try data.write(to: url, options: .atomic)
            recordExport(url, projectID: project.id)
            return true
        } catch {
            errorText = "Could not export reel: \(error.localizedDescription)"
            return false
        }
    }

    public func cancelRendering() {
        renderTask?.cancel()
    }

    @discardableResult
    public func preview(from clipID: UUID? = nil, single: Bool = false, startMonitoring: Bool = true) -> Bool {
        stopPreview()
        guard let project, !project.clips.isEmpty else {
            errorText = "Add clips before previewing"
            return false
        }
        let index: Int
        if let clipID {
            guard let found = project.clips.firstIndex(where: { $0.id == clipID }) else {
                errorText = "This clip no longer exists"
                return false
            }
            index = found
        } else {
            index = 0
        }
        previewQueue = single ? [project.clips[index]] : Array(project.clips[index...])
        guard startNextPreview() else { return false }
        if startMonitoring {
            monitor = Task { [weak self] in
                while !Task.isCancelled {
                    do {
                        try await Task.sleep(nanoseconds: 80_000_000)
                    } catch {
                        return
                    }
                    guard let self, !Task.isCancelled else { return }
                    self.checkPreview()
                    if self.previewClipID == nil { return }
                }
            }
        }
        return true
    }

    private func startNextPreview() -> Bool {
        guard !previewQueue.isEmpty else {
            clearPreview()
            return true
        }
        let clip = previewQueue.removeFirst()
        guard let player, let track = player.portableToolTracks.first(where: { $0.id == clip.trackID }) else {
            clearPreview()
            errorText = "\(clip.trackTitle) is no longer available"
            return false
        }
        if player.currentTrack?.id != track.id {
            if !player.controller.queue.contains(where: { $0.id == track.id }) {
                _ = player.controller.enqueue(track)
            }
            guard player.selectQueueTrack(id: track.id) else {
                clearPreview()
                errorText = "Could not open \(clip.trackTitle)"
                return false
            }
        }
        guard player.seek(to: clip.start) else {
            clearPreview()
            errorText = "Could not seek to this clip"
            return false
        }
        if !player.isPlaying {
            _ = player.togglePlayPause()
        }
        guard player.isPlaying else {
            clearPreview()
            errorText = "Could not play this clip"
            return false
        }
        previewClipID = clip.id
        previewTrackID = clip.trackID
        currentPreviewEnd = clip.end
        if !loadFailed { errorText = nil }
        return true
    }

    private var currentPreviewEnd: TimeInterval = 0

    public func checkPreview() {
        guard previewClipID != nil else { return }
        guard let player, player.currentTrack?.id == previewTrackID else {
            clearPreview()
            return
        }
        if player.currentTime >= currentPreviewEnd {
            if previewQueue.isEmpty {
                stopPreview()
            } else {
                _ = startNextPreview()
            }
        } else if !player.isPlaying {
            clearPreview()
        }
    }

    public func stopPreview() {
        if previewClipID != nil, let player, player.currentTrack?.id == previewTrackID, player.isPlaying {
            _ = player.controller.pause()
            player.refresh()
        }
        clearPreview()
    }

    private func clearPreview() {
        monitor?.cancel()
        monitor = nil
        previewQueue = []
        previewClipID = nil
        previewTrackID = nil
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }
}
