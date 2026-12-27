import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class ContentIntegrityModel: ObservableObject {
    @Published public private(set) var saved = ContentIntegritySavedState()
    @Published public var searchText = ""
    @Published public private(set) var isBusy = false
    @Published public private(set) var isCancelling = false
    @Published public private(set) var canCancel = false
    @Published public private(set) var loadFailed = false
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var lastPreservedFile: URL?

    private var store: MiniPlayerJSONFileStore<ContentIntegritySavedState>?
    private var task: Task<Void, Never>?
    private var cancelWorker: (() -> Void)?

    public init() {}

    public var visibleEntries: [ContentIntegrityEntry] {
        ContentIntegrity.visibleEntries(saved.entries, filter: saved.filter, search: searchText)
    }

    public var attentionCount: Int {
        saved.entries.filter { $0.status.needsAttention }.count
    }

    public var unrecordedCount: Int {
        saved.entries.filter { $0.status == .unrecorded }.count
    }

    public func attach(_ store: MiniPlayerJSONFileStore<ContentIntegritySavedState>) {
        guard !isBusy else { return }
        self.store = store
        do {
            saved = try store.load() ?? ContentIntegritySavedState()
            loadFailed = false
            errorText = nil
        } catch {
            saved = ContentIntegritySavedState()
            loadFailed = true
            errorText = "Could not read saved content integrity data: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recover() -> Bool {
        guard loadFailed, !isBusy, let store else { return false }
        do {
            if let loaded = try? store.load() {
                saved = loaded
            } else {
                let empty = ContentIntegritySavedState()
                try store.save(empty)
                saved = empty
            }
            loadFailed = false
            errorText = nil
            statusText = "Content integrity data is available again"
            return true
        } catch {
            errorText = "Could not recover content integrity data: \(error.localizedDescription)"
            return false
        }
    }

    private func available() -> Bool {
        guard !isBusy else { return false }
        guard !loadFailed else {
            errorText = "Recover the saved content integrity data before continuing"
            return false
        }
        return true
    }

    @discardableResult
    private func commit(_ next: ContentIntegritySavedState, status: String?) -> Bool {
        do {
            try store?.save(next)
        } catch {
            errorText = "Could not save content integrity data: \(error.localizedDescription)"
            return false
        }
        saved = next
        errorText = nil
        statusText = status
        return true
    }

    private func show(_ error: Error) {
        if error is CancellationError {
            errorText = nil
            statusText = "Content integrity operation cancelled"
        } else {
            errorText = error.localizedDescription
            statusText = nil
        }
    }

    private func run<Value: Sendable>(
        cancellable: Bool,
        work: @escaping @Sendable () throws -> Value,
        finish: @escaping @MainActor (Result<Value, Error>) -> Void
    ) {
        isBusy = true
        isCancelling = false
        canCancel = cancellable
        errorText = nil
        statusText = nil
        let worker = Task.detached(priority: .userInitiated) {
            Result { try work() }
        }
        cancelWorker = cancellable ? { worker.cancel() } : nil
        task = Task { [weak self] in
            let result = await worker.value
            guard let self else { return }
            self.isBusy = false
            self.isCancelling = false
            self.canCancel = false
            self.task = nil
            self.cancelWorker = nil
            finish(result)
        }
    }

    private func finishScan(_ result: Result<[ContentIntegrityEntry], Error>, now: Date) {
        switch result {
        case .success(let entries):
            var next = saved
            next.entries = entries
            next.lastScan = now
            let attention = entries.filter { $0.status.needsAttention }.count
            commit(next, status: "Checked \(entries.count) audio files. \(attention) need attention")
        case .failure(let error):
            show(error)
        }
    }

    @discardableResult
    public func scanNow(tracks: [AudioTrack], titles: [UUID: String] = [:], now: Date = Date()) -> Bool {
        guard available() else { return false }
        let result = Result { try ContentIntegrity.scan(tracks: tracks, titles: titles, baselines: saved.baselines) }
        finishScan(result, now: now)
        if case .success = result { return errorText == nil }
        return false
    }

    public func startScan(tracks: [AudioTrack], titles: [UUID: String] = [:], now: Date = Date()) {
        guard available() else { return }
        let baselines = saved.baselines
        run(cancellable: true, work: {
            try ContentIntegrity.scan(tracks: tracks, titles: titles, baselines: baselines, isCancelled: { Task.isCancelled })
        }, finish: { [weak self] result in
            self?.finishScan(result, now: now)
        })
    }

    private nonisolated static func verifiedBaselines(
        entries: [ContentIntegrityEntry],
        tracks: [AudioTrack],
        now: Date,
        isCancelled: () -> Bool
    ) throws -> [ContentIntegrityBaseline] {
        var result: [ContentIntegrityBaseline] = []
        for entry in entries {
            if isCancelled() { throw CancellationError() }
            guard let track = tracks.first(where: { $0.id == entry.trackID }) else {
                throw ContentIntegrityError.trackRemoved
            }
            guard ContentIntegrity.path(of: track.url) == entry.path, let expected = entry.current else {
                throw ContentIntegrityError.fileChanged
            }
            let actual = try AudioContentHasher.fingerprint(of: track.url, isCancelled: isCancelled)
            guard actual == expected else { throw ContentIntegrityError.fileChanged }
            result.append(ContentIntegrityBaseline(trackID: track.id, path: entry.path, fingerprint: actual, recordedAt: now))
        }
        return result
    }

    private func finishBaselines(_ result: Result<[ContentIntegrityBaseline], Error>) {
        switch result {
        case .success(let baselines):
            var next = saved
            for baseline in baselines {
                next.setBaseline(baseline)
                if let entry = next.entries.first(where: { $0.trackID == baseline.trackID }) {
                    next.replaceEntry(ContentIntegrityEntry(
                        trackID: entry.trackID,
                        title: entry.title,
                        path: entry.path,
                        status: .unchanged,
                        current: baseline.fingerprint
                    ))
                }
            }
            commit(next, status: "Saved baselines for \(baselines.count) audio files")
        case .failure(let error):
            show(error)
        }
    }

    private func baselineRequest(id: UUID?) -> [ContentIntegrityEntry]? {
        guard available() else { return nil }
        if let id {
            guard let entry = saved.entries.first(where: { $0.trackID == id }), entry.current != nil else {
                errorText = "This audio file has no readable content to save as a baseline"
                return nil
            }
            return [entry]
        }
        let entries = saved.entries.filter { $0.status == .unrecorded && $0.current != nil }
        return entries.isEmpty ? nil : entries
    }

    @discardableResult
    public func saveBaselinesNow(id: UUID? = nil, tracks: [AudioTrack], now: Date = Date()) -> Bool {
        guard let entries = baselineRequest(id: id) else { return false }
        let result = Result {
            try Self.verifiedBaselines(entries: entries, tracks: tracks, now: now, isCancelled: { false })
        }
        finishBaselines(result)
        return errorText == nil
    }

    public func startSavingBaselines(id: UUID? = nil, tracks: [AudioTrack], now: Date = Date()) {
        guard let entries = baselineRequest(id: id) else { return }
        run(cancellable: true, work: {
            try Self.verifiedBaselines(entries: entries, tracks: tracks, now: now, isCancelled: { Task.isCancelled })
        }, finish: { [weak self] result in
            self?.finishBaselines(result)
        })
    }

    public func canRestore(_ entry: ContentIntegrityEntry) -> Bool {
        guard entry.status == .changed || entry.status == .missing,
              let baseline = saved.baseline(for: entry.trackID) else { return false }
        return baseline.path == entry.path
    }

    private func restorationRequest(
        id: UUID,
        player: PlayerViewModel
    ) -> (AudioTrack, ContentIntegrityEntry, ContentIntegrityBaseline)? {
        guard available() else { return nil }
        guard let track = player.portableToolTracks.first(where: { $0.id == id }) else {
            show(ContentIntegrityError.trackRemoved)
            return nil
        }
        guard let entry = saved.entries.first(where: { $0.trackID == id }) else {
            show(ContentIntegrityError.fileChanged)
            return nil
        }
        guard let baseline = saved.baseline(for: id) else {
            show(ContentIntegrityError.noBaseline)
            return nil
        }
        guard canRestore(entry) else {
            show(ContentIntegrityError.notRestorable)
            return nil
        }
        if let current = player.currentTrack,
           ContentIntegrity.path(of: current.url) == ContentIntegrity.path(of: track.url),
           player.isPlaying {
            show(ContentIntegrityError.currentTrackPlaying)
            return nil
        }
        return (track, entry, baseline)
    }

    private func finishRestore(
        _ result: Result<ContentIntegrityRestoration, Error>,
        track: AudioTrack,
        player: PlayerViewModel
    ) {
        switch result {
        case .success(let restoration):
            lastPreservedFile = restoration.preservedFile
            if let current = player.currentTrack,
               ContentIntegrity.path(of: current.url) == ContentIntegrity.path(of: track.url) {
                let position = player.currentTime
                if player.isPlaying {
                    _ = player.controller.pause()
                }
                if player.selectQueueTrack(id: current.id), position.isFinite, position > 0 {
                    _ = player.seek(to: position)
                }
            }
            var message = "Restored \(restoration.entry.title) from \(restoration.source.lastPathComponent)"
            if let preserved = restoration.preservedFile {
                message += ". The previous file was kept as \(preserved.lastPathComponent)"
            }
            var next = saved
            next.replaceEntry(restoration.entry)
            if !commit(next, status: message) {
                let reason = errorText ?? "Unknown error"
                saved.replaceEntry(restoration.entry)
                statusText = message
                errorText = "The audio file was restored, but the result was not saved. Scan again. \(reason)"
            }
        case .failure(let error):
            show(error)
        }
    }

    @discardableResult
    public func restoreNow(id: UUID, from folder: URL, player: PlayerViewModel) -> Bool {
        guard let request = restorationRequest(id: id, player: player) else { return false }
        let result = Result {
            try ContentIntegrity.restore(track: request.0, entry: request.1, baseline: request.2, from: folder)
        }
        finishRestore(result, track: request.0, player: player)
        if case .success = result { return true }
        return false
    }

    public func startRestore(id: UUID, from folder: URL, player: PlayerViewModel) {
        guard let request = restorationRequest(id: id, player: player) else { return }
        let track = request.0
        let entry = request.1
        let baseline = request.2
        run(cancellable: true, work: {
            try ContentIntegrity.restore(
                track: track,
                entry: entry,
                baseline: baseline,
                from: folder,
                isCancelled: { Task.isCancelled }
            )
        }, finish: { [weak self] result in
            self?.finishRestore(result, track: track, player: player)
        })
    }

    @discardableResult
    public func removeBaseline(id: UUID) -> Bool {
        guard available() else { return false }
        guard saved.baseline(for: id) != nil else { return false }
        var next = saved
        next.baselines.removeAll { $0.trackID == id }
        if let entry = next.entries.first(where: { $0.trackID == id }), entry.current != nil {
            next.replaceEntry(ContentIntegrityEntry(
                trackID: entry.trackID,
                title: entry.title,
                path: entry.path,
                status: .unrecorded,
                current: entry.current
            ))
        }
        return commit(next, status: "Removed the saved baseline. The audio file was not changed")
    }

    public func orphanedBaselineCount(tracks: [AudioTrack]) -> Int {
        let ids = Set(tracks.map(\.id))
        return saved.baselines.filter { !ids.contains($0.trackID) }.count
    }

    @discardableResult
    public func removeOrphanedData(tracks: [AudioTrack]) -> Bool {
        guard available() else { return false }
        let ids = Set(tracks.map(\.id))
        var next = saved
        next.baselines.removeAll { !ids.contains($0.trackID) }
        next.entries.removeAll { !ids.contains($0.trackID) }
        return commit(next, status: "Removed integrity data for audio files no longer in the library or queue")
    }

    public func setFilter(_ filter: ContentIntegrityFilter) {
        guard available(), filter != saved.filter else { return }
        var next = saved
        next.filter = filter
        commit(next, status: statusText)
    }

    @discardableResult
    public func exportReport(to url: URL, tracks: [AudioTrack]) -> Bool {
        guard available() else { return false }
        do {
            let entries = visibleEntries
            try ContentIntegrity.writeReport(
                ContentIntegrity.csv(entries: entries, baselines: saved.baselines),
                to: url,
                tracks: tracks
            )
            errorText = nil
            statusText = "Saved a report for \(entries.count) audio files"
            return true
        } catch {
            show(error)
            return false
        }
    }

    public func cancel() {
        guard isBusy, canCancel else { return }
        isCancelling = true
        cancelWorker?()
    }

    public func waitUntilIdle() async {
        await task?.value
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }
}
