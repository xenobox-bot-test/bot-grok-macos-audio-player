import Foundation
import AudioPlayerCore

public struct EpisodeLinkEditorTarget: Identifiable, Equatable {
    public let id: UUID
    public let trackID: UUID
    public let existingLinkID: UUID?

    public init(trackID: UUID, existingLinkID: UUID? = nil) {
        self.id = existingLinkID ?? UUID()
        self.trackID = trackID
        self.existingLinkID = existingLinkID
    }
}

extension PlayerViewModel {
    var presentTrackIDsForEpisodeLinks: Set<UUID> {
        Set(library.map(\.id)).union(Set(controller.playlist.tracks.map(\.id)))
    }

    func knownTrackForEpisodeLink(_ trackID: UUID) -> AudioTrack? {
        if let track = library.first(where: { $0.id == trackID }) {
            return track
        }
        return controller.playlist.tracks.first(where: { $0.id == trackID })
    }

    func persistEpisodeLinks() {
        libraryStore?.saveEpisodeLinks(episodeLinks)
    }

    func dropEpisodeLinksForTracksNoLongerPresent() {
        let kept = EpisodeLinkLog.prune(episodeLinks, keeping: presentTrackIDsForEpisodeLinks)
        if kept != episodeLinks {
            episodeLinks = kept
            persistEpisodeLinks()
        }
    }

    public var totalEpisodeLinkCount: Int {
        episodeLinks.count
    }

    public var episodeLinksSidebarTitle: String {
        totalEpisodeLinkCount == 0 ? "Saved Links" : "Saved Links (\(totalEpisodeLinkCount))"
    }

    public func episodeLinkCount(for trackID: UUID) -> Int {
        episodeLinks.filter { $0.trackID == trackID }.count
    }

    public func episodeLinks(for trackID: UUID) -> [EpisodeLink] {
        episodeLinks.filter { $0.trackID == trackID }
    }

    public func episodeLink(id: UUID) -> EpisodeLink? {
        episodeLinks.first { $0.id == id }
    }

    public func episodeLinkTrackTitle(_ link: EpisodeLink) -> String {
        guard let track = knownTrackForEpisodeLink(link.trackID) else {
            return "Unknown Track"
        }
        return displayTitle(for: track)
    }

    public var visibleEpisodeLinks: [EpisodeLink] {
        EpisodeLinkLog.filtered(
            episodeLinks,
            filter: episodeLinkFilter,
            currentTrackID: currentTrack?.id,
            search: episodeLinkSearchText,
            sort: episodeLinkSortOrder,
            trackTitle: { [self] trackID in
                guard let track = knownTrackForEpisodeLink(trackID) else { return nil }
                return displayTitle(for: track) + " " + track.title
            }
        )
    }

    @discardableResult
    public func selectEpisodeLinks() -> Bool {
        isEpisodeLinksSelected = true
        isListeningProfilesSelected = false
        isTimeBudgetsSelected = false
        selectedPlaylistID = nil
        selectedTrackTagKey = nil
        selectedSmartPlaylistID = nil
        podcastFeedSelection = nil
        selectedSavedLibrarySearchID = nil
        isAudioClipLibrarySelected = false
        isHiddenTracksSelected = false
        isListenLaterSelected = false
        isRenamedTracksSelected = false
        isListeningRemindersSelected = false
        touch()
        return true
    }

    public func clearEpisodeLinkStatus() {
        episodeLinkStatusText = nil
        episodeLinkErrorText = nil
        touch()
    }

    public func openEpisodeLinkEditor(for trackID: UUID, existingLinkID: UUID? = nil) {
        episodeLinkErrorText = nil
        episodeLinkEditorTarget = EpisodeLinkEditorTarget(trackID: trackID, existingLinkID: existingLinkID)
        touch()
    }

    public func openEpisodeLinkImportSheet(for trackID: UUID) {
        episodeLinkErrorText = nil
        episodeLinkImportTargetTrackID = trackID
        touch()
    }

    @discardableResult
    public func addEpisodeLink(
        for trackID: UUID,
        title: String,
        urlString: String,
        timestamp: TimeInterval? = nil,
        category: EpisodeLinkCategory = .resource,
        note: String = ""
    ) -> UUID? {
        guard presentTrackIDsForEpisodeLinks.contains(trackID) else {
            episodeLinkErrorText = EpisodeLinkError.trackMissing.message
            touch()
            return nil
        }
        switch EpisodeLinkLog.add(
            to: episodeLinks,
            trackID: trackID,
            title: title,
            urlString: urlString,
            timestamp: timestamp,
            category: category,
            note: note,
            now: currentDate()
        ) {
        case .success(let result):
            episodeLinks = result.links
            persistEpisodeLinks()
            episodeLinkErrorText = nil
            episodeLinkStatusText = "Saved link \(result.link.title)"
            touch()
            return result.link.id
        case .failure(let error):
            episodeLinkErrorText = error.message
            touch()
            return nil
        }
    }

    @discardableResult
    public func updateEpisodeLink(
        id: UUID,
        title: String,
        urlString: String,
        timestamp: TimeInterval?,
        category: EpisodeLinkCategory,
        note: String
    ) -> Bool {
        switch EpisodeLinkLog.update(
            in: episodeLinks,
            id: id,
            title: title,
            urlString: urlString,
            timestamp: timestamp,
            category: category,
            note: note,
            now: currentDate()
        ) {
        case .success(let result):
            episodeLinks = result.links
            persistEpisodeLinks()
            episodeLinkErrorText = nil
            episodeLinkStatusText = "Updated link \(result.link.title)"
            touch()
            return true
        case .failure(let error):
            episodeLinkErrorText = error.message
            touch()
            return false
        }
    }

    @discardableResult
    public func deleteEpisodeLink(id: UUID) -> Bool {
        let removedTitle = episodeLink(id: id)?.title
        switch EpisodeLinkLog.remove(from: episodeLinks, id: id) {
        case .success(let updated):
            episodeLinks = updated
            persistEpisodeLinks()
            episodeLinkErrorText = nil
            if let removedTitle {
                episodeLinkStatusText = "Deleted link \(removedTitle)"
            }
            touch()
            return true
        case .failure(let error):
            episodeLinkErrorText = error.message
            touch()
            return false
        }
    }

    @discardableResult
    public func deleteAllEpisodeLinks(for trackID: UUID) -> Int {
        let before = episodeLinks.count
        let updated = EpisodeLinkLog.removeAll(forTrackID: trackID, from: episodeLinks)
        let removed = before - updated.count
        guard removed > 0 else { return 0 }
        episodeLinks = updated
        persistEpisodeLinks()
        episodeLinkErrorText = nil
        episodeLinkStatusText = removed == 1 ? "Deleted 1 saved link" : "Deleted \(removed) saved links"
        touch()
        return removed
    }

    @discardableResult
    public func importEpisodeLinksFromShowNotes(
        for trackID: UUID,
        text: String,
        defaultCategory: EpisodeLinkCategory = .resource
    ) -> Int {
        guard presentTrackIDsForEpisodeLinks.contains(trackID) else {
            episodeLinkErrorText = EpisodeLinkError.trackMissing.message
            touch()
            return 0
        }
        switch EpisodeLinkLog.importFromShowNotes(
            into: episodeLinks,
            trackID: trackID,
            text: text,
            defaultCategory: defaultCategory,
            now: currentDate()
        ) {
        case .success(let result):
            episodeLinks = result.links
            persistEpisodeLinks()
            episodeLinkErrorText = nil
            if result.addedCount == 0 {
                episodeLinkStatusText = "All \(result.skippedCount) links were already saved"
            } else if result.skippedCount > 0 {
                episodeLinkStatusText = "Imported \(result.addedCount) links (\(result.skippedCount) skipped)"
            } else {
                episodeLinkStatusText = result.addedCount == 1 ? "Imported 1 link" : "Imported \(result.addedCount) links"
            }
            touch()
            return result.addedCount
        case .failure(let error):
            episodeLinkErrorText = error.message
            touch()
            return 0
        }
    }

    @discardableResult
    public func playEpisodeLinkTimestamp(id: UUID) -> Bool {
        guard let link = episodeLink(id: id) else {
            episodeLinkErrorText = EpisodeLinkError.linkNotFound.message
            touch()
            return false
        }
        guard let track = knownTrackForEpisodeLink(link.trackID) else {
            episodeLinkErrorText = EpisodeLinkError.trackMissing.message
            touch()
            return false
        }
        let started = playFromLibrary(trackID: track.id)
        guard started else { return false }
        if let timestamp = link.timestamp {
            _ = seek(to: timestamp)
        }
        episodeLinkErrorText = nil
        touch()
        return true
    }

    public var episodeLinksEmptyText: String {
        if episodeLinks.isEmpty {
            return "No saved links yet. Add a link or paste show notes to extract references."
        }
        if !episodeLinkSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "No saved links match your search."
        }
        switch episodeLinkFilter {
        case .all:
            return "No saved links."
        case .currentTrack:
            return "No saved links for the current track."
        case .withTimestamp:
            return "No timestamped links."
        default:
            return "No \(episodeLinkFilter.title.lowercased()) links."
        }
    }

    public var episodeLinksSummaryText: String {
        let shown = visibleEpisodeLinks.count
        let total = episodeLinks.count
        return "\(shown) of \(total) links"
    }
}
