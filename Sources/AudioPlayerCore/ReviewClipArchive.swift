import Foundation

public enum ReviewArchiveRestoreDestination: Equatable, Sendable {
    case original
    case playlist(UUID)
    case newPlaylist(String)
}

public struct ReviewArchivedClip: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var clip: ReviewReplayClip
    public let originalPlaylistID: UUID
    public let originalPlaylistTitle: String
    public let originalIndex: Int
    public let archivedAt: Date
    public var folder: String
    public var reason: String
    public var cue: ReviewMemoryCue?
    public var recall: ReviewRecallRecord?

    public func validate() throws {
        try clip.validate()
        guard !PodcastGlossaryText.clean(originalPlaylistTitle).isEmpty,
              originalPlaylistTitle.count <= 200,
              (0..<500).contains(originalIndex),
              archivedAt.timeIntervalSince1970.isFinite,
              folder.count <= 80, reason.count <= 1_000 else {
            throw ReviewReplayError.invalid("The archived clip information is invalid")
        }
        let key = ReviewRecallKey(clip)
        if let cue {
            guard cue.key == key, !cue.text.isEmpty,
                  cue.text == (try? ReviewAnnotationText.cue(cue.text)),
                  cue.updatedAt.timeIntervalSince1970.isFinite else {
                throw ReviewReplayError.invalid("The archived memory cue is invalid")
            }
        }
        if let recall {
            guard recall.key == key else {
                throw ReviewReplayError.invalid("The archived recall schedule does not match its clip")
            }
            try recall.schedule.validate()
        }
    }
}

public struct ReviewClipArchiveState: Codable, Equatable, Sendable {
    public static let maximumClips = 2_000
    public var clips: [ReviewArchivedClip] = []
    public var defaultFolder = ""
    public var resetProgressOnRestore = false

    public init() {}

    public var folders: [String] {
        var seen = Set<String>()
        return clips.map(\.folder)
            .filter { !$0.isEmpty && seen.insert(PodcastGlossaryText.key($0)).inserted }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    public func validate() throws {
        guard clips.count <= Self.maximumClips,
              Set(clips.map(\.id)).count == clips.count,
              defaultFolder.count <= 80 else {
            throw ReviewReplayError.invalid("The clip archive can contain up to 2,000 different clips")
        }
        for clip in clips { try clip.validate() }
    }

    public func search(_ text: String, folder: String? = nil) -> [ReviewArchivedClip] {
        let terms = ReviewNotesText.fold(text).split(whereSeparator: { $0.isWhitespace }).map(String.init)
        return clips.enumerated().filter { _, item in
            if let folder, PodcastGlossaryText.key(item.folder) != PodcastGlossaryText.key(folder) {
                return false
            }
            let content = ReviewNotesText.fold([
                item.clip.title,
                item.clip.notes,
                item.clip.source.episodeTitle,
                item.clip.source.show,
                item.originalPlaylistTitle,
                item.folder,
                item.reason,
                item.cue?.text ?? "",
                item.clip.clipTags.joined(separator: " ")
            ].joined(separator: "\n"))
            return terms.allSatisfy { content.contains($0) }
        }.sorted {
            if $0.element.archivedAt != $1.element.archivedAt {
                return $0.element.archivedAt > $1.element.archivedAt
            }
            return $0.offset < $1.offset
        }.map(\.element)
    }
}

public struct ReviewArchiveRestoreResult: Equatable, Sendable {
    public var restored: [ReviewAnnotationLocation] = []
    public var skipped: [UUID] = []
    public var createdPlaylists: [UUID] = []
    public init() {}
}

public extension ReviewReplayState {
    func validateClipArchive() throws {
        try clipArchive?.validate()
    }

    mutating func setClipArchivePreferences(defaultFolder: String, resetProgressOnRestore: Bool) throws {
        let folder = PodcastGlossaryText.clean(defaultFolder)
        guard folder.count <= 80 else {
            throw ReviewReplayError.invalid("Enter an archive folder name of up to 80 characters")
        }
        var archive = clipArchive ?? ReviewClipArchiveState()
        archive.defaultFolder = folder
        archive.resetProgressOnRestore = resetProgressOnRestore
        clipArchive = archive
    }

    @discardableResult
    mutating func archiveReviewClips(
        _ locations: Set<ReviewAnnotationLocation>,
        folder: String,
        reason: String,
        at date: Date
    ) throws -> [UUID] {
        guard !locations.isEmpty else {
            throw ReviewReplayError.invalid("Select at least one clip to archive")
        }
        let cleanFolder = PodcastGlossaryText.clean(folder)
        let cleanReason = PodcastGlossaryText.clean(reason)
        guard cleanFolder.count <= 80, cleanReason.count <= 1_000 else {
            throw ReviewReplayError.invalid("Use up to 80 characters for the folder and 1,000 characters for the archive note")
        }
        guard date.timeIntervalSince1970.isFinite else {
            throw ReviewReplayError.invalid("The archive date is invalid")
        }
        var archive = clipArchive ?? ReviewClipArchiveState()
        guard archive.clips.count + locations.count <= ReviewClipArchiveState.maximumClips else {
            throw ReviewReplayError.invalid("The clip archive can contain up to 2,000 clips. Restore or delete some archived clips first")
        }
        let canonicalFolder = archive.folders.first(where: {
            PodcastGlossaryText.key($0) == PodcastGlossaryText.key(cleanFolder)
        }) ?? cleanFolder
        var next = self
        var added: [UUID] = []
        for p in next.playlists.indices {
            let playlist = next.playlists[p]
            var remaining: [ReviewReplayClip] = []
            for (index, clip) in playlist.clips.enumerated() {
                let location = ReviewAnnotationLocation(playlistID: playlist.id, clipID: clip.id)
                guard locations.contains(location) else {
                    remaining.append(clip)
                    continue
                }
                let key = ReviewRecallKey(clip)
                let item = ReviewArchivedClip(
                    id: UUID(),
                    clip: clip,
                    originalPlaylistID: playlist.id,
                    originalPlaylistTitle: playlist.title,
                    originalIndex: index,
                    archivedAt: date,
                    folder: canonicalFolder,
                    reason: cleanReason,
                    cue: memoryCues?.cues.first(where: { $0.key == key }),
                    recall: recallRecords?.first(where: { $0.key == key })
                )
                archive.clips.append(item)
                added.append(item.id)
            }
            if remaining.count != playlist.clips.count {
                next.playlists[p].clips = remaining
                if let current = playlist.currentClipID, !remaining.contains(where: { $0.id == current }) {
                    let oldIndex = playlist.clips.firstIndex(where: { $0.id == current }) ?? 0
                    let following = playlist.clips.dropFirst(oldIndex + 1).first(where: { candidate in
                        remaining.contains(where: { $0.id == candidate.id })
                    })
                    next.playlists[p].currentClipID = following?.id ?? remaining.last?.id
                }
            }
        }
        guard added.count == locations.count else {
            throw ReviewReplayError.invalid("Some selected clips are no longer in your review playlists")
        }
        next.clipArchive = archive
        try next.validate()
        self = next
        return added
    }

    @discardableResult
    mutating func restoreArchivedClips(
        _ ids: Set<UUID>,
        destination: ReviewArchiveRestoreDestination,
        resetProgress: Bool,
        at date: Date
    ) throws -> ReviewArchiveRestoreResult {
        guard !ids.isEmpty else {
            throw ReviewReplayError.invalid("Select at least one archived clip to restore")
        }
        var archive = clipArchive ?? ReviewClipArchiveState()
        let selected = archive.clips.filter { ids.contains($0.id) }
        guard selected.count == ids.count else {
            throw ReviewReplayError.invalid("Some archived clips are no longer available")
        }
        var next = self
        var result = ReviewArchiveRestoreResult()
        var fixedDestination: UUID?
        switch destination {
        case .original:
            break
        case .playlist(let id):
            guard next.playlists.contains(where: { $0.id == id }) else {
                throw ReviewReplayError.invalid("The destination review playlist no longer exists")
            }
            fixedDestination = id
        case .newPlaylist(let title):
            let name = PodcastGlossaryText.clean(title)
            guard !name.isEmpty, name.count <= 200 else {
                throw ReviewReplayError.invalid("Enter a playlist name of 1 to 200 characters")
            }
            let playlist = ReviewReplayPlaylist(title: name, createdAt: date)
            next.playlists.append(playlist)
            fixedDestination = playlist.id
            result.createdPlaylists.append(playlist.id)
        }

        let ordered = selected.enumerated().sorted {
            if $0.element.originalIndex != $1.element.originalIndex {
                return $0.element.originalIndex < $1.element.originalIndex
            }
            return $0.offset < $1.offset
        }.map(\.element)

        var restoredIDs = Set<UUID>()
        for item in ordered {
            var playlistID: UUID
            if let fixedDestination {
                playlistID = fixedDestination
            } else if next.playlists.contains(where: { $0.id == item.originalPlaylistID }) {
                playlistID = item.originalPlaylistID
            } else {
                let playlist = ReviewReplayPlaylist(id: item.originalPlaylistID, title: item.originalPlaylistTitle, createdAt: date)
                next.playlists.append(playlist)
                result.createdPlaylists.append(playlist.id)
                playlistID = playlist.id
            }
            guard let p = next.playlists.firstIndex(where: { $0.id == playlistID }) else {
                throw ReviewReplayError.invalid("The destination review playlist no longer exists")
            }
            let key = ReviewRecallKey(item.clip)
            if next.playlists[p].clips.contains(where: { ReviewRecallKey($0) == key }) {
                result.skipped.append(item.id)
                continue
            }
            guard next.playlists[p].clips.count < 500 else {
                throw ReviewReplayError.invalid("\"\(next.playlists[p].title)\" already contains 500 clips")
            }
            var clip = item.clip
            if next.playlists[p].clips.contains(where: { $0.id == clip.id }) {
                clip = ReviewReplayClip(
                    title: clip.title,
                    source: clip.source,
                    notes: clip.notes,
                    origin: clip.origin,
                    impact: clip.impact,
                    start: clip.start,
                    end: clip.end
                )
                clip.position = item.clip.position
                clip.status = item.clip.status
                clip.speed = item.clip.speed
                clip.playCount = item.clip.playCount
                clip.tags = item.clip.tags
            }
            if resetProgress { clip.resetProgress() }
            let insertion: Int
            if destination == .original {
                insertion = min(item.originalIndex, next.playlists[p].clips.count)
            } else {
                insertion = next.playlists[p].clips.count
            }
            next.playlists[p].clips.insert(clip, at: insertion)
            if next.playlists[p].currentClipID == nil {
                next.playlists[p].currentClipID = clip.id
            }
            let activeElsewhere = self.playlists.contains { playlist in
                playlist.clips.contains { ReviewRecallKey($0) == key }
            }
            if let cue = item.cue {
                var data = next.memoryCues ?? ReviewMemoryCueState()
                if let index = data.cues.firstIndex(where: { $0.key == key }) {
                    if !activeElsewhere && data.cues[index].updatedAt < cue.updatedAt {
                        data.cues[index] = cue
                    }
                } else {
                    data.cues.append(cue)
                }
                next.memoryCues = data
            }
            if let recall = item.recall {
                var records = next.recallRecords ?? []
                if !records.contains(where: { $0.key == key }) {
                    records.append(recall)
                    next.recallRecords = records
                }
            }
            restoredIDs.insert(item.id)
            result.restored.append(ReviewAnnotationLocation(playlistID: playlistID, clipID: clip.id))
        }
        guard !result.restored.isEmpty else {
            throw ReviewReplayError.invalid("All selected clips already exist in the destination playlist. They remain in the archive")
        }
        archive.clips.removeAll { restoredIDs.contains($0.id) }
        next.clipArchive = archive
        if next.selectedID == nil {
            next.selectedID = next.playlists.first?.id
        }
        try next.validate()
        self = next
        return result
    }

    mutating func updateArchivedClip(_ id: UUID, folder: String, reason: String) throws {
        guard var archive = clipArchive,
              let index = archive.clips.firstIndex(where: { $0.id == id }) else {
            throw ReviewReplayError.invalid("This archived clip is no longer available")
        }
        let cleanFolder = PodcastGlossaryText.clean(folder)
        let cleanReason = PodcastGlossaryText.clean(reason)
        guard cleanFolder.count <= 80, cleanReason.count <= 1_000 else {
            throw ReviewReplayError.invalid("Use up to 80 characters for the folder and 1,000 characters for the archive note")
        }
        archive.clips[index].folder = archive.folders.first(where: {
            PodcastGlossaryText.key($0) == PodcastGlossaryText.key(cleanFolder)
        }) ?? cleanFolder
        archive.clips[index].reason = cleanReason
        clipArchive = archive
    }

    mutating func renameArchiveFolder(_ old: String, to new: String) throws {
        let name = PodcastGlossaryText.clean(new)
        guard !name.isEmpty, name.count <= 80 else {
            throw ReviewReplayError.invalid("Enter an archive folder name of 1 to 80 characters")
        }
        guard var archive = clipArchive,
              archive.clips.contains(where: { PodcastGlossaryText.key($0.folder) == PodcastGlossaryText.key(old) }),
              !old.isEmpty else {
            throw ReviewReplayError.invalid("Choose an existing archive folder")
        }
        let target = archive.folders.first(where: {
            PodcastGlossaryText.key($0) == PodcastGlossaryText.key(name) &&
            PodcastGlossaryText.key($0) != PodcastGlossaryText.key(old)
        }) ?? name
        for index in archive.clips.indices where PodcastGlossaryText.key(archive.clips[index].folder) == PodcastGlossaryText.key(old) {
            archive.clips[index].folder = target
        }
        if PodcastGlossaryText.key(archive.defaultFolder) == PodcastGlossaryText.key(old) {
            archive.defaultFolder = target
        }
        clipArchive = archive
    }

    mutating func deleteArchivedClips(_ ids: Set<UUID>) throws {
        guard !ids.isEmpty else {
            throw ReviewReplayError.invalid("Select at least one archived clip to delete")
        }
        guard var archive = clipArchive,
              ids.isSubset(of: Set(archive.clips.map(\.id))) else {
            throw ReviewReplayError.invalid("Some archived clips are no longer available")
        }
        archive.clips.removeAll { ids.contains($0.id) }
        clipArchive = archive
    }
}
