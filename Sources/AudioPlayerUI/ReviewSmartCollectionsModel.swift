import Foundation
import AudioPlayerCore

public extension ReviewNotesLibraryModel {
    var smartCollections: [ReviewSmartCollection] {
        replay.saved.savedSmartCollections
    }

    var smartCollectionSummaries: [ReviewSmartCollectionSummary] {
        replay.saved.smartCollectionSummaries(at: replay.now)
    }

    var activeSmartCollection: ReviewSmartCollection? {
        activeSmartCollectionID.flatMap { replay.saved.smartCollection($0) }
    }

    var activeSmartCollectionHasChanges: Bool {
        guard let active = activeSmartCollection else { return false }
        return !active.matches(query)
    }

    func smartCollectionEntries(_ id: UUID) -> [ReviewNotesLibraryEntry] {
        replay.saved.smartCollectionEntries(id, at: replay.now)
    }

    func smartCollectionSummary(_ collection: ReviewSmartCollection) -> String {
        let q = collection.query
        var parts: [String] = []
        let text = q.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { parts.append("Search: \(text)") }
        if let id = q.playlistID {
            parts.append(replay.saved.playlists.first { $0.id == id }?.title ?? "Deleted playlist")
        }
        if let id = q.trackID {
            parts.append(replay.saved.notesLibraryEpisodes().first { $0.id == id }?.title ?? "Unavailable episode")
        }
        if q.content != .all { parts.append(q.content.rawValue) }
        if q.status != .all { parts.append(q.status.rawValue) }
        if q.untaggedOnly { parts.append("Untagged") }
        if !q.tags.isEmpty {
            let separator = q.tagMatch == .all ? " and " : " or "
            parts.append(q.tags.map { "#" + $0 }.joined(separator: separator))
        }
        if !q.removedTags.isEmpty {
            parts.append("Removed tags: " + q.removedTags.map { "#" + $0 }.joined(separator: ", "))
        }
        if parts.isEmpty { parts.append("All clips") }
        parts.append(q.sort.rawValue)
        return parts.joined(separator: " | ")
    }

    @discardableResult
    func saveSmartCollection(name: String) -> UUID? {
        let current = query
        var created: UUID?
        let success = changeSmartCollections("Saved smart collection") { state in
            created = try state.saveSmartCollection(name: name, query: current)
        }
        guard success, let id = created else { return nil }
        activeSmartCollectionID = id
        if let saved = replay.saved.smartCollection(id) {
            query = saved.query
            reportSmartCollection("Saved smart collection \"\(saved.name)\"")
        }
        return id
    }

    @discardableResult
    func openSmartCollection(_ id: UUID) -> Bool {
        guard let collection = replay.saved.smartCollection(id) else {
            reportSmartCollectionError("This smart collection no longer exists")
            return false
        }
        query = collection.query
        activeSmartCollectionID = id
        showingNewOnlyForSmartCollection = false
        selection.removeAll()
        selectionAnchor = nil
        if canChange {
            replay.updateNotesMetadata { try $0.recordSmartCollectionOpen(id, at: replay.now) }
        }
        reportSmartCollection("Opened smart collection \"\(collection.name)\"")
        return true
    }

    func closeSmartCollection() {
        activeSmartCollectionID = nil
        showingNewOnlyForSmartCollection = false
    }

    @discardableResult
    func renameSmartCollection(_ id: UUID, to name: String) -> Bool {
        let success = changeSmartCollections("Renamed smart collection") {
            try $0.renameSmartCollection(id, to: name)
        }
        if success, let saved = replay.saved.smartCollection(id) {
            reportSmartCollection("Renamed smart collection to \"\(saved.name)\"")
        }
        return success
    }

    @discardableResult
    func updateSmartCollection(_ id: UUID) -> Bool {
        let current = query
        let success = changeSmartCollections("Updated smart collection") {
            try $0.updateSmartCollection(id, query: current)
        }
        if success, let saved = replay.saved.smartCollection(id) {
            activeSmartCollectionID = id
            query = saved.query
            reportSmartCollection("Updated smart collection \"\(saved.name)\" with the current filters")
        }
        return success
    }

    @discardableResult
    func deleteSmartCollection(_ id: UUID) -> Bool {
        guard let collection = replay.saved.smartCollection(id) else {
            reportSmartCollectionError("This smart collection no longer exists")
            return false
        }
        let success = changeSmartCollections("Deleted smart collection") {
            try $0.deleteSmartCollection(id)
        }
        if success {
            if activeSmartCollectionID == id { activeSmartCollectionID = nil }
            reportSmartCollection("Deleted smart collection \"\(collection.name)\". Use Undo to restore it.")
        }
        return success
    }

    @discardableResult
    func moveSmartCollection(_ id: UUID, by offset: Int) -> Bool {
        guard let index = smartCollections.firstIndex(where: { $0.id == id }) else {
            reportSmartCollectionError("This smart collection no longer exists")
            return false
        }
        let destination = index + offset
        guard smartCollections.indices.contains(destination) else {
            reportSmartCollectionError("The smart collection cannot move further in that direction")
            return false
        }
        let success = changeSmartCollections("Reordered smart collections") {
            try $0.moveSmartCollection(id, to: destination)
        }
        if success { reportSmartCollection("Reordered smart collections") }
        return success
    }

    @discardableResult
    func reorderSmartCollections(from offsets: IndexSet, to destination: Int) -> Bool {
        let success = changeSmartCollections("Reordered smart collections") {
            try $0.reorderSmartCollections(from: offsets, to: destination)
        }
        if success { reportSmartCollection("Reordered smart collections") }
        return success
    }

    @discardableResult
    func createPlaylist(fromSmartCollection id: UUID, title: String? = nil, play: Bool = false) -> UUID? {
        guard canChange else {
            reportSmartCollectionError(replay.loadFailed
                ? "Recover the saved review playlists before making changes"
                : "Save or cancel your current edits before creating a playlist")
            return nil
        }
        guard let collection = replay.saved.smartCollection(id) else {
            reportSmartCollectionError("This smart collection no longer exists")
            return nil
        }
        let date = replay.now
        let entries = replay.saved.searchNotesLibrary(collection.query, at: date)
        guard !entries.isEmpty else {
            reportSmartCollectionError("No clips currently match the smart collection \"\(collection.name)\"")
            return nil
        }
        if play && !entries.contains(where: { replay.isAvailable($0.clip) }) {
            reportSmartCollectionError("None of these clips has audio available in your library")
            return nil
        }
        var created: UUID?
        if play { replay.pause() }
        let success = replay.changeNotesLibrary("Created a review playlist from a smart collection") { state in
            created = try state.createSmartCollectionPlaylist(id, title: title, at: date)
            if play, let created { state.selectedID = created }
        }
        guard success, let playlistID = created else {
            reportSmartCollectionError(replay.errorText ?? "Could not create the review playlist")
            return nil
        }
        selection.removeAll()
        selectionAnchor = nil
        let name = replay.saved.playlists.first { $0.id == playlistID }?.title ?? collection.name
        if play {
            if replay.playNotesLibraryPlaylist(playlistID) {
                reportSmartCollection("Playing smart collection \"\(collection.name)\"")
            } else {
                reportSmartCollection("Created review playlist \"\(name)\", but playback did not start.")
                reportSmartCollectionError(replay.errorText ?? "Could not play this review playlist")
            }
        } else {
            reportSmartCollection("Created review playlist \"\(name)\"")
        }
        return playlistID
    }

    func discardRemovedTagFilters() {
        query.removedTags = []
        pruneSelection()
    }

    func changeSmartCollections(
        _ message: String,
        _ body: (inout ReviewReplayState) throws -> Void
    ) -> Bool {
        guard canChange else {
            reportSmartCollectionError(replay.loadFailed
                ? "Recover the saved review playlists before making changes"
                : "Save or cancel your current edits before changing smart collections")
            return false
        }
        guard replay.changeNotesLibrary(message, body) else {
            reportSmartCollectionError(replay.errorText ?? "Could not change the smart collections")
            return false
        }
        pruneSelection()
        return true
    }
}

public extension ReviewNotesLibraryModel {
    var canExportSmartCollections: Bool {
        !replay.loadFailed && replay.annotationDraft == nil && replay.draft == nil
    }

    var suggestedSmartCollectionsExportName: String {
        let defaultName = "Smart Collections Backup.json"
        guard smartCollectionsImportPreview != nil,
              smartCollectionsImportName.compare(defaultName, options: [.caseInsensitive]) == .orderedSame else {
            return defaultName
        }
        return "Smart Collections Backup Before Import.json"
    }

    var smartCollectionsImportIsStale: Bool {
        guard let preview = smartCollectionsImportPreview else { return false }
        return (try? replay.saved.currentSmartCollectionsImport(preview)) != preview
    }

    @discardableResult
    func exportSmartCollections(to url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
        }
        do {
            guard !replay.loadFailed else {
                throw ReviewReplayError.invalid("Recover the saved review playlists before exporting")
            }
            guard replay.annotationDraft == nil, replay.draft == nil else {
                throw ReviewReplayError.invalid("Save or cancel your current edits before exporting")
            }
            guard !replay.notesLibraryExportIsProtected(url) else {
                throw ReviewReplayError.invalid("Choose another file to avoid overwriting audio or saved review data")
            }
            if smartCollectionsImportPreview != nil, let source = smartCollectionsImportSource,
               ReviewSmartCollectionsBackup.filesOverlap(url, source) {
                throw ReviewReplayError.invalid("Choose another file to keep the backup you are previewing. Finish or cancel the import before replacing this file.")
            }
            let backup = try replay.saved.smartCollectionsBackup(at: replay.now)
            try backup.write(to: url, protectedURLs: replay.notesLibraryProtectedExportURLs())
            smartCollectionsBackupError = nil
            let count = backup.collections.count
            let message = "Exported \(count) smart \(count == 1 ? "collection" : "collections") to \(url.lastPathComponent)"
            smartCollectionsBackupStatus = message
            reportSmartCollection(message)
            return true
        } catch {
            smartCollectionsBackupError = error.localizedDescription
            reportSmartCollectionError(error.localizedDescription)
            return false
        }
    }

    @discardableResult
    func loadSmartCollectionsImport(from url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
        }
        smartCollectionsImportPreview = nil
        smartCollectionsImportName = ""
        smartCollectionsImportSource = nil
        smartCollectionsBackupStatus = nil
        do {
            guard !replay.loadFailed else {
                throw ReviewReplayError.invalid("Recover the saved review playlists before importing")
            }
            let backup = try ReviewSmartCollectionsBackup.read(from: url)
            smartCollectionsImportPreview = try replay.saved.previewSmartCollectionsImport(backup)
            smartCollectionsImportName = url.lastPathComponent
            smartCollectionsImportSource = url
            smartCollectionsImportMode = .keepExisting
            smartCollectionsBackupError = nil
            return true
        } catch {
            smartCollectionsBackupError = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func refreshSmartCollectionsImport() -> Bool {
        guard let previous = smartCollectionsImportPreview else { return false }
        do {
            guard !replay.loadFailed else {
                throw ReviewReplayError.invalid("Recover the saved review playlists before importing")
            }
            let refreshed = try replay.saved.refreshedSmartCollectionsImport(previous)
            smartCollectionsImportPreview = refreshed.preview
            smartCollectionsBackupError = discardedRepairMessage(refreshed.discardedRepairs)
            return true
        } catch {
            smartCollectionsBackupError = error.localizedDescription
            return false
        }
    }

    func canApplySmartCollectionsImport(_ mode: ReviewSmartCollectionImportMode) -> Bool {
        guard canChange, let preview = smartCollectionsImportPreview else { return false }
        return !smartCollectionsImportIsStale && !preview.exceedsLimit(for: mode) && preview.changesCollections(for: mode)
    }

    @discardableResult
    func applySmartCollectionsImport(mode selectedMode: ReviewSmartCollectionImportMode? = nil) -> Bool {
        guard let preview = smartCollectionsImportPreview else {
            smartCollectionsBackupError = "Choose a smart collections backup and review the preview first"
            return false
        }
        let mode = selectedMode ?? smartCollectionsImportMode
        guard canChange else {
            smartCollectionsBackupError = replay.loadFailed
                ? "Recover the saved review playlists before making changes"
                : "Save or cancel your current edits before changing smart collections"
            return false
        }
        do {
            let refreshed = try replay.saved.refreshedSmartCollectionsImport(preview)
            let current = refreshed.preview
            guard current == preview else {
                smartCollectionsImportPreview = current
                var message = "Your smart collections or library changed after the preview. Review the updated preview before importing."
                if let discarded = discardedRepairMessage(refreshed.discardedRepairs) {
                    message += " " + discarded
                }
                smartCollectionsBackupError = message
                return false
            }
            guard !preview.exceedsLimit(for: mode) else {
                throw ReviewReplayError.invalid("This import would exceed the limit of 100 smart collections. Delete some collections or choose Replace All.")
            }
            guard preview.changesCollections(for: mode) else {
                smartCollectionsBackupError = "There are no imported smart collection changes to apply"
                return false
            }
        } catch {
            smartCollectionsBackupError = error.localizedDescription
            return false
        }
        let success = replay.changeNotesLibrary("Imported smart collections") { state in
            try state.applySmartCollectionsImport(preview, mode: mode)
        }
        guard success else {
            smartCollectionsBackupError = replay.errorText ?? "Could not import the smart collections"
            return false
        }
        pruneSelection()
        let added = preview.added.count
        let updated = mode == .keepExisting ? 0 : preview.conflicts.count
        let removed = mode == .replaceAll ? preview.removedByReplacement.count : 0
        var parts = ["\(added) added", "\(updated) updated"]
        if mode == .replaceAll { parts.append("\(removed) removed") }
        let message = "Imported smart collections: " + parts.joined(separator: ", ") + ". Use Undo to restore the previous collections."
        smartCollectionsImportPreview = nil
        smartCollectionsImportName = ""
        smartCollectionsImportSource = nil
        smartCollectionsBackupError = nil
        smartCollectionsBackupStatus = message
        reportSmartCollection(message)
        return true
    }

    func cancelSmartCollectionsImport() {
        smartCollectionsImportPreview = nil
        smartCollectionsImportName = ""
        smartCollectionsImportSource = nil
        smartCollectionsBackupError = nil
    }

    func resetSmartCollectionsBackup() {
        cancelSmartCollectionsImport()
        smartCollectionsBackupStatus = nil
        smartCollectionsImportMode = .keepExisting
    }

    @discardableResult
    func undoSmartCollectionsImport() -> Bool {
        guard undoChange() else {
            smartCollectionsBackupError = errorText ?? "There is no change to undo"
            return false
        }
        finishSmartCollectionsBackupHistory("Undid the last change")
        return true
    }

    @discardableResult
    func redoSmartCollectionsImport() -> Bool {
        guard redoChange() else {
            smartCollectionsBackupError = errorText ?? "There is no change to redo"
            return false
        }
        finishSmartCollectionsBackupHistory("Redid the last change")
        return true
    }

    private func finishSmartCollectionsBackupHistory(_ message: String) {
        smartCollectionsBackupError = nil
        smartCollectionsBackupStatus = message
        if smartCollectionsImportPreview != nil {
            _ = refreshSmartCollectionsImport()
        }
    }
}
