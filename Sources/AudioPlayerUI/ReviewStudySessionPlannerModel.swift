import Foundation
import AudioPlayerCore

@MainActor
public final class ReviewStudySessionPlannerModel: ObservableObject {
    public let replay: ReviewReplayModel
    public weak var library: ReviewNotesLibraryModel?

    @Published public var preferences: ReviewStudySessionPreferences
    @Published public var customTitle = ""
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?

    public static let presetMinutes = [5, 10, 15, 20, 30, 45, 60]
    public static let speedOptions: [Double] = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0]

    public init(replay: ReviewReplayModel, library: ReviewNotesLibraryModel? = nil) {
        self.replay = replay
        self.library = library
        self.preferences = replay.saved.studySessionPreferences ?? ReviewStudySessionPreferences()
    }

    public var canCreatePlaylist: Bool {
        !replay.loadFailed && replay.canEdit && replay.annotationDraft == nil
    }

    public var plan: ReviewStudySessionPlan? {
        let filtered = preferences.sourceScope == .currentFilter ? library?.results : nil
        return try? replay.saved.planStudySession(
            preferences: preferences,
            filteredEntries: filtered,
            defaultSpeed: replay.defaultSpeed,
            at: replay.now
        )
    }

    public func savePreferences() {
        do {
            try preferences.validate()
            let updated = preferences
            try replay.saveNotesMetadata { state in
                state.studySessionPreferences = updated
            }
            errorText = nil
            statusText = "Saved study session preferences"
        } catch {
            statusText = nil
            errorText = error.localizedDescription
        }
    }

    @discardableResult
    public func createSessionPlaylist(play: Bool = false) -> UUID? {
        guard canCreatePlaylist else {
            errorText = replay.loadFailed
                ? "Recover the saved review playlists before creating a study session"
                : "Save or cancel your current edits before creating a study session"
            return nil
        }
        let filtered = preferences.sourceScope == .currentFilter ? library?.results : nil
        let prefs = preferences
        let title = customTitle
        let defaultSpeed = replay.defaultSpeed
        let now = replay.now
        var createdID: UUID?

        let success = replay.changeNotesLibraryStructure("Created study session playlist") { state in
            let planned = try state.planStudySession(
                preferences: prefs,
                filteredEntries: filtered,
                defaultSpeed: defaultSpeed,
                at: now
            )
            createdID = try state.createStudySessionPlaylist(
                title: title,
                plan: planned,
                preferences: prefs,
                at: now
            )
        }
        guard success, let playlistID = createdID else {
            errorText = replay.errorText ?? "Could not create the study session playlist"
            return nil
        }
        let name = replay.saved.playlists.first(where: { $0.id == playlistID })?.title ?? "Study Session"
        if play {
            if replay.playNotesLibraryPlaylist(playlistID) {
                errorText = nil
                statusText = "Playing \"\(name)\""
            } else {
                errorText = replay.errorText ?? "Could not play \"\(name)\""
            }
        } else {
            errorText = nil
            statusText = "Created study session \"\(name)\""
        }
        return playlistID
    }

    public func dismissError() {
        errorText = nil
    }
}
