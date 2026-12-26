import AppKit
import Foundation
import AudioPlayerCore

enum AudioClipEditorTarget: Identifiable, Equatable {
    case saveMarked
    case edit(UUID)

    var id: String {
        switch self {
        case .saveMarked: return "saveMarked"
        case .edit(let clipID): return "edit-" + clipID.uuidString
        }
    }
}

extension PlayerViewModel {
    private var presentTrackIDsForClips: Set<UUID> {
        Set(library.map(\.id) + controller.queue.map(\.id))
    }

    public func audioClipTrack(for trackID: UUID) -> AudioTrack? {
        library.first { $0.id == trackID } ?? controller.queue.first { $0.id == trackID }
    }

    public func audioClip(id: UUID) -> AudioClip? {
        audioClips.first { $0.id == id }
    }

    public func audioClips(for trackID: UUID) -> [AudioClip] {
        AudioClipLog.clips(for: trackID, in: audioClips)
    }

    public var currentTrackAudioClips: [AudioClip] {
        guard let current = controller.currentTrack else { return [] }
        return audioClips(for: current.id)
    }

    public var audioClipCountText: String {
        audioClips.count == 1 ? "1 clip" : "\(audioClips.count) clips"
    }

    public var audioClipsSidebarTitle: String {
        audioClips.isEmpty ? "Clips" : "Clips (\(audioClips.count))"
    }

    private func persistAudioClips() {
        libraryStore?.saveAudioClips(audioClips)
    }

    func dropAudioClipsForTracksNoLongerPresent() {
        let kept = AudioClipLog.keeping(trackIDs: presentTrackIDsForClips, in: audioClips)
        if kept != audioClips {
            audioClips = kept
            persistAudioClips()
        }
        if let active = activeAudioClipID, audioClip(id: active) == nil {
            activeAudioClipID = nil
        }
        if let marked = audioClipMarkTrackID, !presentTrackIDsForClips.contains(marked) {
            clearAudioClipMarks()
        }
    }

    private func setAudioClipError(_ error: AudioClipError) {
        audioClipErrorText = error.errorDescription
        audioClipStatusText = nil
    }

    public func clearAudioClipError() {
        audioClipErrorText = nil
        touch()
    }

    public func clearAudioClipStatus() {
        audioClipStatusText = nil
        touch()
    }

    @discardableResult
    public func selectAudioClipLibrary() -> Bool {
        isAudioClipLibrarySelected = true
        isHiddenTracksSelected = false
        isListenLaterSelected = false
        isRenamedTracksSelected = false
        isListeningRemindersSelected = false
        isEpisodeLinksSelected = false
        isListeningProfilesSelected = false
        isTimeBudgetsSelected = false
        selectedPlaylistID = nil
        selectedTrackTagKey = nil
        selectedSmartPlaylistID = nil
        podcastFeedSelection = nil
        selectedSavedLibrarySearchID = nil
        touch()
        return true
    }

    public var canMarkAudioClip: Bool {
        guard controller.currentTrack != nil else { return false }
        switch state {
        case .playing, .paused, .stopped: return true
        case .idle, .loading, .failed: return false
        }
    }

    private var audioClipMarksBelongToCurrentTrack: Bool {
        guard let current = controller.currentTrack, let marked = audioClipMarkTrackID else { return false }
        return current.id == marked
    }

    public var audioClipMarkStart: TimeInterval? {
        audioClipMarksBelongToCurrentTrack ? storedAudioClipMarkStart : nil
    }

    public var audioClipMarkEnd: TimeInterval? {
        audioClipMarksBelongToCurrentTrack ? storedAudioClipMarkEnd : nil
    }

    public var hasAudioClipMarks: Bool {
        audioClipMarkStart != nil || audioClipMarkEnd != nil
    }

    public var canSaveMarkedAudioClip: Bool {
        audioClipMarkStart != nil && audioClipMarkEnd != nil
    }

    public var audioClipMarksText: String? {
        guard hasAudioClipMarks else { return nil }
        let startText = audioClipMarkStart.map(AudioClipLog.clock) ?? "not set"
        let endText = audioClipMarkEnd.map(AudioClipLog.clock) ?? "not set"
        return "Clip marks: \(startText) to \(endText)"
    }

    public var audioClipMenuTitle: String {
        if let active = activeAudioClip, let clip = audioClip(id: active) {
            return "Clip: \(clip.title)"
        }
        if hasAudioClipMarks { return "Clips Marked" }
        return "Clips"
    }

    private var activeAudioClip: UUID? {
        guard let activeAudioClipID, let clip = audioClip(id: activeAudioClipID) else { return nil }
        return controller.currentTrack?.id == clip.trackID ? activeAudioClipID : nil
    }

    public var activeAudioClipTitle: String? {
        guard let active = activeAudioClip, let clip = audioClip(id: active) else { return nil }
        return "Playing clip \(clip.title)"
    }

    @discardableResult
    public func markAudioClipStart() -> Bool {
        guard canMarkAudioClip, let current = controller.currentTrack else {
            setAudioClipError(.noTrackLoaded)
            touch()
            return false
        }
        if audioClipMarkTrackID != current.id {
            storedAudioClipMarkEnd = nil
        }
        audioClipMarkTrackID = current.id
        storedAudioClipMarkStart = max(0, controller.currentTime)
        if let end = storedAudioClipMarkEnd, end <= controller.currentTime {
            storedAudioClipMarkEnd = nil
        }
        audioClipErrorText = nil
        audioClipStatusText = "Clip start set at \(AudioClipLog.clock(controller.currentTime))"
        touch()
        return true
    }

    @discardableResult
    public func markAudioClipEnd() -> Bool {
        guard canMarkAudioClip, let current = controller.currentTrack else {
            setAudioClipError(.noTrackLoaded)
            touch()
            return false
        }
        guard let start = audioClipMarkStart else {
            setAudioClipError(.startNotMarked)
            touch()
            return false
        }
        let end = controller.currentTime
        if let error = AudioClipLog.rangeError(start: start, end: end, trackDuration: clipTrackDuration(for: current)) {
            setAudioClipError(error)
            touch()
            return false
        }
        audioClipMarkTrackID = current.id
        storedAudioClipMarkEnd = end
        audioClipErrorText = nil
        audioClipStatusText = "Clip end set at \(AudioClipLog.clock(end))"
        touch()
        return true
    }

    public func clearAudioClipMarks() {
        audioClipMarkTrackID = nil
        storedAudioClipMarkStart = nil
        storedAudioClipMarkEnd = nil
    }

    private func clipTrackDuration(for track: AudioTrack) -> TimeInterval? {
        if controller.currentTrack?.id == track.id, controller.duration > 0 {
            return controller.duration
        }
        return track.duration > 0 ? track.duration : nil
    }

    public var markedAudioClipStartText: String {
        audioClipMarkStart.map(AudioClipLog.clockWithFraction) ?? ""
    }

    public var markedAudioClipEndText: String {
        audioClipMarkEnd.map(AudioClipLog.clockWithFraction) ?? ""
    }

    public func audioClipDraftProblem(startText: String, endText: String, title: String, editing clipID: UUID?, trackID: UUID?) -> String? {
        audioClipDraftError(startText: startText, endText: endText, title: title, editing: clipID, trackID: trackID)?.errorDescription
    }

    private func audioClipDraftError(startText: String, endText: String, title: String, editing clipID: UUID?, trackID: UUID?) -> AudioClipError? {
        let resolvedTrackID: UUID
        if let clipID {
            guard let clip = audioClip(id: clipID) else { return .notFound }
            resolvedTrackID = clip.trackID
        } else if let trackID = trackID ?? audioClipMarkTrackID ?? controller.currentTrack?.id {
            resolvedTrackID = trackID
        } else {
            return .noTrackLoaded
        }
        guard let track = audioClipTrack(for: resolvedTrackID) else { return .trackMissing }
        let start: TimeInterval
        switch AudioClipLog.parseTime(startText) {
        case .success(let value): start = value
        case .failure(let error): return error
        }
        let end: TimeInterval
        switch AudioClipLog.parseTime(endText) {
        case .success(let value): end = value
        case .failure(let error): return error
        }
        if let error = AudioClipLog.rangeError(start: start, end: end, trackDuration: clipTrackDuration(for: track)) {
            return error
        }
        if let normalized = AudioClipLog.normalizedTitle(title), normalized.count > AudioClipLog.maximumTitleLength {
            return .titleTooLong(AudioClipLog.maximumTitleLength)
        }
        if let duplicate = audioClips.first(where: { $0.id != clipID && AudioClipLog.sameRange($0, trackID: resolvedTrackID, start: start, end: end) }) {
            return .duplicateRange(duplicate.title)
        }
        if clipID == nil, audioClips(for: resolvedTrackID).count >= AudioClipLog.maximumClipsPerTrack {
            return .tooManyClipsForTrack(AudioClipLog.maximumClipsPerTrack)
        }
        return nil
    }

    @discardableResult
    public func saveAudioClip(startText: String, endText: String, title: String, note: String, editing clipID: UUID? = nil, trackID: UUID? = nil) -> UUID? {
        let targetTrackID = clipID == nil ? (trackID ?? audioClipMarkTrackID ?? controller.currentTrack?.id) : nil
        if let error = audioClipDraftError(startText: startText, endText: endText, title: title, editing: clipID, trackID: targetTrackID) {
            setAudioClipError(error)
            touch()
            return nil
        }
        guard case .success(let start) = AudioClipLog.parseTime(startText),
              case .success(let end) = AudioClipLog.parseTime(endText) else { return nil }
        if let clipID {
            guard let index = audioClips.firstIndex(where: { $0.id == clipID }) else { return nil }
            audioClips[index].start = start
            audioClips[index].end = end
            audioClips[index].title = AudioClipLog.normalizedTitle(title) ?? AudioClipLog.defaultTitle(start: start, end: end)
            audioClips[index].note = AudioClipLog.normalizedNote(note)
            persistAudioClips()
            audioClipErrorText = nil
            audioClipStatusText = "Updated clip \(audioClips[index].title)"
            touch()
            return clipID
        }
        guard let targetTrackID else { return nil }
        let clip = AudioClip(trackID: targetTrackID, title: title, start: start, end: end, note: note, createdAt: currentDate())
        audioClips.append(clip)
        audioClips = AudioClipLog.normalized(audioClips)
        persistAudioClips()
        if clipID == nil, audioClipMarkTrackID == targetTrackID {
            clearAudioClipMarks()
        }
        audioClipErrorText = nil
        audioClipStatusText = "Saved clip \(clip.title)"
        touch()
        return clip.id
    }

    @discardableResult
    public func saveMarkedAudioClip(title: String = "", note: String = "") -> UUID? {
        guard let start = audioClipMarkStart else {
            setAudioClipError(canMarkAudioClip ? .startNotMarked : .noTrackLoaded)
            touch()
            return nil
        }
        guard let end = audioClipMarkEnd else {
            setAudioClipError(.endNotMarked)
            touch()
            return nil
        }
        return saveAudioClip(
            startText: AudioClipLog.clockWithFraction(start),
            endText: AudioClipLog.clockWithFraction(end),
            title: title,
            note: note,
            trackID: audioClipMarkTrackID
        )
    }

    @discardableResult
    public func renameAudioClip(id: UUID, to title: String) -> Bool {
        guard let index = audioClips.firstIndex(where: { $0.id == id }) else {
            setAudioClipError(.notFound)
            touch()
            return false
        }
        if let normalized = AudioClipLog.normalizedTitle(title), normalized.count > AudioClipLog.maximumTitleLength {
            setAudioClipError(.titleTooLong(AudioClipLog.maximumTitleLength))
            touch()
            return false
        }
        let clip = audioClips[index]
        audioClips[index].title = AudioClipLog.normalizedTitle(title) ?? AudioClipLog.defaultTitle(start: clip.start, end: clip.end)
        persistAudioClips()
        audioClipErrorText = nil
        touch()
        return true
    }

    @discardableResult
    public func deleteAudioClip(id: UUID) -> Bool {
        guard let index = audioClips.firstIndex(where: { $0.id == id }) else {
            setAudioClipError(.notFound)
            touch()
            return false
        }
        let removed = audioClips.remove(at: index)
        persistAudioClips()
        if activeAudioClipID == id {
            activeAudioClipID = nil
        }
        audioClipErrorText = nil
        audioClipStatusText = "Deleted clip \(removed.title)"
        touch()
        return true
    }

    @discardableResult
    public func deleteAudioClips(for trackID: UUID) -> Int {
        let before = audioClips.count
        audioClips.removeAll { $0.trackID == trackID }
        let removed = before - audioClips.count
        guard removed > 0 else { return 0 }
        persistAudioClips()
        if let active = activeAudioClipID, audioClip(id: active) == nil {
            activeAudioClipID = nil
        }
        audioClipStatusText = removed == 1 ? "Deleted 1 clip" : "Deleted \(removed) clips"
        touch()
        return removed
    }

    @discardableResult
    public func playAudioClip(id: UUID) -> Bool {
        guard let clip = audioClip(id: id) else {
            setAudioClipError(.notFound)
            touch()
            return false
        }
        guard let track = audioClipTrack(for: clip.trackID) else {
            setAudioClipError(.trackMissing)
            touch()
            return false
        }
        if controller.currentTrack?.id != track.id || !canMarkAudioClip {
            if !controller.queue.contains(where: { $0.id == track.id }) {
                controller.enqueue(track)
            }
            guard controller.load(trackID: track.id) else {
                touch()
                return false
            }
        }
        if !controller.isPlaying {
            controller.play()
        }
        guard controller.isPlaying else {
            touch()
            return false
        }
        controller.seek(to: clip.start)
        rebaseMiniPlayerSavings()
        activeAudioClipID = clip.id
        audioClipErrorText = nil
        audioClipStatusText = "Playing clip \(clip.title)"
        touch()
        return true
    }

    public func stopAudioClipPlayback() {
        activeAudioClipID = nil
        touch()
    }

    @discardableResult
    public func setRepeatsAudioClips(_ repeats: Bool) -> Bool {
        guard repeatsAudioClips != repeats else { return false }
        repeatsAudioClips = repeats
        touch()
        return true
    }

    @discardableResult
    func enforceActiveAudioClipEnd() -> Bool {
        guard let activeID = activeAudioClipID else { return false }
        guard let clip = audioClip(id: activeID), controller.currentTrack?.id == clip.trackID else {
            activeAudioClipID = nil
            return false
        }
        guard controller.isPlaying, controller.currentTime >= clip.end else { return false }
        if repeatsAudioClips {
            controller.seek(to: clip.start)
            return true
        }
        controller.pause()
        controller.seek(to: clip.end)
        activeAudioClipID = nil
        audioClipStatusText = "Clip \(clip.title) ended"
        return true
    }

    public func setAudioClipSortOrder(_ order: AudioClipSortOrder) {
        audioClipSortOrder = order
        touch()
    }

    public var visibleAudioClips: [AudioClip] {
        let titles = Dictionary(audioClipKnownTracks.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        let order = (library + controller.queue).map(\.id)
        let filtered = audioClips.filter { clip in
            if audioClipShowsCurrentTrackOnly, clip.trackID != controller.currentTrack?.id { return false }
            return AudioClipLog.matches(clip, search: audioClipSearchText, trackTitle: titles[clip.trackID])
        }
        return AudioClipLog.sorted(filtered, by: audioClipSortOrder, trackOrder: order, titles: titles)
    }

    private var audioClipKnownTracks: [AudioTrack] {
        library + controller.queue
    }

    public func audioClipTrackTitle(_ clip: AudioClip) -> String {
        audioClipTrack(for: clip.trackID)?.title ?? "Unknown Track"
    }

    public func audioClipDetailText(_ clip: AudioClip) -> String {
        "\(audioClipTrackTitle(clip)), \(clip.rangeText), \(AudioClipLog.durationText(clip.duration))"
    }

    public var audioClipLibraryEmptyText: String {
        if audioClips.isEmpty {
            return "No clips yet. Play a track, set a clip start and end from the Clips menu, then save the clip"
        }
        if audioClipShowsCurrentTrackOnly, controller.currentTrack == nil {
            return "Play a track to see its clips"
        }
        if !audioClipSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "No clips match \(audioClipSearchText)"
        }
        return "The current track has no clips"
    }

    public var audioClipExportText: String {
        let titles = Dictionary(audioClipKnownTracks.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        return AudioClipLog.exportText(visibleAudioClips) { titles[$0] }
    }

    @discardableResult
    public func copyVisibleAudioClips() -> Bool {
        let clips = visibleAudioClips
        guard !clips.isEmpty else {
            audioClipStatusText = "There are no clips to copy"
            touch()
            return false
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(audioClipExportText, forType: .string)
        audioClipStatusText = clips.count == 1 ? "Copied 1 clip" : "Copied \(clips.count) clips"
        touch()
        return true
    }

    public func audioClipProgress(for clip: AudioClip) -> Double? {
        guard activeAudioClip == clip.id, clip.duration > 0 else { return nil }
        return min(1, max(0, (controller.currentTime - clip.start) / clip.duration))
    }
}
