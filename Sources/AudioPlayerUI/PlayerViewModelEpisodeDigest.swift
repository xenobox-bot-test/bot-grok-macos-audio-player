import AppKit
import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    var episodeDigestInputs: [EpisodeDigestItemInput] {
        let ratingsByTrack = Dictionary(
            trackRatings.map { ($0.trackID, $0.stars) },
            uniquingKeysWith: { _, latest in latest }
        )
        let notesByTrack = Dictionary(
            episodeNotes.map { ($0.trackID, $0.text) },
            uniquingKeysWith: { _, latest in latest }
        )
        let lastPlayedByTrack = Dictionary(
            listeningHistory.map { ($0.trackID, $0.lastPlayedAt) },
            uniquingKeysWith: { lhs, rhs in max(lhs, rhs) }
        )

        return library.map { track in
            let tagsForTrack = trackTags
                .filter { $0.trackID == track.id }
                .map(\.name)
            let linksForTrack = episodeLinks
                .filter { $0.trackID == track.id }
            return EpisodeDigestItemInput(
                trackID: track.id,
                title: displayTitle(for: track),
                showKey: ShowIdentity.key(for: track) ?? "__ungrouped__",
                showName: ShowIdentity.name(for: track) ?? "Single Episodes",
                duration: track.duration,
                rating: ratingsByTrack[track.id],
                listeningStatus: listeningStatus(for: track.id),
                lastPlayedAt: lastPlayedByTrack[track.id],
                chapters: ChapterIndex.chapters(chapters, for: track.id),
                bookmarks: bookmarkStore.bookmarks(for: track.id),
                noteText: notesByTrack[track.id],
                links: linksForTrack,
                tags: tagsForTrack,
                isHidden: isTrackHidden(track.id)
            )
        }
    }

    public var episodeDigestAvailableShows: [(key: String, name: String)] {
        var seen: [String: String] = [:]
        for input in episodeDigestInputs where !input.isHidden {
            if seen[input.showKey] == nil {
                seen[input.showKey] = input.showName
            }
        }
        return seen
            .map { (key: $0.key, name: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public var episodeDigestButtonTitle: String {
        "Digest"
    }

    public func presentEpisodeDigest(now: Date = Date()) {
        episodeDigestErrorText = nil
        episodeDigestStatusText = nil
        if episodeDigestPreferences.selectedShowKey == nil,
           let firstShow = episodeDigestAvailableShows.first {
            episodeDigestPreferences.selectedShowKey = firstShow.key
        }
        refreshEpisodeDigestPreview(now: now)
        isEpisodeDigestPresented = true
        touch()
    }

    public func closeEpisodeDigest() {
        isEpisodeDigestPresented = false
    }

    @discardableResult
    public func refreshEpisodeDigestPreview(now: Date = Date()) -> EpisodeDigestOutput {
        let matched = EpisodeDigestBuilder.filterItems(
            episodeDigestInputs,
            scope: episodeDigestPreferences.selectedScope,
            currentTrackID: currentTrack?.id,
            selectedShowKey: episodeDigestPreferences.selectedShowKey,
            customTrackIDs: episodeDigestCustomTrackIDs,
            sortNewestFirst: episodeDigestPreferences.sortNewestFirst
        )
        let output = EpisodeDigestBuilder.build(
            items: matched,
            format: episodeDigestPreferences.selectedFormat,
            sections: episodeDigestPreferences.sections,
            generatedAt: now
        )
        episodeDigestOutput = output
        touch()
        return output
    }

    public func setEpisodeDigestFormat(_ format: EpisodeDigestFormat, now: Date = Date()) {
        episodeDigestPreferences.selectedFormat = format
        persistEpisodeDigestPreferences()
        refreshEpisodeDigestPreview(now: now)
    }

    public func setEpisodeDigestScope(_ scope: EpisodeDigestScope, now: Date = Date()) {
        episodeDigestPreferences.selectedScope = scope
        if scope == .selectedShow && episodeDigestPreferences.selectedShowKey == nil {
            episodeDigestPreferences.selectedShowKey = episodeDigestAvailableShows.first?.key
        }
        persistEpisodeDigestPreferences()
        refreshEpisodeDigestPreview(now: now)
    }

    public func setEpisodeDigestSelectedShowKey(_ showKey: String?, now: Date = Date()) {
        episodeDigestPreferences.selectedShowKey = showKey
        persistEpisodeDigestPreferences()
        refreshEpisodeDigestPreview(now: now)
    }

    public func setEpisodeDigestSections(_ sections: EpisodeDigestSectionOptions, now: Date = Date()) {
        episodeDigestPreferences.sections = sections
        persistEpisodeDigestPreferences()
        refreshEpisodeDigestPreview(now: now)
    }

    public func setEpisodeDigestSortNewestFirst(_ newestFirst: Bool, now: Date = Date()) {
        episodeDigestPreferences.sortNewestFirst = newestFirst
        persistEpisodeDigestPreferences()
        refreshEpisodeDigestPreview(now: now)
    }

    public func toggleEpisodeDigestCustomTrack(_ trackID: UUID, now: Date = Date()) {
        if episodeDigestCustomTrackIDs.contains(trackID) {
            episodeDigestCustomTrackIDs.remove(trackID)
        } else {
            episodeDigestCustomTrackIDs.insert(trackID)
        }
        refreshEpisodeDigestPreview(now: now)
    }

    @discardableResult
    public func saveEpisodeDigestPreset(name: String) -> EpisodeDigestPreset? {
        switch EpisodeDigestBuilder.savePreset(
            name: name,
            format: episodeDigestPreferences.selectedFormat,
            scope: episodeDigestPreferences.selectedScope,
            sections: episodeDigestPreferences.sections,
            sortNewestFirst: episodeDigestPreferences.sortNewestFirst,
            existing: episodeDigestPreferences.presets
        ) {
        case .failure(let error):
            episodeDigestStatusText = nil
            episodeDigestErrorText = error.localizedDescription
            touch()
            return nil
        case .success(let preset):
            episodeDigestPreferences.presets.append(preset)
            persistEpisodeDigestPreferences()
            episodeDigestErrorText = nil
            episodeDigestStatusText = "Saved digest preset \(preset.name)."
            touch()
            return preset
        }
    }

    @discardableResult
    public func applyEpisodeDigestPreset(id: UUID, now: Date = Date()) -> Bool {
        guard let preset = episodeDigestPreferences.presets.first(where: { $0.id == id }) else {
            return false
        }
        episodeDigestPreferences.selectedFormat = preset.format
        episodeDigestPreferences.selectedScope = preset.scope
        episodeDigestPreferences.sections = preset.sections
        episodeDigestPreferences.sortNewestFirst = preset.sortNewestFirst
        persistEpisodeDigestPreferences()
        refreshEpisodeDigestPreview(now: now)
        episodeDigestErrorText = nil
        episodeDigestStatusText = "Applied preset \(preset.name)."
        touch()
        return true
    }

    public func deleteEpisodeDigestPreset(id: UUID) {
        episodeDigestPreferences.presets.removeAll { $0.id == id }
        persistEpisodeDigestPreferences()
        episodeDigestErrorText = nil
        episodeDigestStatusText = "Deleted digest preset."
        touch()
    }

    @discardableResult
    public func copyEpisodeDigestToClipboard(now: Date = Date()) -> String? {
        let output = refreshEpisodeDigestPreview(now: now)
        guard output.includedEpisodeCount > 0 else {
            episodeDigestStatusText = nil
            episodeDigestErrorText = EpisodeDigestError.noMatchingEpisodes.localizedDescription
            touch()
            return nil
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(output.renderedText, forType: .string)
        episodeDigestErrorText = nil
        episodeDigestStatusText = "Copied \(output.format.displayName) digest (\(output.includedEpisodeCount) episode(s)) to clipboard."
        touch()
        return output.renderedText
    }

    @discardableResult
    public func exportEpisodeDigest(to url: URL, now: Date = Date()) -> Result<URL, EpisodeDigestError> {
        let output = refreshEpisodeDigestPreview(now: now)
        guard output.includedEpisodeCount > 0 else {
            episodeDigestStatusText = nil
            episodeDigestErrorText = EpisodeDigestError.noMatchingEpisodes.localizedDescription
            touch()
            return .failure(.noMatchingEpisodes)
        }
        do {
            try output.renderedText.write(to: url, atomically: true, encoding: .utf8)
            episodeDigestErrorText = nil
            episodeDigestStatusText = "Exported digest to \(url.lastPathComponent)."
            touch()
            return .success(url)
        } catch {
            let digestError = EpisodeDigestError.writeFailed(error.localizedDescription)
            episodeDigestStatusText = nil
            episodeDigestErrorText = digestError.localizedDescription
            touch()
            return .failure(digestError)
        }
    }

    func persistEpisodeDigestPreferences() {
        guard libraryStore?.corruptionBackupURL == nil else { return }
        libraryStore?.saveEpisodeDigestPreferences(episodeDigestPreferences)
    }
}
