import AppKit
import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    public var currentTrackLyrics: LyricsDocument {
        guard let track = currentTrack, lyricsTrackID == track.id, let document = loadedLyrics else { return .missing }
        return document
    }

    public var isCurrentTrackLyricsLoading: Bool {
        guard let track = currentTrack else { return false }
        return lyricsTrackID != track.id || loadedLyrics == nil
    }

    public var currentLyricLines: [LyricLine] {
        currentTrackLyrics.lines
    }

    public var hasLyricsForCurrentTrack: Bool {
        currentTrackLyrics.status == .loaded
    }

    public var currentTrackLyricsAreSynchronized: Bool {
        currentTrackLyrics.isSynchronized
    }

    public var lyricsUserOffset: TimeInterval {
        guard let track = currentTrack else { return 0 }
        return lyricsOffsetsByTrackPath[Self.lyricsOffsetKey(for: track)] ?? 0
    }

    static func lyricsOffsetKey(for track: AudioTrack) -> String {
        track.url.standardizedFileURL.path
    }

    public var currentLyricTime: TimeInterval {
        LyricsTimeline.lyricTime(
            playbackTime: currentTime,
            fileOffset: currentTrackLyrics.fileOffset,
            userOffset: lyricsUserOffset
        )
    }

    public var activeLyricLineIndex: Int? {
        guard currentTrackLyricsAreSynchronized else { return nil }
        return LyricsTimeline.activeLineIndex(in: currentLyricLines, at: currentLyricTime)
    }

    public var activeLyricLineID: Int? {
        guard let index = activeLyricLineIndex else { return nil }
        return currentLyricLines[index].id
    }

    public var activeLyricLineText: String? {
        guard let index = activeLyricLineIndex else { return nil }
        let text = currentLyricLines[index].text
        return text.isEmpty ? nil : text
    }

    public var visibleLyricLines: [LyricLine] {
        LyricsTimeline.matchingLines(in: currentLyricLines, query: lyricsSearchText)
    }

    public var isLyricsSearchActive: Bool {
        !lyricsSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var lyricsSearchSummaryText: String? {
        guard hasLyricsForCurrentTrack, isLyricsSearchActive else { return nil }
        let count = visibleLyricLines.count
        if count == 0 { return "No lines match" }
        return count == 1 ? "1 matching line" : "\(count) matching lines"
    }

    public var lyricsPanelStatusText: String? {
        guard let track = currentTrack else { return "Play a track to see its lyrics" }
        if isCurrentTrackLyricsLoading { return "Looking for lyrics…" }
        switch currentTrackLyrics.status {
        case .loaded:
            return nil
        case .missing:
            let stem = track.url.deletingPathExtension().lastPathComponent
            return "No lyrics found. Put \(stem).lrc next to the audio file, then reload"
        case .unreadable:
            return "The lyrics file could not be read"
        case .empty:
            return "The lyrics file is empty"
        }
    }

    public var lyricsSourceText: String? {
        let document = currentTrackLyrics
        guard document.status == .loaded, let source = document.source else { return nil }
        let count = document.lines.count
        let kind = document.isSynchronized ? "synced" : "plain"
        return "\(source.label), \(count) \(count == 1 ? "line" : "lines"), \(kind)"
    }

    public var lyricsToggleHelp: String {
        isLyricsPanelPresented ? "Hide Lyrics" : "Show Lyrics"
    }

    public var lyricsOffsetText: String {
        LyricsTimeline.offsetText(lyricsUserOffset)
    }

    public var canAdjustLyricsOffset: Bool {
        currentTrack != nil && currentTrackLyricsAreSynchronized
    }

    public var canMakeLyricsEarlier: Bool {
        canAdjustLyricsOffset && lyricsUserOffset < LyricsTimeline.offsetLimit
    }

    public var canMakeLyricsLater: Bool {
        canAdjustLyricsOffset && lyricsUserOffset > -LyricsTimeline.offsetLimit
    }

    public var canResetLyricsOffset: Bool {
        canAdjustLyricsOffset && abs(lyricsUserOffset) >= 0.001
    }

    public var lyricsFollowButtonTitle: String {
        followsLyricsPlayback ? "Stop Following Playback" : "Follow Playback"
    }

    private var canSeekWithinLyrics: Bool {
        switch state {
        case .playing, .paused, .stopped: return currentTrack != nil
        case .idle, .loading, .failed: return false
        }
    }

    public func canSeek(toLyricLine line: LyricLine) -> Bool {
        line.isTimed && canSeekWithinLyrics && currentLyricLines.contains(line)
    }

    @discardableResult
    public func seek(toLyricLine line: LyricLine) -> Bool {
        guard canSeek(toLyricLine: line),
              let time = LyricsTimeline.playbackTime(
                for: line,
                fileOffset: currentTrackLyrics.fileOffset,
                userOffset: lyricsUserOffset
              ) else { return false }
        return seek(to: time)
    }

    public var canJumpToNextLyricLine: Bool {
        canSeekWithinLyrics && currentTrackLyricsAreSynchronized
            && LyricsTimeline.nextLineTime(in: currentLyricLines, after: currentLyricTime) != nil
    }

    public var canJumpToPreviousLyricLine: Bool {
        canSeekWithinLyrics && currentTrackLyricsAreSynchronized
            && LyricsTimeline.previousLineTime(in: currentLyricLines, before: currentLyricTime) != nil
    }

    @discardableResult
    public func jumpToNextLyricLine() -> Bool {
        guard canJumpToNextLyricLine,
              let time = LyricsTimeline.nextLineTime(in: currentLyricLines, after: currentLyricTime) else { return false }
        return seek(to: max(0, time - currentTrackLyrics.fileOffset - lyricsUserOffset))
    }

    @discardableResult
    public func jumpToPreviousLyricLine() -> Bool {
        guard canJumpToPreviousLyricLine,
              let time = LyricsTimeline.previousLineTime(in: currentLyricLines, before: currentLyricTime) else { return false }
        return seek(to: max(0, time - currentTrackLyrics.fileOffset - lyricsUserOffset))
    }

    public func refreshLyricsForCurrentTrack() async {
        lyricsLoadGeneration += 1
        let generation = lyricsLoadGeneration
        guard let track = currentTrack else {
            lyricsTrackID = nil
            loadedLyrics = nil
            return
        }
        if lyricsTrackID != track.id {
            loadedLyrics = nil
            lyricsSearchText = ""
            lyricsCopyStatus = nil
        }
        lyricsTrackID = track.id
        let document = await LyricsLoader.load(for: track.url, reader: lyricsReader)
        guard generation == lyricsLoadGeneration, currentTrack?.id == track.id else { return }
        loadedLyrics = document
    }

    public func reloadLyricsForCurrentTrack() async {
        loadedLyrics = nil
        await refreshLyricsForCurrentTrack()
    }

    public func setLyricsPanelPresented(_ presented: Bool) {
        guard presented != isLyricsPanelPresented else { return }
        isLyricsPanelPresented = presented
        persistLyricsPreferences()
    }

    public func toggleLyricsPanel() {
        setLyricsPanelPresented(!isLyricsPanelPresented)
    }

    public func setFollowsLyricsPlayback(_ follows: Bool) {
        guard follows != followsLyricsPlayback else { return }
        followsLyricsPlayback = follows
        persistLyricsPreferences()
    }

    public func toggleFollowsLyricsPlayback() {
        setFollowsLyricsPlayback(!followsLyricsPlayback)
    }

    public func makeLyricsEarlier() {
        setLyricsUserOffset(lyricsUserOffset + LyricsTimeline.offsetStep)
    }

    public func makeLyricsLater() {
        setLyricsUserOffset(lyricsUserOffset - LyricsTimeline.offsetStep)
    }

    public func resetLyricsOffset() {
        setLyricsUserOffset(0)
    }

    public func setLyricsUserOffset(_ offset: TimeInterval) {
        guard canAdjustLyricsOffset, let track = currentTrack else { return }
        let clamped = LyricsTimeline.clampedOffset(offset)
        let key = Self.lyricsOffsetKey(for: track)
        guard clamped != lyricsUserOffset else { return }
        if abs(clamped) < 0.001 {
            lyricsOffsetsByTrackPath[key] = nil
        } else {
            lyricsOffsetsByTrackPath[key] = clamped
        }
        persistLyricsPreferences()
    }

    public var canCopyLyrics: Bool {
        hasLyricsForCurrentTrack
    }

    @discardableResult
    public func copyLyrics() -> Bool {
        guard canCopyLyrics else { return false }
        let text = currentLyricLines.map(\.text).joined(separator: "\n")
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let copied = pasteboard.setString(text, forType: .string)
        lyricsCopyStatus = copied ? "Copied lyrics" : "Could not copy lyrics"
        return copied
    }

    public func clearLyricsSearch() {
        lyricsSearchText = ""
    }

    public var lyricsPreferences: LyricsPreferences {
        LyricsPreferences(
            isPanelPresented: isLyricsPanelPresented,
            followsPlayback: followsLyricsPlayback,
            offsetsByTrackPath: lyricsOffsetsByTrackPath
        )
    }

    private func persistLyricsPreferences() {
        lyricsPreferencesStore?.saveLyricsPreferences(lyricsPreferences)
    }
}
