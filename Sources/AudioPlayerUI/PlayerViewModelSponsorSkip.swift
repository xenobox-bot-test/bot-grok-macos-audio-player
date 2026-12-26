import AppKit
import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var sponsorSkipButtonTitle: String {
        let count = currentTrackSponsorSegments.count
        if count > 0 {
            return "Ad Skip (\(count))"
        }
        return "Ad Skip"
    }

    public var currentTrackSponsorSegments: [SponsorSegment] {
        guard let trackID = currentTrack?.id else { return [] }
        return SponsorSegmentEngine.segments(for: trackID, in: sponsorSkipPreferences)
    }

    public var sponsorSkipSummary: SponsorSkipSummary {
        SponsorSegmentEngine.summary(for: currentTrack?.id, preferences: sponsorSkipPreferences)
    }

    public var currentTrackEffectiveDuration: TimeInterval {
        guard let track = currentTrack else { return 0 }
        return SponsorSegmentEngine.effectiveDuration(
            for: track.id,
            rawDuration: track.duration,
            preferences: sponsorSkipPreferences
        )
    }

    public func presentSponsorSkip() {
        sponsorSkipErrorText = nil
        sponsorSkipStatusText = nil
        isSponsorSkipPresented = true
        touch()
    }

    public func closeSponsorSkip() {
        isSponsorSkipPresented = false
    }

    public func setSponsorAutoSkipEnabled(_ enabled: Bool) {
        sponsorSkipPreferences.isAutoSkipEnabled = enabled
        persistSponsorSkipPreferences()
        sponsorSkipErrorText = nil
        sponsorSkipStatusText = enabled ? "Sponsor auto-skip enabled" : "Sponsor auto-skip paused"
        touch()
    }

    public func toggleSponsorCategory(_ category: SponsorSegmentCategory) {
        if let index = sponsorSkipPreferences.enabledCategories.firstIndex(of: category) {
            sponsorSkipPreferences.enabledCategories.remove(at: index)
        } else {
            sponsorSkipPreferences.enabledCategories.append(category)
        }
        persistSponsorSkipPreferences()
        sponsorSkipErrorText = nil
        touch()
    }

    @discardableResult
    public func addSponsorSegmentForCurrentTrack(
        startText: String,
        endText: String,
        category: SponsorSegmentCategory,
        label: String,
        now: Date = Date()
    ) -> SponsorSegment? {
        guard let track = currentTrack else {
            sponsorSkipStatusText = nil
            sponsorSkipErrorText = "Play or load an episode first to add a segment."
            touch()
            return nil
        }
        guard let startTime = SponsorSegmentEngine.parseTimestamp(startText),
              let endTime = SponsorSegmentEngine.parseTimestamp(endText) else {
            sponsorSkipStatusText = nil
            sponsorSkipErrorText = "Enter valid start and end times (for example 1:30 or 90)."
            touch()
            return nil
        }
        let result = SponsorSegmentEngine.validateAndCreateSegment(
            trackID: track.id,
            startTime: startTime,
            endTime: endTime,
            trackDuration: track.duration,
            category: category,
            label: label,
            existing: sponsorSkipPreferences.segments,
            now: now
        )
        switch result {
        case .failure(let error):
            sponsorSkipStatusText = nil
            sponsorSkipErrorText = error.localizedDescription
            touch()
            return nil
        case .success(let segment):
            sponsorSkipPreferences.segments.append(segment)
            sponsorSkipPreferences = SponsorSkipPreferences(
                isAutoSkipEnabled: sponsorSkipPreferences.isAutoSkipEnabled,
                enabledCategories: sponsorSkipPreferences.enabledCategories,
                chapterTitleKeywords: sponsorSkipPreferences.chapterTitleKeywords,
                segments: sponsorSkipPreferences.segments,
                totalSkippedSeconds: sponsorSkipPreferences.totalSkippedSeconds,
                totalSkipCount: sponsorSkipPreferences.totalSkipCount
            )
            persistSponsorSkipPreferences()
            sponsorSkipErrorText = nil
            sponsorSkipStatusText = "Added \(segment.displayTitle) (\(SponsorSegmentEngine.formatTimestamp(segment.startTime)) - \(SponsorSegmentEngine.formatTimestamp(segment.endTime)))"
            touch()
            return segment
        }
    }

    @discardableResult
    public func detectSponsorSegmentsFromCurrentTrackChapters(now: Date = Date()) -> Int {
        guard let track = currentTrack else {
            sponsorSkipStatusText = nil
            sponsorSkipErrorText = "Play or load an episode first to scan chapters."
            touch()
            return 0
        }
        let detected = SponsorSegmentEngine.detectSponsorSegmentsFromChapters(
            trackID: track.id,
            trackDuration: track.duration,
            chapters: chapters,
            keywords: sponsorSkipPreferences.chapterTitleKeywords,
            existing: sponsorSkipPreferences.segments,
            now: now
        )
        guard !detected.isEmpty else {
            sponsorSkipErrorText = nil
            sponsorSkipStatusText = "No new sponsor chapters matched your keywords."
            touch()
            return 0
        }
        sponsorSkipPreferences.segments.append(contentsOf: detected)
        sponsorSkipPreferences = SponsorSkipPreferences(
            isAutoSkipEnabled: sponsorSkipPreferences.isAutoSkipEnabled,
            enabledCategories: sponsorSkipPreferences.enabledCategories,
            chapterTitleKeywords: sponsorSkipPreferences.chapterTitleKeywords,
            segments: sponsorSkipPreferences.segments,
            totalSkippedSeconds: sponsorSkipPreferences.totalSkippedSeconds,
            totalSkipCount: sponsorSkipPreferences.totalSkipCount
        )
        persistSponsorSkipPreferences()
        sponsorSkipErrorText = nil
        sponsorSkipStatusText = "Detected \(detected.count) segment(s) from chapters."
        touch()
        return detected.count
    }

    public func toggleSponsorSegmentEnabled(id: UUID) {
        guard let index = sponsorSkipPreferences.segments.firstIndex(where: { $0.id == id }) else { return }
        sponsorSkipPreferences.segments[index].isEnabled.toggle()
        persistSponsorSkipPreferences()
        sponsorSkipErrorText = nil
        touch()
    }

    public func deleteSponsorSegment(id: UUID) {
        let before = sponsorSkipPreferences.segments.count
        sponsorSkipPreferences.segments.removeAll { $0.id == id }
        guard sponsorSkipPreferences.segments.count != before else { return }
        if lastAutoSkippedSponsorSegment?.id == id {
            lastAutoSkippedSponsorSegment = nil
        }
        persistSponsorSkipPreferences()
        sponsorSkipErrorText = nil
        sponsorSkipStatusText = "Removed segment."
        touch()
    }

    @discardableResult
    public func addSponsorChapterKeyword(_ keyword: String) -> Bool {
        switch SponsorSegmentEngine.addKeyword(keyword, to: sponsorSkipPreferences.chapterTitleKeywords) {
        case .failure(let error):
            sponsorSkipStatusText = nil
            sponsorSkipErrorText = error.localizedDescription
            touch()
            return false
        case .success(let updated):
            sponsorSkipPreferences.chapterTitleKeywords = updated
            persistSponsorSkipPreferences()
            sponsorSkipErrorText = nil
            sponsorSkipStatusText = "Added chapter keyword."
            touch()
            return true
        }
    }

    public func removeSponsorChapterKeyword(_ keyword: String) {
        sponsorSkipPreferences.chapterTitleKeywords.removeAll { $0.caseInsensitiveCompare(keyword) == .orderedSame }
        persistSponsorSkipPreferences()
        sponsorSkipErrorText = nil
        touch()
    }

    @discardableResult
    public func evaluateSponsorAutoSkip(at playbackTime: TimeInterval? = nil) -> SponsorSegment? {
        guard let track = currentTrack else { return nil }
        let position = playbackTime ?? currentTime
        guard let target = SponsorSegmentEngine.activeSkipTarget(
            for: track.id,
            at: position,
            preferences: sponsorSkipPreferences
        ) else {
            return nil
        }
        guard seek(to: target.endTime) else { return nil }
        let skippedAmount = max(0, target.endTime - position)
        sponsorSkipPreferences.totalSkippedSeconds += skippedAmount
        sponsorSkipPreferences.totalSkipCount += 1
        lastAutoSkippedSponsorSegment = target
        persistSponsorSkipPreferences()
        sponsorSkipErrorText = nil
        sponsorSkipStatusText = "Skipped \(target.displayTitle) (\(SponsorSegmentEngine.formatTimestamp(skippedAmount)))"
        touch()
        return target
    }

    @discardableResult
    public func undoLastSponsorAutoSkip() -> Bool {
        guard let segment = lastAutoSkippedSponsorSegment,
              currentTrack?.id == segment.trackID else {
            sponsorSkipStatusText = nil
            sponsorSkipErrorText = "Nothing to undo for the current episode."
            touch()
            return false
        }
        if let index = sponsorSkipPreferences.segments.firstIndex(where: { $0.id == segment.id }) {
            sponsorSkipPreferences.segments[index].isEnabled = false
        }
        let sought = seek(to: segment.startTime)
        lastAutoSkippedSponsorSegment = nil
        persistSponsorSkipPreferences()
        sponsorSkipErrorText = sought ? nil : "Paused segment, but could not seek back."
        sponsorSkipStatusText = sought ? "Rewound to \(SponsorSegmentEngine.formatTimestamp(segment.startTime)) and paused \(segment.displayTitle)." : nil
        touch()
        return sought
    }

    @discardableResult
    public func jumpToSponsorSegment(id: UUID) -> Bool {
        guard let segment = currentTrackSponsorSegments.first(where: { $0.id == id }) else { return false }
        return seek(to: segment.startTime)
    }

    @discardableResult
    public func copySponsorSegmentsMarkdown() -> String {
        let title = currentTrack.map { displayTitle(for: $0) } ?? "No Episode Loaded"
        let markdown = SponsorSegmentEngine.exportMarkdown(
            trackTitle: title,
            segments: currentTrackSponsorSegments,
            preferences: sponsorSkipPreferences
        )
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown, forType: .string)
        sponsorSkipErrorText = nil
        sponsorSkipStatusText = "Copied sponsor segments Markdown to clipboard."
        touch()
        return markdown
    }

    func persistSponsorSkipPreferences() {
        guard libraryStore?.corruptionBackupURL == nil else { return }
        libraryStore?.saveSponsorSkipPreferences(sponsorSkipPreferences)
    }
}
