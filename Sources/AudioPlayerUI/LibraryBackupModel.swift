import Combine
import Foundation
import AudioPlayerCore

public struct LibraryBackupListing: Identifiable, Equatable {
    public var id: UUID
    public var url: URL
    public var archive: LibraryBackupArchive?
    public var problem: String?
    public var modifiedAt: Date
}

@MainActor
public final class LibraryBackupModel: ObservableObject {
    @Published public private(set) var listings: [LibraryBackupListing] = []
    @Published public private(set) var preferences = LibraryBackupPreferences()
    @Published public private(set) var preferencesFailed = false
    @Published public private(set) var selectedArchive: LibraryBackupArchive?
    @Published public private(set) var migrated = false
    @Published public private(set) var plan: LibraryBackupPlan?
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var needsRecovery = false
    @Published public private(set) var undoBackupID: UUID?
    @Published public var backupSelection = Set(LibraryBackupSection.allCases)
    @Published public var restoreSelection = Set<LibraryBackupSection>() {
        didSet { if oldValue != restoreSelection { plan = nil } }
    }
    @Published public var mode: LibraryBackupMode = .mergeKeepCurrent {
        didSet { if oldValue != mode { plan = nil } }
    }
    @Published public var mapping: [UUID: UUID] = [:] {
        didSet { if oldValue != mapping { plan = nil } }
    }

    private weak var playlists: ChapterPlaylistModel?
    private weak var player: PlayerViewModel?
    private var playlistURL: URL?
    private var originalArchive: LibraryBackupArchive?
    private var pendingHiddenTracks: [HiddenTrackRecord]?
    private let now: () -> Date
    var beforeWrite: ((LibraryBackupSection) throws -> Void)?

    public init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    public var isAvailable: Bool { playlistURL != nil }

    func finishAttaching() {
        refresh()
    }

    public var tracks: [AudioTrack] { player?.batchTranscriptChapterTracks ?? [] }

    public var missingEpisodes: [LibraryBackupEpisode] {
        let available = Set(tracks.map { $0.id })
        return originalArchive?.episodes.filter { !available.contains($0.id) } ?? []
    }

    public var sourceEpisodes: [LibraryBackupEpisode] { originalArchive?.episodes ?? [] }

    func attach(playlistURL: URL, playlists: ChapterPlaylistModel) {
        self.playlistURL = playlistURL
        self.playlists = playlists
        selectedArchive = nil
        originalArchive = nil
        plan = nil
        mapping = [:]
        undoBackupID = nil
        errorText = nil
        statusText = nil
        let store = StudyFileStore<LibraryBackupPreferences>(fileURL: preferencesURL(playlistURL))
        do {
            preferences = try store.load() ?? LibraryBackupPreferences()
            preferencesFailed = false
        } catch {
            preferences = LibraryBackupPreferences()
            preferencesFailed = true
            errorText = "Could not read backup settings: \(error.localizedDescription)"
        }
        backupSelection = Set(LibraryBackupSection.allCases).subtracting(preferences.excludedSections)
        mode = preferences.defaultMode
        do {
            if let journal = try LibraryBackupTransaction.pendingJournal(playlistURL: playlistURL) {
                needsRecovery = true
                if player == nil, let hidden = journal.hiddenTracks {
                    try LibraryBackup.encode(hidden).write(to: visibilityRecoveryURL(playlistURL), options: .atomic)
                }
                try LibraryBackupTransaction.rollback(journal, playlistURL: playlistURL)
                restoreVisibility(journal.hiddenTracks)
                if player != nil {
                    let visibility = visibilityRecoveryURL(playlistURL)
                    if FileManager.default.fileExists(atPath: visibility.path) {
                        try FileManager.default.removeItem(at: visibility)
                    }
                }
                needsRecovery = false
                statusText = "An interrupted restore was rolled back"
            } else {
                let visibility = visibilityRecoveryURL(playlistURL)
                if let data = try LibraryBackup.existing(visibility) {
                    restoreVisibility(try JSONDecoder().decode([HiddenTrackRecord].self, from: data))
                    if player != nil {
                        try FileManager.default.removeItem(at: visibility)
                    }
                }
                needsRecovery = false
            }
        } catch {
            needsRecovery = true
            errorText = "Could not recover an interrupted restore: \(error.localizedDescription)"
        }
    }

    public func connect(player: PlayerViewModel) {
        self.player = player
        if let hidden = pendingHiddenTracks {
            player.hiddenTracks = hidden
            player.persistArchivedChapterVisibility()
            pendingHiddenTracks = nil
            if let playlistURL {
                let visibility = visibilityRecoveryURL(playlistURL)
                do {
                    if FileManager.default.fileExists(atPath: visibility.path) {
                        try FileManager.default.removeItem(at: visibility)
                    }
                } catch {
                    errorText = "Could not finish restoring hidden episodes: \(error.localizedDescription)"
                }
            }
        }
        refresh()
        runAutomaticBackupIfNeeded()
    }

    private func visibilityRecoveryURL(_ url: URL) -> URL {
        LibraryBackupTransaction.directory(for: url).appendingPathComponent("restore-visibility.data")
    }

    private func restoreVisibility(_ hidden: [HiddenTrackRecord]?) {
        guard let hidden else { return }
        if let player {
            player.hiddenTracks = hidden
            player.persistArchivedChapterVisibility()
            pendingHiddenTracks = nil
        } else {
            pendingHiddenTracks = hidden
        }
    }

    private func preferencesURL(_ url: URL) -> URL {
        LibraryBackupTransaction.directory(for: url).appendingPathComponent("preferences.settings")
    }

    private func snapshotURL(_ id: UUID, playlistURL: URL) -> URL {
        LibraryBackupTransaction.directory(for: playlistURL).appendingPathComponent(id.uuidString + ".json")
    }

    private func requireURL() throws -> URL {
        guard let playlistURL, playlists != nil else {
            throw ChapterPlaylistError.invalid("The library storage is not available")
        }
        return playlistURL
    }

    @discardableResult
    private func perform(_ action: String, _ body: () throws -> Void) -> Bool {
        do {
            try body()
            errorText = nil
            return true
        } catch {
            errorText = "\(action): \(error.localizedDescription)"
            return false
        }
    }

    public func report(_ error: Error) {
        errorText = error.localizedDescription
    }

    public func dismissMessages() {
        errorText = nil
        statusText = nil
    }

    public func refresh() {
        guard let playlistURL else {
            listings = []
            return
        }
        let directory = LibraryBackupTransaction.directory(for: playlistURL)
        guard FileManager.default.fileExists(atPath: directory.path) else {
            listings = []
            return
        }
        do {
            let files = try FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            )
            var result: [LibraryBackupListing] = []
            for file in files where file.pathExtension == "json" {
                guard let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent) else { continue }
                let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                do {
                    let decoded = try LibraryBackup.decode(LibraryBackup.read(file))
                    guard decoded.archive.id == id else {
                        throw ChapterPlaylistError.invalid("The backup identifier does not match its file")
                    }
                    result.append(LibraryBackupListing(id: id, url: file, archive: decoded.archive, problem: nil, modifiedAt: decoded.archive.createdAt))
                } catch {
                    result.append(LibraryBackupListing(id: id, url: file, archive: nil, problem: error.localizedDescription, modifiedAt: modified))
                }
            }
            listings = result.sorted {
                if $0.modifiedAt != $1.modifiedAt { return $0.modifiedAt > $1.modifiedAt }
                return $0.id.uuidString < $1.id.uuidString
            }
        } catch {
            errorText = "Could not list backups: \(error.localizedDescription)"
        }
    }

    private func prepareCurrentData(sections: Set<LibraryBackupSection>) throws {
        guard let playlists else {
            throw ChapterPlaylistError.invalid("The library storage is not available")
        }
        guard !needsRecovery else {
            throw ChapterPlaylistError.invalid("Recover the interrupted restore first")
        }
        if sections.contains(.notebook), playlists.notebook.draftUnsaved {
            throw ChapterPlaylistError.invalid("Save or discard the unsaved notebook draft first")
        }
        if sections.contains(.timelines), playlists.timelineEditor.hasAnyUnsavedBackupDraft {
            throw ChapterPlaylistError.invalid("Save or discard the unsaved chapter timeline changes first")
        }
        if sections.contains(.insights), playlists.insights.hasUnsavedChanges {
            guard playlists.insights.flush() else {
                throw ChapterPlaylistError.invalid(playlists.insights.errorText ?? "Could not save listening insights")
            }
        }
    }

    private func writeSnapshot(_ archive: LibraryBackupArchive) throws {
        let url = try requireURL()
        try LibraryBackup.verify(archive)
        let data = try LibraryBackup.encode(archive)
        guard data.count <= LibraryBackup.maximumBytes else {
            throw ChapterPlaylistError.invalid("The backup is larger than 100 MB")
        }
        let destination = snapshotURL(archive.id, playlistURL: url)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: destination, options: .atomic)
    }

    private func pruneAutomatic(keeping protected: Set<UUID> = []) throws {
        refresh()
        let automatic = listings.filter { $0.archive?.automatic == true }
        for listing in automatic.dropFirst(preferences.keepAutomaticBackups) where !protected.contains(listing.id) {
            try FileManager.default.removeItem(at: listing.url)
        }
        refresh()
    }

    @discardableResult
    public func createBackup(name: String) -> UUID? {
        var created: UUID?
        perform("Could not create the backup") {
            let url = try requireURL()
            try prepareCurrentData(sections: backupSelection)
            let archive = try LibraryBackup.make(
                name: name,
                playlistURL: url,
                sections: backupSelection,
                tracks: tracks,
                date: now()
            )
            try writeSnapshot(archive)
            created = archive.id
            refresh()
            statusText = "Created backup \(archive.name)"
        }
        return created
    }

    public func runAutomaticBackupIfNeeded() {
        guard preferences.automaticBackupEnabled, !preferencesFailed, !needsRecovery,
              let playlistURL, !backupSelection.isEmpty else { return }
        let interval = TimeInterval(preferences.automaticIntervalDays) * 86_400
        let current = now()
        if let latest = listings.compactMap({ $0.archive }).filter({ $0.automatic })
            .map({ $0.createdAt }).filter({ $0 <= current }).max(),
           current.timeIntervalSince(latest) < interval {
            return
        }
        perform("Could not create the automatic backup") {
            try prepareCurrentData(sections: backupSelection)
            let archive = try LibraryBackup.make(
                name: "Automatic Backup",
                playlistURL: playlistURL,
                sections: backupSelection,
                tracks: tracks,
                automatic: true,
                date: now()
            )
            try writeSnapshot(archive)
            try pruneAutomatic(keeping: [archive.id])
            statusText = "Created an automatic backup"
        }
    }

    @discardableResult
    public func savePreferences(_ next: LibraryBackupPreferences) -> Bool {
        perform("Could not save backup settings") {
            let url = try requireURL()
            guard !preferencesFailed else {
                throw ChapterPlaylistError.invalid("Reset the unreadable backup settings first")
            }
            try StudyFileStore<LibraryBackupPreferences>(fileURL: preferencesURL(url)).save(next)
            preferences = next
            statusText = "Backup settings saved"
        }
    }

    public func rememberBackupSelection() {
        var next = preferences
        next.excludedSections = LibraryBackupSection.allCases.filter { !backupSelection.contains($0) }
        next.defaultMode = mode
        _ = savePreferences(next)
    }

    public func resetPreferences() {
        perform("Could not reset backup settings") {
            let url = try requireURL()
            let empty = LibraryBackupPreferences()
            try StudyFileStore<LibraryBackupPreferences>(fileURL: preferencesURL(url)).save(empty)
            preferences = empty
            preferencesFailed = false
            backupSelection = Set(LibraryBackupSection.allCases)
            statusText = "Backup settings were reset"
        }
    }

    @discardableResult
    public func select(_ id: UUID) -> Bool {
        perform("Could not open the backup") {
            let url = try requireURL()
            do {
                let decoded = try LibraryBackup.decode(LibraryBackup.read(snapshotURL(id, playlistURL: url)))
                guard decoded.archive.id == id else {
                    throw ChapterPlaylistError.invalid("The backup identifier does not match its file")
                }
                open(decoded.archive, migrated: decoded.migrated)
            } catch {
                clearSelection()
                refresh()
                throw error
            }
        }
    }

    private func open(_ archive: LibraryBackupArchive, migrated: Bool) {
        originalArchive = archive
        selectedArchive = archive
        self.migrated = migrated
        restoreSelection = Set(archive.sections)
        mapping = [:]
        plan = nil
        statusText = migrated ? "Opened a version 1 backup and converted it to version 2" : "Backup verified"
    }

    public func clearSelection() {
        originalArchive = nil
        selectedArchive = nil
        plan = nil
        migrated = false
        restoreSelection = []
        mapping = [:]
    }

    @discardableResult
    public func importBackup(from url: URL) -> UUID? {
        var imported: UUID?
        perform("Could not import the backup") {
            let decoded = try LibraryBackup.decode(LibraryBackup.read(url))
            var archive = decoded.archive
            let root = try requireURL()
            if FileManager.default.fileExists(atPath: snapshotURL(archive.id, playlistURL: root).path) {
                archive.id = UUID()
                archive = try LibraryBackup.seal(archive)
            }
            try writeSnapshot(archive)
            refresh()
            open(archive, migrated: decoded.migrated)
            imported = archive.id
        }
        return imported
    }

    @discardableResult
    public func exportBackup(_ id: UUID, to destination: URL) -> Bool {
        perform("Could not export the backup") {
            let root = try requireURL()
            guard destination.isFileURL else {
                throw ChapterPlaylistError.invalid("Choose a file on this Mac")
            }
            let target = destination.standardizedFileURL.resolvingSymlinksInPath()
            let live = LibraryBackupSection.allCases.map {
                $0.url(playlistURL: root).standardizedFileURL.resolvingSymlinksInPath()
            }
            let directory = LibraryBackupTransaction.directory(for: root).standardizedFileURL.resolvingSymlinksInPath()
            guard !live.contains(target),
                  !target.path.hasPrefix(directory.path + "/"),
                  !tracks.contains(where: { $0.url.standardizedFileURL.resolvingSymlinksInPath() == target }) else {
                throw ChapterPlaylistError.invalid("Choose a location outside the library's saved data and audio files")
            }
            let archive = try LibraryBackup.decode(LibraryBackup.read(snapshotURL(id, playlistURL: root))).archive
            try LibraryBackup.encode(archive).write(to: destination, options: .atomic)
            statusText = "Exported \(archive.name)"
        }
    }

    public func rename(_ id: UUID, to name: String) {
        perform("Could not rename the backup") {
            let root = try requireURL()
            let archive = try LibraryBackup.decode(LibraryBackup.read(snapshotURL(id, playlistURL: root))).archive
            let renamed = try LibraryBackup.rename(archive, to: name)
            try writeSnapshot(renamed)
            if originalArchive?.id == id {
                originalArchive = renamed
                if var selected = selectedArchive {
                    selected.name = renamed.name
                    selectedArchive = try LibraryBackup.seal(selected)
                }
            }
            refresh()
            statusText = "Renamed the backup"
        }
    }

    public func delete(_ id: UUID) {
        perform("Could not delete the backup") {
            let root = try requireURL()
            try FileManager.default.removeItem(at: snapshotURL(id, playlistURL: root))
            if selectedArchive?.id == id { clearSelection() }
            if undoBackupID == id { undoBackupID = nil }
            refresh()
            statusText = "Deleted the backup"
        }
    }

    public func suggestEpisodeMapping() {
        guard let originalArchive else { return }
        mapping = LibraryBackup.suggestedMapping(archive: originalArchive, tracks: tracks)
        statusText = mapping.isEmpty ? "No matching episodes were found" : "Matched \(mapping.count) episodes by title, artist, and duration"
    }

    public func stopChapterPlayback() {
        guard let playlists else { return }
        if playlists.loopPractice.isActive { playlists.loopPractice.stop() }
        if playlists.isActive { playlists.stop() }
        plan = nil
        statusText = "Chapter playback stopped"
    }

    public var hasActiveChapterPlayback: Bool {
        guard let playlists else { return false }
        return playlists.isActive || playlists.loopPractice.isActive
    }

    private func checkRestoreReady(_ sections: Set<LibraryBackupSection>) throws {
        try prepareCurrentData(sections: sections)
        guard let playlists else { return }
        guard !playlists.isActive, !playlists.loopPractice.isActive else {
            throw ChapterPlaylistError.invalid("Stop chapter playback before restoring a backup")
        }
        guard !playlists.archive.isScanning else {
            throw ChapterPlaylistError.invalid("Wait for the episode archive scan to finish")
        }
    }

    @discardableResult
    public func previewRestore() -> Bool {
        plan = nil
        return perform("Could not preview the restore") {
            let root = try requireURL()
            guard let originalArchive else {
                throw ChapterPlaylistError.invalid("Choose a backup first")
            }
            try checkRestoreReady(restoreSelection)
            if let stored = try? LibraryBackup.decode(LibraryBackup.read(snapshotURL(originalArchive.id, playlistURL: root))).archive {
                guard stored == originalArchive else {
                    throw ChapterPlaylistError.invalid("The saved backup changed. Open it again")
                }
            } else {
                throw ChapterPlaylistError.invalid("The saved backup is missing or damaged. Open it again")
            }
            let archive = try LibraryBackup.remap(originalArchive, mapping: mapping, tracks: tracks)
            selectedArchive = archive
            plan = try LibraryBackup.plan(
                archive: archive,
                playlistURL: root,
                sections: restoreSelection,
                mode: mode,
                tracks: tracks
            )
            statusText = "Review the changes before restoring"
        }
    }

    @discardableResult
    public func restore() -> Bool {
        perform("Could not restore the backup") {
            let root = try requireURL()
            guard let playlists, let plan else {
                throw ChapterPlaylistError.invalid("Preview the restore first")
            }
            let sections = Set(plan.sections.map { $0.section })
            try checkRestoreReady(sections)
            do {
                try LibraryBackupTransaction.checkCurrent(plan, playlistURL: root)
            } catch {
                self.plan = nil
                throw error
            }
            var readable = Set<LibraryBackupSection>()
            for section in plan.sections where !section.repairsUnreadableData {
                readable.insert(section.section)
            }
            var safety: LibraryBackupArchive?
            if !readable.isEmpty {
                let archive = try LibraryBackup.make(
                    name: "Before Restore",
                    playlistURL: root,
                    sections: readable,
                    tracks: tracks,
                    automatic: true,
                    date: now()
                )
                try writeSnapshot(archive)
                safety = archive
            }
            let hiddenBefore = player?.hiddenTracks
            do {
                _ = try LibraryBackupTransaction.apply(
                    plan,
                    playlistURL: root,
                    hiddenTracks: hiddenBefore,
                    beforeWrite: beforeWrite
                )
            } catch {
                self.plan = nil
                needsRecovery = FileManager.default.fileExists(atPath: LibraryBackupTransaction.journalURL(for: root).path)
                playlists.reloadAfterLibraryBackup(sections)
                refresh()
                throw error
            }
            let oldArchive = playlists.archive.state
            playlists.reloadAfterLibraryBackup(sections)
            if sections.contains(.archive), let player {
                let before = Set(oldArchive.archived.map { $0.id })
                let after = Set(playlists.archive.state.archived.map { $0.id })
                var hidden = HiddenTrackLog.unhiding(before.subtracting(after), in: player.hiddenTracks)
                hidden = HiddenTrackLog.hiding(
                    playlists.archive.state.archived.map { $0.id },
                    at: now(),
                    in: hidden
                )
                player.hiddenTracks = hidden
                player.persistArchivedChapterVisibility()
            }
            self.plan = nil
            undoBackupID = safety?.id
            do {
                try LibraryBackupTransaction.finish(playlistURL: root)
            } catch {
                needsRecovery = true
                throw ChapterPlaylistError.invalid("The data was restored, but the recovery record could not be removed: \(error.localizedDescription)")
            }
            var protected = Set<UUID>()
            if let safety { protected.insert(safety.id) }
            protected.insert(plan.archiveID)
            do {
                try pruneAutomatic(keeping: protected)
                statusText = "Restored \(sections.count) sections"
            } catch {
                refresh()
                statusText = "Restored \(sections.count) sections, but older automatic backups could not be removed: \(error.localizedDescription)"
            }
        }
    }

    @discardableResult
    public func prepareUndo() -> Bool {
        guard let undoBackupID, select(undoBackupID) else { return false }
        mode = .replace
        return previewRestore()
    }

    public func recoverInterruptedRestore() {
        perform("Could not recover the interrupted restore") {
            let root = try requireURL()
            if let journal = try LibraryBackupTransaction.pendingJournal(playlistURL: root) {
                if player == nil, let hidden = journal.hiddenTracks {
                    try LibraryBackup.encode(hidden).write(to: visibilityRecoveryURL(root), options: .atomic)
                }
                try LibraryBackupTransaction.rollback(journal, playlistURL: root)
                playlists?.reloadAfterLibraryBackup(Set(journal.items.map { $0.section }))
                restoreVisibility(journal.hiddenTracks)
            }
            needsRecovery = false
            plan = nil
            refresh()
            statusText = "The interrupted restore was rolled back"
        }
    }
}
