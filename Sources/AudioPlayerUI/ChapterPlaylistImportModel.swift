import Combine
import Foundation
import AudioPlayerCore

public enum SharedChapterImportDestination: Hashable, Sendable {
    case newPlaylist
    case existingPlaylist(UUID)
}

extension ChapterPlaylistModel {
    func sharedPlaylistLocalEpisodes(player: PlayerViewModel) -> [ChapterPlaylistLocalEpisode] {
        player.batchTranscriptChapterTracks.map { track in
            ChapterPlaylistLocalEpisode(
                track: track,
                displayTitle: player.displayTitle(for: track),
                chapters: candidates(for: track.id, player: player)
            )
        }
    }

    public func makeSharedPlaylist(
        playlistID: UUID,
        options: ChapterPlaylistShareOptions,
        player: PlayerViewModel
    ) throws -> SharedChapterPlaylist {
        guard var playlist = saved.playlists.first(where: { $0.id == playlistID }) else {
            throw ChapterPlaylistError.invalid("This chapter playlist was deleted")
        }
        if activePlaylistID == playlistID, let entry = activeEntry {
            let time = position
            playlist.checkpoint = ChapterPlaylistCheckpoint(
                entryID: entry.id,
                position: entry.contains(time) ? time : entry.startTime
            )
        }
        var tracks: [UUID: AudioTrack] = [:]
        var titles: [UUID: String] = [:]
        for entry in playlist.entries {
            if let track = player.batchTranscriptChapterTrack(entry.trackID) {
                tracks[track.id] = track
            }
            if let source = sourceCandidate(for: entry, player: player) {
                titles[entry.id] = source.chapter.title
            }
        }
        return try SharedChapterPlaylist(
            playlist: playlist,
            options: options,
            tracks: tracks,
            originalChapterTitles: titles
        )
    }

    func suggestedSharedPlaylistName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count <= 120,
           !saved.playlists.contains(where: { $0.name.lowercased() == trimmed.lowercased() }) {
            return trimmed
        }
        return uniqueName(trimmed)
    }

    func saveSharedImport(
        shared: SharedChapterPlaylist,
        plan: SharedChapterImportPlan,
        destination: SharedChapterImportDestination,
        name: String,
        skipDuplicates: Bool,
        restorePosition: Bool,
        deferred: Set<Int> = [],
        matches: [Int: SharedEpisodeMatch] = [:]
    ) throws -> UUID {
        let deferredOnly = !deferred.isEmpty && plan.unresolvedCount == 0 && plan.entries.isEmpty
        guard plan.canImport || deferredOnly else {
            throw ChapterPlaylistError.invalid("Match or skip every unavailable chapter and include at least one chapter")
        }
        var next = saved
        let resultID: UUID
        var importedCount = 0
        var duplicateCount = 0

        switch destination {
        case .newPlaylist:
            let trimmed = try validatedName(name)
            var playlist = ChapterPlaylist(name: trimmed)
            playlist.entries = plan.entries
            playlist.repeats = shared.repeats
            playlist.pausesBetweenChapters = shared.pausesBetweenChapters
            if restorePosition { playlist.checkpoint = plan.checkpoint }
            next.playlists.append(playlist)
            resultID = playlist.id
            importedCount = playlist.entries.count
        case .existingPlaylist(let id):
            guard let index = next.playlists.firstIndex(where: { $0.id == id }) else {
                throw ChapterPlaylistError.invalid("The destination playlist was deleted. Choose another destination")
            }
            if isActive && activePlaylistID == id {
                capturePosition()
                next = saved
            }
            let existing = next.playlists[index].entries
            var additions: [ChapterPlaylistEntry] = []
            for entry in plan.entries {
                let duplicate = existing.contains {
                    $0.trackID == entry.trackID
                        && abs($0.startTime - entry.startTime) < 0.01
                        && abs($0.endTime - entry.endTime) < 0.01
                }
                if skipDuplicates && duplicate {
                    duplicateCount += 1
                } else {
                    additions.append(entry)
                }
            }
            guard !additions.isEmpty || !deferred.isEmpty else {
                throw ChapterPlaylistError.invalid("All of these chapters are already in the destination playlist")
            }
            next.playlists[index].entries.append(contentsOf: additions)
            resultID = id
            importedCount = additions.count
        }

        if !deferred.isEmpty, let destinationPlaylist = next.playlists.first(where: { $0.id == resultID }) {
            var anchors: [PendingChapterAnchor] = []
            for resolution in plan.resolutions {
                guard let entry = resolution.entry else { continue }
                if destinationPlaylist.entries.contains(where: { $0.id == entry.id }) {
                    anchors.append(PendingChapterAnchor(chapter: resolution.id, entryID: entry.id))
                } else if let duplicate = destinationPlaylist.entries.first(where: {
                    $0.trackID == entry.trackID
                        && abs($0.startTime - entry.startTime) < 0.01
                        && abs($0.endTime - entry.endTime) < 0.01
                }) {
                    anchors.append(PendingChapterAnchor(chapter: resolution.id, entryID: duplicate.id))
                }
            }
            let links = matches.keys.sorted().compactMap { episode -> PendingEpisodeLink? in
                guard let match = matches[episode], let trackID = match.trackID,
                      match.kind != .skipped else { return nil }
                return PendingEpisodeLink(episode: episode, trackID: trackID, offset: match.offset)
            }
            var pending = next.pendingImports ?? []
            if pending.contains(where: {
                $0.playlistID == resultID && $0.shared == shared
                    && !Set($0.pendingChapters).isDisjoint(with: deferred)
            }) {
                throw ChapterPlaylistError.invalid("These chapters are already waiting in Pending Imports for this playlist")
            }
            let checkpointDeferred = shared.checkpoint.map { deferred.contains($0.chapter) } ?? false
            pending.append(PendingChapterPlaylistImport(
                playlistID: resultID,
                playlistName: destinationPlaylist.name,
                shared: shared,
                pendingChapters: Array(deferred),
                anchors: anchors,
                episodeLinks: links,
                skipDuplicates: skipDuplicates,
                restorePosition: destination == .newPlaylist && restorePosition && checkpointDeferred,
                initialCheckpoint: destinationPlaylist.checkpoint
            ))
            next.pendingImports = pending
        }

        next.selectedID = resultID
        let before = saved
        guard commit(next) else {
            throw ChapterPlaylistError.invalid(errorText ?? "Could not save the imported chapter playlist")
        }
        reconcilePlayback(before: before)
        let destinationName = next.playlists.first(where: { $0.id == resultID })?.name ?? name
        var status = "Imported \(importedCount) \(importedCount == 1 ? "chapter" : "chapters") into \(destinationName)"
        if duplicateCount > 0 {
            status += ". Skipped \(duplicateCount) \(duplicateCount == 1 ? "duplicate" : "duplicates")"
        }
        let discardedCount = plan.skippedCount - deferred.count
        if !deferred.isEmpty {
            status += ". Saved \(deferred.count) \(deferred.count == 1 ? "chapter" : "chapters") for later"
        }
        if discardedCount > 0 {
            status += ". Skipped \(discardedCount) \(discardedCount == 1 ? "chapter" : "chapters")"
        }
        statusText = status
        return resultID
    }
}

@MainActor
public final class ChapterPlaylistImportModel: ObservableObject {
    @Published public var inputText = "" {
        didSet {
            if inputText != oldValue && shared != nil && !settingInput {
                shared = nil
                matches = [:]
                choices = [:]
                plan = nil
                statusText = nil
            }
        }
    }
    @Published public private(set) var shared: SharedChapterPlaylist?
    @Published public private(set) var library: [ChapterPlaylistLocalEpisode] = []
    @Published public private(set) var matches: [Int: SharedEpisodeMatch] = [:]
    @Published public private(set) var choices: [Int: SharedChapterChoice] = [:]
    @Published public private(set) var plan: SharedChapterImportPlan?
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var importedPlaylistID: UUID?
    @Published public var name = ""
    @Published public var destination: SharedChapterImportDestination = .newPlaylist
    @Published public var skipDuplicates = true
    @Published public var restorePosition = true
    @Published public var offsetTexts: [Int: String] = [:]

    private weak var player: PlayerViewModel?
    private weak var playlists: ChapterPlaylistModel?
    private var settingInput = false

    public init(player: PlayerViewModel, playlists: ChapterPlaylistModel) {
        self.player = player
        self.playlists = playlists
    }

    public var invalidOffsets: Bool {
        offsetTexts.contains { episode, text in
            guard matches[episode]?.trackID != nil else { return false }
            return Self.parseOffset(text) == nil
        }
    }

    public var deferredChapters: Set<Int> {
        guard let shared, let plan else { return [] }
        let skipped = Set(plan.resolutions.filter { $0.skipped }.map { $0.id })
        return Set(shared.chapters.filter {
            choices[$0.id]?.deferred == true && skipped.contains($0.id)
        }.map { $0.id })
    }

    public var canImport: Bool {
        guard let plan else { return false }
        let deferredOnly = plan.unresolvedCount == 0 && plan.entries.isEmpty && !deferredChapters.isEmpty
        guard importedPlaylistID == nil, shared != nil, plan.canImport || deferredOnly,
              !invalidOffsets, let playlists, !playlists.loadFailed else { return false }
        if case .newPlaylist = destination {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            return !trimmed.isEmpty && trimmed.count <= 120
                && !playlists.saved.playlists.contains { $0.name.lowercased() == trimmed.lowercased() }
        }
        if case .existingPlaylist(let id) = destination {
            return playlists.saved.playlists.contains { $0.id == id }
        }
        return false
    }

    @discardableResult
    public func open(_ url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let text: String
            let decoded = try SharedChapterPlaylist.read(from: url)
            text = try decoded.encodedText()
            load(decoded, text: text)
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    private func load(_ decoded: SharedChapterPlaylist, text: String) {
        settingInput = true
        inputText = text
        settingInput = false
        shared = decoded
        importedPlaylistID = nil
        matches = [:]
        choices = [:]
        offsetTexts = [:]
        destination = .newPlaylist
        name = playlists?.suggestedSharedPlaylistName(decoded.name) ?? decoded.name
        errorText = nil
        statusText = nil
        refreshLibrary()
    }

    @discardableResult
    public func preview() -> Bool {
        do {
            let decoded = try SharedChapterPlaylist.decode(inputText)
            load(decoded, text: inputText)
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    public func refreshLibrary() {
        guard let player, let playlists, let shared, importedPlaylistID == nil else { return }
        library = playlists.sharedPlaylistLocalEpisodes(player: player)
        let available = Set(library.map { $0.id })
        for episode in shared.episodes {
            if let previous = matches[episode.id] {
                if previous.kind == .skipped { continue }
                if previous.kind == .manual {
                    if let id = previous.trackID, available.contains(id) { continue }
                    matches[episode.id] = SharedEpisodeMatch(
                        kind: .missing,
                        reason: "The chosen episode is no longer in your library"
                    )
                    resetChoices(for: episode.id)
                    offsetTexts[episode.id] = nil
                    continue
                }
            }
            let updated = SharedChapterPlaylistMatcher.match(episode, in: library)
            if let previous = matches[episode.id] {
                if previous.trackID == updated.trackID {
                    var kept = updated
                    kept.offset = previous.offset
                    matches[episode.id] = kept
                } else {
                    matches[episode.id] = updated
                    resetChoices(for: episode.id)
                    offsetTexts[episode.id] = nil
                }
            } else {
                matches[episode.id] = updated
            }
        }
        rebuild()
    }

    public func chooseEpisode(_ trackID: UUID?, for episode: Int) {
        guard importedPlaylistID == nil, let shared, shared.episodes.indices.contains(episode) else { return }
        let previous = matches[episode]
        if let trackID {
            guard library.contains(where: { $0.id == trackID }) else {
                errorText = "This episode is no longer in your library"
                return
            }
            matches[episode] = SharedEpisodeMatch(
                kind: .manual,
                trackID: trackID,
                suggestions: previous?.suggestions ?? [],
                reason: "Chosen by you"
            )
        } else {
            matches[episode] = SharedEpisodeMatch(
                kind: .skipped,
                suggestions: previous?.suggestions ?? [],
                reason: "Skipped this episode"
            )
        }
        resetChoices(for: episode)
        offsetTexts[episode] = nil
        errorText = nil
        rebuild()
    }

    public func useAutomaticMatch(for episode: Int) {
        guard importedPlaylistID == nil, let shared, shared.episodes.indices.contains(episode) else { return }
        matches[episode] = SharedChapterPlaylistMatcher.match(shared.episodes[episode], in: library)
        resetChoices(for: episode)
        offsetTexts[episode] = nil
        errorText = nil
        rebuild()
    }

    public func setOffsetText(_ text: String, for episode: Int) {
        guard importedPlaylistID == nil, var match = matches[episode], match.trackID != nil else { return }
        offsetTexts[episode] = text
        if let value = Self.parseOffset(text) {
            match.offset = value
            matches[episode] = match
            errorText = nil
        }
        rebuild()
    }

    public static func parseOffset(_ text: String) -> TimeInterval? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return 0 }
        guard let value = Double(trimmed.replacingOccurrences(of: ",", with: ".")),
              value.isFinite, abs(value) <= 10_000_000 else { return nil }
        return value
    }

    public func setSkipped(_ skipped: Bool, chapter: Int) {
        guard importedPlaylistID == nil, let shared, shared.chapters.indices.contains(chapter) else { return }
        var choice = choices[chapter] ?? SharedChapterChoice()
        choice.skipped = skipped
        choice.deferred = false
        choices[chapter] = choice
        errorText = nil
        rebuild()
    }

    public func setTiming(_ timing: SharedChapterTiming, chapter: Int) {
        guard importedPlaylistID == nil, let shared, shared.chapters.indices.contains(chapter) else { return }
        var choice = choices[chapter] ?? SharedChapterChoice()
        choice.timing = timing
        choices[chapter] = choice
        errorText = nil
        rebuild()
    }

    public func setDeferred(_ deferred: Bool, chapter: Int) {
        guard importedPlaylistID == nil, let shared, shared.chapters.indices.contains(chapter) else { return }
        var choice = choices[chapter] ?? SharedChapterChoice()
        choice.skipped = deferred
        choice.deferred = deferred
        choices[chapter] = choice
        errorText = nil
        rebuild()
    }

    public func deferEpisode(_ episode: Int) {
        guard importedPlaylistID == nil, let shared, shared.episodes.indices.contains(episode) else { return }
        for chapter in shared.chapters where chapter.episode == episode {
            var choice = choices[chapter.id] ?? SharedChapterChoice()
            choice.skipped = true
            choice.deferred = true
            choices[chapter.id] = choice
        }
        errorText = nil
        rebuild()
    }

    public func deferUnresolved() {
        guard importedPlaylistID == nil, let plan else { return }
        for resolution in plan.resolutions where !resolution.skipped && resolution.entry == nil {
            var choice = choices[resolution.id] ?? SharedChapterChoice()
            choice.skipped = true
            choice.deferred = true
            choices[resolution.id] = choice
        }
        errorText = nil
        rebuild()
    }

    public func deferSkipped() {
        guard importedPlaylistID == nil, let plan else { return }
        for resolution in plan.resolutions where resolution.skipped {
            var choice = choices[resolution.id] ?? SharedChapterChoice()
            choice.skipped = true
            choice.deferred = true
            choices[resolution.id] = choice
        }
        errorText = nil
        rebuild()
    }

    public func skipUnresolved() {
        guard importedPlaylistID == nil, let plan else { return }
        for resolution in plan.resolutions where !resolution.skipped && resolution.entry == nil {
            var choice = choices[resolution.id] ?? SharedChapterChoice()
            choice.skipped = true
            choices[resolution.id] = choice
        }
        errorText = nil
        rebuild()
    }

    public func restoreSkipped() {
        guard importedPlaylistID == nil, let shared else { return }
        for chapter in shared.chapters {
            if var choice = choices[chapter.id] {
                choice.skipped = false
                choice.deferred = false
                choices[chapter.id] = choice
            }
        }
        for episode in shared.episodes where matches[episode.id]?.kind == .skipped {
            matches[episode.id] = SharedChapterPlaylistMatcher.match(episode, in: library)
        }
        errorText = nil
        rebuild()
    }

    public func localEpisode(for episode: Int) -> ChapterPlaylistLocalEpisode? {
        guard let id = matches[episode]?.trackID else { return nil }
        return library.first { $0.id == id }
    }

    @discardableResult
    public func save(play: Bool = false) -> UUID? {
        guard importedPlaylistID == nil else { return nil }
        guard let player, let playlists, let shared, let previous = plan else {
            errorText = "Preview a shared chapter playlist before importing"
            return nil
        }
        guard !invalidOffsets else {
            errorText = "Enter time adjustments as a number of seconds"
            return nil
        }
        refreshLibrary()
        guard let current = plan else { return nil }
        guard previous.hasSameContent(as: current) else {
            errorText = "Your library changed. Review the updated matches and import again"
            return nil
        }
        do {
            let id = try playlists.saveSharedImport(
                shared: shared,
                plan: current,
                destination: destination,
                name: name,
                skipDuplicates: skipDuplicates,
                restorePosition: restorePosition,
                deferred: deferredChapters,
                matches: matches
            )
            importedPlaylistID = id
            errorText = nil
            statusText = playlists.statusText
            if play && !current.entries.isEmpty {
                if destination == .newPlaylist {
                    _ = playlists.start(player: player, playlistID: id, resume: restorePosition && current.checkpoint != nil)
                } else {
                    let existingIDs = Set(playlists.saved.playlists.first(where: { $0.id == id })?.entries.map { $0.id } ?? [])
                    if let first = current.entries.first(where: { existingIDs.contains($0.id) }) {
                        _ = playlists.start(player: player, playlistID: id, entryID: first.id)
                    }
                }
            }
            return id
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }

    private func resetChoices(for episode: Int) {
        guard let shared else { return }
        for chapter in shared.chapters where chapter.episode == episode {
            choices[chapter.id] = nil
        }
    }

    private func rebuild() {
        guard let shared else {
            plan = nil
            return
        }
        plan = SharedChapterPlaylistMatcher.plan(shared, library: library, matches: matches, choices: choices)
    }
}
