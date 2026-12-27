import Foundation
import AudioPlayerCore

public enum ReviewNotesCoverageTab: String, CaseIterable, Identifiable, Sendable {
    case episodes = "Episodes"
    case tags = "Tags"

    public var id: String { rawValue }
}

@MainActor
public final class ReviewNotesCoverageModel: ObservableObject {
    public let replay: ReviewReplayModel
    public weak var library: ReviewNotesLibraryModel?

    @Published public var tab: ReviewNotesCoverageTab = .episodes
    @Published public var sort: ReviewNotesCoverageSort = .needsAttention
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?

    public init(replay: ReviewReplayModel, library: ReviewNotesLibraryModel? = nil) {
        self.replay = replay
        self.library = library
    }

    public var report: ReviewNotesCoverageReport {
        replay.saved.notesCoverageReport(at: replay.now, sort: sort)
    }

    public var canCreatePlaylist: Bool {
        !replay.loadFailed && replay.canEdit && replay.annotationDraft == nil
    }

    public func percentageText(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }

    public func filterLibrary(byEpisode trackID: UUID, content: ReviewNotesContentFilter = .all) {
        guard let library else { return }
        library.resetFilters()
        library.query.trackID = trackID
        library.query.content = content
        errorText = nil
        statusText = "Filtered review notes library by episode"
    }

    public func filterLibrary(byTag tag: String, content: ReviewNotesContentFilter = .all) {
        guard let library else { return }
        library.resetFilters()
        library.query.tags = [tag]
        library.query.tagMatch = .all
        library.query.content = content
        errorText = nil
        statusText = "Filtered review notes library by #\(tag)"
    }

    public func filterLibraryUntagged() {
        guard let library else { return }
        library.resetFilters()
        library.query.untaggedOnly = true
        errorText = nil
        statusText = "Filtered review notes library to untagged clips"
    }

    @discardableResult
    public func createNeedsAttentionPlaylist(scope: ReviewNotesCoverageScope, play: Bool = false) -> UUID? {
        guard canCreatePlaylist else {
            errorText = replay.loadFailed
                ? "Recover the saved review playlists before creating a playlist"
                : "Save or cancel your current edits before creating a playlist"
            return nil
        }
        var created: UUID?
        let now = replay.now
        let success = replay.changeNotesLibrary("Created unfinished review notes playlist") { state in
            created = try state.createNeedsAttentionPlaylist(scope: scope, at: now)
        }
        guard success, let playlistID = created else {
            errorText = replay.errorText ?? "Could not create the unfinished notes playlist"
            return nil
        }
        let name = replay.saved.playlists.first(where: { $0.id == playlistID })?.title ?? "Unfinished Notes"
        if play {
            if replay.playNotesLibraryPlaylist(playlistID) {
                errorText = nil
                statusText = "Playing \"\(name)\""
            } else {
                errorText = replay.errorText ?? "Could not play \"\(name)\""
            }
        } else {
            errorText = nil
            statusText = "Created review playlist \"\(name)\""
        }
        return playlistID
    }

    public func dismissError() {
        errorText = nil
    }
}
