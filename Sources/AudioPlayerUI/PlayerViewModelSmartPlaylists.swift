import Foundation
import AudioPlayerCore

public enum SmartPlaylistRuleField: String, CaseIterable, Identifiable, Sendable {
    case tag
    case withoutTag
    case minimumRating
    case unrated
    case listeningStatus
    case duration
    case show
    case title
    case kind
    case favorite
    case hasNote

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .tag: return "Tag is"
        case .withoutTag: return "Tag is not"
        case .minimumRating: return "Rating at least"
        case .unrated: return "Not rated"
        case .listeningStatus: return "Listening status"
        case .duration: return "Length in minutes"
        case .show: return "Show or artist"
        case .title: return "Title"
        case .kind: return "Kind"
        case .favorite: return "Favorite"
        case .hasNote: return "Note"
        }
    }

    public var usesText: Bool {
        self == .tag || self == .withoutTag || self == .show || self == .title
    }

    public var usesComparison: Bool {
        self == .show || self == .title
    }
}

public struct SmartPlaylistRuleDraft: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var field: SmartPlaylistRuleField
    public var text: String
    public var comparison: SmartPlaylistTextComparison
    public var minimumStars: Int
    public var status: ListeningStatus
    public var minimumMinutesText: String
    public var maximumMinutesText: String
    public var kind: MediaKind
    public var flag: Bool

    public init(
        id: UUID = UUID(),
        field: SmartPlaylistRuleField = .listeningStatus,
        text: String = "",
        comparison: SmartPlaylistTextComparison = .contains,
        minimumStars: Int = 4,
        status: ListeningStatus = .unplayed,
        minimumMinutesText: String = "",
        maximumMinutesText: String = "",
        kind: MediaKind = .podcast,
        flag: Bool = true
    ) {
        self.id = id
        self.field = field
        self.text = text
        self.comparison = comparison
        self.minimumStars = minimumStars
        self.status = status
        self.minimumMinutesText = minimumMinutesText
        self.maximumMinutesText = maximumMinutesText
        self.kind = kind
        self.flag = flag
    }

    public init(rule: SmartPlaylistRule) {
        self.init()
        switch rule {
        case .tag(let name):
            field = .tag
            text = name
        case .withoutTag(let name):
            field = .withoutTag
            text = name
        case .minimumRating(let stars):
            field = .minimumRating
            minimumStars = stars
        case .unrated:
            field = .unrated
        case .listeningStatus(let status):
            field = .listeningStatus
            self.status = status
        case .durationMinutes(let minimum, let maximum):
            field = .duration
            minimumMinutesText = minimum.map(SmartPlaylistRule.minutesText) ?? ""
            maximumMinutesText = maximum.map(SmartPlaylistRule.minutesText) ?? ""
        case .show(let comparison, let text):
            field = .show
            self.comparison = comparison
            self.text = text
        case .title(let comparison, let text):
            field = .title
            self.comparison = comparison
            self.text = text
        case .kind(let kind):
            field = .kind
            self.kind = kind
        case .favorite(let flag):
            field = .favorite
            self.flag = flag
        case .hasNote(let flag):
            field = .hasNote
            self.flag = flag
        }
    }

    public static func minutes(from text: String) -> Double?? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        if trimmed.isEmpty { return .some(nil) }
        guard let value = Double(trimmed), value.isFinite, value >= 0 else { return nil }
        return .some(value)
    }

    public var rule: SmartPlaylistRule? {
        switch field {
        case .tag:
            return .tag(text)
        case .withoutTag:
            return .withoutTag(text)
        case .minimumRating:
            return .minimumRating(minimumStars)
        case .unrated:
            return .unrated
        case .listeningStatus:
            return .listeningStatus(status)
        case .duration:
            guard let minimum = SmartPlaylistRuleDraft.minutes(from: minimumMinutesText),
                  let maximum = SmartPlaylistRuleDraft.minutes(from: maximumMinutesText) else {
                return .durationMinutes(minimum: -1, maximum: nil)
            }
            return .durationMinutes(minimum: minimum, maximum: maximum)
        case .show:
            return .show(comparison, text)
        case .title:
            return .title(comparison, text)
        case .kind:
            return .kind(kind)
        case .favorite:
            return .favorite(flag)
        case .hasNote:
            return .hasNote(flag)
        }
    }
}

public enum SmartPlaylistEditorTarget: Identifiable, Equatable, Sendable {
    case create
    case edit(UUID)

    public var id: String {
        switch self {
        case .create: return "create"
        case .edit(let playlistID): return "edit-\(playlistID.uuidString)"
        }
    }

    public var editedPlaylistID: UUID? {
        switch self {
        case .create: return nil
        case .edit(let playlistID): return playlistID
        }
    }
}

extension PlayerViewModel {
    var smartPlaylistContext: SmartPlaylistContext {
        SmartPlaylistContext(
            tags: trackTags,
            ratings: trackRatings,
            listeningStatuses: listeningStatuses,
            favoriteTrackIDs: Set(favoriteTrackIDs),
            notedTrackIDs: Set(episodeNotes.filter { !$0.isEmpty }.map(\.trackID))
        )
    }

    var smartPlaylistCandidateTracks: [AudioTrack] {
        var seen = Set(library.map(\.id))
        let queueOnly = controller.queue.filter { seen.insert($0.id).inserted }
        return library + queueOnly
    }

    public var selectedSmartPlaylist: SmartPlaylist? {
        guard let selectedSmartPlaylistID else { return nil }
        return smartPlaylists.first { $0.id == selectedSmartPlaylistID }
    }

    public var isSmartPlaylistSelectionActive: Bool {
        selectedSmartPlaylist != nil
    }

    public func smartPlaylist(id: UUID) -> SmartPlaylist? {
        smartPlaylists.first { $0.id == id }
    }

    public func smartPlaylistTracks(_ playlist: SmartPlaylist) -> [AudioTrack] {
        SmartPlaylistCollection.tracks(matching: playlist, in: smartPlaylistCandidateTracks, context: smartPlaylistContext)
    }

    public func smartPlaylistTrackCount(_ playlist: SmartPlaylist) -> Int {
        smartPlaylistTracks(playlist).count
    }

    public func smartPlaylistSidebarTitle(_ playlist: SmartPlaylist) -> String {
        "\(playlist.name) (\(smartPlaylistTrackCount(playlist)))"
    }

    public var selectedSmartPlaylistRulesText: String? {
        selectedSmartPlaylist?.rulesSummaryText
    }

    @discardableResult
    public func selectSmartPlaylist(id: UUID) -> Bool {
        guard smartPlaylist(id: id) != nil else { return false }
        selectedSmartPlaylistID = id
        selectedPlaylistID = nil
        selectedTrackTagKey = nil
        podcastFeedSelection = nil
        selectedSavedLibrarySearchID = nil
        isAudioClipLibrarySelected = false
        isHiddenTracksSelected = false
        isListenLaterSelected = false
        isRenamedTracksSelected = false
        isListeningRemindersSelected = false
        isEpisodeLinksSelected = false
        isListeningProfilesSelected = false
        isTimeBudgetsSelected = false
        touch()
        return true
    }

    func clearSelectedSmartPlaylistIfMissing() {
        guard let selectedSmartPlaylistID else { return }
        if smartPlaylist(id: selectedSmartPlaylistID) == nil {
            self.selectedSmartPlaylistID = nil
        }
    }

    public func smartPlaylistDraftProblemText(name: String, rules: [SmartPlaylistRuleDraft], editing playlistID: UUID?) -> String? {
        let converted = rules.compactMap(\.rule)
        guard converted.count == rules.count else { return SmartPlaylistError.noRules.errorDescription }
        return SmartPlaylistCollection.validationError(
            name: name,
            rules: converted,
            existing: smartPlaylists,
            excluding: playlistID
        )?.errorDescription
    }

    public func canSaveSmartPlaylistDraft(name: String, rules: [SmartPlaylistRuleDraft], editing playlistID: UUID?) -> Bool {
        smartPlaylistDraftProblemText(name: name, rules: rules, editing: playlistID) == nil
    }

    public func smartPlaylistDraftPreviewCount(name: String, matchMode: SmartPlaylistMatchMode, rules: [SmartPlaylistRuleDraft]) -> Int? {
        let converted = rules.compactMap(\.rule)
        guard converted.count == rules.count else { return nil }
        guard SmartPlaylistCollection.validationError(name: name.isEmpty ? "Preview" : name, rules: converted, existing: []) == nil else { return nil }
        let preview = SmartPlaylist(name: "Preview", matchMode: matchMode, rules: converted.compactMap(SmartPlaylistCollection.normalizedRule))
        return smartPlaylistTrackCount(preview)
    }

    public func smartPlaylistDraftPreviewText(name: String, matchMode: SmartPlaylistMatchMode, rules: [SmartPlaylistRuleDraft]) -> String {
        guard let count = smartPlaylistDraftPreviewCount(name: name, matchMode: matchMode, rules: rules) else {
            return "Finish the rules to preview matching tracks"
        }
        return count == 1 ? "1 track matches now" : "\(count) tracks match now"
    }

    @discardableResult
    public func createSmartPlaylist(named name: String, matchMode: SmartPlaylistMatchMode, rules: [SmartPlaylistRuleDraft]) -> UUID? {
        let converted = rules.compactMap(\.rule)
        if let error = SmartPlaylistCollection.validationError(name: name, rules: converted, existing: smartPlaylists) {
            smartPlaylistErrorText = error.errorDescription
            touch()
            return nil
        }
        let playlist = SmartPlaylist(
            name: name,
            matchMode: matchMode,
            rules: converted.compactMap(SmartPlaylistCollection.normalizedRule)
        )
        smartPlaylists.append(playlist)
        smartPlaylistErrorText = nil
        persistSmartPlaylists()
        touch()
        return playlist.id
    }

    @discardableResult
    public func updateSmartPlaylist(id: UUID, name: String, matchMode: SmartPlaylistMatchMode, rules: [SmartPlaylistRuleDraft]) -> Bool {
        guard let index = smartPlaylists.firstIndex(where: { $0.id == id }) else {
            smartPlaylistErrorText = SmartPlaylistError.notFound.errorDescription
            touch()
            return false
        }
        let converted = rules.compactMap(\.rule)
        if let error = SmartPlaylistCollection.validationError(name: name, rules: converted, existing: smartPlaylists, excluding: id) {
            smartPlaylistErrorText = error.errorDescription
            touch()
            return false
        }
        smartPlaylists[index] = SmartPlaylist(
            id: id,
            name: name,
            matchMode: matchMode,
            rules: converted.compactMap(SmartPlaylistCollection.normalizedRule)
        )
        smartPlaylistErrorText = nil
        persistSmartPlaylists()
        touch()
        return true
    }

    public func smartPlaylistEditorDrafts(for target: SmartPlaylistEditorTarget) -> (name: String, matchMode: SmartPlaylistMatchMode, rules: [SmartPlaylistRuleDraft]) {
        guard let playlistID = target.editedPlaylistID, let playlist = smartPlaylist(id: playlistID) else {
            return ("", .all, [SmartPlaylistRuleDraft()])
        }
        return (playlist.name, playlist.matchMode, playlist.rules.map(SmartPlaylistRuleDraft.init(rule:)))
    }

    @discardableResult
    public func duplicateSmartPlaylist(id: UUID) -> UUID? {
        guard let index = smartPlaylists.firstIndex(where: { $0.id == id }) else {
            smartPlaylistErrorText = SmartPlaylistError.notFound.errorDescription
            touch()
            return nil
        }
        let source = smartPlaylists[index]
        let copy = SmartPlaylist(
            name: SmartPlaylistCollection.duplicateName(for: source.name, in: smartPlaylists),
            matchMode: source.matchMode,
            rules: source.rules
        )
        smartPlaylists.insert(copy, at: index + 1)
        smartPlaylistErrorText = nil
        persistSmartPlaylists()
        selectSmartPlaylist(id: copy.id)
        return copy.id
    }

    @discardableResult
    public func deleteSmartPlaylist(id: UUID) -> Bool {
        guard smartPlaylist(id: id) != nil else { return false }
        smartPlaylists.removeAll { $0.id == id }
        clearSelectedSmartPlaylistIfMissing()
        smartPlaylistErrorText = nil
        persistSmartPlaylists()
        touch()
        return true
    }

    public var canDeleteAllSmartPlaylists: Bool {
        !smartPlaylists.isEmpty
    }

    @discardableResult
    public func deleteAllSmartPlaylists() -> Bool {
        guard !smartPlaylists.isEmpty else { return false }
        smartPlaylists = []
        selectedSmartPlaylistID = nil
        smartPlaylistErrorText = nil
        persistSmartPlaylists()
        touch()
        return true
    }

    public func canMoveSmartPlaylist(id: UUID, _ direction: UserPlaylistMoveDirection) -> Bool {
        guard let index = smartPlaylists.firstIndex(where: { $0.id == id }) else { return false }
        let target = direction == .up ? index - 1 : index + 1
        return smartPlaylists.indices.contains(target)
    }

    @discardableResult
    public func moveSmartPlaylist(id: UUID, _ direction: UserPlaylistMoveDirection) -> Bool {
        guard canMoveSmartPlaylist(id: id, direction), let index = smartPlaylists.firstIndex(where: { $0.id == id }) else { return false }
        let target = direction == .up ? index - 1 : index + 1
        smartPlaylists.swapAt(index, target)
        persistSmartPlaylists()
        touch()
        return true
    }

    @discardableResult
    public func playSmartPlaylist(id: UUID) -> Bool {
        guard let playlist = smartPlaylist(id: id) else { return false }
        let tracks = smartPlaylistTracks(playlist)
        guard !tracks.isEmpty else { return false }
        for track in tracks {
            controller.enqueue(track)
        }
        for track in tracks where playFromLibrary(trackID: track.id) {
            return true
        }
        return false
    }

    @discardableResult
    public func addSmartPlaylistToQueue(id: UUID) -> Int {
        guard let playlist = smartPlaylist(id: id) else { return 0 }
        var added = 0
        for track in smartPlaylistTracks(playlist) where controller.enqueue(track) {
            added += 1
        }
        touch()
        return added
    }

    public func savedPlaylistName(forSmartPlaylist id: UUID) -> String? {
        guard let playlist = smartPlaylist(id: id) else { return nil }
        if !UserPlaylistCollection.containsName(playlist.name, in: userPlaylists) {
            return playlist.name
        }
        var counter = 2
        var candidate = "\(playlist.name) \(counter)"
        while UserPlaylistCollection.containsName(candidate, in: userPlaylists) {
            counter += 1
            candidate = "\(playlist.name) \(counter)"
        }
        return candidate
    }

    @discardableResult
    public func saveSmartPlaylistAsPlaylist(id: UUID) -> UUID? {
        guard let smart = smartPlaylist(id: id), let name = savedPlaylistName(forSmartPlaylist: id) else { return nil }
        let tracks = smartPlaylistTracks(smart)
        guard !tracks.isEmpty else { return nil }
        let playlist = UserPlaylist(name: name, trackIDs: tracks.map(\.id))
        userPlaylists.append(playlist)
        libraryStore?.saveUserPlaylists(userPlaylists)
        touch()
        return playlist.id
    }

    public func clearSmartPlaylistError() {
        smartPlaylistErrorText = nil
        touch()
    }

    public func smartPlaylistTagChoices(including current: String) -> [String] {
        var names = trackTagSummaries.map(\.name)
        if let normalized = TrackTagLog.normalizedName(current), !names.contains(where: { TrackTagLog.key($0) == TrackTagLog.key(normalized) }) {
            names.append(normalized)
        }
        return names
    }

    private func persistSmartPlaylists() {
        libraryStore?.saveSmartPlaylists(smartPlaylists)
    }
}
