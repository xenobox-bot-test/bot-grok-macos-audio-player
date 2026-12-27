import AVFoundation
import Combine
import Foundation
import AudioPlayerCore

public enum SnippetLibraryFilter: String, CaseIterable, Identifiable {
    case all = "All Clips"
    case favorites = "Favorites"
    case needsAttention = "Needs Attention"
    case trash = "Trash"
    public var id: String { rawValue }
}

public enum SnippetSort: String, CaseIterable, Identifiable {
    case newest = "Newest"
    case title = "Title"
    case episode = "Episode"
    public var id: String { rawValue }
}

@MainActor
public final class AudioSnippetStudioModel: ObservableObject {
    public typealias Renderer = @Sendable (AudioSnippet, URL, SnippetCancellation, @escaping @Sendable (Double) -> Void) throws -> SnippetRenderResult

    @Published public private(set) var state = AudioSnippetState()
    @Published public var draft: AudioSnippet?
    @Published public var tagText = ""
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var isRendering = false
    @Published public private(set) var renderingID: UUID?
    @Published public private(set) var progress = 0.0
    @Published public private(set) var previewID: UUID?
    @Published public private(set) var previewTime: TimeInterval = 0
    @Published public private(set) var previewDuration: TimeInterval = 0
    @Published public private(set) var previewPaused = false
    @Published public var query = ""
    @Published public var filter: SnippetLibraryFilter = .all
    @Published public var selectedTag: String?
    @Published public var sort: SnippetSort = .newest

    private var store: StudyFileStore<AudioSnippetState>?
    private weak var player: PlayerViewModel?
    private let renderer: Renderer
    private var cancellation: SnippetCancellation?
    private var audio: AVAudioPlayer?
    private var previewMonitor: Task<Void, Never>?
    private var temporaryPreview: URL?
    private var generation = UUID()

    public init(renderer: @escaping Renderer = { snippet, url, cancellation, progress in
        try AudioSnippetRenderer.render(snippet, to: url, cancellation: cancellation, progress: progress)
    }) {
        self.renderer = renderer
    }

    deinit {
        cancellation?.cancel()
        previewMonitor?.cancel()
        if let temporaryPreview { try? FileManager.default.removeItem(at: temporaryPreview) }
    }

    public func attach(_ store: StudyFileStore<AudioSnippetState>) {
        cancelRendering()
        stopPreview()
        generation = UUID()
        self.store = store
        reloadStore()
    }

    public func connect(player: PlayerViewModel) {
        self.player = player
    }

    public func reload() {
        guard !isRendering else { return }
        reloadStore()
    }

    private func reloadStore() {
        guard let store else { return }
        do {
            state = try store.load() ?? AudioSnippetState()
            draft = state.draft
            tagText = draft?.tags.joined(separator: ", ") ?? ""
            loadFailed = false
            errorText = nil
        } catch {
            loadFailed = true
            errorText = "Could not read saved audio clips: \(error.localizedDescription)"
        }
    }

    public var tracks: [AudioTrack] {
        guard let player else { return [] }
        let hidden = Set(player.hiddenTracks.map { $0.trackID })
        return player.batchTranscriptChapterTracks.filter { !hidden.contains($0.id) }
    }

    public var allTags: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for clip in state.clips where clip.deletedAt == nil {
            for tag in clip.tags where seen.insert(SnippetText.fold(tag)).inserted {
                result.append(tag)
            }
        }
        return result.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public var visibleClips: [AudioSnippet] {
        let words = SnippetText.fold(query).split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let result = state.clips.filter { clip in
            switch filter {
            case .all:
                if clip.deletedAt != nil { return false }
            case .favorites:
                if clip.deletedAt != nil || !clip.favorite { return false }
            case .needsAttention:
                if clip.deletedAt != nil { return false }
                if !clip.needsRendering && clip.lastError == nil && availableFile(for: clip) != nil { return false }
            case .trash:
                if clip.deletedAt == nil { return false }
            }
            if let selectedTag, !clip.tags.contains(where: { SnippetText.fold($0) == SnippetText.fold(selectedTag) }) {
                return false
            }
            let text = SnippetText.fold(([clip.title, clip.episodeTitle, clip.cardText] + clip.tags + clip.captions.map { $0.text }).joined(separator: " "))
            return words.allSatisfy { text.contains($0) }
        }
        return result.sorted { a, b in
            switch sort {
            case .newest:
                if a.createdAt != b.createdAt { return a.createdAt > b.createdAt }
                return a.id.uuidString < b.id.uuidString
            case .title:
                return a.title.localizedStandardCompare(b.title) == .orderedAscending
            case .episode:
                let order = a.episodeTitle.localizedStandardCompare(b.episodeTitle)
                if order == .orderedSame { return a.start < b.start }
                return order == .orderedAscending
            }
        }
    }

    private var mediaDirectory: URL? {
        guard let store else { return nil }
        return store.fileURL.deletingPathExtension().appendingPathExtension("media")
    }

    public func availableFile(for clip: AudioSnippet) -> URL? {
        guard let name = clip.renderedFile, let directory = mediaDirectory else { return nil }
        let url = directory.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public func chapters(for trackID: UUID) -> [ChapterPlaylistCandidate] {
        guard let player else { return [] }
        return player.chapterPlaylists.candidates(for: trackID, player: player)
    }

    public func notes(for trackID: UUID) -> [ChapterNotebookNote] {
        player?.chapterPlaylists.notebook.state.notes.filter { $0.trackID == trackID } ?? []
    }

    public func dismissError() {
        errorText = nil
    }

    private func fail(_ message: String) {
        errorText = message
    }

    @discardableResult
    private func commit(_ next: AudioSnippetState) -> Bool {
        guard !loadFailed else {
            fail("Recover the saved audio clips before making changes")
            return false
        }
        guard let store else {
            fail("Audio clip storage is not available")
            return false
        }
        do {
            try store.save(next)
            state = next
            errorText = nil
            return true
        } catch {
            fail("Could not save audio clips: \(error.localizedDescription)")
            return false
        }
    }

    private func editable() -> Bool {
        if isRendering {
            fail("Wait for the current extraction to finish or cancel it")
            return false
        }
        return true
    }

    public func recoverUnreadableClips() {
        guard loadFailed, !isRendering, let store else { return }
        do {
            let empty = AudioSnippetState()
            try store.save(empty)
            state = empty
            draft = nil
            tagText = ""
            loadFailed = false
            errorText = nil
            statusText = "Audio clips were reset. The unreadable library file was backed up"
        } catch {
            fail("Could not recover audio clips: \(error.localizedDescription)")
        }
    }

    public func newClip(trackID: UUID? = nil) {
        guard editable() else { return }
        guard let player else {
            fail("The player is not available")
            return
        }
        let id = trackID ?? player.currentTrack?.id ?? tracks.first?.id
        guard let id, let track = player.batchTranscriptChapterTrack(id) else {
            fail("Add an episode to the library before creating a clip")
            return
        }
        let duration: Double
        if track.duration > 0 {
            duration = track.duration
        } else {
            do {
                duration = try AudioSnippetRenderer.duration(of: track.url)
            } catch {
                fail(error.localizedDescription)
                return
            }
        }
        guard duration >= 10 else {
            fail("This episode is shorter than 10 seconds")
            return
        }
        var start = 0.0
        if player.currentTrack?.id == id, player.currentTime.isFinite {
            start = min(max(0, player.currentTime), duration - 10)
        }
        let end = min(duration, start + 30)
        var clip = AudioSnippet(
            trackID: id,
            sourceURL: track.url,
            episodeTitle: player.displayTitle(for: track),
            title: String(player.displayTitle(for: track).prefix(100)) + " Clip",
            start: start,
            end: end
        )
        clip.format = state.defaultFormat
        draft = clip
        tagText = ""
        errorText = nil
        statusText = nil
    }

    public func chooseChapter(_ candidate: ChapterPlaylistCandidate) {
        guard editable(), var clip = draft, clip.trackID == candidate.chapter.trackID else { return }
        let start = candidate.chapter.startTime
        let end = min(candidate.endTime ?? (start + 30), start + 180)
        guard end - start >= 10 else {
            fail("This chapter is shorter than 10 seconds. Choose a longer time range manually")
            return
        }
        clip.start = start
        clip.end = end
        clip.title = String(candidate.chapter.title.prefix(120))
        clip.captions = []
        draft = clip
        errorText = nil
    }

    public func useCurrentTime(asStart: Bool) {
        guard editable(), var clip = draft, let player else { return }
        guard player.currentTrack?.id == clip.trackID, player.currentTime.isFinite else {
            fail("Play this episode to use the current playback position")
            return
        }
        if asStart {
            clip.start = max(0, player.currentTime)
        } else {
            clip.end = max(0, player.currentTime)
        }
        clip.captions.removeAll { $0.end <= clip.start || $0.start >= clip.end }
        clip.captions = clip.captions.map {
            SnippetCaption(start: max(clip.start, $0.start), end: min(clip.end, $0.end), text: $0.text)
        }
        draft = clip
        errorText = nil
    }

    public func loadTranscript(fillCard: Bool) {
        guard editable(), var clip = draft, let player else { return }
        guard let track = player.batchTranscriptChapterTrack(clip.trackID) else {
            fail("This episode is no longer in the library")
            return
        }
        let transcript = player.batchTranscript(for: track, refreshMissing: true)
        guard transcript.status == .loaded else {
            fail(transcript.status == .unreadable ? "The transcript could not be read" : "This episode has no transcript")
            return
        }
        clip.setCaptions(from: transcript.cues)
        if clip.captions.isEmpty {
            fail("The transcript has no text in this time range")
            return
        }
        if fillCard {
            clip.cardText = String(clip.captions.map { $0.text }.joined(separator: " ").prefix(5_000))
        }
        draft = clip
        errorText = nil
        statusText = "Loaded \(clip.captions.count) subtitle lines"
    }

    public func useNote(_ note: ChapterNotebookNote) {
        guard editable(), var clip = draft, clip.trackID == note.trackID else { return }
        clip.cardText = String(note.text.prefix(5_000))
        clip.tags = Array(SnippetText.tags((clip.tags + note.tags).joined(separator: ",")).prefix(30))
        if let position = note.position {
            let duration = player?.batchTranscriptChapterTrack(clip.trackID)?.duration ?? 0
            var start = max(0, position)
            var end = note.endPosition ?? (position + 30)
            end = max(end, start + 10)
            end = min(end, start + 180)
            if duration >= 10 {
                if end > duration {
                    end = duration
                    start = min(start, duration - 10)
                }
                clip.start = start
                clip.end = end
                clip.captions = []
            }
        }
        draft = clip
        tagText = clip.tags.joined(separator: ", ")
        errorText = nil
    }

    public func select(_ id: UUID) {
        guard let clip = state.clips.first(where: { $0.id == id }) else { return }
        guard !isRendering else { return }
        draft = clip
        tagText = clip.tags.joined(separator: ", ")
        errorText = nil
    }

    public func closeDraft() {
        guard editable() else { return }
        var next = state
        next.draft = nil
        if next != state {
            guard commit(next) else { return }
        }
        draft = nil
        tagText = ""
    }

    private func preparedDraft() throws -> AudioSnippet {
        guard var clip = draft else {
            throw ChapterPlaylistError.invalid("Create or choose a clip first")
        }
        clip.title = clip.title.trimmingCharacters(in: .whitespacesAndNewlines)
        clip.tags = SnippetText.tags(tagText)
        clip.captions = clip.captions.compactMap { caption in
            let a = max(clip.start, caption.start)
            let b = min(clip.end, caption.end)
            guard b > a else { return nil }
            return SnippetCaption(start: a, end: b, text: caption.text)
        }
        if let existing = state.clips.first(where: { $0.id == clip.id }) {
            clip.renderedFile = existing.renderedFile
            clip.renderedDuration = existing.renderedDuration
            clip.renderedSettings = existing.renderedSettings
            clip.deletedAt = existing.deletedAt
        }
        try clip.validate()
        return clip
    }

    @discardableResult
    public func saveDraft() -> UUID? {
        guard editable() else { return nil }
        do {
            var clip = try preparedDraft()
            guard clip.deletedAt == nil else {
                throw ChapterPlaylistError.invalid("Restore this clip from the trash before editing it")
            }
            clip.updatedAt = Date()
            var next = state
            if let index = next.clips.firstIndex(where: { $0.id == clip.id }) {
                next.clips[index] = clip
            } else {
                next.clips.append(clip)
            }
            next.selectedID = clip.id
            next.draft = nil
            guard commit(next) else { return nil }
            draft = clip
            tagText = clip.tags.joined(separator: ", ")
            statusText = "Saved \(clip.title)"
            return clip.id
        } catch {
            fail(error.localizedDescription)
            return nil
        }
    }

    @discardableResult
    public func keepDraft() -> Bool {
        guard !isRendering else { return false }
        if loadFailed && draft == nil { return true }
        var next = state
        if var clip = draft {
            clip.tags = SnippetText.tags(tagText)
            next.draft = clip
        } else {
            next.draft = nil
        }
        guard next != state else { return true }
        return commit(next)
    }

    public func extractDraft() async {
        guard let id = saveDraft() else { return }
        await renderClips([id])
    }

    public func renderClips(_ ids: [UUID]) async {
        guard editable(), let directory = mediaDirectory else { return }
        guard !loadFailed else {
            fail("Recover the saved audio clips before extracting audio")
            return
        }
        let clips = ids.compactMap { id in state.clips.first { $0.id == id && $0.deletedAt == nil } }
        guard !clips.isEmpty else {
            fail("There are no clips to extract")
            return
        }
        let token = SnippetCancellation()
        cancellation = token
        isRendering = true
        errorText = nil
        progress = 0
        let currentGeneration = generation
        defer {
            isRendering = false
            renderingID = nil
            cancellation = nil
        }
        var completed = 0
        var failures: [String] = []
        for (number, original) in clips.enumerated() {
            do {
                try token.check()
            } catch {
                break
            }
            var clip = original
            if let track = player?.batchTranscriptChapterTrack(clip.trackID),
               !FileManager.default.fileExists(atPath: clip.sourceURL.path),
               FileManager.default.fileExists(atPath: track.url.path) {
                clip.sourceURL = track.url
            }
            let name = clip.id.uuidString + "-" + UUID().uuidString + "." + clip.format.rawValue
            let destination = directory.appendingPathComponent(name)
            renderingID = clip.id
            progress = Double(number) / Double(clips.count)
            let input = clip
            let render = renderer
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try render(input, destination, token) { [weak self] value in
                        Task { @MainActor [weak self] in
                            guard let self, self.isRendering, self.renderingID == input.id else { return }
                            self.progress = (Double(number) + max(0, min(1, value))) / Double(clips.count)
                        }
                    }
                }.value
                try token.check()
                guard currentGeneration == generation,
                      let index = state.clips.firstIndex(where: { $0.id == clip.id }) else {
                    throw CancellationError()
                }
                var next = state
                let previous = next.clips[index].renderedFile
                clip.renderedFile = name
                clip.renderedDuration = result.duration
                clip.renderedSettings = clip.settings
                clip.lastError = nil
                clip.updatedAt = Date()
                next.clips[index] = clip
                if next.draft?.id == clip.id { next.draft = clip }
                guard commit(next) else {
                    throw ChapterPlaylistError.invalid(errorText ?? "Could not save the extracted clip")
                }
                if previewID == clip.id { stopPreview() }
                if let previous {
                    try? FileManager.default.removeItem(at: directory.appendingPathComponent(previous))
                }
                if draft?.id == clip.id { draft = clip }
                completed += 1
            } catch {
                try? FileManager.default.removeItem(at: destination)
                if error is CancellationError { break }
                let message = error.localizedDescription
                failures.append("\(clip.title): \(message)")
                if currentGeneration == generation,
                   let index = state.clips.firstIndex(where: { $0.id == clip.id }) {
                    var next = state
                    next.clips[index].lastError = message
                    if commit(next), draft?.id == clip.id {
                        draft?.lastError = message
                    }
                }
            }
        }
        progress = Double(completed) / Double(clips.count)
        var cancelled = false
        do { try token.check() } catch { cancelled = true }
        if cancelled {
            statusText = "Extraction cancelled. \(completed) clips were completed; previous audio was kept for unfinished clips"
        } else {
            statusText = "Extracted \(completed) of \(clips.count) clips"
        }
        if !failures.isEmpty {
            errorText = failures.joined(separator: "\n")
        }
    }

    public func cancelRendering() {
        cancellation?.cancel()
    }

    public func retryUnfinished() async {
        let ids = state.clips.filter {
            $0.deletedAt == nil && ($0.needsRendering || $0.lastError != nil || availableFile(for: $0) == nil)
        }.map { $0.id }
        await renderClips(ids)
    }

    public func toggleFavorite(_ id: UUID) {
        update(id) { $0.favorite.toggle() }
    }

    private func update(_ id: UUID, _ change: (inout AudioSnippet) -> Void) {
        guard editable(), let index = state.clips.firstIndex(where: { $0.id == id }) else { return }
        var next = state
        change(&next.clips[index])
        next.clips[index].updatedAt = Date()
        if commit(next), draft?.id == id {
            draft?.favorite = next.clips[index].favorite
        }
    }

    @discardableResult
    public func duplicate(_ id: UUID) -> UUID? {
        guard editable(), let original = state.clips.first(where: { $0.id == id }),
              let directory = mediaDirectory else { return nil }
        var copy = original
        copy.id = UUID()
        copy.title = String(original.title.prefix(111)) + " (Copy)"
        copy.createdAt = Date()
        copy.updatedAt = copy.createdAt
        copy.deletedAt = nil
        copy.renderedFile = nil
        var copiedURL: URL?
        do {
            if let source = availableFile(for: original) {
                let name = copy.id.uuidString + "-" + UUID().uuidString + "." + source.pathExtension
                let destination = directory.appendingPathComponent(name)
                try FileManager.default.copyItem(at: source, to: destination)
                copiedURL = destination
                copy.renderedFile = name
            } else {
                copy.renderedDuration = nil
                copy.renderedSettings = nil
            }
            var next = state
            next.clips.append(copy)
            guard commit(next) else {
                if let copiedURL { try? FileManager.default.removeItem(at: copiedURL) }
                return nil
            }
            select(copy.id)
            statusText = "Duplicated the clip"
            return copy.id
        } catch {
            if let copiedURL { try? FileManager.default.removeItem(at: copiedURL) }
            fail("Could not duplicate the clip: \(error.localizedDescription)")
            return nil
        }
    }

    public func moveToTrash(_ id: UUID) {
        guard editable(), let index = state.clips.firstIndex(where: { $0.id == id }) else { return }
        var next = state
        next.clips[index].deletedAt = Date()
        if next.draft?.id == id { next.draft = nil }
        guard commit(next) else { return }
        if previewID == id { stopPreview() }
        if draft?.id == id {
            draft = nil
            tagText = ""
        }
        statusText = "Moved the clip to the trash"
    }

    public func restoreFromTrash(_ id: UUID) {
        guard editable(), let index = state.clips.firstIndex(where: { $0.id == id }) else { return }
        var next = state
        next.clips[index].deletedAt = nil
        if commit(next) {
            select(id)
            statusText = "Restored the clip"
        }
    }

    public func deletePermanently(_ id: UUID) {
        guard editable(), let clip = state.clips.first(where: { $0.id == id }), clip.deletedAt != nil else { return }
        var next = state
        next.clips.removeAll { $0.id == id }
        if next.selectedID == id { next.selectedID = nil }
        guard commit(next) else { return }
        if previewID == id { stopPreview() }
        if draft?.id == id { draft = nil }
        if let file = availableFile(for: clip) {
            do {
                try FileManager.default.removeItem(at: file)
            } catch {
                fail("The clip was removed from the library, but its audio file could not be deleted: \(error.localizedDescription)")
                return
            }
        }
        statusText = "Permanently deleted the clip"
    }

    public func renameTag(_ old: String, to new: String) {
        guard editable() else { return }
        let replacement = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard replacement.count <= 60, !replacement.contains(",") else {
            fail("Use a tag of 60 characters or fewer without commas")
            return
        }
        var next = state
        for index in next.clips.indices {
            let tags = next.clips[index].tags.map {
                SnippetText.fold($0) == SnippetText.fold(old) ? replacement : $0
            }
            next.clips[index].tags = SnippetText.tags(tags.joined(separator: ","))
        }
        if var savedDraft = next.draft {
            savedDraft.tags = SnippetText.tags(savedDraft.tags.map {
                SnippetText.fold($0) == SnippetText.fold(old) ? replacement : $0
            }.joined(separator: ","))
            next.draft = savedDraft
        }
        guard commit(next) else { return }
        if draft != nil {
            tagText = SnippetText.tags(SnippetText.tags(tagText).map {
                SnippetText.fold($0) == SnippetText.fold(old) ? replacement : $0
            }.joined(separator: ",")).joined(separator: ", ")
            if let id = draft?.id, let saved = state.clips.first(where: { $0.id == id }) {
                draft?.tags = saved.tags
            }
        }
        if let selectedTag, SnippetText.fold(selectedTag) == SnippetText.fold(old) {
            self.selectedTag = replacement.isEmpty ? nil : replacement
        }
        statusText = replacement.isEmpty ? "Removed the tag" : "Renamed the tag"
    }

    public func savePreset(name: String) {
        guard editable() else { return }
        do {
            let clip = try preparedDraft()
            let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty, value.count <= 120 else {
                throw ChapterPlaylistError.invalid("Enter a preset name of 1 to 120 characters")
            }
            var next = state
            var preset = SnippetPreset(name: value, snippet: clip)
            if let index = next.presets.firstIndex(where: { SnippetText.fold($0.name) == SnippetText.fold(value) }) {
                preset.id = next.presets[index].id
                next.presets[index] = preset
            } else {
                next.presets.append(preset)
            }
            if commit(next) { statusText = "Saved preset \(value)" }
        } catch {
            fail(error.localizedDescription)
        }
    }

    public func applyPreset(_ id: UUID) {
        guard editable(), let clip = draft, let preset = state.presets.first(where: { $0.id == id }) else { return }
        let next = preset.apply(to: clip)
        do {
            var checked = next
            checked.tags = SnippetText.tags(tagText)
            try checked.validate()
            draft = next
            errorText = nil
        } catch {
            fail(error.localizedDescription)
        }
    }

    public func deletePreset(_ id: UUID) {
        guard editable() else { return }
        var next = state
        next.presets.removeAll { $0.id == id }
        _ = commit(next)
    }

    public func setDefaultFormat(_ format: SnippetFormat) {
        guard editable() else { return }
        var next = state
        next.defaultFormat = format
        _ = commit(next)
    }

    public func relocateDraft(to url: URL) {
        guard editable(), var clip = draft else { return }
        do {
            let duration = try AudioSnippetRenderer.duration(of: url)
            guard clip.end <= duration + 0.02 else {
                throw ChapterPlaylistError.invalid("The chosen audio file is shorter than the selected clip")
            }
            clip.sourceURL = url
            draft = clip
            errorText = nil
            statusText = "Selected another source file. Save or extract the clip to keep this change"
        } catch {
            fail(error.localizedDescription)
        }
    }

    public func preview(_ id: UUID) {
        guard let clip = state.clips.first(where: { $0.id == id }) else { return }
        guard let url = availableFile(for: clip) else {
            fail("The extracted audio is missing. Extract the clip again")
            return
        }
        startPreview(url: url, id: id, temporary: false)
        if clip.needsRendering, previewID == id {
            statusText = "Playing the previous extraction. Extract again to hear your latest changes"
        }
    }

    public func previewDraft() async {
        guard editable() else { return }
        do {
            var clip = try preparedDraft()
            clip.format = .wav
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("snippet-preview-\(UUID().uuidString).wav")
            let token = SnippetCancellation()
            cancellation = token
            isRendering = true
            renderingID = clip.id
            progress = 0
            errorText = nil
            let input = clip
            let render = renderer
            defer {
                isRendering = false
                renderingID = nil
                cancellation = nil
            }
            do {
                _ = try await Task.detached(priority: .userInitiated) {
                    try render(input, url, token) { _ in }
                }.value
                try token.check()
                startPreview(url: url, id: clip.id, temporary: true)
            } catch {
                try? FileManager.default.removeItem(at: url)
                throw error
            }
        } catch is CancellationError {
            statusText = "Preview cancelled"
        } catch {
            fail("Could not preview the clip: \(error.localizedDescription)")
        }
    }

    private func startPreview(url: URL, id: UUID, temporary: Bool) {
        stopPreview()
        do {
            let audio = try AVAudioPlayer(contentsOf: url)
            if let player {
                if player.chapterPlaylists.loopPractice.isActive {
                    player.chapterPlaylists.loopPractice.stop()
                }
                if player.chapterPlaylists.isActive {
                    player.chapterPlaylists.stop()
                }
                player.chapterPlaylists.pendingAlerts.quickChoices.stopPreview(resume: false)
                if player.controller.isPlaying {
                    _ = player.controller.pause()
                    player.refresh()
                }
            }
            guard audio.prepareToPlay(), audio.play() else {
                throw ChapterPlaylistError.invalid("The audio could not be played")
            }
            self.audio = audio
            previewID = id
            previewDuration = audio.duration
            previewTime = 0
            previewPaused = false
            temporaryPreview = temporary ? url : nil
            errorText = nil
            previewMonitor = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(nanoseconds: 200_000_000) }
                    catch { return }
                    guard let self, let audio = self.audio else { return }
                    self.previewTime = audio.currentTime
                    if !audio.isPlaying && !self.previewPaused {
                        self.stopPreview()
                        return
                    }
                }
            }
        } catch {
            if temporary { try? FileManager.default.removeItem(at: url) }
            fail("Could not preview the clip: \(error.localizedDescription)")
        }
    }

    public func togglePreviewPause() {
        guard let audio else { return }
        if previewPaused {
            if audio.play() {
                previewPaused = false
            } else {
                stopPreview()
                fail("Could not resume the clip preview")
            }
        } else {
            audio.pause()
            previewPaused = true
        }
    }

    public func seekPreview(to time: TimeInterval) {
        guard let audio, time.isFinite else { return }
        audio.currentTime = max(0, min(audio.duration, time))
        previewTime = audio.currentTime
    }

    public func stopPreview() {
        previewMonitor?.cancel()
        previewMonitor = nil
        audio?.stop()
        audio = nil
        previewID = nil
        previewTime = 0
        previewDuration = 0
        previewPaused = false
        if let temporaryPreview {
            try? FileManager.default.removeItem(at: temporaryPreview)
        }
        temporaryPreview = nil
    }

    public func playSource(_ id: UUID) {
        guard let player, let clip = state.clips.first(where: { $0.id == id }) else { return }
        guard let track = player.batchTranscriptChapterTrack(clip.trackID),
              FileManager.default.fileExists(atPath: track.url.path) else {
            fail("The original episode is not available")
            return
        }
        stopPreview()
        if player.chapterPlaylists.loopPractice.isActive { player.chapterPlaylists.loopPractice.stop() }
        if player.chapterPlaylists.isActive { player.chapterPlaylists.stop() }
        player.chapterPlaylists.pendingAlerts.quickChoices.stopPreview(resume: false)
        guard player.playFromLibrary(trackID: track.id) else {
            fail("Could not play the original episode")
            return
        }
        guard player.seek(to: clip.start) else {
            _ = player.controller.pause()
            player.refresh()
            fail("Could not move to the start of the clip")
            return
        }
        errorText = nil
    }

    @discardableResult
    public func export(_ ids: [UUID], to folder: URL, includeText: Bool) -> [URL] {
        var created: [URL] = []
        do {
            guard folder.isFileURL else {
                throw ChapterPlaylistError.invalid("Choose a folder on this Mac")
            }
            let manager = FileManager.default
            var isDirectory: ObjCBool = false
            guard manager.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
                throw ChapterPlaylistError.invalid("The export folder does not exist")
            }
            if let directory = mediaDirectory,
               folder.standardizedFileURL.resolvingSymlinksInPath() == directory.standardizedFileURL.resolvingSymlinksInPath() {
                throw ChapterPlaylistError.invalid("Choose a folder outside the clip library")
            }
            let clips = ids.compactMap { id in state.clips.first { $0.id == id && $0.deletedAt == nil } }
            guard !clips.isEmpty else {
                throw ChapterPlaylistError.invalid("Choose clips to export")
            }
            for clip in clips {
                guard availableFile(for: clip) != nil, !clip.needsRendering else {
                    throw ChapterPlaylistError.invalid("Extract \(clip.title) again before exporting it")
                }
            }
            for clip in clips {
                guard let source = availableFile(for: clip) else {
                    throw ChapterPlaylistError.invalid("The audio for \(clip.title) is missing")
                }
                var base = clip.safeFileName
                var number = 2
                let extensions = [source.pathExtension, "srt", "md"]
                while extensions.contains(where: { manager.fileExists(atPath: folder.appendingPathComponent(base + "." + $0).path) }) {
                    base = clip.safeFileName + " \(number)"
                    number += 1
                }
                let audioURL = folder.appendingPathComponent(base + "." + source.pathExtension)
                try manager.copyItem(at: source, to: audioURL)
                created.append(audioURL)
                if includeText {
                    let card = folder.appendingPathComponent(base + ".md")
                    try Data(clip.card().utf8).write(to: card, options: .withoutOverwriting)
                    created.append(card)
                    let subtitles = clip.subtitles()
                    if !subtitles.isEmpty {
                        let subtitleURL = folder.appendingPathComponent(base + ".srt")
                        try Data(subtitles.utf8).write(to: subtitleURL, options: .withoutOverwriting)
                        created.append(subtitleURL)
                    }
                }
            }
            errorText = nil
            statusText = "Exported \(clips.count) clips to \(folder.lastPathComponent)"
            return created
        } catch {
            var remaining: [String] = []
            for url in created {
                do { try FileManager.default.removeItem(at: url) }
                catch { remaining.append(url.lastPathComponent) }
            }
            var message = "Could not export clips: \(error.localizedDescription)"
            if !remaining.isEmpty {
                message += ". Some exported files remain: " + remaining.joined(separator: ", ")
            }
            fail(message)
            return []
        }
    }
}
