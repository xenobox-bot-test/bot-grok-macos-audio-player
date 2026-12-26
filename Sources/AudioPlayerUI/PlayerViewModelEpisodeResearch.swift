import AppKit
import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var episodeResearchButtonTitle: String {
        let count = episodeResearchPreferences.items.count
        return count == 0 ? "Research" : "Research (\(count))"
    }

    public var visibleEpisodeResearchItems: [ResearchNoteItem] {
        EpisodeResearchEngine.filteredItems(
            preferences: episodeResearchPreferences,
            searchText: episodeResearchSearchText
        )
    }

    public var episodeResearchStats: ResearchWorkspaceStats {
        EpisodeResearchEngine.stats(for: episodeResearchPreferences.items)
    }

    public func presentEpisodeResearch() {
        episodeResearchErrorText = nil
        episodeResearchStatusText = nil
        isEpisodeResearchPresented = true
        touch()
    }

    public func closeEpisodeResearch() {
        isEpisodeResearchPresented = false
    }

    @discardableResult
    public func addEpisodeResearchItem(
        trackID: UUID,
        timestampSeconds: TimeInterval,
        kind: ResearchItemKind = .claim,
        priority: ResearchPriority = .medium,
        headline: String,
        detail: String = "",
        sourceURLString: String = "",
        tagsText: String = "",
        now: Date = Date()
    ) -> ResearchNoteItem? {
        guard let track = library.first(where: { $0.id == trackID }) else {
            episodeResearchStatusText = nil
            episodeResearchErrorText = "Track could not be found in library."
            touch()
            return nil
        }
        let showName = ShowIdentity.name(for: track) ?? ""
        switch EpisodeResearchEngine.addItem(
            trackID: track.id,
            trackTitle: displayTitle(for: track),
            showName: showName,
            timestampSeconds: timestampSeconds,
            kind: kind,
            priority: priority,
            headline: headline,
            detail: detail,
            sourceURLString: sourceURLString,
            tags: EpisodeResearchEngine.parseTagString(tagsText),
            in: episodeResearchPreferences,
            now: now
        ) {
        case .failure(let error):
            episodeResearchStatusText = nil
            episodeResearchErrorText = error.localizedDescription
            touch()
            return nil
        case .success(let result):
            episodeResearchPreferences = result.preferences
            persistEpisodeResearchPreferences()
            episodeResearchErrorText = nil
            episodeResearchStatusText = "Saved research item for \(displayTitle(for: track))."
            touch()
            return result.item
        }
    }

    @discardableResult
    public func captureCurrentTrackResearchItem(
        kind: ResearchItemKind = .claim,
        priority: ResearchPriority = .medium,
        headline: String,
        detail: String = "",
        sourceURLString: String = "",
        tagsText: String = "",
        now: Date = Date()
    ) -> ResearchNoteItem? {
        guard let track = currentTrack else {
            episodeResearchStatusText = nil
            episodeResearchErrorText = "Play an episode first to anchor a research note at the current timestamp."
            touch()
            return nil
        }
        return addEpisodeResearchItem(
            trackID: track.id,
            timestampSeconds: max(0, currentTime),
            kind: kind,
            priority: priority,
            headline: headline,
            detail: detail,
            sourceURLString: sourceURLString,
            tagsText: tagsText,
            now: now
        )
    }

    @discardableResult
    public func setEpisodeResearchStatus(
        id: UUID,
        status: ResearchVerificationStatus,
        now: Date = Date()
    ) -> Bool {
        switch EpisodeResearchEngine.setStatus(id: id, status: status, in: episodeResearchPreferences, now: now) {
        case .failure(let error):
            episodeResearchStatusText = nil
            episodeResearchErrorText = error.localizedDescription
            touch()
            return false
        case .success(let updated):
            episodeResearchPreferences = updated
            persistEpisodeResearchPreferences()
            episodeResearchErrorText = nil
            episodeResearchStatusText = "Updated status to \(status.displayName)."
            touch()
            return true
        }
    }

    @discardableResult
    public func cycleEpisodeResearchStatus(id: UUID, now: Date = Date()) -> Bool {
        switch EpisodeResearchEngine.cycleStatus(id: id, in: episodeResearchPreferences, now: now) {
        case .failure(let error):
            episodeResearchStatusText = nil
            episodeResearchErrorText = error.localizedDescription
            touch()
            return false
        case .success(let updated):
            episodeResearchPreferences = updated
            persistEpisodeResearchPreferences()
            episodeResearchErrorText = nil
            episodeResearchStatusText = "Updated research status."
            touch()
            return true
        }
    }

    @discardableResult
    public func deleteEpisodeResearchItem(id: UUID) -> Bool {
        switch EpisodeResearchEngine.deleteItem(id: id, in: episodeResearchPreferences) {
        case .failure(let error):
            episodeResearchStatusText = nil
            episodeResearchErrorText = error.localizedDescription
            touch()
            return false
        case .success(let updated):
            episodeResearchPreferences = updated
            persistEpisodeResearchPreferences()
            episodeResearchErrorText = nil
            episodeResearchStatusText = "Deleted research item."
            touch()
            return true
        }
    }

    @discardableResult
    public func jumpToResearchItem(_ item: ResearchNoteItem) -> Bool {
        guard playFromLibrary(trackID: item.trackID) else {
            episodeResearchStatusText = nil
            episodeResearchErrorText = "Could not play \(item.trackTitle)."
            touch()
            return false
        }
        _ = seek(to: item.timestampSeconds)
        episodeResearchErrorText = nil
        episodeResearchStatusText = "Jumped to \(item.formattedTimestamp) in \(item.trackTitle)."
        touch()
        return true
    }

    public func setEpisodeResearchStatusFilter(_ status: ResearchVerificationStatus?) {
        episodeResearchPreferences.statusFilter = status
        persistEpisodeResearchPreferences()
        touch()
    }

    public func setEpisodeResearchKindFilter(_ kind: ResearchItemKind?) {
        episodeResearchPreferences.kindFilter = kind
        persistEpisodeResearchPreferences()
        touch()
    }

    public func setEpisodeResearchSortOrder(_ order: ResearchSortOrder) {
        episodeResearchPreferences.sortOrder = order
        persistEpisodeResearchPreferences()
        touch()
    }

    @discardableResult
    public func copyEpisodeResearchMarkdown() -> String? {
        switch EpisodeResearchEngine.exportMarkdown(items: visibleEpisodeResearchItems) {
        case .failure(let error):
            episodeResearchStatusText = nil
            episodeResearchErrorText = error.localizedDescription
            touch()
            return nil
        case .success(let markdown):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(markdown, forType: .string)
            episodeResearchErrorText = nil
            episodeResearchStatusText = "Copied research Markdown to clipboard."
            touch()
            return markdown
        }
    }

    @discardableResult
    public func copyEpisodeResearchCSV() -> String? {
        switch EpisodeResearchEngine.exportCSV(items: visibleEpisodeResearchItems) {
        case .failure(let error):
            episodeResearchStatusText = nil
            episodeResearchErrorText = error.localizedDescription
            touch()
            return nil
        case .success(let csv):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(csv, forType: .string)
            episodeResearchErrorText = nil
            episodeResearchStatusText = "Copied research CSV to clipboard."
            touch()
            return csv
        }
    }

    @discardableResult
    public func copyEpisodeResearchJSON() -> String? {
        switch EpisodeResearchEngine.exportJSON(from: episodeResearchPreferences) {
        case .failure(let error):
            episodeResearchStatusText = nil
            episodeResearchErrorText = error.localizedDescription
            touch()
            return nil
        case .success(let json):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(json, forType: .string)
            episodeResearchErrorText = nil
            episodeResearchStatusText = "Copied research JSON to clipboard."
            touch()
            return json
        }
    }

    @discardableResult
    public func importEpisodeResearchJSON(_ jsonText: String, now: Date = Date()) -> Int? {
        switch EpisodeResearchEngine.importJSON(jsonText, into: episodeResearchPreferences, now: now) {
        case .failure(let error):
            episodeResearchStatusText = nil
            episodeResearchErrorText = error.localizedDescription
            touch()
            return nil
        case .success(let result):
            episodeResearchPreferences = result.preferences
            persistEpisodeResearchPreferences()
            episodeResearchErrorText = nil
            episodeResearchStatusText = "Imported \(result.importedCount) research item(s)."
            touch()
            return result.importedCount
        }
    }

    func persistEpisodeResearchPreferences() {
        guard libraryStore?.corruptionBackupURL == nil else { return }
        libraryStore?.saveEpisodeResearchPreferences(episodeResearchPreferences)
    }
}
