import AVFoundation
import Combine
import Foundation
import AudioPlayerCore

private final class ChapterExportCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
}

@MainActor
public final class ChapterPlaylistAudioExportModel: ObservableObject {
    @Published public var options = ChapterPlaylistAudioOptions()
    @Published public private(set) var playlist: ChapterPlaylist
    @Published public private(set) var plan: ChapterPlaylistAudioPlan?
    @Published public private(set) var isPreparing = false
    @Published public private(set) var isExporting = false
    @Published public private(set) var progress: Double = 0
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var result: ChapterPlaylistAudioResult?
    @Published public private(set) var libraryTrackIDs: [UUID] = []

    private weak var player: PlayerViewModel?
    private var preparationTask: Task<Void, Never>?
    private var preparationCancellation: ChapterExportCancellation?
    private var preparationID = UUID()
    private var exportTask: Task<Void, Never>?
    private var exportCancellation: ChapterExportCancellation?
    private var plannedOptions: ChapterPlaylistAudioOptions?

    public init(playlist: ChapterPlaylist, player: PlayerViewModel) {
        self.player = player
        self.playlist = Self.snapshot(playlist, player: player)
    }

    deinit {
        preparationCancellation?.cancel()
        exportCancellation?.cancel()
    }

    private static func snapshot(_ playlist: ChapterPlaylist, player: PlayerViewModel) -> ChapterPlaylist {
        var copy = playlist
        let model = player.chapterPlaylists
        if model.activePlaylistID == playlist.id, let entry = model.activeEntry {
            let time = model.position
            copy.checkpoint = ChapterPlaylistCheckpoint(
                entryID: entry.id,
                position: entry.contains(time) ? time : entry.startTime
            )
        }
        return copy
    }

    public var canExport: Bool {
        !isPreparing && !isExporting && plan?.canExport == true && plannedOptions == options
    }

    public var sourcePlaylistChanged: Bool {
        guard let player else { return false }
        guard let current = player.chapterPlaylists.saved.playlists.first(where: { $0.id == playlist.id }) else {
            return true
        }
        return current.name != playlist.name || current.entries != playlist.entries
    }

    public func reloadPlaylist() {
        guard !isExporting, let player else { return }
        guard let current = player.chapterPlaylists.saved.playlists.first(where: { $0.id == playlist.id }) else {
            errorText = "This chapter playlist was deleted"
            return
        }
        playlist = Self.snapshot(current, player: player)
        options.excludedEntryIDs.formIntersection(Set(current.entries.map { $0.id }))
        if playlist.checkpoint == nil {
            options.remainingOnly = false
        }
        prepare()
    }

    public func setIncluded(_ included: Bool, entryID: UUID) {
        guard !isExporting else { return }
        if included {
            options.excludedEntryIDs.remove(entryID)
        } else {
            options.excludedEntryIDs.insert(entryID)
        }
    }

    public func entriesInScope() -> [ChapterPlaylistEntry] {
        if options.remainingOnly, let checkpoint = playlist.checkpoint,
           let index = playlist.entries.firstIndex(where: { $0.id == checkpoint.entryID }) {
            return Array(playlist.entries[index...])
        }
        return playlist.entries
    }

    public func prepare() {
        guard !isExporting, let player else { return }
        preparationCancellation?.cancel()
        preparationTask?.cancel()
        let id = UUID()
        preparationID = id
        let cancellation = ChapterExportCancellation()
        preparationCancellation = cancellation
        let snapshot = playlist
        let selectedOptions = options
        let tracks = player.batchTranscriptChapterTracks
        isPreparing = true
        errorText = nil
        plan = nil
        plannedOptions = nil

        preparationTask = Task { [weak self] in
            let worker = Task.detached(priority: .userInitiated) {
                try ChapterPlaylistAudioPlan.make(
                    playlist: snapshot,
                    tracks: tracks,
                    options: selectedOptions,
                    isCancelled: { cancellation.isCancelled }
                )
            }
            do {
                let prepared = try await worker.value
                guard let self, self.preparationID == id, !cancellation.isCancelled else { return }
                self.plan = prepared
                self.plannedOptions = selectedOptions
                self.isPreparing = false
            } catch {
                guard let self, self.preparationID == id, !cancellation.isCancelled else { return }
                self.isPreparing = false
                if !(error is CancellationError) {
                    self.errorText = error.localizedDescription
                }
            }
        }
    }

    public func waitForPreparation() async {
        await preparationTask?.value
    }

    public func waitForExport() async {
        await exportTask?.value
    }

    @discardableResult
    public func export(to destination: URL) -> Bool {
        guard canExport, let plan, let player else {
            errorText = "Wait for the export preview and select at least one available chapter"
            return false
        }
        let protected = player.batchTranscriptChapterTracks.map { $0.url }
        do {
            try ChapterPlaylistAudioRenderer.validateDestination(destination, plan: plan, protectedFiles: protected)
        } catch {
            errorText = error.localizedDescription
            return false
        }
        let cancellation = ChapterExportCancellation()
        exportCancellation = cancellation
        isExporting = true
        progress = 0
        errorText = nil
        statusText = "Exporting audio"
        result = nil
        libraryTrackIDs = []

        exportTask = Task { [weak self] in
            let worker = Task.detached(priority: .userInitiated) {
                try ChapterPlaylistAudioRenderer.render(
                    plan: plan,
                    to: destination,
                    protectedFiles: protected,
                    isCancelled: { cancellation.isCancelled },
                    progress: { value in
                        Task { @MainActor [weak self] in
                            guard let self, self.isExporting,
                                  self.exportCancellation === cancellation else { return }
                            self.progress = max(self.progress, value)
                        }
                    }
                )
            }
            do {
                let exported = try await worker.value
                guard let self else { return }
                self.isExporting = false
                self.progress = 1
                self.result = exported
                let count = exported.audio.count
                var message = count == 1
                    ? "Saved \(destination.lastPathComponent)"
                    : "Saved \(count) audio files in \(destination.lastPathComponent)"
                if !exported.skipped.isEmpty {
                    message += ". Skipped \(exported.skipped.count) unavailable \(exported.skipped.count == 1 ? "chapter" : "chapters")"
                }
                self.statusText = message
                self.exportTask = nil
            } catch {
                guard let self else { return }
                self.isExporting = false
                self.progress = 0
                self.exportTask = nil
                if error is CancellationError {
                    self.statusText = "Export cancelled. No existing file was changed"
                } else {
                    self.statusText = nil
                    self.errorText = "Could not export audio: \(error.localizedDescription)"
                }
            }
        }
        return true
    }

    public func cancelExport() {
        guard isExporting else { return }
        exportCancellation?.cancel()
        statusText = "Cancelling export"
    }

    public func close() {
        preparationCancellation?.cancel()
        preparationTask?.cancel()
        exportCancellation?.cancel()
    }

    @discardableResult
    public func saveChapterList(to destination: URL) -> Bool {
        guard let plan, !plan.segments.isEmpty else { return false }
        do {
            guard destination.isFileURL, destination.pathExtension.lowercased() == "txt" else {
                throw ChapterPlaylistError.invalid("Save the chapter list as a .txt file")
            }
            let protected = (player?.batchTranscriptChapterTracks.map { $0.url } ?? [])
                + plan.segments.map { $0.source }
                + (result?.audio.map { $0.url } ?? [])
            guard !protected.contains(where: { ChapterPlaylistAudioRenderer.sameFile($0, destination) }) else {
                throw ChapterPlaylistError.invalid("Choose another name to keep your audio files")
            }
            try Data(plan.chapterListText.utf8).write(to: destination, options: .atomic)
            errorText = nil
            statusText = "Saved chapter list to \(destination.lastPathComponent)"
            return true
        } catch {
            errorText = "Could not save chapter list: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func addToLibrary() -> [UUID] {
        guard let result, let player, !isExporting else { return [] }
        do {
            for audio in result.audio {
                guard FileManager.default.fileExists(atPath: audio.url.path) else {
                    throw ChapterPlaylistError.invalid("\(audio.url.lastPathComponent) was moved or deleted")
                }
            }
            var ids: [UUID] = []
            var newChapters: [Chapter] = []
            for audio in result.audio {
                if let existing = player.library.first(where: {
                    ChapterPlaylistAudioRenderer.sameFile($0.url, audio.url)
                }) {
                    ids.append(existing.id)
                    continue
                }
                let track = AudioTrack(
                    url: audio.url,
                    title: audio.title,
                    album: audio.chapters.count > 1 ? nil : playlist.name,
                    duration: audio.duration,
                    kind: .podcast
                )
                player.addToLibrary(track)
                ids.append(track.id)
                for segment in audio.chapters {
                    newChapters.append(Chapter(
                        trackID: track.id,
                        title: segment.title,
                        startTime: segment.outputStart
                    ))
                }
            }
            if !newChapters.isEmpty {
                player.userChapters = UserChapterLog.normalized(player.userChapters + newChapters)
                player.libraryStore?.saveUserChapters(player.userChapters)
                player.touch()
            }
            libraryTrackIDs = ids
            errorText = nil
            statusText = ids.count == 1
                ? "Added the exported audio and its chapters to your library"
                : "Added \(ids.count) exported audio files to your library"
            return ids
        } catch {
            errorText = error.localizedDescription
            return []
        }
    }

    public func playExported() {
        guard let player else { return }
        let ids = libraryTrackIDs.isEmpty ? addToLibrary() : libraryTrackIDs
        guard let first = ids.first else { return }
        if player.chapterPlaylists.isActive {
            player.chapterPlaylists.stop()
        }
        if !player.playFromLibrary(trackID: first) {
            errorText = "Could not play the exported audio"
        }
    }
}
