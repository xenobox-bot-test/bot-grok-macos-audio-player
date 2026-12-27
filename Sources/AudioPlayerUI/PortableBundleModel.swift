import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class PortableBundleModel: ObservableObject {
    @Published public private(set) var saved = PortableBundleSavedState()
    @Published public var selectedIDs: [UUID] = [] {
        didSet {
            if oldValue != selectedIDs { plan = nil }
        }
    }
    @Published public private(set) var plan: PortableBundlePlan?
    @Published public private(set) var verification: PortableBundleVerification?
    @Published public private(set) var isBusy = false
    @Published public private(set) var isCancelling = false
    @Published public private(set) var loadFailed = false
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?

    private var store: MiniPlayerJSONFileStore<PortableBundleSavedState>?
    private var task: Task<Void, Never>?
    private var cancelWorker: (() -> Void)?

    public init() {}

    public func attach(_ store: MiniPlayerJSONFileStore<PortableBundleSavedState>) {
        guard !isBusy else { return }
        self.store = store
        plan = nil
        do {
            saved = try store.load() ?? PortableBundleSavedState()
            loadFailed = false
            errorText = nil
        } catch {
            saved = PortableBundleSavedState()
            loadFailed = true
            errorText = "Could not read portable bundle settings: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recover() -> Bool {
        guard loadFailed, !isBusy, let store else { return false }
        do {
            if let loaded = try? store.load() {
                saved = loaded
            } else {
                let empty = PortableBundleSavedState()
                try store.save(empty)
                saved = empty
            }
            loadFailed = false
            errorText = nil
            statusText = "Portable bundle settings are available again"
            return true
        } catch {
            errorText = "Could not recover portable bundle settings: \(error.localizedDescription)"
            return false
        }
    }

    private func commit(_ next: PortableBundleSavedState) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved portable bundle settings before making changes"
            return false
        }
        do {
            try store?.save(next)
        } catch {
            errorText = "Could not save portable bundle settings: \(error.localizedDescription)"
            return false
        }
        saved = next
        errorText = nil
        return true
    }

    @discardableResult
    public func updateOptions(_ options: PortableBundleOptions) -> Bool {
        guard !isBusy else { return false }
        guard options != saved.options else { return true }
        var next = saved
        next.options = options
        guard commit(next) else { return false }
        plan = nil
        statusText = nil
        return true
    }

    public func toggle(_ id: UUID) {
        guard !isBusy else { return }
        if let index = selectedIDs.firstIndex(of: id) {
            selectedIDs.remove(at: index)
        } else {
            selectedIDs.append(id)
        }
    }

    public func select(_ tracks: [AudioTrack]) {
        guard !isBusy else { return }
        var seen: Set<UUID> = []
        selectedIDs = tracks.map(\.id).filter { seen.insert($0).inserted }
        errorText = loadFailed ? errorText : nil
        statusText = nil
    }

    public func move(_ id: UUID, by offset: Int) {
        guard !isBusy, let index = selectedIDs.firstIndex(of: id) else { return }
        let target = index + offset
        guard selectedIDs.indices.contains(target) else { return }
        selectedIDs.swapAt(index, target)
    }

    private func sources(from tracks: [AudioTrack], title: (AudioTrack) -> String) -> [PortableBundleSource] {
        var lookup: [UUID: AudioTrack] = [:]
        for track in tracks where lookup[track.id] == nil {
            lookup[track.id] = track
        }
        return selectedIDs.compactMap { id in
            lookup[id].map { PortableBundleSource(track: $0, title: title($0)) }
        }
    }

    @discardableResult
    public func prepare(tracks: [AudioTrack], title: (AudioTrack) -> String = { $0.title }) -> Bool {
        guard !isBusy else { return false }
        guard !loadFailed else {
            errorText = "Recover the saved portable bundle settings before creating a bundle"
            return false
        }
        let selected = sources(from: tracks, title: title)
        guard selected.count == selectedIDs.count else {
            let available = Set(selected.map(\.id))
            selectedIDs = selectedIDs.filter { available.contains($0) }
            plan = nil
            errorText = "Some selected episodes are no longer in the library or queue. Review the selection and preview again"
            return false
        }
        do {
            let prepared = try PortableAudioBundle.plan(sources: selected, options: saved.options)
            plan = prepared
            errorText = prepared.blockingError?.localizedDescription
            statusText = nil
            return true
        } catch {
            plan = nil
            errorText = error.localizedDescription
            return false
        }
    }

    private func validatedPlan(tracks: [AudioTrack], title: (AudioTrack) -> String) -> PortableBundlePlan? {
        guard !isBusy else { return nil }
        guard let previous = plan else {
            errorText = "Preview the bundle before copying files"
            return nil
        }
        guard prepare(tracks: tracks, title: title) else { return nil }
        guard let current = plan else { return nil }
        guard current == previous else {
            errorText = "The selected files or settings changed since the preview. Review the updated preview before copying"
            return nil
        }
        if let blocking = current.blockingError {
            errorText = blocking.localizedDescription
            return nil
        }
        return current
    }

    private func finishExport(_ result: Result<PortableBundleRecord, Error>) {
        switch result {
        case .success(let record):
            plan = nil
            verification = nil
            var next = saved
            next.history.insert(record, at: 0)
            next.history = Array(next.history.prefix(30))
            if commit(next) {
                statusText = "Created \(record.name) with \(record.trackCount) audio files"
            } else {
                let reason = errorText ?? "Unknown error"
                statusText = "Created \(record.name) at \(record.folder.path)"
                errorText = "The bundle was created, but its history was not saved. \(reason)"
            }
        case .failure(let error):
            if error is CancellationError {
                errorText = nil
                statusText = "Bundle creation cancelled. No bundle was left in the destination"
            } else {
                errorText = error.localizedDescription
                statusText = nil
            }
        }
    }

    @discardableResult
    public func exportNow(
        tracks: [AudioTrack],
        to parent: URL,
        now: Date = Date(),
        title: (AudioTrack) -> String = { $0.title }
    ) -> Bool {
        guard let current = validatedPlan(tracks: tracks, title: title) else { return false }
        let result = Result { try PortableAudioBundle.export(plan: current, to: parent, now: now) }
        finishExport(result)
        if case .success = result { return true }
        return false
    }

    public func startExport(
        tracks: [AudioTrack],
        to parent: URL,
        now: Date = Date(),
        title: (AudioTrack) -> String = { $0.title }
    ) {
        guard let current = validatedPlan(tracks: tracks, title: title) else { return }
        begin()
        let worker = Task.detached(priority: .userInitiated) {
            Result { try PortableAudioBundle.export(plan: current, to: parent, now: now, isCancelled: { Task.isCancelled }) }
        }
        cancelWorker = { worker.cancel() }
        task = Task { [weak self] in
            let result = await worker.value
            guard let self else { return }
            self.end()
            self.finishExport(result)
        }
    }

    private func finishVerification(_ result: Result<PortableBundleVerification, Error>) {
        switch result {
        case .success(let report):
            verification = report
            errorText = nil
            statusText = report.isIntact
                ? "All files in \(report.folder.lastPathComponent) are intact"
                : "\(report.problemCount) files in \(report.folder.lastPathComponent) need attention"
        case .failure(let error):
            verification = nil
            if error is CancellationError {
                errorText = nil
                statusText = "Bundle verification cancelled"
            } else {
                errorText = error.localizedDescription
                statusText = nil
            }
        }
    }

    @discardableResult
    public func verifyNow(_ folder: URL) -> Bool {
        guard !isBusy else { return false }
        let result = Result { try PortableAudioBundle.verify(folder: folder) }
        finishVerification(result)
        return verification?.isIntact ?? false
    }

    public func startVerification(_ folder: URL) {
        guard !isBusy else { return }
        begin()
        let worker = Task.detached(priority: .userInitiated) {
            Result { try PortableAudioBundle.verify(folder: folder, isCancelled: { Task.isCancelled }) }
        }
        cancelWorker = { worker.cancel() }
        task = Task { [weak self] in
            let result = await worker.value
            guard let self else { return }
            self.end()
            self.finishVerification(result)
        }
    }

    @discardableResult
    public func removeHistory(_ id: UUID) -> Bool {
        guard !isBusy else { return false }
        var next = saved
        guard next.history.contains(where: { $0.id == id }) else { return false }
        next.history.removeAll { $0.id == id }
        guard commit(next) else { return false }
        statusText = "Removed the history entry. The copied bundle was kept"
        return true
    }

    public func cancel() {
        guard isBusy else { return }
        isCancelling = true
        cancelWorker?()
    }

    public func waitUntilIdle() async {
        await task?.value
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }

    private func begin() {
        isBusy = true
        isCancelling = false
        if !loadFailed { errorText = nil }
        statusText = nil
    }

    private func end() {
        isBusy = false
        isCancelling = false
        task = nil
        cancelWorker = nil
    }
}

@MainActor
extension PlayerViewModel {
    public var portableToolTracks: [AudioTrack] {
        var seen: Set<UUID> = []
        var tracks = library + controller.queue
        if let currentTrack { tracks.append(currentTrack) }
        return tracks.filter { seen.insert($0.id).inserted }
    }
}
