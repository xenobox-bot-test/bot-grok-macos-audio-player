import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class CueAlbumModel: ObservableObject {
    @Published public private(set) var state = CueAlbumState()
    @Published public private(set) var preview: CueAlbum?
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var activeAlbumID: UUID?
    @Published public private(set) var activeEntryID: UUID?
    @Published public private(set) var position: TimeInterval = 0
    @Published private var undoHistory: [CueAlbumState] = []

    private var store: StudyFileStore<CueAlbumState>?
    private weak var player: PlayerViewModel?
    private var monitor: Task<Void, Never>?
    private var activeTrackID: UUID?
    private var expectedSeeks = 0
    private var expectedStops = 0
    private var expectedFinishes = 0
    private var expectedLoads = 0
    private var expectedSleep = 0
    private var lastSavedPosition: TimeInterval = 0
    private var finishToken = UUID()
    private var ownsFinishHandler = false

    public init() {}

    deinit {
        monitor?.cancel()
    }

    public var isActive: Bool { activeAlbumID != nil && activeEntryID != nil }
    public var canUndo: Bool { !undoHistory.isEmpty && !loadFailed }
    public var library: [AudioTrack] { player?.library ?? [] }

    public var activeAlbum: CueAlbum? {
        state.albums.first { $0.id == activeAlbumID }
    }

    public var activeEntry: CueAlbumEntry? {
        activeAlbum?.entries.first { $0.id == activeEntryID }
    }

    public func connect(player: PlayerViewModel) {
        if let current = self.player, current !== player {
            stop()
        }
        self.player = player
    }

    public func attach(_ store: StudyFileStore<CueAlbumState>) {
        stop()
        self.store = store
        reload()
    }

    public func reload() {
        guard let store else { return }
        stop()
        do {
            state = try store.load() ?? CueAlbumState()
            loadFailed = false
            errorText = nil
            undoHistory = []
        } catch {
            loadFailed = true
            errorText = "Could not read saved CUE albums: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recoverUnreadableData() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let empty = CueAlbumState()
            try store.save(empty)
            state = empty
            loadFailed = false
            errorText = nil
            undoHistory = []
            statusText = "CUE albums were reset. The unreadable file was backed up"
            return true
        } catch {
            errorText = "Could not recover CUE albums: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }

    public func report(_ error: Error) {
        errorText = error.localizedDescription
    }

    @discardableResult
    private func commit(_ next: CueAlbumState, recordUndo: Bool = true) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved CUE albums before making changes"
            return false
        }
        do {
            try next.validate()
            try store?.save(next)
            if recordUndo && next != state {
                undoHistory.append(state)
                if undoHistory.count > 30 { undoHistory.removeFirst(undoHistory.count - 30) }
            }
            state = next
            errorText = nil
            return true
        } catch {
            errorText = "Could not save CUE albums: \(error.localizedDescription)"
            return false
        }
    }

    private func albumIndex(_ id: UUID) -> Int? {
        guard let index = state.albums.firstIndex(where: { $0.id == id }) else {
            errorText = "This CUE album no longer exists"
            return nil
        }
        return index
    }

    public func select(_ id: UUID) {
        guard state.albums.contains(where: { $0.id == id }), state.selectedID != id else { return }
        var next = state
        next.selectedID = id
        _ = commit(next, recordUndo: false)
    }

    public func undo() {
        guard canUndo, let previous = undoHistory.last else { return }
        stop()
        if commit(previous, recordUndo: false) {
            undoHistory.removeLast()
            statusText = "Undid the last CUE album change"
        }
    }

    @discardableResult
    public func prepareImport(_ text: String, baseDirectory: URL? = nil, fallbackTitle: String = "Imported CUE Album") -> Bool {
        do {
            let parsed = try CueSheet.parse(text, fallbackTitle: fallbackTitle)
            preview = CueSheet.resolve(parsed, library: library, baseDirectory: baseDirectory)
            if !loadFailed { errorText = nil }
            statusText = "Review the imported CUE sheet before saving"
            return true
        } catch {
            preview = nil
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func prepareImport(from url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            guard url.isFileURL else { throw CueAlbumError.invalid("Choose a local CUE file") }
            let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard values.isRegularFile == true else {
                throw CueAlbumError.invalid("Choose a CUE file, not a folder")
            }
            guard (values.fileSize ?? 0) <= CueSheet.maximumBytes else {
                throw CueAlbumError.invalid("The CUE sheet is larger than 1 MB")
            }
            let data = try Data(contentsOf: url)
            guard data.count <= CueSheet.maximumBytes else {
                throw CueAlbumError.invalid("The CUE sheet is larger than 1 MB")
            }
            let text: String?
            if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
                text = String(data: data, encoding: .utf16)
            } else {
                text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
            }
            guard let text else {
                throw CueAlbumError.invalid("The CUE file uses an unsupported text encoding")
            }
            let fallback = url.deletingPathExtension().lastPathComponent
            return prepareImport(
                text,
                baseDirectory: url.deletingLastPathComponent(),
                fallbackTitle: fallback.isEmpty ? "Imported CUE Album" : fallback
            )
        } catch {
            preview = nil
            errorText = "Could not open the CUE file: \(error.localizedDescription)"
            return false
        }
    }

    public func mapPreviewSource(_ sourceID: UUID, to trackID: UUID?) {
        guard var next = preview, let index = next.sources.firstIndex(where: { $0.id == sourceID }) else { return }
        if let trackID, !library.contains(where: { $0.id == trackID }) {
            errorText = "The selected audio is no longer in the library"
            return
        }
        next.sources[index].trackID = trackID
        preview = next
    }

    public func cancelImport() {
        preview = nil
    }

    @discardableResult
    public func savePreview() -> UUID? {
        guard let preview else {
            errorText = "Import a CUE sheet first"
            return nil
        }
        guard saveNew(preview) else { return nil }
        self.preview = nil
        return preview.id
    }

    private func saveNew(_ album: CueAlbum) -> Bool {
        var next = state
        next.albums.append(album)
        next.selectedID = album.id
        guard commit(next) else { return false }
        let problems = CueSheet.problems(in: album, library: library)
        statusText = problems.isEmpty
            ? "Saved \(album.title)"
            : "Saved \(album.title). Fix its audio files before playing the affected tracks"
        return true
    }

    @discardableResult
    public func createFromLibrary(_ trackID: UUID) -> UUID? {
        guard let player, let track = player.library.first(where: { $0.id == trackID }) else {
            errorText = "Choose audio from the library"
            return nil
        }
        do {
            let album = try CueSheet.create(from: track, chapters: player.batchTranscriptChapters(for: trackID))
            return saveNew(album) ? album.id : nil
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }

    @discardableResult
    private func edit(_ id: UUID, affectsPlayback: Bool = true, _ body: (inout CueAlbum) throws -> Void) -> Bool {
        guard let index = albumIndex(id) else { return false }
        do {
            var candidate = state.albums[index]
            try body(&candidate)
            try candidate.validate()
            if affectsPlayback && activeAlbumID == id {
                stop()
            }
            var next = state
            var updated = state.albums[index]
            try body(&updated)
            next.albums[index] = updated
            return commit(next)
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func rename(_ id: UUID, title: String, performer: String) -> Bool {
        edit(id, affectsPlayback: false) { album in
            album.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            album.performer = performer.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    @discardableResult
    public func mapSource(_ sourceID: UUID, in albumID: UUID, to trackID: UUID?) -> Bool {
        if let trackID {
            guard let track = library.first(where: { $0.id == trackID }) else {
                errorText = "The selected audio is no longer in the library"
                return false
            }
            if let album = state.albums.first(where: { $0.id == albumID }) {
                let entries = album.entries.filter { $0.sourceID == sourceID }
                if track.duration <= 0 || entries.contains(where: { $0.start >= track.duration }) {
                    errorText = "The selected audio is too short for these CUE tracks"
                    return false
                }
            }
        }
        return edit(albumID) { album in
            guard let index = album.sources.firstIndex(where: { $0.id == sourceID }) else {
                throw CueAlbumError.invalid("This audio file is no longer part of the album")
            }
            guard album.sources[index].trackID != trackID else { return }
            album.sources[index].trackID = trackID
            let ids = Set(album.entries.filter { $0.sourceID == sourceID }.map(\.id))
            if let checkpoint = album.checkpoint, ids.contains(checkpoint.entryID) {
                album.checkpoint = nil
            }
            album.completedEntryIDs.removeAll { ids.contains($0) }
        }
    }

    @discardableResult
    public func updateEntry(_ entryID: UUID, in albumID: UUID, title: String, performer: String, startText: String) -> Bool {
        do {
            let start = try CueSheet.parseTime(startText.trimmingCharacters(in: .whitespacesAndNewlines))
            guard let album = state.albums.first(where: { $0.id == albumID }),
                  let entry = album.entries.first(where: { $0.id == entryID }) else {
                throw CueAlbumError.invalid("This CUE track no longer exists")
            }
            if let id = album.source(for: entry)?.trackID,
               let track = library.first(where: { $0.id == id }),
               start >= track.duration {
                throw CueAlbumError.invalid("The track must start before the end of the audio")
            }
            return edit(albumID) { album in
                guard let index = album.entries.firstIndex(where: { $0.id == entryID }) else {
                    throw CueAlbumError.invalid("This CUE track no longer exists")
                }
                let changedTime = album.entries[index].start != start
                album.entries[index].title = title.trimmingCharacters(in: .whitespacesAndNewlines)
                album.entries[index].performer = performer.trimmingCharacters(in: .whitespacesAndNewlines)
                album.entries[index].start = start
                if changedTime {
                    album.checkpoint = nil
                    album.completedEntryIDs.removeAll { $0 == entryID }
                    if index > 0, album.entries[index - 1].sourceID == album.entries[index].sourceID {
                        let previous = album.entries[index - 1].id
                        album.completedEntryIDs.removeAll { $0 == previous }
                    }
                }
            }
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func splitCurrentEntry(title: String) -> Bool {
        check()
        guard let player, let album = activeAlbum, let entry = activeEntry,
              player.currentTrack?.id == activeTrackID else {
            errorText = "Play a CUE track before splitting it"
            return false
        }
        do {
            let time = try CueSheet.parseTime(CueSheet.formatTime(player.currentTime))
            guard let end = album.endTime(for: entry.id, library: library),
                  time > entry.start, time < end else {
                throw CueAlbumError.invalid("Move inside the CUE track before splitting it")
            }
            let added = CueAlbumEntry(
                sourceID: entry.sourceID,
                title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                performer: entry.performer,
                start: time
            )
            return edit(album.id) { album in
                guard let index = album.entries.firstIndex(where: { $0.id == entry.id }) else {
                    throw CueAlbumError.invalid("This CUE track no longer exists")
                }
                album.entries.insert(added, at: index + 1)
                album.checkpoint = CueAlbumCheckpoint(entryID: added.id, position: time)
                album.completedEntryIDs.removeAll { $0 == entry.id }
            }
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func mergeWithNext(_ entryID: UUID, in albumID: UUID) -> Bool {
        edit(albumID) { album in
            guard let index = album.entries.firstIndex(where: { $0.id == entryID }),
                  index + 1 < album.entries.count,
                  album.entries[index + 1].sourceID == album.entries[index].sourceID else {
                throw CueAlbumError.invalid("Only consecutive tracks in the same audio file can be merged")
            }
            let removed = album.entries.remove(at: index + 1)
            if let checkpoint = album.checkpoint,
               checkpoint.entryID == removed.id || checkpoint.entryID == entryID {
                album.checkpoint = CueAlbumCheckpoint(entryID: entryID, position: checkpoint.position)
            }
            album.completedEntryIDs.removeAll { $0 == entryID || $0 == removed.id }
        }
    }

    @discardableResult
    public func delete(_ id: UUID) -> Bool {
        guard albumIndex(id) != nil else { return false }
        if activeAlbumID == id { stop() }
        var next = state
        next.albums.removeAll { $0.id == id }
        if next.selectedID == id { next.selectedID = next.albums.first?.id }
        guard commit(next) else { return false }
        statusText = "Deleted the CUE album. The original audio files were not changed"
        return true
    }

    @discardableResult
    public func setMode(_ mode: CuePlaybackMode, for id: UUID) -> Bool {
        edit(id, affectsPlayback: false) { $0.mode = mode }
    }

    @discardableResult
    public func resetProgress(_ id: UUID) -> Bool {
        edit(id) { album in
            album.checkpoint = nil
            album.completedEntryIDs = []
        }
    }

    @discardableResult
    public func export(_ id: UUID, to url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            guard let album = state.albums.first(where: { $0.id == id }) else {
                throw CueAlbumError.invalid("This CUE album no longer exists")
            }
            guard url.isFileURL else { throw CueAlbumError.invalid("Choose a local destination") }
            let destination = url.standardizedFileURL.resolvingSymlinksInPath()
            let protected = library.map { $0.url.standardizedFileURL.resolvingSymlinksInPath() }
            if protected.contains(destination) ||
                store?.fileURL.standardizedFileURL.resolvingSymlinksInPath() == destination {
                throw CueAlbumError.invalid("Choose a different file so that audio and saved data are not overwritten")
            }
            let text = try CueSheet.export(album, library: library, relativeTo: url.deletingLastPathComponent())
            try Data(text.utf8).write(to: url, options: .atomic)
            if !loadFailed { errorText = nil }
            statusText = "Exported \(album.title)"
            return true
        } catch {
            errorText = "Could not export the CUE album: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func resume(_ albumID: UUID) -> Bool {
        guard let album = state.albums.first(where: { $0.id == albumID }) else {
            errorText = "This CUE album no longer exists"
            return false
        }
        if let checkpoint = album.checkpoint {
            let end = album.endTime(for: checkpoint.entryID, library: library)
            var position: TimeInterval? = checkpoint.position
            if let end, checkpoint.position >= end {
                position = nil
            }
            return play(albumID: albumID, entryID: checkpoint.entryID, from: position)
        }
        guard let first = album.entries.first else { return false }
        return play(albumID: albumID, entryID: first.id)
    }

    @discardableResult
    public func play(albumID: UUID, entryID: UUID, from requested: TimeInterval? = nil) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved CUE albums before playing"
            return false
        }
        guard let player else {
            errorText = "The player is not available"
            return false
        }
        guard let album = state.albums.first(where: { $0.id == albumID }),
              let entry = album.entries.first(where: { $0.id == entryID }) else {
            errorText = "This CUE track no longer exists"
            return false
        }
        guard let trackID = album.source(for: entry)?.trackID,
              let track = player.library.first(where: { $0.id == trackID }) else {
            errorText = "Choose an available audio file for \(entry.title)"
            return false
        }
        guard let end = album.endTime(for: entryID, library: player.library),
              end > entry.start, entry.start < track.duration else {
            errorText = "\(entry.title) is outside the audio file"
            return false
        }
        let start = requested ?? entry.start
        guard start.isFinite, start >= entry.start, start < end else {
            errorText = "Choose a position inside this CUE track"
            return false
        }
        if track.url.isFileURL && !FileManager.default.fileExists(atPath: track.url.path) {
            errorText = "The audio file for \(entry.title) is missing. Choose another file"
            return false
        }

        if isActive { stop() }
        if player.chapterPlaylists.isActive { player.chapterPlaylists.stop() }
        if player.chapterPlaylists.loopPractice.isActive { player.chapterPlaylists.loopPractice.stop() }
        player.chapterPlaylists.plsPlaylists.relinquish()
        player.chapterPlaylists.recordingComparisons.relinquish()
        player.chapterPlaylists.listeningTournaments.relinquish()
        player.chapterPlaylists.listeningClubs.relinquish()
        player.chapterPlaylists.audioIntervals.relinquish()
        player.chapterPlaylists.podcastErrata.relinquish()
        player.chapterPlaylists.contentWarnings.relinquish()
        player.chapterPlaylists.bilingualSubtitles.relinquish()
        player.chapterPlaylists.listeningMoodMaps.relinquish()
        player.chapterPlaylists.listeningCoverage.relinquish()
        player.chapterPlaylists.guidedBreathing.relinquish()
        player.chapterPlaylists.episodePreviewSampler.relinquish()
        player.chapterPlaylists.dramaGuides.relinquish()
        player.chapterPlaylists.podcastDecisions.relinquish()
        player.chapterPlaylists.podcastExperiments.relinquish()
        player.chapterPlaylists.expiringAudio.relinquish()
        player.chapterPlaylists.audioPresentations.relinquish()
        player.chapterPlaylists.podcastLectureOutlines.relinquish()
        player.chapterPlaylists.episodeSittingPlans.relinquish()
        player.chapterPlaylists.podcastOpinionSurveys.relinquish()
        player.chapterPlaylists.audioPrivacyReviews.relinquish()
        player.chapterPlaylists.audioMeetingMinutes.relinquish()
        player.chapterPlaylists.podcastTutorials.relinquish()
        player.chapterPlaylists.audioQualityReports.relinquish()
        player.chapterPlaylists.podcastDubbingProjects.relinquish()
        player.chapterPlaylists.fieldRecordingJournals.relinquish()
        player.chapterPlaylists.audioAuctions.relinquish()
        player.chapterPlaylists.audioFamilyTrees.relinquish()
        player.chapterPlaylists.podcastInterviewPreps.relinquish()
        player.chapterPlaylists.podcastListenerMailbags.relinquish()
        player.chapterPlaylists.podcastAdBreaks.relinquish()
        player.chapterPlaylists.podcastAudioJigsaws.relinquish()
        player.chapterPlaylists.podcastWordSearches.relinquish()
        player.chapterPlaylists.podcastRecordingSchedules.relinquish()
        player.chapterPlaylists.podcastCrowdfundings.relinquish()
        player.chapterPlaylists.podcastTeleprompters.relinquish()
        player.chapterPlaylists.podcastRankedVotings.relinquish()
        player.chapterPlaylists.podcastVersionAlignments.relinquish()
        player.chapterPlaylists.podcastVideoShots.relinquish()
        player.chapterPlaylists.podcastListeningBingos.relinquish()
        player.chapterPlaylists.podcastStudioEquipment.relinquish()
        player.chapterPlaylists.podcastAudioDescriptions.relinquish()
        player.chapterPlaylists.podcastProductionBudgets.relinquish()
        player.chapterPlaylists.podcastCutPlans.relinquish()
        player.chapterPlaylists.podcastSponsorships.relinquish()
        player.chapterPlaylists.podcastLiveShows.relinquish()
        player.chapterPlaylists.audioMuseumExhibitions.relinquish()
        player.chapterPlaylists.audioEscapeRooms.relinquish()
        player.chapterPlaylists.sportsMatchLogs.relinquish()
        player.chapterPlaylists.foleyCueSheets.relinquish()
        player.chapterPlaylists.podcastRightsClearances.relinquish()
        player.chapterPlaylists.audioMysteryCases.relinquish()
        player.chapterPlaylists.oralHistoryArchives.relinquish()
        player.chapterPlaylists.listeningScavengerHunts.relinquish()
        player.chapterPlaylists.podcastDataNotebooks.relinquish()
        player.chapterPlaylists.productWishlists.relinquish()
        player.chapterPlaylists.rhythmMaps.relinquish()
        player.chapterPlaylists.audacityLabels.relinquish()
        player.chapterPlaylists.audioCourses.relinquish()
        player.chapterPlaylists.audiobooks.relinquish()
        player.chapterPlaylists.soundboards.relinquish()
        player.chapterPlaylists.branchingStories.relinquish()
        player.chapterPlaylists.pendingAlerts.quickChoices.stopPreview(resume: false)

        let controller = player.controller
        controller.clearChapterRepeat()
        controller.clearSegmentLoop()
        if let queued = controller.queue.first(where: { $0.id == track.id }), queued.url != track.url {
            _ = controller.removeFromQueue(id: track.id)
        }
        if !controller.queue.contains(where: { $0.id == track.id }) {
            _ = controller.enqueue(track)
        }
        player.relinquishRegisteredAudioTools(except: self)
        guard controller.load(trackID: track.id) else {
            errorText = "Could not open the audio for \(entry.title)"
            player.refresh()
            return false
        }
        if controller.duration.isFinite, controller.duration > 0,
           start >= controller.duration || end > controller.duration + 0.05 {
            _ = controller.pause()
            errorText = "The audio file is shorter than the CUE sheet describes"
            player.refresh()
            return false
        }
        guard controller.play(), controller.seek(to: start) else {
            _ = controller.pause()
            errorText = "Could not play \(entry.title)"
            player.refresh()
            return false
        }
        activeAlbumID = albumID
        activeEntryID = entryID
        activeTrackID = trackID
        player.cueAlbumMonitoringEnabled = false
        player.registeredAudioTools.removeAll { $0.tool == nil || $0.tool === self }
        position = start
        lastSavedPosition = start
        installFinishHandler()
        player.refresh()
        recordCounters()
        player.cueAlbumMonitoringEnabled = true
        player.registerAudioTool(self)
        errorText = nil
        statusText = "Playing \(entry.title)"
        saveCheckpoint(position: start)
        startMonitoring()
        return true
    }

    public func togglePause() {
        check()
        guard isActive, let player else { return }
        if player.isPlaying {
            _ = player.controller.pause()
            saveCheckpoint(position: player.currentTime)
            statusText = "Paused"
        } else {
            guard player.controller.play(), player.controller.seek(to: position) else {
                finishSession(pause: true)
                errorText = "Could not resume this CUE track"
                return
            }
            recordCounters()
            statusText = activeEntry.map { "Playing \($0.title)" }
        }
        player.refresh()
    }

    @discardableResult
    public func seek(to offset: TimeInterval) -> Bool {
        check()
        guard let player, let album = activeAlbum, let entry = activeEntry,
              let end = album.endTime(for: entry.id, library: library) else {
            errorText = "Play a CUE track before seeking"
            return false
        }
        guard offset.isFinite, offset >= 0, offset < end - entry.start else {
            errorText = "Choose a position inside this CUE track"
            return false
        }
        guard player.controller.seek(to: entry.start + offset) else {
            errorText = "Could not move to that position"
            return false
        }
        position = entry.start + offset
        recordCounters()
        saveCheckpoint(position: position)
        player.refresh()
        return true
    }

    public func next() {
        guard let album = activeAlbum, let entry = activeEntry,
              let index = album.entries.firstIndex(where: { $0.id == entry.id }) else { return }
        if index + 1 < album.entries.count {
            _ = play(albumID: album.id, entryID: album.entries[index + 1].id)
        } else if album.mode == .repeatAlbum, let first = album.entries.first {
            _ = play(albumID: album.id, entryID: first.id)
        } else {
            stop()
        }
    }

    public func previous() {
        guard let album = activeAlbum, let entry = activeEntry,
              let index = album.entries.firstIndex(where: { $0.id == entry.id }) else { return }
        if let player, player.currentTime - entry.start > 3 {
            _ = seek(to: 0)
        } else if index > 0 {
            _ = play(albumID: album.id, entryID: album.entries[index - 1].id)
        } else {
            _ = seek(to: 0)
        }
    }

    public func stop() {
        guard isActive else { return }
        capturePosition()
        saveCheckpoint(position: position)
        let savedError = errorText
        finishSession(pause: true)
        errorText = savedError
        statusText = "CUE playback stopped. Your place was saved"
    }

    public func relinquish() {
        guard isActive else { return }
        capturePosition()
        saveCheckpoint(position: position)
        finishSession(pause: false)
        statusText = "CUE playback ended because another player tool started"
    }

    private func capturePosition() {
        guard let player, let album = activeAlbum, let entry = activeEntry,
              player.currentTrack?.id == activeTrackID,
              player.controller.chapterAudioLoadCount == expectedLoads,
              player.controller.finishedPlaybackCount == expectedFinishes else { return }
        let time = player.currentTime
        guard time.isFinite else { return }
        let end = album.endTime(for: entry.id, library: library) ?? time
        position = min(max(time, entry.start), max(entry.start, end))
    }

    private func saveCheckpoint(position: TimeInterval) {
        guard let albumID = activeAlbumID, let entryID = activeEntryID,
              let index = state.albums.firstIndex(where: { $0.id == albumID }) else { return }
        var next = state
        next.albums[index].checkpoint = CueAlbumCheckpoint(entryID: entryID, position: position)
        if next != state {
            if commit(next, recordUndo: false) {
                lastSavedPosition = position
            }
        }
    }

    private func recordCounters() {
        guard let controller = player?.controller else { return }
        expectedSeeks = controller.userSeekCount
        expectedStops = controller.playbackStopCount
        expectedFinishes = controller.finishedPlaybackCount
        expectedLoads = controller.chapterAudioLoadCount
        expectedSleep = controller.sleepPauseCount + controller.sleepStoppedFinishCount
    }

    private func installFinishHandler() {
        guard let player else { return }
        let token = UUID()
        finishToken = token
        ownsFinishHandler = true
        player.controller.chapterPlaylistFinishHandler = { [weak self] in
            guard let self, self.finishToken == token else { return }
            self.check()
        }
    }

    private func finishSession(pause: Bool) {
        monitor?.cancel()
        monitor = nil
        finishToken = UUID()
        if let player {
            let otherOwner = player.chapterPlaylists.isActive || player.chapterPlaylists.loopPractice.isActive
            if ownsFinishHandler && !otherOwner {
                player.controller.chapterPlaylistFinishHandler = nil
            }
            if pause && !otherOwner && player.currentTrack?.id == activeTrackID &&
                player.controller.chapterAudioLoadCount == expectedLoads && player.isPlaying {
                _ = player.controller.pause()
            }
        }
        ownsFinishHandler = false
        activeAlbumID = nil
        activeEntryID = nil
        activeTrackID = nil
        player?.refresh()
    }

    private func startMonitoring() {
        monitor?.cancel()
        monitor = nil
        guard let player, player.chapterPlaylists.automaticMonitoring else { return }
        monitor = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: 100_000_000)
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                self.check()
                if !self.isActive { return }
            }
        }
    }

    func releaseIfPlayerChanged() {
        guard isActive, let player else { return }
        if player.currentTrack?.id != activeTrackID ||
            player.controller.chapterAudioLoadCount != expectedLoads {
            finishSession(pause: false)
            statusText = "CUE playback ended because other audio was opened"
        }
    }

    public func check() {
        guard isActive, let player, let album = activeAlbum, let entry = activeEntry else { return }
        let controller = player.controller
        if player.chapterPlaylists.isActive || player.chapterPlaylists.loopPractice.isActive {
            finishSession(pause: false)
            statusText = "CUE playback ended because another player tool started"
            return
        }
        let sleep = controller.sleepPauseCount + controller.sleepStoppedFinishCount
        if sleep != expectedSleep {
            capturePosition()
            saveCheckpoint(position: position)
            finishSession(pause: true)
            statusText = "CUE playback stopped by the sleep timer"
            return
        }
        guard player.currentTrack?.id == activeTrackID,
              controller.chapterAudioLoadCount == expectedLoads else {
            finishSession(pause: false)
            statusText = "CUE playback ended because other audio was opened"
            return
        }
        if case .failed = controller.state {
            saveCheckpoint(position: position)
            finishSession(pause: false)
            errorText = "The CUE track could not be played. Check its audio file"
            return
        }
        guard let end = album.endTime(for: entry.id, library: library) else {
            finishSession(pause: true)
            errorText = "The audio for this CUE track was removed from the library"
            return
        }
        if controller.finishedPlaybackCount != expectedFinishes {
            player.consumeChapterPlaylistFinishedTracks()
            completeEntry()
            return
        }
        if controller.playbackStopCount != expectedStops || controller.state == .stopped || controller.state == .idle {
            saveCheckpoint(position: position)
            finishSession(pause: false)
            statusText = "CUE playback stopped"
            return
        }
        let time = player.currentTime
        guard time.isFinite else {
            finishSession(pause: true)
            errorText = "The current playback time is unavailable"
            return
        }
        if controller.userSeekCount != expectedSeeks {
            expectedSeeks = controller.userSeekCount
            if time < entry.start - 0.05 || time >= end {
                finishSession(pause: false)
                statusText = "CUE playback ended because you moved outside the track"
                return
            }
        }
        if time >= end {
            completeEntry()
            return
        }
        if time < entry.start - 0.5 {
            finishSession(pause: false)
            statusText = "CUE playback ended because the audio moved before this track"
            return
        }
        position = max(entry.start, time)
        if abs(position - lastSavedPosition) >= 5 {
            lastSavedPosition = position
            saveCheckpoint(position: position)
        }
    }

    private func completeEntry() {
        guard let album = activeAlbum, let entry = activeEntry,
              let index = album.entries.firstIndex(where: { $0.id == entry.id }),
              let albumIndex = state.albums.firstIndex(where: { $0.id == album.id }) else { return }

        var nextIndex: Int?
        switch album.mode {
        case .continuous:
            nextIndex = index + 1 < album.entries.count ? index + 1 : nil
        case .single:
            nextIndex = nil
        case .repeatEntry:
            nextIndex = index
        case .repeatAlbum:
            nextIndex = index + 1 < album.entries.count ? index + 1 : 0
        }

        var next = state
        if !next.albums[albumIndex].completedEntryIDs.contains(entry.id) {
            next.albums[albumIndex].completedEntryIDs.append(entry.id)
        }
        let following = index + 1 < album.entries.count ? album.entries[index + 1] : nil
        if album.mode == .repeatEntry {
            next.albums[albumIndex].checkpoint = CueAlbumCheckpoint(entryID: entry.id, position: entry.start)
        } else if let following {
            next.albums[albumIndex].checkpoint = CueAlbumCheckpoint(entryID: following.id, position: following.start)
        } else {
            next.albums[albumIndex].checkpoint = nil
        }
        let saved = commit(next, recordUndo: false)
        let saveError = errorText

        if let nextIndex {
            let target = album.entries[nextIndex]
            finishSession(pause: true)
            if !play(albumID: album.id, entryID: target.id) {
                let playbackError = errorText ?? "Could not play the next CUE track"
                errorText = playbackError
            } else if !saved {
                errorText = saveError
            }
        } else {
            finishSession(pause: true)
            statusText = following == nil ? "Finished \(album.title)" : "Finished \(entry.title)"
            if !saved { errorText = saveError }
        }
    }
}
