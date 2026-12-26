import AppKit
import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var opmlCatalogButtonTitle: String {
        let count = opmlCatalogPreferences.entries.count
        return count == 0 ? "OPML Catalog" : "OPML (\(count))"
    }

    public var opmlCatalogFolders: [String] {
        OPMLCatalogEngine.folderNames(from: opmlCatalogPreferences.entries)
    }

    public var visibleOPMLEntries: [OPMLSubscriptionEntry] {
        OPMLCatalogEngine.filteredEntries(
            preferences: opmlCatalogPreferences,
            searchText: opmlCatalogSearchText
        )
    }

    public func presentOPMLCatalog() {
        opmlCatalogErrorText = nil
        opmlCatalogStatusText = nil
        refreshOPMLCatalogAudit()
        isOPMLCatalogPresented = true
        touch()
    }

    public func closeOPMLCatalog() {
        isOPMLCatalogPresented = false
    }

    public func refreshOPMLCatalogAudit() {
        let knownShowKeys = Set(library.compactMap { ShowIdentity.key(for: $0) })
        opmlCatalogAuditIssues = OPMLCatalogEngine.auditCatalog(
            entries: opmlCatalogPreferences.entries,
            knownShowKeys: knownShowKeys
        )
        touch()
    }

    @discardableResult
    public func addOPMLSubscription(
        title: String,
        feedURL: String,
        siteURL: String = "",
        folderName: String = "",
        notes: String = "",
        now: Date = Date()
    ) -> OPMLSubscriptionEntry? {
        let matchedShowKey = library.first { track in
            guard let name = ShowIdentity.name(for: track) else { return false }
            return name.caseInsensitiveCompare(title.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame
        }.flatMap { ShowIdentity.key(for: $0) }

        switch OPMLCatalogEngine.addEntry(
            title: title,
            feedURL: feedURL,
            siteURL: siteURL,
            folderName: folderName,
            notes: notes,
            linkedShowKey: matchedShowKey,
            in: opmlCatalogPreferences,
            now: now
        ) {
        case .failure(let error):
            opmlCatalogStatusText = nil
            opmlCatalogErrorText = error.localizedDescription
            touch()
            return nil
        case .success(let result):
            opmlCatalogPreferences = result.preferences
            persistOPMLCatalogPreferences()
            refreshOPMLCatalogAudit()
            opmlCatalogErrorText = nil
            opmlCatalogStatusText = "Added subscription \"\(result.entry.title)\"."
            touch()
            return result.entry
        }
    }

    @discardableResult
    public func toggleOPMLSubscriptionMuted(id: UUID, now: Date = Date()) -> Bool {
        switch OPMLCatalogEngine.toggleMuted(id: id, in: opmlCatalogPreferences, now: now) {
        case .failure(let error):
            opmlCatalogStatusText = nil
            opmlCatalogErrorText = error.localizedDescription
            touch()
            return false
        case .success(let updated):
            opmlCatalogPreferences = updated
            persistOPMLCatalogPreferences()
            opmlCatalogErrorText = nil
            opmlCatalogStatusText = "Updated subscription mute state."
            touch()
            return true
        }
    }

    @discardableResult
    public func deleteOPMLSubscription(id: UUID) -> Bool {
        switch OPMLCatalogEngine.deleteEntry(id: id, in: opmlCatalogPreferences) {
        case .failure(let error):
            opmlCatalogStatusText = nil
            opmlCatalogErrorText = error.localizedDescription
            touch()
            return false
        case .success(let updated):
            opmlCatalogPreferences = updated
            persistOPMLCatalogPreferences()
            refreshOPMLCatalogAudit()
            opmlCatalogErrorText = nil
            opmlCatalogStatusText = "Removed subscription."
            touch()
            return true
        }
    }

    @discardableResult
    public func previewOPMLImport(_ opmlXML: String, now: Date = Date()) -> OPMLImportPreview? {
        switch OPMLCatalogEngine.previewImport(opmlXML: opmlXML, existing: opmlCatalogPreferences, now: now) {
        case .failure(let error):
            opmlCatalogStatusText = nil
            opmlCatalogErrorText = error.localizedDescription
            touch()
            return nil
        case .success(let preview):
            opmlCatalogErrorText = nil
            opmlCatalogStatusText = "Parsed \(preview.totalParsed) feed(s): \(preview.newEntries.count) new, \(preview.duplicateFeedURLs.count) duplicate."
            touch()
            return preview
        }
    }

    @discardableResult
    public func importOPMLCatalog(_ opmlXML: String, now: Date = Date()) -> OPMLImportPreview? {
        switch OPMLCatalogEngine.applyImport(opmlXML: opmlXML, into: opmlCatalogPreferences, now: now) {
        case .failure(let error):
            opmlCatalogStatusText = nil
            opmlCatalogErrorText = error.localizedDescription
            touch()
            return nil
        case .success(let result):
            opmlCatalogPreferences = result.preferences
            _ = autoLinkOPMLSubscriptionsToLibrary(now: now)
            persistOPMLCatalogPreferences()
            refreshOPMLCatalogAudit()
            opmlCatalogErrorText = nil
            opmlCatalogStatusText = "Imported \(result.preview.newEntries.count) new subscription(s) (\(result.preview.duplicateFeedURLs.count) skipped)."
            touch()
            return result.preview
        }
    }

    @discardableResult
    public func autoLinkOPMLSubscriptionsToLibrary(now: Date = Date()) -> Int {
        var seen: Set<String> = []
        var knownShows: [(key: String, name: String)] = []
        for track in library {
            if let key = ShowIdentity.key(for: track),
               let name = ShowIdentity.name(for: track),
               seen.insert(key).inserted {
                knownShows.append((key: key, name: name))
            }
        }
        let result = OPMLCatalogEngine.autoLinkLocalShows(
            knownShows: knownShows,
            in: opmlCatalogPreferences,
            now: now
        )
        opmlCatalogPreferences = result.preferences
        persistOPMLCatalogPreferences()
        refreshOPMLCatalogAudit()
        opmlCatalogErrorText = nil
        opmlCatalogStatusText = "Linked \(result.linkedCount) subscription(s) to local shows."
        touch()
        return result.linkedCount
    }

    @discardableResult
    public func queueUnplayedEpisodesForOPMLEntry(id: UUID) -> Int {
        guard let entry = opmlCatalogPreferences.entries.first(where: { $0.id == id }) else {
            opmlCatalogStatusText = nil
            opmlCatalogErrorText = OPMLCatalogError.entryNotFound.localizedDescription
            touch()
            return 0
        }
        guard let showKey = entry.linkedShowKey else {
            opmlCatalogStatusText = nil
            opmlCatalogErrorText = "Link \"\(entry.title)\" to a local show first."
            touch()
            return 0
        }
        let matching = library.filter {
            ShowIdentity.key(for: $0) == showKey && listeningStatus(for: $0.id) != .played
        }
        var queued = 0
        for track in matching {
            if enqueueFromLibrary(trackID: track.id) {
                queued += 1
            }
        }
        opmlCatalogErrorText = nil
        opmlCatalogStatusText = "Queued \(queued) unplayed episode(s) for \(entry.title)."
        touch()
        return queued
    }

    @discardableResult
    public func copyOPMLCatalogXML() -> String? {
        switch OPMLCatalogEngine.exportOPML(from: opmlCatalogPreferences) {
        case .failure(let error):
            opmlCatalogStatusText = nil
            opmlCatalogErrorText = error.localizedDescription
            touch()
            return nil
        case .success(let xml):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(xml, forType: .string)
            opmlCatalogErrorText = nil
            opmlCatalogStatusText = "Copied OPML 2.0 XML to clipboard."
            touch()
            return xml
        }
    }

    public func setOPMLSelectedFolder(_ folder: String?) {
        opmlCatalogPreferences.selectedFolder = folder
        persistOPMLCatalogPreferences()
        touch()
    }

    public func setOPMLSortOrder(_ order: OPMLCatalogSortOrder) {
        opmlCatalogPreferences.sortOrder = order
        persistOPMLCatalogPreferences()
        touch()
    }

    public func setOPMLExcludeMutedFromExport(_ exclude: Bool) {
        opmlCatalogPreferences.excludeMutedFromExport = exclude
        persistOPMLCatalogPreferences()
        touch()
    }

    func persistOPMLCatalogPreferences() {
        guard libraryStore?.corruptionBackupURL == nil else { return }
        libraryStore?.saveOPMLCatalogPreferences(opmlCatalogPreferences)
    }
}
