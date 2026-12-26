import AppKit
import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    public var miniPlayerClipShareHasTrack: Bool {
        canMarkAudioClip
    }

    private var miniPlayerClipShareDuration: TimeInterval {
        guard let track = currentTrack else { return 0 }
        if controller.duration > 0 { return controller.duration }
        return track.duration > 0 ? track.duration : 0
    }

    private var miniPlayerClipShareShowName: String? {
        guard let track = currentTrack else { return nil }
        return MiniPlayerClipShare.showName(album: track.album, artist: track.artist)
    }

    public var miniPlayerClipShareWindows: [MiniPlayerClipWindow] {
        MiniPlayerClipWindow.allCases
    }

    public var miniPlayerClipShareStyles: [MiniPlayerClipShareStyle] {
        MiniPlayerClipShareStyle.allCases
    }

    public func miniPlayerClipRange(for window: MiniPlayerClipWindow) -> MiniPlayerClipRange? {
        guard miniPlayerClipShareHasTrack, let track = currentTrack else { return nil }
        let duration = miniPlayerClipShareDuration
        let now = controller.currentTime
        switch window {
        case .last30Seconds:
            return MiniPlayerClipShare.lastSecondsRange(currentTime: now, seconds: MiniPlayerClipShare.lastSeconds, duration: duration)
        case .around15Seconds:
            return MiniPlayerClipShare.aroundRange(currentTime: now, seconds: MiniPlayerClipShare.aroundSeconds, duration: duration)
        case .segmentLoop:
            let loop = controller.segmentLoop
            return MiniPlayerClipShare.loopRange(
                start: loop.start,
                end: loop.end,
                loopTrackID: loop.trackID,
                currentTrackID: track.id,
                duration: duration
            )
        case .currentChapter:
            return MiniPlayerClipShare.chapterRange(
                chapters: allKnownChapters,
                trackID: track.id,
                at: now,
                duration: duration
            )
        }
    }

    public var miniPlayerClipShareRange: MiniPlayerClipRange? {
        miniPlayerClipRange(for: miniPlayerClipWindow)
    }

    public func isMiniPlayerClipWindowAvailable(_ window: MiniPlayerClipWindow) -> Bool {
        miniPlayerClipRange(for: window) != nil
    }

    public func isMiniPlayerClipWindowSelected(_ window: MiniPlayerClipWindow) -> Bool {
        miniPlayerClipWindow == window
    }

    public var miniPlayerClipSharePreviewText: String {
        if let range = miniPlayerClipShareRange {
            return MiniPlayerClipShare.previewText(range)
        }
        return miniPlayerClipShareUnavailableText ?? MiniPlayerClipShareText.noWindow
    }

    public var miniPlayerClipShareUnavailableText: String? {
        guard miniPlayerClipShareRange == nil else { return nil }
        let loop = controller.segmentLoop
        let hasLoop = loop.start != nil && loop.end != nil && loop.trackID == currentTrack?.id
        let hasChapters = currentTrack.map { !ChapterIndex.chapters(allKnownChapters, for: $0.id).isEmpty } ?? false
        return MiniPlayerClipShareText.unavailable(
            miniPlayerClipWindow,
            hasTrack: miniPlayerClipShareHasTrack,
            hasLoop: hasLoop,
            hasChapters: hasChapters
        )
    }

    public var miniPlayerClipShareTimestampCitation: String? {
        guard miniPlayerClipShareHasTrack, let track = currentTrack else { return nil }
        return MiniPlayerClipShare.timestampCitation(
            show: miniPlayerClipShareShowName,
            episode: track.title,
            time: controller.currentTime,
            chapterTitle: miniPlayerCurrentChapterRow?.title,
            style: miniPlayerClipShareStyle
        )
    }

    public var miniPlayerClipShareClipCitation: String? {
        guard let track = currentTrack, let range = miniPlayerClipShareRange else { return nil }
        return MiniPlayerClipShare.clipCitation(
            show: miniPlayerClipShareShowName,
            episode: track.title,
            range: range,
            style: miniPlayerClipShareStyle
        )
    }

    public var miniPlayerClipShareSavedClips: [AudioClip] {
        currentTrackAudioClips
    }

    public var miniPlayerClipShareBadgeText: String {
        MiniPlayerClipShare.badgeText(
            savedCount: miniPlayerClipShareSavedClips.count,
            range: miniPlayerClipShareHasTrack ? miniPlayerClipShareRange : nil
        )
    }

    public var miniPlayerClipShareIsHighlighted: Bool {
        miniPlayerClipShareHasTrack && (miniPlayerClipShareRange != nil || !miniPlayerClipShareSavedClips.isEmpty)
    }

    public var miniPlayerClipShareButtonHelp: String {
        guard miniPlayerClipShareHasTrack else { return MiniPlayerClipShareText.title }
        return "\(MiniPlayerClipShareText.title), \(miniPlayerClipWindow.title), \(miniPlayerClipSharePreviewText)"
    }

    var miniPlayerClipShareSignature: String {
        let loop = controller.segmentLoop
        let loopBelongs = loop.trackID != nil && loop.trackID == currentTrack?.id
        return MiniPlayerClipShare.signature(
            trackID: currentTrack?.id,
            window: miniPlayerClipWindow,
            style: miniPlayerClipShareStyle,
            clipIDs: miniPlayerClipShareSavedClips.map(\.id),
            loopStart: loopBelongs ? loop.start : nil,
            loopEnd: loopBelongs ? loop.end : nil
        )
    }

    public var miniPlayerClipShareStatusText: String? {
        guard let status = storedMiniPlayerClipShareStatus else { return nil }
        guard status.signature == miniPlayerClipShareSignature else { return nil }
        return status.text
    }

    func recordMiniPlayerClipShareStatus(_ text: String) {
        storedMiniPlayerClipShareStatus = (miniPlayerClipShareSignature, text)
    }

    public func dismissMiniPlayerClipShareStatus() {
        guard storedMiniPlayerClipShareStatus != nil else { return }
        storedMiniPlayerClipShareStatus = nil
        touch()
    }

    @discardableResult
    public func selectMiniPlayerClipWindow(_ window: MiniPlayerClipWindow) -> Bool {
        defer { touch() }
        guard miniPlayerClipWindow != window else { return false }
        miniPlayerClipWindow = window
        if let reason = miniPlayerClipShareUnavailableText {
            recordMiniPlayerClipShareStatus(reason)
        } else {
            storedMiniPlayerClipShareStatus = nil
        }
        return true
    }

    @discardableResult
    public func selectMiniPlayerClipShareStyle(_ style: MiniPlayerClipShareStyle) -> Bool {
        defer { touch() }
        guard miniPlayerClipShareStyle != style else { return false }
        miniPlayerClipShareStyle = style
        storedMiniPlayerClipShareStatus = nil
        return true
    }

    private func writeMiniPlayerClipShare(_ text: String, to pasteboard: NSPasteboard) -> Bool {
        pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string)
    }

    @discardableResult
    public func copyMiniPlayerTimestampCitation(to pasteboard: NSPasteboard = .general) -> Bool {
        defer { touch() }
        guard let citation = miniPlayerClipShareTimestampCitation else {
            recordMiniPlayerClipShareStatus(MiniPlayerClipShareText.needsTrack)
            return false
        }
        guard writeMiniPlayerClipShare(citation, to: pasteboard) else { return false }
        recordMiniPlayerClipShareStatus(MiniPlayerClipShareText.copiedTimestamp(citation, style: miniPlayerClipShareStyle))
        return true
    }

    @discardableResult
    public func copyMiniPlayerClipCitation(to pasteboard: NSPasteboard = .general) -> Bool {
        defer { touch() }
        guard let citation = miniPlayerClipShareClipCitation else {
            recordMiniPlayerClipShareStatus(miniPlayerClipShareUnavailableText ?? MiniPlayerClipShareText.needsTrack)
            return false
        }
        guard writeMiniPlayerClipShare(citation, to: pasteboard) else { return false }
        recordMiniPlayerClipShareStatus(MiniPlayerClipShareText.copiedClip(citation, style: miniPlayerClipShareStyle))
        return true
    }

    @discardableResult
    public func saveMiniPlayerClip() -> UUID? {
        defer { touch() }
        guard let track = currentTrack, miniPlayerClipShareHasTrack else {
            recordMiniPlayerClipShareStatus(MiniPlayerClipShareText.needsTrack)
            return nil
        }
        guard let range = miniPlayerClipShareRange else {
            recordMiniPlayerClipShareStatus(miniPlayerClipShareUnavailableText ?? MiniPlayerClipShareText.noWindow)
            return nil
        }
        if let duplicate = audioClips.first(where: { AudioClipLog.sameRange($0, trackID: track.id, start: range.start, end: range.end) }) {
            recordMiniPlayerClipShareStatus(MiniPlayerClipShareText.duplicateClip(duplicate.title))
            return nil
        }
        let title = range.label.map { "\($0) \(MiniPlayerClipShare.rangeText(range))" } ?? ""
        let saved = saveAudioClip(
            startText: AudioClipLog.clockWithFraction(range.start),
            endText: AudioClipLog.clockWithFraction(range.end),
            title: title,
            note: "",
            trackID: track.id
        )
        guard let saved else {
            recordMiniPlayerClipShareStatus(audioClipErrorText ?? MiniPlayerClipShareText.noWindow)
            return nil
        }
        recordMiniPlayerClipShareStatus(MiniPlayerClipShareText.savedClip(range))
        return saved
    }

    @discardableResult
    public func previewMiniPlayerClipFromStart() -> Bool {
        defer { touch() }
        guard miniPlayerClipShareHasTrack else {
            recordMiniPlayerClipShareStatus(MiniPlayerClipShareText.needsTrack)
            return false
        }
        guard let range = miniPlayerClipShareRange else {
            recordMiniPlayerClipShareStatus(miniPlayerClipShareUnavailableText ?? MiniPlayerClipShareText.noWindow)
            return false
        }
        guard seek(to: range.start) else { return false }
        if !isPlaying {
            _ = togglePlayPause()
        }
        recordMiniPlayerClipShareStatus(MiniPlayerClipShareText.previewing(range))
        return true
    }

    public func miniPlayerClipShareSavedClipText(_ clip: AudioClip) -> String {
        "\(clip.title), \(AudioClipLog.clock(clip.start))–\(AudioClipLog.clock(clip.end))"
    }

    @discardableResult
    public func jumpToMiniPlayerSavedClip(_ clipID: UUID) -> Bool {
        defer { touch() }
        guard let clip = audioClip(id: clipID), clip.trackID == currentTrack?.id else { return false }
        guard seek(to: clip.start) else { return false }
        recordMiniPlayerClipShareStatus("Jumped to saved clip \(clip.title) at \(AudioClipLog.clock(clip.start))")
        return true
    }
}
