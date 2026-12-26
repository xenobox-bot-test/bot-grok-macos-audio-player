import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    public static let sourceFolderWatchInterval: TimeInterval = 3

    public var sourceFolderWatchStatusText: String {
        LibraryFolderWatchText.status(
            isEnabled: isSourceFolderWatchEnabled,
            hasSourceFolders: !librarySourceFolders.isEmpty,
            isWaiting: sourceFolderWatchTracker.isWaitingForFilesToSettle,
            lastAddedCount: lastSourceFolderWatchAddedCount,
            lastRejectedCount: lastSourceFolderWatchRejectedCount
        )
    }

    public var sourceFolderWatchSymbolName: String {
        isSourceFolderWatchEnabled ? "eye" : "eye.slash"
    }

    public func setSourceFolderWatchEnabled(_ enabled: Bool) {
        guard enabled != isSourceFolderWatchEnabled else { return }
        isSourceFolderWatchEnabled = enabled
        persistSourceFolderWatchPreferences()
        if !enabled {
            lastSourceFolderWatchAddedCount = nil
            lastSourceFolderWatchRejectedCount = 0
        }
        touch()
    }

    func persistSourceFolderWatchPreferences() {
        sourceFolderWatchPreferencesStore?.saveLibraryFolderWatchPreferences(
            LibraryFolderWatchPreferences(
                isEnabled: isSourceFolderWatchEnabled,
                baseline: sourceFolderWatchTracker.baseline
            )
        )
    }

    public func adoptCurrentSourceFolderSnapshotAsWatchBaseline() {
        guard sourceFolderWatchPreferencesStore != nil || sourceFolderWatchTracker.baseline != nil else { return }
        sourceFolderWatchTracker.adoptBaseline(
            LibraryFolderSnapshotReader.snapshot(sourceFolders: librarySourceFolders)
        )
        persistSourceFolderWatchPreferences()
    }

    @discardableResult
    public func checkSourceFoldersForChanges() async -> LibraryFolderWatchObservation {
        guard isSourceFolderWatchEnabled, !librarySourceFolders.isEmpty else { return .unchanged }
        guard !isCheckingSourceFolders else { return .unchanged }
        isCheckingSourceFolders = true
        defer { isCheckingSourceFolders = false }
        let folders = librarySourceFolders
        let snapshot = LibraryFolderSnapshotReader.snapshot(sourceFolders: folders)
        let observation = sourceFolderWatchTracker.observe(snapshot)
        if observation == .baselineRecorded {
            persistSourceFolderWatchPreferences()
        }
        guard case .settledChange(let newFilePaths) = observation else {
            if observation == .waitingForFilesToSettle {
                touch()
            }
            return observation
        }
        persistSourceFolderWatchPreferences()
        guard !newFilePaths.isEmpty else {
            touch()
            return observation
        }
        let result = await AudioLibraryImporter.scan(
            newFilePaths.map { URL(fileURLWithPath: $0) },
            existing: library
        )
        let knownIDs = Set(library.map(\.id))
        let knownPaths = Set(library.map { $0.url.standardizedFileURL.resolvingSymlinksInPath().path })
        let added = result.tracks.filter {
            !knownIDs.contains($0.id) && !knownPaths.contains($0.url.standardizedFileURL.resolvingSymlinksInPath().path)
        }
        library.append(contentsOf: added)
        if !added.isEmpty {
            persistLibrary()
        }
        lastSourceFolderWatchAddedCount = added.count
        lastSourceFolderWatchRejectedCount = result.rejections.count
        lastSourceFolderWatchAddedTracks = added
        touch()
        return observation
    }

    public func runSourceFolderWatchLoop() async {
        while !Task.isCancelled {
            await checkSourceFoldersForChanges()
            try? await Task.sleep(nanoseconds: UInt64(Self.sourceFolderWatchInterval * 1_000_000_000))
        }
    }
}
