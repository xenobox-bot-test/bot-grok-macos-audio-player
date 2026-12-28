import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class PLSPlaylistModel: ObservableObject {
    @Published public private(set) var state = PLSPlaylistState()
    @Published public private(set) var preview: PLSPlaylist?
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var activePlaylistID: UUID?
    @Published public private(set) var activeEntryID: UUID?
    @Published public private(set) var position: TimeInterval = 0
    @Published private var undoHistory: [PLSPlaylistState] = []

    private var store: StudyFileStore<PLSPlaylistState>?
    private weak var player: PlayerViewModel?
    private var monitor: Task<Void, Never>?
    private var previewDirectory: URL?
    private var activeTrackID: UUID?
    private var expectedLoad = 0
    private var expectedFinish = 0
    private var expectedStop = 0
    private var expectedSleep = 0
    private var lastSaved = 0.0
    private var finishToken = UUID()

    public init() {}

    deinit { monitor?.cancel() }

    public var isActive: Bool { activePlaylistID != nil && activeEntryID != nil }
    public var canUndo: Bool { !undoHistory.isEmpty && !loadFailed }

    public func connect(player: PlayerViewModel) {
        if let current = self.player, current !== player { stop() }
        self.player = player
    }

    public func attach(_ store: StudyFileStore<PLSPlaylistState>) {
        stop()
        self.store = store
        reload()
    }

    public func reload() {
        guard let store else { return }
        stop()
        do {
            state = try store.load() ?? PLSPlaylistState()
            loadFailed = false
            errorText = nil
            undoHistory = []
        } catch {
            loadFailed = true
            errorText = "Could not read saved PLS playlists: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recoverUnreadableData() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let empty = PLSPlaylistState()
            try store.save(empty)
            state = empty
            loadFailed = false
            errorText = nil
            undoHistory = []
            statusText = "PLS playlists were reset. The unreadable file was backed up"
            return true
        } catch {
            errorText = "Could not recover PLS playlists: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }

    @discardableResult
    private func commit(_ next: PLSPlaylistState, undo: Bool = true) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved PLS playlists before making changes"
            return false
        }
        do {
            try next.validate()
            try store?.save(next)
            if undo && state != next {
                undoHistory.append(state)
                if undoHistory.count > 30 { undoHistory.removeFirst() }
            }
            state = next
            errorText = nil
            return true
        } catch {
            errorText = "Could not save PLS playlists: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    private func edit(_ id: UUID, interrupts: Bool = false, _ body: (inout PLSPlaylist) throws -> Void) -> Bool {
        guard let index = state.playlists.firstIndex(where: { $0.id == id }) else {
            errorText = "This PLS playlist no longer exists"
            return false
        }
        do {
            var candidate = state.playlists[index]
            try body(&candidate)
            try candidate.validate()
            if interrupts && activePlaylistID == id { stop() }
            var next = state
            var updated = next.playlists[index]
            try body(&updated)
            next.playlists[index] = updated
            return commit(next)
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    public func select(_ id: UUID) {
        guard state.selectedID != id, state.playlists.contains(where: { $0.id == id }) else { return }
        var next = state
        next.selectedID = id
        _ = commit(next, undo: false)
    }

    public func undo() {
        guard canUndo, let previous = undoHistory.last else { return }
        stop()
        if commit(previous, undo: false) {
            undoHistory.removeLast()
            statusText = "Undid the last PLS playlist change"
        }
    }

    public func uniqueName(_ proposed: String) -> String {
        var base = proposed.trimmingCharacters(in: .whitespacesAndNewlines)
        if base.isEmpty { base = "Imported PLS Playlist" }
        base = String(base.prefix(180))
        let names = Set(state.playlists.map {
            $0.name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        })
        func key(_ value: String) -> String {
            value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        }
        if !names.contains(key(base)) { return base }
        var number = 2
        while names.contains(key("\(base) \(number)")) { number += 1 }
        return "\(base) \(number)"
    }

    @discardableResult
    public func create(name: String, fromQueue: Bool = false) -> UUID? {
        guard let player else {
            errorText = "The player is not available"
            return nil
        }
        var entries: [PLSEntry] = []
        if fromQueue {
            for track in player.controller.queue {
                guard let libraryTrack = player.library.first(where: { $0.id == track.id }) else {
                    errorText = "\(track.title) is in the queue but not in the library. Add it to the library first"
                    return nil
                }
                entries.append(PLSEntry(track: libraryTrack))
            }
            guard !entries.isEmpty else {
                errorText = "The playback queue is empty"
                return nil
            }
        }
        let playlist = PLSPlaylist(name: name.trimmingCharacters(in: .whitespacesAndNewlines), entries: entries)
        return saveNew(playlist) ? playlist.id : nil
    }

    private func saveNew(_ playlist: PLSPlaylist) -> Bool {
        var next = state
        next.playlists.append(playlist)
        next.selectedID = playlist.id
        guard commit(next) else { return false }
        statusText = "Saved \(playlist.name)"
        return true
    }

    @discardableResult
    public func prepareImport(_ text: String, name: String, baseDirectory: URL? = nil) -> Bool {
        do {
            let parsed = try PLSCodec.parse(text, name: name.trimmingCharacters(in: .whitespacesAndNewlines))
            preview = PLSCodec.resolve(parsed, library: player?.library ?? [], baseDirectory: baseDirectory)
            previewDirectory = baseDirectory
            if !loadFailed { errorText = nil }
            let unresolved = preview?.entries.filter { $0.trackID == nil }.count ?? 0
            statusText = "Review \(parsed.entries.count) entries. \(unresolved) could not be matched"
            return true
        } catch {
            preview = nil
            previewDirectory = nil
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func prepareImport(from url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            guard url.isFileURL else { throw PLSPlaylistError.invalid("Choose a local PLS file") }
            let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard values.isRegularFile == true else {
                throw PLSPlaylistError.invalid("Choose a PLS file, not a folder")
            }
            guard (values.fileSize ?? 0) <= PLSCodec.maximumBytes else {
                throw PLSPlaylistError.invalid("The PLS file is larger than 2 MB")
            }
            let data = try Data(contentsOf: url)
            guard data.count <= PLSCodec.maximumBytes else {
                throw PLSPlaylistError.invalid("The PLS file is larger than 2 MB")
            }
            let text: String?
            if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
                text = String(data: data, encoding: .utf16)
            } else {
                text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
            }
            guard let text else {
                throw PLSPlaylistError.invalid("The PLS file uses an unsupported text encoding")
            }
            return prepareImport(
                text,
                name: uniqueName(url.deletingPathExtension().lastPathComponent),
                baseDirectory: url.deletingLastPathComponent()
            )
        } catch {
            preview = nil
            previewDirectory = nil
            errorText = "Could not open the PLS file: \(error.localizedDescription)"
            return false
        }
    }

    public func renamePreview(_ name: String) {
        preview?.name = name
    }

    public func mapPreview(_ entryID: UUID, to trackID: UUID?) {
        guard let index = preview?.entries.firstIndex(where: { $0.id == entryID }) else { return }
        if let trackID, player?.library.contains(where: { $0.id == trackID }) != true {
            errorText = "The selected audio is no longer in the library"
            return
        }
        preview?.entries[index].trackID = trackID
    }

    public func cancelImport() {
        preview = nil
        previewDirectory = nil
    }

    @discardableResult
    public func savePreview(appendingTo destination: UUID? = nil, omitUnresolved: Bool = false) -> UUID? {
        guard var incoming = preview else {
            errorText = "Import a PLS playlist first"
            return nil
        }
        incoming.name = incoming.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let previewDirectory, previewDirectory.isFileURL {
            for index in incoming.entries.indices {
                let entry = incoming.entries[index]
                let normalized = entry.location.replacingOccurrences(of: "\\", with: "/")
                if !entry.isRemote, !entry.location.lowercased().hasPrefix("file:"), !normalized.hasPrefix("/") {
                    incoming.entries[index].baseDirectory = previewDirectory.standardizedFileURL.path
                }
            }
        }
        if omitUnresolved {
            let available = Set((player?.library ?? []).map(\.id))
            incoming.entries.removeAll { entry in
                guard let id = entry.trackID else { return true }
                return !available.contains(id)
            }
        }
        let result: UUID
        if let destination {
            guard edit(destination, interrupts: true, { playlist in
                playlist.entries.append(contentsOf: incoming.entries)
            }) else { return nil }
            result = destination
            statusText = "Added \(incoming.entries.count) entries to the playlist"
        } else {
            guard saveNew(incoming) else { return nil }
            result = incoming.id
        }
        cancelImport()
        return result
    }

    @discardableResult
    public func rename(_ id: UUID, to name: String) -> Bool {
        edit(id) { $0.name = name.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    @discardableResult
    public func add(_ trackID: UUID, to id: UUID) -> Bool {
        guard let track = player?.library.first(where: { $0.id == trackID }) else {
            errorText = "Choose audio from the library"
            return false
        }
        return edit(id) { $0.entries.append(PLSEntry(track: track)) }
    }

    @discardableResult
    public func remove(_ entryID: UUID, from id: UUID) -> Bool {
        let isCurrent = activePlaylistID == id && activeEntryID == entryID
        return edit(id, interrupts: isCurrent) { playlist in
            guard let index = playlist.entries.firstIndex(where: { $0.id == entryID }) else {
                throw PLSPlaylistError.invalid("This PLS entry no longer exists")
            }
            playlist.entries.remove(at: index)
            if playlist.currentEntryID == entryID {
                playlist.currentEntryID = index < playlist.entries.count ? playlist.entries[index].id : nil
                playlist.position = 0
            }
        }
    }

    @discardableResult
    public func move(_ entryID: UUID, in id: UUID, by offset: Int) -> Bool {
        edit(id) { playlist in
            guard let index = playlist.entries.firstIndex(where: { $0.id == entryID }),
                  offset == -1 || offset == 1,
                  playlist.entries.indices.contains(index + offset) else {
                throw PLSPlaylistError.invalid("This entry cannot be moved further")
            }
            playlist.entries.swapAt(index, index + offset)
        }
    }

    @discardableResult
    public func updateTitle(_ title: String, entryID: UUID, in id: UUID) -> Bool {
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return edit(id) { playlist in
            guard !cleaned.isEmpty else { throw PLSPlaylistError.invalid("Enter a title for this entry") }
            guard let index = playlist.entries.firstIndex(where: { $0.id == entryID }) else {
                throw PLSPlaylistError.invalid("This PLS entry no longer exists")
            }
            playlist.entries[index].title = cleaned
        }
    }

    @discardableResult
    public func map(_ entryID: UUID, in id: UUID, to trackID: UUID?) -> Bool {
        if let trackID, player?.library.contains(where: { $0.id == trackID }) != true {
            errorText = "The selected audio is no longer in the library"
            return false
        }
        return edit(id, interrupts: activePlaylistID == id && activeEntryID == entryID) { playlist in
            guard let index = playlist.entries.firstIndex(where: { $0.id == entryID }) else {
                throw PLSPlaylistError.invalid("This PLS entry no longer exists")
            }
            if playlist.entries[index].trackID != trackID {
                playlist.entries[index].trackID = trackID
                if playlist.currentEntryID == entryID { playlist.position = 0 }
            }
        }
    }

    @discardableResult
    public func rematch(_ id: UUID, directory: URL? = nil) -> Bool {
        guard let player else { return false }
        guard edit(id, { playlist in
            playlist = PLSCodec.resolve(playlist, library: player.library, baseDirectory: directory)
        }) else { return false }
        let count = state.playlists.first(where: { $0.id == id })?.entries.filter { unavailableReason($0) != nil }.count ?? 0
        statusText = count == 0 ? "All entries are available" : "\(count) entries still need attention"
        return true
    }

    @discardableResult
    public func removeDuplicates(_ id: UUID) -> Bool {
        edit(id, interrupts: true) { playlist in
            var seen = Set<String>()
            var kept: [PLSEntry] = []
            var replacements: [UUID: UUID] = [:]
            var firstByKey: [String: UUID] = [:]
            for entry in playlist.entries {
                let key = entry.trackID.map { "track:" + $0.uuidString } ?? "location:" + entry.location
                if seen.insert(key).inserted {
                    kept.append(entry)
                    firstByKey[key] = entry.id
                } else if let original = firstByKey[key] {
                    replacements[entry.id] = original
                }
            }
            playlist.entries = kept
            if let current = playlist.currentEntryID, let replacement = replacements[current] {
                playlist.currentEntryID = replacement
            }
        }
    }

    @discardableResult
    public func setOptions(_ id: UUID, repeats: Bool, skipUnavailable: Bool) -> Bool {
        edit(id) {
            $0.repeats = repeats
            $0.skipUnavailable = skipUnavailable
        }
    }

    @discardableResult
    public func delete(_ id: UUID) -> Bool {
        guard state.playlists.contains(where: { $0.id == id }) else {
            errorText = "This PLS playlist no longer exists"
            return false
        }
        if activePlaylistID == id { stop() }
        var next = state
        next.playlists.removeAll { $0.id == id }
        if next.selectedID == id { next.selectedID = next.playlists.first?.id }
        return commit(next)
    }

    public func unavailableReason(_ entry: PLSEntry) -> String? {
        guard let id = entry.trackID, let track = player?.library.first(where: { $0.id == id }) else {
            return entry.isRemote ? "This stream is not in the local library" : "No matching audio in the library"
        }
        if track.url.isFileURL && !FileManager.default.fileExists(atPath: track.url.path) {
            return "The audio file is missing"
        }
        return nil
    }

    @discardableResult
    public func addToQueue(_ id: UUID) -> Int {
        guard let player, let playlist = state.playlists.first(where: { $0.id == id }) else {
            errorText = "This PLS playlist is not available"
            return 0
        }
        var added = 0
        var skipped = 0
        for entry in playlist.entries {
            guard unavailableReason(entry) == nil, let trackID = entry.trackID,
                  let track = player.library.first(where: { $0.id == trackID }) else {
                skipped += 1
                continue
            }
            if player.controller.queue.contains(where: { $0.id == track.id }) {
                skipped += 1
            } else if player.enqueue(track) {
                added += 1
            } else {
                skipped += 1
            }
        }
        statusText = "Added \(added) tracks to the queue. Skipped \(skipped) unavailable or existing entries"
        return added
    }

    @discardableResult
    public func setExportStyle(_ style: PLSPathStyle) -> Bool {
        var next = state
        next.exportStyle = style
        return commit(next, undo: false)
    }

    @discardableResult
    public func export(_ id: UUID, to url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            guard let playlist = state.playlists.first(where: { $0.id == id }) else {
                throw PLSPlaylistError.invalid("This PLS playlist no longer exists")
            }
            guard url.isFileURL else { throw PLSPlaylistError.invalid("Choose a local destination") }
            let library = player?.library ?? []
            let destination = url.standardizedFileURL.resolvingSymlinksInPath()
            if library.contains(where: { $0.url.standardizedFileURL.resolvingSymlinksInPath() == destination }) ||
                store?.fileURL.standardizedFileURL.resolvingSymlinksInPath() == destination {
                throw PLSPlaylistError.invalid("Choose a different file so that audio and saved data are not overwritten")
            }
            let text = try PLSCodec.export(playlist, library: library, directory: url.deletingLastPathComponent(), style: state.exportStyle)
            try Data(text.utf8).write(to: url, options: .atomic)
            if !loadFailed { errorText = nil }
            statusText = "Exported \(playlist.name)"
            return true
        } catch {
            errorText = "Could not export the PLS playlist: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func resume(_ id: UUID) -> Bool {
        guard let playlist = state.playlists.first(where: { $0.id == id }) else {
            errorText = "This PLS playlist no longer exists"
            return false
        }
        if activePlaylistID == id {
            if let player, !player.isPlaying { togglePause() }
            return isActive
        }
        guard let entryID = playlist.currentEntryID ?? playlist.entries.first?.id else {
            errorText = "Add audio to this playlist before playing"
            return false
        }
        return play(id, entryID: entryID, from: playlist.position)
    }

    @discardableResult
    public func play(_ id: UUID, entryID: UUID, from requested: TimeInterval = 0) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved PLS playlists before playing"
            return false
        }
        guard let player else {
            errorText = "The player is not available"
            return false
        }
        guard let playlist = state.playlists.first(where: { $0.id == id }),
              let startIndex = playlist.entries.firstIndex(where: { $0.id == entryID }) else {
            errorText = "This PLS entry no longer exists"
            return false
        }
        guard requested.isFinite, requested >= 0 else {
            errorText = "Choose a valid playback position"
            return false
        }

        var chosen: PLSEntry?
        var skipped = 0
        for index in startIndex..<playlist.entries.count {
            let entry = playlist.entries[index]
            if unavailableReason(entry) == nil {
                chosen = entry
                break
            }
            if !playlist.skipUnavailable { break }
            skipped += 1
        }
        guard let entry = chosen, let trackID = entry.trackID,
              let track = player.library.first(where: { $0.id == trackID }) else {
            let first = playlist.entries[startIndex]
            errorText = unavailableReason(first) ?? "No playable audio remains in this playlist"
            return false
        }

        if isActive { stop() }
        let tools = player.chapterPlaylists
        if tools.isActive { tools.stop() }
        if tools.loopPractice.isActive { tools.loopPractice.stop() }
        tools.cueAlbums.relinquish()
        tools.recordingComparisons.relinquish()
        tools.listeningTournaments.relinquish()
        tools.listeningClubs.relinquish()
        tools.audioIntervals.relinquish()
        tools.podcastErrata.relinquish()
        tools.contentWarnings.relinquish()
        tools.bilingualSubtitles.relinquish()
        tools.listeningMoodMaps.relinquish()
        tools.listeningCoverage.relinquish()
        tools.guidedBreathing.relinquish()
        tools.episodePreviewSampler.relinquish()
        tools.dramaGuides.relinquish()
        tools.podcastDecisions.relinquish()
        tools.podcastExperiments.relinquish()
        tools.expiringAudio.relinquish()
        tools.audioPresentations.relinquish()
        tools.podcastLectureOutlines.relinquish()
        tools.episodeSittingPlans.relinquish()
        tools.podcastOpinionSurveys.relinquish()
        tools.audioPrivacyReviews.relinquish()
        tools.audioMeetingMinutes.relinquish()
        tools.podcastTutorials.relinquish()
        tools.audioQualityReports.relinquish()
        tools.podcastDubbingProjects.relinquish()
        tools.fieldRecordingJournals.relinquish()
        tools.audioAuctions.relinquish()
        tools.audioFamilyTrees.relinquish()
        tools.podcastInterviewPreps.relinquish()
        tools.podcastListenerMailbags.relinquish()
        tools.podcastAdBreaks.relinquish()
        tools.podcastAudioJigsaws.relinquish()
        tools.podcastWordSearches.relinquish()
        tools.podcastRecordingSchedules.relinquish()
        tools.podcastCrowdfundings.relinquish()
        tools.podcastTeleprompters.relinquish()
        tools.podcastRankedVotings.relinquish()
        tools.podcastVersionAlignments.relinquish()
        tools.podcastVideoShots.relinquish()
        tools.podcastListeningBingos.relinquish()
        tools.podcastStudioEquipment.relinquish()
        tools.podcastAudioDescriptions.relinquish()
        tools.podcastProductionBudgets.relinquish()
        tools.podcastCutPlans.relinquish()
        tools.podcastSponsorships.relinquish()
        tools.podcastLiveShows.relinquish()
        tools.audioMuseumExhibitions.relinquish()
        tools.audioEscapeRooms.relinquish()
        tools.sportsMatchLogs.relinquish()
        tools.foleyCueSheets.relinquish()
        tools.podcastRightsClearances.relinquish()
        tools.audioMysteryCases.relinquish()
        tools.oralHistoryArchives.relinquish()
        tools.listeningScavengerHunts.relinquish()
        tools.podcastDataNotebooks.relinquish()
        tools.productWishlists.relinquish()
        tools.rhythmMaps.relinquish()
        tools.audacityLabels.relinquish()
        tools.audioCourses.relinquish()
        tools.audiobooks.relinquish()
        tools.soundboards.relinquish()
        tools.branchingStories.relinquish()
        tools.pendingAlerts.quickChoices.stopPreview(resume: false)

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
            errorText = "Could not open \(entry.title)"
            player.refresh()
            return false
        }
        let initial = entry.id == entryID ? requested : 0
        let duration = controller.duration
        let start = duration.isFinite && duration > 0 && initial >= duration ? 0 : initial
        guard controller.play(), controller.seek(to: start) else {
            _ = controller.pause()
            errorText = "Could not play \(entry.title)"
            player.refresh()
            return false
        }

        activePlaylistID = id
        activeEntryID = entry.id
        activeTrackID = track.id
        position = start
        lastSaved = start
        let token = UUID()
        finishToken = token
        controller.chapterPlaylistFinishHandler = { [weak self] in
            guard let self, self.finishToken == token else { return }
            self.check()
        }
        recordCounters()
        player.plsPlaylistMonitoringEnabled = true
        player.registerAudioTool(self)
        player.refresh()
        errorText = nil
        statusText = skipped == 0 ? "Playing \(entry.title)" : "Playing \(entry.title). Skipped \(skipped) unavailable entries"
        savePosition()
        startMonitoring()
        return true
    }

    public func togglePause() {
        check()
        guard isActive, let player else { return }
        if player.isPlaying {
            _ = player.controller.pause()
            capture()
            savePosition()
            statusText = "Paused"
        } else {
            guard player.controller.play(), player.controller.seek(to: position) else {
                end(pause: true)
                errorText = "Could not resume the PLS playlist"
                return
            }
            recordCounters()
            statusText = "Playing"
        }
        player.refresh()
    }

    @discardableResult
    public func seek(to time: TimeInterval) -> Bool {
        guard isActive, let player else {
            errorText = "Play a PLS playlist before seeking"
            return false
        }
        let duration = player.controller.duration
        guard time.isFinite, time >= 0, duration.isFinite, time < duration else {
            errorText = "Choose a position inside the current audio"
            return false
        }
        guard player.controller.seek(to: time) else {
            errorText = "Could not move to that position"
            return false
        }
        position = time
        savePosition()
        player.refresh()
        return true
    }

    public func next() {
        advance(automatic: false)
    }

    public func previous() {
        guard let id = activePlaylistID, let entryID = activeEntryID,
              let playlist = state.playlists.first(where: { $0.id == id }),
              let index = playlist.entries.firstIndex(where: { $0.id == entryID }) else { return }
        capture()
        if position > 3 || index == 0 {
            _ = seek(to: 0)
            return
        }
        var target = index - 1
        if playlist.skipUnavailable {
            while target > 0 && unavailableReason(playlist.entries[target]) != nil {
                target -= 1
            }
            if unavailableReason(playlist.entries[target]) != nil {
                _ = seek(to: 0)
                return
            }
        }
        _ = play(id, entryID: playlist.entries[target].id)
    }

    private func advance(automatic: Bool) {
        guard let id = activePlaylistID, let entryID = activeEntryID,
              let playlist = state.playlists.first(where: { $0.id == id }),
              let index = playlist.entries.firstIndex(where: { $0.id == entryID }) else { return }

        var target: PLSEntry?
        if index + 1 < playlist.entries.count {
            let remaining = playlist.entries.dropFirst(index + 1)
            target = playlist.skipUnavailable ? remaining.first(where: { unavailableReason($0) == nil }) : remaining.first
        }
        if target == nil && playlist.repeats {
            target = playlist.skipUnavailable
                ? playlist.entries.first(where: { unavailableReason($0) == nil })
                : playlist.entries.first
        }
        if automatic {
            end(pause: true)
        } else {
            stop()
        }
        if let target {
            if !play(id, entryID: target.id) {
                let message = errorText
                setCheckpoint(id, entryID: target.id, position: 0)
                if let message { errorText = message }
            }
        } else {
            setCheckpoint(id, entryID: nil, position: 0)
            statusText = "Finished \(playlist.name)"
        }
    }

    public func stop() {
        guard isActive else { return }
        capture()
        savePosition()
        let savedError = errorText
        end(pause: true)
        errorText = savedError
        statusText = "PLS playback stopped. Your place was saved"
    }

    public func relinquish() {
        guard isActive else { return }
        capture()
        savePosition()
        end(pause: false)
        statusText = "PLS playback ended because another player tool started"
    }

    func releaseIfPlayerChanged() {
        guard isActive, let player else { return }
        if player.currentTrack?.id != activeTrackID || player.controller.chapterAudioLoadCount != expectedLoad {
            end(pause: false)
            statusText = "PLS playback ended because other audio was opened"
        }
    }

    private func capture() {
        guard let player, player.currentTrack?.id == activeTrackID,
              player.controller.chapterAudioLoadCount == expectedLoad,
              player.controller.finishedPlaybackCount == expectedFinish else { return }
        let time = player.currentTime
        if time.isFinite { position = max(0, time) }
    }

    private func savePosition() {
        guard let id = activePlaylistID, let entryID = activeEntryID else { return }
        setCheckpoint(id, entryID: entryID, position: position)
        lastSaved = position
    }

    private func setCheckpoint(_ id: UUID, entryID: UUID?, position: TimeInterval) {
        guard let index = state.playlists.firstIndex(where: { $0.id == id }) else { return }
        var next = state
        next.playlists[index].currentEntryID = entryID
        next.playlists[index].position = entryID == nil ? 0 : position
        if next != state { _ = commit(next, undo: false) }
    }

    private func recordCounters() {
        guard let controller = player?.controller else { return }
        expectedLoad = controller.chapterAudioLoadCount
        expectedFinish = controller.finishedPlaybackCount
        expectedStop = controller.playbackStopCount
        expectedSleep = controller.sleepPauseCount + controller.sleepStoppedFinishCount
    }

    private func end(pause: Bool) {
        monitor?.cancel()
        monitor = nil
        finishToken = UUID()
        if let player {
            let tools = player.chapterPlaylists
            let otherOwner = tools.isActive || tools.loopPractice.isActive || tools.cueAlbums.isActive
            if !otherOwner {
                player.controller.chapterPlaylistFinishHandler = nil
                if pause && player.currentTrack?.id == activeTrackID &&
                    player.controller.chapterAudioLoadCount == expectedLoad && player.isPlaying {
                    _ = player.controller.pause()
                }
            }
        }
        activePlaylistID = nil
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
                    try await Task.sleep(nanoseconds: 150_000_000)
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                self.check()
                if !self.isActive { return }
            }
        }
    }

    public func check() {
        guard isActive, let player else { return }
        let controller = player.controller
        let tools = player.chapterPlaylists
        if tools.isActive || tools.loopPractice.isActive || tools.cueAlbums.isActive {
            end(pause: false)
            statusText = "PLS playback ended because another player tool started"
            return
        }
        if controller.sleepPauseCount + controller.sleepStoppedFinishCount != expectedSleep {
            capture()
            savePosition()
            end(pause: true)
            statusText = "PLS playback stopped by the sleep timer"
            return
        }
        guard player.currentTrack?.id == activeTrackID, controller.chapterAudioLoadCount == expectedLoad else {
            end(pause: false)
            statusText = "PLS playback ended because other audio was opened"
            return
        }
        if case .failed = controller.state {
            savePosition()
            end(pause: false)
            errorText = "The PLS entry could not be played. Choose another audio file or try again"
            return
        }
        if controller.finishedPlaybackCount != expectedFinish {
            player.consumeChapterPlaylistFinishedTracks()
            advance(automatic: true)
            return
        }
        if controller.playbackStopCount != expectedStop || controller.state == .stopped || controller.state == .idle {
            savePosition()
            end(pause: false)
            statusText = "PLS playback stopped"
            return
        }
        let time = player.currentTime
        guard time.isFinite else {
            end(pause: true)
            errorText = "The current playback time is unavailable"
            return
        }
        position = max(0, time)
        if abs(position - lastSaved) >= 5 {
            savePosition()
        }
    }
}
