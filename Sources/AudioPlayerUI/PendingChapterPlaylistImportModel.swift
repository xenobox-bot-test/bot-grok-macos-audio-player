import Combine
import Foundation
import AudioPlayerCore

extension ChapterPlaylistModel {
    public var pendingChapterImports: [PendingChapterPlaylistImport] {
        saved.pendingImports ?? []
    }

    func pendingImport(_ id: UUID) -> PendingChapterPlaylistImport? {
        pendingChapterImports.first { $0.id == id }
    }

    func storePendingImports(_ imports: [PendingChapterPlaylistImport], in state: inout ChapterPlaylistState) {
        let remaining = imports.filter { !$0.pendingChapters.isEmpty }
        state.pendingImports = remaining.isEmpty ? nil : remaining
    }

    @discardableResult
    public func discardPendingChapters(_ chapters: Set<Int>? = nil, from id: UUID) -> Bool {
        guard var pending = pendingImport(id) else {
            errorText = "This pending import is no longer available"
            return false
        }
        let removed = chapters ?? Set(pending.pendingChapters)
        let count = pending.pendingChapters.filter { removed.contains($0) }.count
        guard count > 0 else { return false }
        pending.discard(removed)
        var next = saved
        storePendingImports(pendingChapterImports.map { $0.id == id ? pending : $0 }, in: &next)
        guard commit(next) else { return false }
        statusText = "Removed \(count) pending \(count == 1 ? "chapter" : "chapters")"
        return true
    }

    @discardableResult
    public func movePendingImport(_ id: UUID, to destination: SharedChapterImportDestination) -> Bool {
        guard var pending = pendingImport(id) else {
            errorText = "This pending import is no longer available"
            return false
        }
        var next = saved
        switch destination {
        case .newPlaylist:
            var playlist = ChapterPlaylist(name: uniqueName(pending.shared.name))
            playlist.repeats = pending.shared.repeats
            playlist.pausesBetweenChapters = pending.shared.pausesBetweenChapters
            next.playlists.append(playlist)
            pending.playlistID = playlist.id
            pending.originalPlaylistName = playlist.name
            pending.initialCheckpoint = nil
        case .existingPlaylist(let playlistID):
            guard let playlist = saved.playlists.first(where: { $0.id == playlistID }) else {
                errorText = "The destination playlist was deleted. Choose another destination"
                return false
            }
            guard playlistID != pending.playlistID else { return true }
            pending.playlistID = playlistID
            pending.originalPlaylistName = playlist.name
            pending.restorePosition = false
            pending.initialCheckpoint = playlist.checkpoint
        }
        pending.anchors = []
        storePendingImports(pendingChapterImports.map { $0.id == id ? pending : $0 }, in: &next)
        next.selectedID = pending.playlistID
        guard commit(next) else { return false }
        statusText = "Pending chapters will be added to \(pending.originalPlaylistName)"
        return true
    }

    func readyPendingChapterCount(player: PlayerViewModel) -> Int {
        guard !pendingChapterImports.isEmpty else { return 0 }
        let library = sharedPlaylistLocalEpisodes(player: player)
        return pendingChapterImports.reduce(0) { total, pending in
            let matches = pending.automaticMatches(in: library)
            return total + pending.plan(library: library, matches: matches).entries.count
        }
    }
}

@MainActor
public final class PendingChapterPlaylistImportModel: ObservableObject {
    public let pendingID: UUID
    @Published public private(set) var library: [ChapterPlaylistLocalEpisode] = []
    @Published public private(set) var matches: [Int: SharedEpisodeMatch] = [:]
    @Published public private(set) var choices: [Int: SharedChapterChoice] = [:]
    @Published public private(set) var plan: SharedChapterImportPlan?
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var isImportingAudio = false
    @Published public var offsetTexts: [Int: String] = [:]
    @Published public var placement: PendingChapterPlacement = .originalOrder
    @Published public var skipDuplicates: Bool

    private weak var player: PlayerViewModel?
    private weak var playlists: ChapterPlaylistModel?
    private var rematchedEpisodes = Set<Int>()

    public init(pendingID: UUID, player: PlayerViewModel, playlists: ChapterPlaylistModel) {
        self.pendingID = pendingID
        self.player = player
        self.playlists = playlists
        skipDuplicates = playlists.pendingImport(pendingID)?.skipDuplicates ?? true
        refreshLibrary()
    }

    public var pending: PendingChapterPlaylistImport? {
        playlists?.pendingImport(pendingID)
    }

    public var destination: ChapterPlaylist? {
        guard let pending, let playlists else { return nil }
        return playlists.saved.playlists.first { $0.id == pending.playlistID }
    }

    public var invalidOffsets: Bool {
        offsetTexts.contains { episode, text in
            matches[episode]?.trackID != nil && ChapterPlaylistImportModel.parseOffset(text) == nil
        }
    }

    public var canImport: Bool {
        guard let playlists, !playlists.loadFailed, !isImportingAudio,
              destination != nil, !invalidOffsets else { return false }
        return plan?.entries.isEmpty == false
    }

    public func refreshLibrary() {
        guard let player, let pending, let playlists else {
            plan = nil
            return
        }
        library = playlists.sharedPlaylistLocalEpisodes(player: player)
        let available = Set(library.map { $0.id })
        var automatic = pending.automaticMatches(in: library)
        for episode in pending.pendingEpisodes where rematchedEpisodes.contains(episode.id) {
            automatic[episode.id] = SharedChapterPlaylistMatcher.match(episode, in: library)
        }
        var updated: [Int: SharedEpisodeMatch] = [:]
        for episode in pending.pendingEpisodes {
            if let previous = matches[episode.id] {
                if previous.kind == .skipped {
                    updated[episode.id] = previous
                    continue
                }
                if previous.kind == .manual, let id = previous.trackID, available.contains(id) {
                    updated[episode.id] = previous
                    continue
                }
                if let current = automatic[episode.id] {
                    if previous.kind == .automatic && previous.trackID == current.trackID {
                        var kept = current
                        kept.offset = previous.offset
                        updated[episode.id] = kept
                    } else {
                        updated[episode.id] = current
                        if previous.trackID != current.trackID {
                            resetEpisodeChoices(episode.id)
                        }
                    }
                }
            } else {
                updated[episode.id] = automatic[episode.id]
                if let offset = automatic[episode.id]?.offset, offset != 0 {
                    offsetTexts[episode.id] = String(offset)
                }
            }
        }
        matches = updated
        rebuild()
    }

    public func chooseEpisode(_ trackID: UUID?, for episode: Int) {
        guard let pending, pending.pendingEpisodes.contains(where: { $0.id == episode }) else { return }
        if let trackID {
            guard library.contains(where: { $0.id == trackID }) else {
                errorText = "This episode is no longer in your library"
                return
            }
            matches[episode] = SharedEpisodeMatch(
                kind: .manual,
                trackID: trackID,
                suggestions: matches[episode]?.suggestions ?? [],
                reason: "Chosen by you"
            )
        } else {
            matches[episode] = SharedEpisodeMatch(kind: .skipped, reason: "Keep this episode for later")
        }
        resetEpisodeChoices(episode)
        errorText = nil
        rebuild()
    }

    public func useAutomaticMatch(for episode: Int) {
        guard let pending, pending.pendingEpisodes.contains(where: { $0.id == episode }) else { return }
        rematchedEpisodes.insert(episode)
        matches[episode] = SharedChapterPlaylistMatcher.match(pending.shared.episodes[episode], in: library)
        resetEpisodeChoices(episode)
        errorText = nil
        rebuild()
    }

    public func setOffsetText(_ text: String, for episode: Int) {
        guard var match = matches[episode], match.trackID != nil else { return }
        offsetTexts[episode] = text
        if let value = ChapterPlaylistImportModel.parseOffset(text) {
            match.offset = value
            matches[episode] = match
            errorText = nil
        }
        rebuild()
    }

    public func setKeptForLater(_ keep: Bool, chapter: Int) {
        guard pending?.pendingChapters.contains(chapter) == true else { return }
        var choice = choices[chapter] ?? SharedChapterChoice()
        choice.skipped = keep
        choices[chapter] = choice
        rebuild()
    }

    public func setTiming(_ timing: SharedChapterTiming, chapter: Int) {
        guard pending?.pendingChapters.contains(chapter) == true else { return }
        var choice = choices[chapter] ?? SharedChapterChoice()
        choice.timing = timing
        choices[chapter] = choice
        rebuild()
    }

    public func localEpisode(for episode: Int) -> ChapterPlaylistLocalEpisode? {
        guard let id = matches[episode]?.trackID else { return nil }
        return library.first { $0.id == id }
    }

    public func addAudio(from urls: [URL]) async {
        guard !urls.isEmpty, !isImportingAudio, let player, let playlists else { return }
        isImportingAudio = true
        errorText = nil
        let scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
        defer {
            for url in scoped { url.stopAccessingSecurityScopedResource() }
            isImportingAudio = false
        }
        let result = await player.importAudio(from: urls)
        await playlists.loadEmbeddedChapters(player: player)
        refreshLibrary()
        var message = "Added \(result.tracks.count) audio \(result.tracks.count == 1 ? "file" : "files") to your library"
        if result.duplicateCount > 0 {
            message += ". \(result.duplicateCount) already in your library"
        }
        statusText = message
        if !result.rejections.isEmpty {
            let names = result.rejections.map { $0.url.lastPathComponent }.joined(separator: ", ")
            errorText = "Could not add: \(names)"
        }
    }

    @discardableResult
    public func save(play: Bool = false) -> UUID? {
        guard let player, let playlists else { return nil }
        guard !isImportingAudio else {
            errorText = "Wait for the audio files to finish importing"
            return nil
        }
        guard var currentPending = pending else {
            errorText = "This pending import is no longer available"
            return nil
        }
        guard !invalidOffsets else {
            errorText = "Enter time adjustments as a number of seconds"
            return nil
        }
        let previous = plan
        refreshLibrary()
        guard let current = plan, let previous, previous.hasSameContent(as: current) else {
            errorText = "Your library changed. Review the updated matches and import again"
            return nil
        }
        guard !current.entries.isEmpty else {
            errorText = "No pending chapters are ready to import"
            return nil
        }
        let target = currentPending.playlistID
        guard savedContains(target, in: playlists) else {
            errorText = "The destination playlist was deleted. Choose another destination"
            return nil
        }
        let active = playlists.isActive && playlists.activePlaylistID == target
        if active { playlists.capturePosition() }
        let before = playlists.saved
        var next = playlists.saved
        guard let index = next.playlists.firstIndex(where: { $0.id == target }) else { return nil }

        for episode in currentPending.pendingEpisodes {
            if let match = matches[episode.id], let trackID = match.trackID {
                currentPending.episodeLinks.removeAll { $0.episode == episode.id }
                currentPending.episodeLinks.append(PendingEpisodeLink(
                    episode: episode.id, trackID: trackID, offset: match.offset
                ))
            }
        }
        let result = currentPending.apply(
            plan: current,
            to: &next.playlists[index],
            placement: placement,
            skipDuplicates: skipDuplicates,
            preserveCheckpoint: active
        )
        playlists.storePendingImports(
            playlists.pendingChapterImports.map { $0.id == pendingID ? currentPending : $0 },
            in: &next
        )
        next.selectedID = target
        guard playlists.commit(next) else {
            errorText = playlists.errorText ?? "Could not save the pending chapters"
            return nil
        }
        playlists.reconcilePlayback(before: before)
        var message = "Added \(result.added.count) pending \(result.added.count == 1 ? "chapter" : "chapters") to \(next.playlists[index].name)"
        if result.duplicates > 0 {
            message += ". \(result.duplicates) already in the playlist"
        }
        let remaining = currentPending.pendingChapters.count
        message += remaining == 0
            ? ". Import complete"
            : ". \(remaining) still waiting"
        playlists.statusText = message
        statusText = message
        errorText = nil

        for chapter in Set(choices.keys).subtracting(currentPending.pendingChapters) {
            choices[chapter] = nil
        }
        refreshLibrary()
        if play, let first = result.added.first {
            _ = playlists.start(player: player, playlistID: target, entryID: first.id)
        }
        return target
    }

    @discardableResult
    public func discard(_ chapter: Int? = nil) -> Bool {
        guard let playlists else { return false }
        let chapters = chapter.map { Set([$0]) }
        guard playlists.discardPendingChapters(chapters, from: pendingID) else {
            errorText = playlists.errorText
            return false
        }
        if let chapter { choices[chapter] = nil }
        errorText = nil
        statusText = playlists.statusText
        refreshLibrary()
        return true
    }

    public func move(to destination: SharedChapterImportDestination) {
        guard let playlists else { return }
        if playlists.movePendingImport(pendingID, to: destination) {
            errorText = nil
            statusText = playlists.statusText
        } else {
            errorText = playlists.errorText
        }
        refreshLibrary()
    }

    private func savedContains(_ id: UUID, in playlists: ChapterPlaylistModel) -> Bool {
        playlists.saved.playlists.contains { $0.id == id }
    }

    private func resetEpisodeChoices(_ episode: Int) {
        guard let pending else { return }
        for chapter in pending.shared.chapters where chapter.episode == episode {
            choices[chapter.id] = nil
        }
        offsetTexts[episode] = nil
    }

    private func rebuild() {
        guard let pending else {
            plan = nil
            return
        }
        plan = pending.plan(library: library, matches: matches, choices: choices)
    }
}
