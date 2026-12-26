import AppKit
import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var highlightReelButtonTitle: String {
        let count = highlightReelPreferences.reels.count
        return count == 0 ? "Highlight Reels" : "Reels (\(count))"
    }

    public var selectedHighlightReel: HighlightReel? {
        if let id = highlightReelPreferences.selectedReelID,
           let match = highlightReelPreferences.reels.first(where: { $0.id == id }) {
            return match
        }
        return highlightReelPreferences.reels.first
    }

    public var highlightReelSummary: HighlightReelSummary {
        HighlightReelEngine.summary(for: highlightReelPreferences)
    }

    public func presentHighlightReelStudio() {
        highlightReelErrorText = nil
        highlightReelStatusText = nil
        isHighlightReelPresented = true
        touch()
    }

    public func closeHighlightReelStudio() {
        isHighlightReelPresented = false
    }

    public func selectHighlightReel(_ id: UUID?) {
        highlightReelPreferences.selectedReelID = id
        persistHighlightReelPreferences()
        touch()
    }

    @discardableResult
    public func createHighlightReel(
        title: String,
        subtitle: String = "",
        category: HighlightReelCategory = .insights,
        defaultPlaybackRate: Double = 1.0,
        now: Date = Date()
    ) -> HighlightReel? {
        switch HighlightReelEngine.createReel(
            title: title,
            subtitle: subtitle,
            category: category,
            defaultPlaybackRate: defaultPlaybackRate,
            in: highlightReelPreferences,
            now: now
        ) {
        case .failure(let error):
            highlightReelStatusText = nil
            highlightReelErrorText = error.localizedDescription
            touch()
            return nil
        case .success(let result):
            highlightReelPreferences = result.preferences
            persistHighlightReelPreferences()
            highlightReelErrorText = nil
            highlightReelStatusText = "Created reel \"\(result.reel.title)\"."
            touch()
            return result.reel
        }
    }

    @discardableResult
    public func renameHighlightReel(
        id: UUID,
        title: String,
        subtitle: String = "",
        category: HighlightReelCategory,
        now: Date = Date()
    ) -> Bool {
        switch HighlightReelEngine.renameReel(
            id: id,
            title: title,
            subtitle: subtitle,
            category: category,
            in: highlightReelPreferences,
            now: now
        ) {
        case .failure(let error):
            highlightReelStatusText = nil
            highlightReelErrorText = error.localizedDescription
            touch()
            return false
        case .success(let updated):
            highlightReelPreferences = updated
            persistHighlightReelPreferences()
            highlightReelErrorText = nil
            highlightReelStatusText = "Updated highlight reel."
            touch()
            return true
        }
    }

    @discardableResult
    public func duplicateHighlightReel(id: UUID, now: Date = Date()) -> HighlightReel? {
        switch HighlightReelEngine.duplicateReel(id: id, in: highlightReelPreferences, now: now) {
        case .failure(let error):
            highlightReelStatusText = nil
            highlightReelErrorText = error.localizedDescription
            touch()
            return nil
        case .success(let result):
            highlightReelPreferences = result.preferences
            persistHighlightReelPreferences()
            highlightReelErrorText = nil
            highlightReelStatusText = "Duplicated as \"\(result.reel.title)\"."
            touch()
            return result.reel
        }
    }

    @discardableResult
    public func deleteHighlightReel(id: UUID) -> Bool {
        switch HighlightReelEngine.deleteReel(id: id, in: highlightReelPreferences) {
        case .failure(let error):
            highlightReelStatusText = nil
            highlightReelErrorText = error.localizedDescription
            touch()
            return false
        case .success(let updated):
            highlightReelPreferences = updated
            persistHighlightReelPreferences()
            highlightReelErrorText = nil
            highlightReelStatusText = "Deleted highlight reel."
            touch()
            return true
        }
    }

    @discardableResult
    public func addHighlightSegment(
        toReelID reelID: UUID,
        trackID: UUID,
        startTime: TimeInterval,
        endTime: TimeInterval,
        quoteText: String = "",
        speakerName: String = "",
        label: String = "",
        now: Date = Date()
    ) -> HighlightSegment? {
        guard let track = library.first(where: { $0.id == trackID }) else {
            highlightReelStatusText = nil
            highlightReelErrorText = "Track could not be found in library."
            touch()
            return nil
        }
        let showName = ShowIdentity.name(for: track) ?? ""
        switch HighlightReelEngine.addSegment(
            toReelID: reelID,
            trackID: track.id,
            trackTitle: displayTitle(for: track),
            showName: showName,
            trackDuration: track.duration > 0 ? track.duration : nil,
            startTime: startTime,
            endTime: endTime,
            quoteText: quoteText,
            speakerName: speakerName,
            label: label,
            in: highlightReelPreferences,
            now: now
        ) {
        case .failure(let error):
            highlightReelStatusText = nil
            highlightReelErrorText = error.localizedDescription
            touch()
            return nil
        case .success(let result):
            highlightReelPreferences = result.preferences
            persistHighlightReelPreferences()
            highlightReelErrorText = nil
            highlightReelStatusText = "Added highlight from \(displayTitle(for: track))."
            touch()
            return result.segment
        }
    }

    @discardableResult
    public func captureCurrentTrackHighlight(
        toReelID reelID: UUID,
        quoteText: String = "",
        speakerName: String = "",
        label: String = "",
        now: Date = Date()
    ) -> HighlightSegment? {
        guard let track = currentTrack else {
            highlightReelStatusText = nil
            highlightReelErrorText = "Play an episode first to capture a highlight."
            touch()
            return nil
        }
        let start = max(0, currentTime)
        let length = highlightReelPreferences.defaultCaptureLengthSeconds
        let rawEnd = start + length
        let end = track.duration > 0 ? min(track.duration, rawEnd) : rawEnd
        return addHighlightSegment(
            toReelID: reelID,
            trackID: track.id,
            startTime: start,
            endTime: end,
            quoteText: quoteText,
            speakerName: speakerName,
            label: label,
            now: now
        )
    }

    @discardableResult
    public func importBookmarksIntoHighlightReel(reelID: UUID, now: Date = Date()) -> Int {
        let lookup = Dictionary(uniqueKeysWithValues: library.map { ($0.id, $0) })
        switch HighlightReelEngine.importBookmarks(
            bookmarkStore.bookmarks,
            trackLookup: lookup,
            titleProvider: { [weak self] track in self?.displayTitle(for: track) ?? track.title },
            toReelID: reelID,
            clipLengthSeconds: highlightReelPreferences.defaultCaptureLengthSeconds,
            in: highlightReelPreferences,
            now: now
        ) {
        case .failure(let error):
            highlightReelStatusText = nil
            highlightReelErrorText = error.localizedDescription
            touch()
            return 0
        case .success(let result):
            highlightReelPreferences = result.preferences
            persistHighlightReelPreferences()
            highlightReelErrorText = nil
            highlightReelStatusText = "Imported \(result.importedCount) bookmark(s) into reel."
            touch()
            return result.importedCount
        }
    }

    @discardableResult
    public func removeHighlightSegment(segmentID: UUID, fromReelID reelID: UUID, now: Date = Date()) -> Bool {
        switch HighlightReelEngine.removeSegment(
            segmentID: segmentID,
            fromReelID: reelID,
            in: highlightReelPreferences,
            now: now
        ) {
        case .failure(let error):
            highlightReelStatusText = nil
            highlightReelErrorText = error.localizedDescription
            touch()
            return false
        case .success(let updated):
            highlightReelPreferences = updated
            persistHighlightReelPreferences()
            highlightReelErrorText = nil
            highlightReelStatusText = "Removed segment."
            touch()
            return true
        }
    }

    @discardableResult
    public func moveHighlightSegment(segmentID: UUID, inReelID reelID: UUID, direction: Int, now: Date = Date()) -> Bool {
        switch HighlightReelEngine.moveSegment(
            segmentID: segmentID,
            inReelID: reelID,
            direction: direction,
            in: highlightReelPreferences,
            now: now
        ) {
        case .failure(let error):
            highlightReelStatusText = nil
            highlightReelErrorText = error.localizedDescription
            touch()
            return false
        case .success(let updated):
            highlightReelPreferences = updated
            persistHighlightReelPreferences()
            highlightReelErrorText = nil
            touch()
            return true
        }
    }

    @discardableResult
    public func playHighlightSegment(_ segment: HighlightSegment) -> Bool {
        guard playFromLibrary(trackID: segment.trackID) else {
            highlightReelStatusText = nil
            highlightReelErrorText = "Could not start playback for \(segment.trackTitle)."
            touch()
            return false
        }
        _ = seek(to: segment.startTime)
        highlightReelErrorText = nil
        highlightReelStatusText = "Playing highlight at \(HighlightReelEngine.formatTimestamp(segment.startTime))."
        touch()
        return true
    }

    @discardableResult
    public func queueHighlightReelTracks(reelID: UUID) -> Int {
        guard let reel = highlightReelPreferences.reels.first(where: { $0.id == reelID }) else {
            highlightReelStatusText = nil
            highlightReelErrorText = HighlightReelError.reelNotFound.localizedDescription
            touch()
            return 0
        }
        guard !reel.segments.isEmpty else {
            highlightReelStatusText = nil
            highlightReelErrorText = HighlightReelError.emptyReel.localizedDescription
            touch()
            return 0
        }
        var seen = Set<UUID>()
        var queued = 0
        for segment in reel.segments {
            if seen.insert(segment.trackID).inserted {
                if enqueueFromLibrary(trackID: segment.trackID) {
                    queued += 1
                }
            }
        }
        highlightReelErrorText = nil
        highlightReelStatusText = "Queued \(queued) episode(s) from \"\(reel.title)\"."
        touch()
        return queued
    }

    @discardableResult
    public func copyHighlightReelMarkdown(reelID: UUID) -> String? {
        guard let reel = highlightReelPreferences.reels.first(where: { $0.id == reelID }) else {
            highlightReelStatusText = nil
            highlightReelErrorText = HighlightReelError.reelNotFound.localizedDescription
            touch()
            return nil
        }
        switch HighlightReelEngine.exportMarkdown(
            for: reel,
            includeTimestamps: highlightReelPreferences.includeTimestampsInExport
        ) {
        case .failure(let error):
            highlightReelStatusText = nil
            highlightReelErrorText = error.localizedDescription
            touch()
            return nil
        case .success(let markdown):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(markdown, forType: .string)
            highlightReelErrorText = nil
            highlightReelStatusText = "Copied reel Markdown to clipboard."
            touch()
            return markdown
        }
    }

    @discardableResult
    public func copyHighlightReelJSON(reelID: UUID) -> String? {
        guard let reel = highlightReelPreferences.reels.first(where: { $0.id == reelID }) else {
            highlightReelStatusText = nil
            highlightReelErrorText = HighlightReelError.reelNotFound.localizedDescription
            touch()
            return nil
        }
        switch HighlightReelEngine.exportJSON(for: reel) {
        case .failure(let error):
            highlightReelStatusText = nil
            highlightReelErrorText = error.localizedDescription
            touch()
            return nil
        case .success(let json):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(json, forType: .string)
            highlightReelErrorText = nil
            highlightReelStatusText = "Copied reel JSON to clipboard."
            touch()
            return json
        }
    }

    @discardableResult
    public func importHighlightReelJSON(_ jsonText: String, now: Date = Date()) -> HighlightReel? {
        switch HighlightReelEngine.importJSON(jsonText, into: highlightReelPreferences, now: now) {
        case .failure(let error):
            highlightReelStatusText = nil
            highlightReelErrorText = error.localizedDescription
            touch()
            return nil
        case .success(let result):
            highlightReelPreferences = result.preferences
            persistHighlightReelPreferences()
            highlightReelErrorText = nil
            highlightReelStatusText = "Imported reel \"\(result.reel.title)\"."
            touch()
            return result.reel
        }
    }

    public func setHighlightCaptureLength(_ seconds: Double) {
        highlightReelPreferences.defaultCaptureLengthSeconds = min(300.0, max(5.0, seconds.isFinite ? seconds : 30.0))
        persistHighlightReelPreferences()
        touch()
    }

    func persistHighlightReelPreferences() {
        guard libraryStore?.corruptionBackupURL == nil else { return }
        libraryStore?.saveHighlightReelPreferences(highlightReelPreferences)
    }
}
