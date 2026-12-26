import SwiftUI
import AudioPlayerCore

public struct LibrarySidebarView: View {
    @ObservedObject private var model: PlayerViewModel
    private let onRequestAddFolder: (() -> Void)?
    @State private var nameEditor: UserPlaylistNameEditorTarget?
    @State private var playlistPendingDeletion: UUID?
    @State private var tagRenameTarget: TrackTagEditorTarget?
    @State private var tagPendingDeletion: String?
    @State private var smartPlaylistEditor: SmartPlaylistEditorTarget?
    @State private var smartPlaylistPendingDeletion: UUID?
    @State private var podcastRenameTarget: PodcastSubscriptionRenameTarget?
    @State private var podcastPendingRemoval: UUID?
    @State private var savedSearchNameEditor: SavedLibrarySearchNameEditorTarget?
    @State private var savedSearchPendingDeletion: UUID?
    @State private var unhideAllPending = false
    @State private var listenLaterClearPending = false
    @State private var resetAllCustomNamesPending = false

    public init(model: PlayerViewModel, onRequestAddFolder: (() -> Void)? = nil) {
        self.model = model
        self.onRequestAddFolder = onRequestAddFolder
    }

    public var body: some View {
        List(selection: sectionSelection) {
            Section("Library") {
                ForEach(LibrarySection.allCases) { section in
                    Label(sidebarTitle(for: section), systemImage: section.systemImage)
                        .tag(LibrarySidebarSelection.section(section))
                }
            }
            UserPlaylistsSidebarSection(model: model, nameEditor: $nameEditor, playlistPendingDeletion: $playlistPendingDeletion)
            SmartPlaylistsSidebarSection(model: model, editorTarget: $smartPlaylistEditor, smartPlaylistPendingDeletion: $smartPlaylistPendingDeletion)
            TrackTagsSidebarSection(model: model, renameTarget: $tagRenameTarget, tagPendingDeletion: $tagPendingDeletion)
            PodcastFeedsSidebarSection(model: model, renameTarget: $podcastRenameTarget, subscriptionPendingRemoval: $podcastPendingRemoval)
            SavedSearchesSidebarSection(model: model, nameEditor: $savedSearchNameEditor, savedSearchPendingDeletion: $savedSearchPendingDeletion)
            AudioClipsSidebarSection(model: model)
            HiddenTracksSidebarSection(model: model, unhideAllPending: $unhideAllPending)
            ListenLaterSidebarSection(model: model, clearPending: $listenLaterClearPending)
            RenamedTracksSidebarSection(model: model, resetAllPending: $resetAllCustomNamesPending)
            ListeningRemindersSidebarSection(model: model)
            EpisodeLinksSidebarSection(model: model)
            ListeningProfilesSidebarSection(model: model)
            FollowedShowsSidebarSection(model: model)
            FollowedShowInboxSidebarSection(model: model)
            TimeBudgetsSidebarSection(model: model)
            SourceFoldersSidebarSection(model: model, onRequestAddFolder: onRequestAddFolder)
        }
        .listStyle(.sidebar)
        .navigationTitle("Library")
        .sheet(item: $nameEditor) { target in
            UserPlaylistNameForm(model: model, target: target) { nameEditor = nil }
        }
        .sheet(item: $tagRenameTarget) { target in
            TrackTagRenameForm(model: model, target: target) { tagRenameTarget = nil }
        }
        .sheet(item: $smartPlaylistEditor) { target in
            SmartPlaylistEditorView(model: model, target: target) { smartPlaylistEditor = nil }
        }
        .sheet(item: $podcastRenameTarget) { target in
            PodcastSubscriptionRenameForm(model: model, target: target) { podcastRenameTarget = nil }
        }
        .sheet(item: $savedSearchNameEditor) { target in
            SavedLibrarySearchNameForm(model: model, target: target) { savedSearchNameEditor = nil }
        }
        .confirmationDialog(
            "Delete this saved search?",
            isPresented: Binding(
                get: { savedSearchPendingDeletion != nil },
                set: { if !$0 { savedSearchPendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Saved Search", role: .destructive) {
                if let savedSearchPendingDeletion {
                    model.deleteSavedLibrarySearch(id: savedSearchPendingDeletion)
                }
                savedSearchPendingDeletion = nil
            }
            Button("Cancel", role: .cancel) { savedSearchPendingDeletion = nil }
        }
        .confirmationDialog(
            "Restore all original names?",
            isPresented: $resetAllCustomNamesPending,
            titleVisibility: .visible
        ) {
            Button("Restore All Original Names", role: .destructive) {
                model.resetAllCustomTrackNames()
                resetAllCustomNamesPending = false
            }
            Button("Cancel", role: .cancel) { resetAllCustomNamesPending = false }
        }
        .confirmationDialog(
            "Clear Listen Later?",
            isPresented: $listenLaterClearPending,
            titleVisibility: .visible
        ) {
            Button("Clear Listen Later", role: .destructive) {
                model.clearListenLater()
                listenLaterClearPending = false
            }
            Button("Cancel", role: .cancel) { listenLaterClearPending = false }
        }
        .confirmationDialog(
            "Unhide all hidden tracks?",
            isPresented: $unhideAllPending,
            titleVisibility: .visible
        ) {
            Button("Unhide All") {
                model.unhideAllTracks()
                unhideAllPending = false
            }
            Button("Cancel", role: .cancel) { unhideAllPending = false }
        }
        .confirmationDialog(
            "Unsubscribe from this podcast?",
            isPresented: Binding(
                get: { podcastPendingRemoval != nil },
                set: { if !$0 { podcastPendingRemoval = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Unsubscribe", role: .destructive) {
                if let podcastPendingRemoval {
                    model.unsubscribeFromPodcast(id: podcastPendingRemoval)
                }
                podcastPendingRemoval = nil
            }
            Button("Cancel", role: .cancel) { podcastPendingRemoval = nil }
        }
        .confirmationDialog(
            "Delete this smart playlist?",
            isPresented: Binding(
                get: { smartPlaylistPendingDeletion != nil },
                set: { if !$0 { smartPlaylistPendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Smart Playlist", role: .destructive) {
                if let smartPlaylistPendingDeletion {
                    model.deleteSmartPlaylist(id: smartPlaylistPendingDeletion)
                }
                smartPlaylistPendingDeletion = nil
            }
            Button("Cancel", role: .cancel) { smartPlaylistPendingDeletion = nil }
        }
        .confirmationDialog(
            "Delete this tag from every track?",
            isPresented: Binding(
                get: { tagPendingDeletion != nil },
                set: { if !$0 { tagPendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Tag", role: .destructive) {
                if let tagPendingDeletion {
                    model.deleteTrackTag(tagPendingDeletion)
                }
                tagPendingDeletion = nil
            }
            Button("Cancel", role: .cancel) { tagPendingDeletion = nil }
        }
        .confirmationDialog(
            "Delete this playlist?",
            isPresented: Binding(
                get: { playlistPendingDeletion != nil },
                set: { if !$0 { playlistPendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Playlist", role: .destructive) {
                if let playlistPendingDeletion {
                    model.deleteUserPlaylist(id: playlistPendingDeletion)
                }
                playlistPendingDeletion = nil
            }
            Button("Cancel", role: .cancel) { playlistPendingDeletion = nil }
        }
    }

    private func sidebarTitle(for section: LibrarySection) -> String {
        switch section {
        case .failed: return model.failedSectionTitle
        case .favorites: return model.favoritesSectionTitle
        case .recentlyPlayed: return model.recentlyPlayedSectionTitle
        case .unplayed: return model.unplayedSectionTitle
        case .inProgress: return model.inProgressSectionTitle
        default: return section.title
        }
    }

    private var sectionSelection: Binding<LibrarySidebarSelection?> {
        Binding(
            get: {
                if model.isTimeBudgetsSelected {
                    return .timeBudgets
                }
                if model.isListeningProfilesSelected {
                    return .listeningProfiles
                }
                if model.isEpisodeLinksSelected {
                    return .episodeLinks
                }
                if model.isListeningRemindersSelected {
                    return .listeningReminders
                }
                if model.isRenamedTracksSelected {
                    return .renamedTracks
                }
                if model.isListenLaterSelected {
                    return .listenLater
                }
                if model.isHiddenTracksSelected {
                    return .hiddenTracks
                }
                if model.isAudioClipLibrarySelected {
                    return .audioClips
                }
                if let savedSearchID = model.selectedSavedLibrarySearchID {
                    return .savedSearch(savedSearchID)
                }
                switch model.podcastFeedSelection {
                case .inbox?:
                    return .podcastInbox
                case .subscription(let subscriptionID)?:
                    return .podcastSubscription(subscriptionID)
                case nil:
                    break
                }
                if let playlistID = model.selectedPlaylistID {
                    return .playlist(playlistID)
                }
                if let tagKey = model.selectedTrackTagKey {
                    return .trackTag(tagKey)
                }
                if let smartPlaylistID = model.selectedSmartPlaylistID {
                    return .smartPlaylist(smartPlaylistID)
                }
                return .section(model.selectedSection)
            },
            set: { newValue in
                switch newValue {
                case .section(let section):
                    model.select(section: section)
                case .playlist(let playlistID):
                    model.selectUserPlaylist(id: playlistID)
                case .trackTag(let key):
                    model.selectTrackTag(key)
                case .smartPlaylist(let smartPlaylistID):
                    model.selectSmartPlaylist(id: smartPlaylistID)
                case .podcastInbox:
                    model.selectPodcastInbox()
                case .podcastSubscription(let subscriptionID):
                    model.selectPodcastSubscription(id: subscriptionID)
                case .savedSearch(let savedSearchID):
                    model.applySavedLibrarySearch(id: savedSearchID)
                case .audioClips:
                    model.selectAudioClipLibrary()
                case .hiddenTracks:
                    model.selectHiddenTracks()
                case .listenLater:
                    model.selectListenLater()
                case .renamedTracks:
                    model.selectRenamedTracks()
                case .listeningReminders:
                    model.selectListeningReminders()
                case .episodeLinks:
                    model.selectEpisodeLinks()
                case .listeningProfiles:
                    model.selectListeningProfiles()
                case .timeBudgets:
                    model.selectTimeBudgets()
                case nil:
                    break
                }
            }
        )
    }
}

public struct LibraryTrackListView: View {
    @ObservedObject private var model: PlayerViewModel
    @State private var nameEditor: UserPlaylistNameEditorTarget?
    @State private var playlistPendingDeletion: UUID?
    @State private var trackPendingNoteDeletion: UUID?
    @State private var smartPlaylistEditor: SmartPlaylistEditorTarget?
    @State private var smartPlaylistPendingDeletion: UUID?
    @State private var savedSearchNameEditor: SavedLibrarySearchNameEditorTarget?
    @State private var savedSearchPendingDeletion: UUID?
    @State private var unhideAllPending = false
    @State private var listenLaterClearPending = false
    @State private var resetAllCustomNamesPending = false

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        if model.isTimeBudgetsSelected {
            TimeBudgetsView(model: model, editorTarget: $model.timeBudgetEditorTarget)
        } else if model.isListeningProfilesSelected {
            ListeningProfilesView(model: model, editorTarget: $model.listeningProfileEditorTarget)
        } else if model.isEpisodeLinksSelected {
            EpisodeLinksView(model: model, editorTarget: $model.episodeLinkEditorTarget, importTrackID: $model.episodeLinkImportTargetTrackID)
        } else if model.isListeningRemindersSelected {
            ListeningRemindersView(model: model, editorTarget: $model.listeningReminderEditorTarget)
        } else if model.isAudioClipLibrarySelected {
            AudioClipLibraryView(model: model)
        } else if model.isPodcastFeedSelectionActive {
            PodcastFeedEpisodeListView(model: model)
        } else {
            libraryContent
        }
    }

    private var libraryContent: some View {
        ScrollViewReader { proxy in
        List {
            if model.isLibraryGroupingActive {
                ForEach(model.visibleShowGroups) { group in
                    Section {
                        if !model.isShowGroupCollapsed(group.id) {
                            ForEach(group.tracks) { track in
                                libraryTrackRow(track)
                            }
                        }
                    } header: {
                        LibraryShowGroupHeaderView(model: model, group: group)
                    }
                }
            } else {
                ForEach(model.visibleTracks) { track in
                    libraryTrackRow(track)
                }
                .onMove { offsets, destination in
                    model.moveListenLater(fromOffsets: offsets, toOffset: destination)
                }
            }
        }
        .searchable(text: $model.searchText, prompt: "Search tracks, notes and tags")
        .overlay {
            if model.visibleTracks.isEmpty {
                Text(model.emptyTrackListText)
                    .foregroundStyle(.secondary)
            }
        }
        .safeAreaInset(edge: .top) {
            HStack {
                Picker("Listening Status", selection: $model.listeningStatusFilter) {
                    ForEach(ListeningStatusFilter.allCases) { filter in
                        Text(model.listeningStatusFilterTitle(filter)).tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("listeningStatusFilterPicker")
                Toggle(model.episodeNotesFilterTitle, isOn: $model.showsOnlyTracksWithNotes)
                    .toggleStyle(.button)
                    .accessibilityIdentifier("episodeNotesFilterToggle")
                Menu(model.libraryDurationFilterMenuTitle) {
                    ForEach(LibraryDurationFilter.allCases) { filter in
                        Button {
                            model.setLibraryDurationFilter(filter)
                        } label: {
                            if model.libraryDurationFilter == filter {
                                Label(model.libraryDurationFilterOptionTitle(filter), systemImage: "checkmark")
                            } else {
                                Text(model.libraryDurationFilterOptionTitle(filter))
                            }
                        }
                    }
                    Divider()
                    Button("Show Any Length") { model.resetLibraryDurationFilter() }
                        .disabled(!model.isLibraryDurationFilterActive)
                }
                .fixedSize()
                .help("Shows only tracks whose length falls in the chosen range")
                .accessibilityIdentifier("libraryDurationFilterMenu")
                Menu(model.libraryRatingFilterMenuTitle) {
                    ForEach(LibraryRatingFilter.allCases) { filter in
                        Button {
                            model.setLibraryRatingFilter(filter)
                        } label: {
                            if model.libraryRatingFilter == filter {
                                Label(model.libraryRatingFilterOptionTitle(filter), systemImage: "checkmark")
                            } else {
                                Text(model.libraryRatingFilterOptionTitle(filter))
                            }
                        }
                    }
                    Divider()
                    Button("Show Any Rating") { model.resetLibraryRatingFilter() }
                        .disabled(!model.isLibraryRatingFilterActive)
                    Button("Clear All Ratings", role: .destructive) { model.clearAllTrackRatings() }
                        .disabled(!model.canClearAllTrackRatings)
                }
                .fixedSize()
                .help("Shows only tracks with the chosen star rating")
                .accessibilityIdentifier("libraryRatingFilterMenu")
                TrackColorLabelFilterMenu(model: model)
                TrackColorLabelStatusView(model: model)
                if let error = model.trackRatingErrorText {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("trackRatingError")
                }
                Menu(model.librarySortMenuTitle) {
                    ForEach(LibrarySortOrder.allCases) { order in
                        Button {
                            model.setLibrarySortOrder(order)
                        } label: {
                            if model.librarySortOrder == order {
                                Label(order.title, systemImage: "checkmark")
                            } else {
                                Text(order.title)
                            }
                        }
                    }
                }
                .fixedSize()
                .disabled(!model.isLibrarySortAvailable)
                .help(model.librarySortHelp)
                .accessibilityIdentifier("librarySortMenu")
                Toggle(model.libraryGroupingToggleTitle, isOn: Binding(
                    get: { model.groupsLibraryByShow },
                    set: { model.setLibraryGroupingByShow($0) }
                ))
                .toggleStyle(.button)
                .disabled(!model.isLibraryGroupingAvailable)
                .help(model.libraryGroupingHelp)
                .accessibilityIdentifier("libraryGroupingToggle")
                if model.isLibraryGroupingActive {
                    Button(model.collapseOrExpandAllShowGroupsTitle) { model.collapseOrExpandAllShowGroups() }
                        .disabled(!model.canCollapseOrExpandAllShowGroups)
                        .accessibilityIdentifier("collapseOrExpandAllShowGroupsButton")
                }
                if model.showsPinnedTracksSummary {
                    Label(model.pinnedTracksSummaryText, systemImage: "pin.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .accessibilityIdentifier("pinnedTracksSummaryText")
                    Button(model.unpinAllTracksButtonTitle) { model.unpinAllTracks() }
                        .disabled(!model.canUnpinAllTracks)
                        .help("Removes every pin so the list goes back to its sort order")
                        .accessibilityIdentifier("unpinAllTracksButton")
                }
                Spacer()
                Button(model.playRandomButtonTitle) { model.playRandomVisibleTrack() }
                    .disabled(!model.canPlayRandomVisibleTrack)
                    .help(model.playRandomHelp)
                    .accessibilityIdentifier("playRandomVisibleTrackButton")
                Button("Mark All Played") { model.markVisibleTracksPlayed() }
                    .disabled(!model.canMarkVisibleTracksPlayed)
                    .accessibilityIdentifier("markVisibleTracksPlayedButton")
                Button("Show All") { model.resetListeningStatusFilter() }
                    .disabled(!model.isListeningStatusFilterActive)
                    .accessibilityIdentifier("resetListeningStatusFilterButton")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.bar)
        }
        .safeAreaInset(edge: .bottom) {
            if let playlist = model.selectedUserPlaylist {
                UserPlaylistActionBar(model: model, playlist: playlist, nameEditor: $nameEditor, playlistPendingDeletion: $playlistPendingDeletion)
            }
            if model.isHiddenTracksSelected {
                HiddenTracksActionBar(model: model, unhideAllPending: $unhideAllPending)
            }
            if model.isListenLaterSelected {
                ListenLaterActionBar(model: model, clearPending: $listenLaterClearPending)
            }
            if model.isRenamedTracksSelected {
                RenamedTracksActionBar(model: model, resetAllPending: $resetAllCustomNamesPending)
            }
            if let savedSearch = model.selectedSavedLibrarySearch {
                SavedLibrarySearchActionBar(model: model, search: savedSearch, nameEditor: $savedSearchNameEditor, savedSearchPendingDeletion: $savedSearchPendingDeletion)
            }
            if let smartPlaylist = model.selectedSmartPlaylist {
                SmartPlaylistActionBar(model: model, playlist: smartPlaylist, editorTarget: $smartPlaylistEditor, smartPlaylistPendingDeletion: $smartPlaylistPendingDeletion)
            }
            if model.selectedPlaylistID == nil, model.selectedSmartPlaylistID == nil, model.selectedSection == .recentlyPlayed {
                HStack {
                    Text(model.recentlyPlayedSectionTitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Play Latest") { model.playMostRecentlyPlayedTrack() }
                        .disabled(model.mostRecentlyPlayedTrack == nil)
                        .accessibilityIdentifier("playLatestRecentlyPlayedButton")
                    Button("Clear History") { model.clearListeningHistory() }
                        .disabled(!model.canClearListeningHistory)
                        .accessibilityIdentifier("clearListeningHistoryButton")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.bar)
            }
            if model.selectedPlaylistID == nil, model.selectedSmartPlaylistID == nil, model.selectedSection == .favorites {
                HStack {
                    Text(model.favoritesSectionTitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear Favorites") { model.clearFavorites() }
                        .disabled(!model.canClearFavorites)
                        .accessibilityIdentifier("clearFavoritesButton")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.bar)
            }
            if model.selectedPlaylistID == nil, model.selectedSmartPlaylistID == nil, model.selectedSection == .failed {
                HStack {
                    Picker("Failure", selection: $model.failedTrackFilter) {
                        ForEach(FailedTrackFilter.allCases) { filter in
                            Text(model.failedTrackFilterTitle(filter)).tag(filter)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: 180)
                    Spacer()
                    Button("Clear") { model.clearErrorHistoryFromFailedSection() }
                        .disabled(!model.canClearErrorHistoryFromFailedSection)
                    Button("Clear All Failures") { model.clearAllFailedMarks() }
                        .disabled(!model.canClearAllFailedMarks)
                    Button("Retry All Failed") { model.retryAllFailedTracks() }
                        .disabled(model.presentFailedTrackCount == 0)
                    Button("Remove All Failed", role: .destructive) { model.removeAllFailedTracks() }
                        .disabled(model.presentFailedTrackCount == 0)
                    Button("Retry Filtered") { model.retryFilteredFailedTracks() }
                        .disabled(!model.canRetryFilteredFailedTracks)
                    Button("Remove Filtered", role: .destructive) { model.removeFilteredFailedTracks() }
                        .disabled(!model.canRemoveFilteredFailedTracks)
                    Button("Clear Filtered") { model.clearFilteredFailedMarks() }
                        .disabled(!model.canClearFilteredFailedMarks)
                    Button("Show All Failures") { model.resetFailedTrackFilter() }
                        .disabled(!model.canResetFailedTrackFilter)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.bar)
            }
        }
        .navigationTitle(model.trackListNavigationTitle)
        .sheet(item: $nameEditor) { target in
            UserPlaylistNameForm(model: model, target: target) { nameEditor = nil }
        }
        .sheet(item: $smartPlaylistEditor) { target in
            SmartPlaylistEditorView(model: model, target: target) { smartPlaylistEditor = nil }
        }
        .sheet(item: $savedSearchNameEditor) { target in
            SavedLibrarySearchNameForm(model: model, target: target) { savedSearchNameEditor = nil }
        }
        .confirmationDialog(
            "Delete this saved search?",
            isPresented: Binding(
                get: { savedSearchPendingDeletion != nil },
                set: { if !$0 { savedSearchPendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Saved Search", role: .destructive) {
                if let savedSearchPendingDeletion {
                    model.deleteSavedLibrarySearch(id: savedSearchPendingDeletion)
                }
                savedSearchPendingDeletion = nil
            }
            Button("Cancel", role: .cancel) { savedSearchPendingDeletion = nil }
        }
        .confirmationDialog(
            "Restore all original names?",
            isPresented: $resetAllCustomNamesPending,
            titleVisibility: .visible
        ) {
            Button("Restore All Original Names", role: .destructive) {
                model.resetAllCustomTrackNames()
                resetAllCustomNamesPending = false
            }
            Button("Cancel", role: .cancel) { resetAllCustomNamesPending = false }
        }
        .confirmationDialog(
            "Clear Listen Later?",
            isPresented: $listenLaterClearPending,
            titleVisibility: .visible
        ) {
            Button("Clear Listen Later", role: .destructive) {
                model.clearListenLater()
                listenLaterClearPending = false
            }
            Button("Cancel", role: .cancel) { listenLaterClearPending = false }
        }
        .confirmationDialog(
            "Unhide all hidden tracks?",
            isPresented: $unhideAllPending,
            titleVisibility: .visible
        ) {
            Button("Unhide All") {
                model.unhideAllTracks()
                unhideAllPending = false
            }
            Button("Cancel", role: .cancel) { unhideAllPending = false }
        }
        .confirmationDialog(
            "Delete this smart playlist?",
            isPresented: Binding(
                get: { smartPlaylistPendingDeletion != nil },
                set: { if !$0 { smartPlaylistPendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Smart Playlist", role: .destructive) {
                if let smartPlaylistPendingDeletion {
                    model.deleteSmartPlaylist(id: smartPlaylistPendingDeletion)
                }
                smartPlaylistPendingDeletion = nil
            }
            Button("Cancel", role: .cancel) { smartPlaylistPendingDeletion = nil }
        }
        .confirmationDialog(
            "Delete this playlist?",
            isPresented: Binding(
                get: { playlistPendingDeletion != nil },
                set: { if !$0 { playlistPendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Playlist", role: .destructive) {
                if let playlistPendingDeletion {
                    model.deleteUserPlaylist(id: playlistPendingDeletion)
                }
                playlistPendingDeletion = nil
            }
            Button("Cancel", role: .cancel) { playlistPendingDeletion = nil }
        }
        .confirmationDialog(
            "Delete this note?",
            isPresented: Binding(
                get: { trackPendingNoteDeletion != nil },
                set: { if !$0 { trackPendingNoteDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Note", role: .destructive) {
                if let trackPendingNoteDeletion {
                    model.deleteEpisodeNote(for: trackPendingNoteDeletion)
                }
                trackPendingNoteDeletion = nil
            }
            Button("Cancel", role: .cancel) { trackPendingNoteDeletion = nil }
        }
        .sheet(isPresented: Binding(
            get: { model.episodeNoteEditorTrackID != nil },
            set: { if !$0 { model.dismissEpisodeNoteEditor() } }
        )) {
            EpisodeNoteEditorView(model: model)
        }
        .sheet(item: $model.listeningReminderEditorTarget) { target in
            ListeningReminderEditorView(model: model, target: target) { model.listeningReminderEditorTarget = nil }
        }
        .sheet(item: $model.episodeLinkEditorTarget) { target in
            EpisodeLinkEditorSheet(model: model, target: target) { model.episodeLinkEditorTarget = nil }
        }
        .sheet(
            isPresented: Binding(
                get: { model.episodeLinkImportTargetTrackID != nil },
                set: { if !$0 { model.episodeLinkImportTargetTrackID = nil } }
            )
        ) {
            if let trackID = model.episodeLinkImportTargetTrackID {
                EpisodeLinkImportSheet(model: model, initialTrackID: trackID) {
                    model.episodeLinkImportTargetTrackID = nil
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { model.customTrackNameEditorTrackID != nil },
            set: { if !$0 { model.dismissCustomTrackNameEditor() } }
        )) {
            CustomTrackNameEditorView(model: model)
        }
        .sheet(isPresented: Binding(
            get: { model.trackTagEditorTrackID != nil },
            set: { if !$0 { model.dismissTrackTagEditor() } }
        )) {
            TrackTagEditorView(model: model)
        }
        .sheet(isPresented: Binding(
            get: { model.isTrackColorLabelNamesEditorPresented },
            set: { if !$0 { model.dismissTrackColorLabelNamesEditor() } }
        )) {
            TrackColorLabelNamesEditorView(model: model)
        }
        .followsCurrentTrack(model: model, proxy: proxy, list: .library)
        }
    }

    @ViewBuilder
    private func libraryTrackRow(_ track: AudioTrack) -> some View {
        HStack(spacing: 6) {
            if model.isLibraryBulkSelecting {
                Button {
                    model.toggleLibraryBulkSelection(trackID: track.id)
                } label: {
                    Image(systemName: model.libraryBulkSelectionSymbol(for: track.id))
                        .foregroundStyle(model.isLibraryBulkSelected(track.id) ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.borderless)
                .help(model.isLibraryBulkSelected(track.id) ? "Deselect for bulk actions" : "Select for bulk actions")
                .accessibilityIdentifier("bulkSelectToggle-\(track.id.uuidString)")
            }
            libraryTrackRowContent(track)
        }
        .padding(.vertical, model.playerAppearanceRowVerticalPadding - 2)
        .listRowBackground(model.playerAppearanceRowBackground(for: track))
    }

    @ViewBuilder
    private func libraryTrackRowContent(_ track: AudioTrack) -> some View {
        TrackRowView(track: track, isCurrent: track.id == model.currentTrack?.id, isFailed: model.isFailedTrack(track.id), failureReason: model.failedTrackReason(for: track.id), isFavorite: model.isFavorite(track.id), isPinned: model.isPinned(track.id), listeningDetail: model.listeningDetailText(for: track.id), listeningStatusText: model.listeningStatusBadgeText(for: track.id), listeningStatusSystemImage: model.listeningStatusBadgeSystemImage(for: track.id), hasNote: model.hasEpisodeNote(for: track.id), noteHelp: model.episodeNoteBadgeHelp(for: track.id), ratingBadgeText: model.trackRatingBadgeText(for: track.id), ratingHelp: model.trackRatingHelp(for: track.id), tagBadgeText: model.trackTagBadgeText(for: track.id), tagHelp: model.trackTagHelp(for: track.id), upNextPositionText: model.listenLaterPositionText(for: track.id), displayTitle: model.displayTitle(for: track), displayArtist: model.displayArtist(for: track), renamedBadgeText: model.customTrackNameBadgeText(for: track.id), renamedHelp: model.customTrackNameHelp(for: track.id), colorLabelColor: model.trackColorLabelDisplayColor(for: track.id), colorLabelHelp: model.trackColorLabelHelp(for: track.id), model: model)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                model.playFromLibrary(trackID: track.id)
            }
            .contextMenu {
                Button("Play") { model.playFromLibrary(trackID: track.id) }
                Button("Audio Info…") { model.presentTrackAudioInspector(for: track.id) }
                Button(model.playNextMenuTitle(for: track.id)) { model.playNextFromLibrary(trackID: track.id) }
                    .disabled(!model.canPlayNext(trackID: track.id))
                Button(model.playLastMenuTitle(for: track.id)) { model.playLastFromLibrary(trackID: track.id) }
                    .disabled(!model.canPlayLast(trackID: track.id))
                Button("Add to Queue") { model.enqueueFromLibrary(trackID: track.id) }
                Button(model.favoriteToggleTitle(for: track.id)) { model.toggleFavorite(trackID: track.id) }
                Button(model.pinToggleTitle(for: track.id)) { model.togglePinned(trackID: track.id) }
                if let followTitle = model.followShowToggleTitle(forTrackID: track.id) {
                    Button(followTitle) { model.toggleFollowShow(forTrackID: track.id) }
                }
                Menu("Rate") {
                    ForEach(model.trackRatingChoices, id: \.self) { stars in
                        Button(model.trackRatingChoiceTitle(stars: stars, for: track.id)) { model.setTrackRating(stars, for: track.id) }
                    }
                    Divider()
                    Button("Clear Rating") { model.clearTrackRating(for: track.id) }
                        .disabled(!model.canClearTrackRating(for: track.id))
                }
                TrackColorLabelMenu(model: model, trackID: track.id)
                TrackTagsMenu(model: model, trackID: track.id)
                HiddenTrackMenuButtons(model: model, trackID: track.id)
                ListenLaterMenuButtons(model: model, trackID: track.id)
                CustomTrackNameMenuButtons(model: model, trackID: track.id)
                ListeningReminderMenuButtons(model: model, trackID: track.id, editorTarget: $model.listeningReminderEditorTarget)
            Button("Add Link…") {
                model.openEpisodeLinkEditor(for: track.id)
            }
            Button("Import Show Notes Links…") {
                model.openEpisodeLinkImportSheet(for: track.id)
            }
                AddToUserPlaylistMenu(model: model, trackID: track.id, nameEditor: $nameEditor)
                UserPlaylistTrackMenuButtons(model: model, trackID: track.id)
                ListeningStatusMenuButtons(model: model, trackID: track.id)
                Divider()
                Button(model.hasEpisodeNote(for: track.id) ? "Edit Note…" : "Add Note…") {
                    model.presentEpisodeNoteEditor(for: track.id)
                }
                if model.hasEpisodeNote(for: track.id) {
                    Button("Delete Note", role: .destructive) { trackPendingNoteDeletion = track.id }
                }
                if model.selectedPlaylistID == nil, model.selectedSmartPlaylistID == nil, model.selectedSection == .recentlyPlayed {
                    Button("Remove from Recently Played") { model.removeFromListeningHistory(trackID: track.id) }
                }
                if model.isFailedTrack(track.id) {
                    Button("Retry") { model.retryFailedTrack(id: track.id) }
                    Button("Clear Failure") { model.clearFailedMark(id: track.id) }
                    Button("Remove", role: .destructive) { model.removeFailedTrack(id: track.id) }
                }
            }
    }
}

struct LibraryShowGroupHeaderView: View {
    @ObservedObject var model: PlayerViewModel
    let group: LibraryShowGroup

    var body: some View {
        HStack(spacing: 8) {
            Button {
                model.toggleShowGroupCollapsed(group.id)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: model.isShowGroupCollapsed(group.id) ? "chevron.right" : "chevron.down")
                        .font(.caption)
                        .frame(width: 10)
                    Text(group.title)
                        .font(.headline)
                        .lineLimit(1)
                    Text(model.showGroupSummaryText(group))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(model.isShowGroupCollapsed(group.id) ? "Expand this show" : "Collapse this show")
            .accessibilityIdentifier("libraryShowGroupHeader")
            Spacer()
            Button("Play Show") { model.playShowGroup(group.id) }
                .disabled(!model.canPlayShowGroup(group.id))
                .help(model.playShowGroupMenuTitle(group.id))
                .accessibilityIdentifier("playShowGroupButton")
            Button("Add to Queue") { model.addShowGroupToQueue(group.id) }
                .disabled(!model.canAddShowGroupToQueue(group.id))
                .accessibilityIdentifier("addShowGroupToQueueButton")
        }
        .textCase(nil)
        .contextMenu {
            if let followTitle = model.followShowToggleTitle(forShowGroup: group.id) {
                Button(followTitle) { model.toggleFollowShowGroup(group.id) }
            }
            Button("Open Followed Shows") { model.presentFollowedShows() }
        }
    }
}

struct TrackRowView: View {
    let track: AudioTrack
    let isCurrent: Bool
    var isFailed: Bool = false
    var failureReason: String? = nil
    var isFavorite: Bool = false
    var isPinned: Bool = false
    var listeningDetail: String? = nil
    var listeningStatusText: String? = nil
    var listeningStatusSystemImage: String? = nil
    var hasNote: Bool = false
    var noteHelp: String? = nil
    var ratingBadgeText: String? = nil
    var ratingHelp: String? = nil
    var tagBadgeText: String? = nil
    var tagHelp: String? = nil
    var upNextPositionText: String? = nil
    var displayTitle: String? = nil
    var displayArtist: String? = nil
    var renamedBadgeText: String? = nil
    var renamedHelp: String? = nil
    var colorLabelColor: Color? = nil
    var colorLabelHelp: String? = nil
    var model: PlayerViewModel? = nil

    var body: some View {
        HStack(spacing: 8) {
            if let model {
                TrackRowArtworkView(model: model, track: track)
            }
            Image(systemName: isCurrent ? "speaker.wave.2.fill" : (track.kind == .podcast ? "mic" : "music.note"))
                .foregroundStyle(isCurrent ? Color.accentColor : Color.secondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(displayTitle ?? track.title)
                    .lineLimit(1)
                Text(displayArtist ?? track.displayArtist)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if let listeningStatusText {
                HStack(spacing: 3) {
                    if let listeningStatusSystemImage {
                        Image(systemName: listeningStatusSystemImage)
                    }
                    Text(listeningStatusText)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .help(listeningStatusText)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("listeningStatusBadge")
            }
            if let listeningDetail {
                Text(listeningDetail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .accessibilityIdentifier("listeningDetail")
            }
            if hasNote {
                Image(systemName: "note.text")
                    .foregroundStyle(.secondary)
                    .help(noteHelp ?? "Has note")
                    .accessibilityLabel(noteHelp ?? "Has note")
                    .accessibilityIdentifier("episodeNoteBadge")
            }
            if isPinned {
                Image(systemName: "pin.fill")
                    .foregroundStyle(.orange)
                    .help("Pinned to top")
                    .accessibilityLabel("Pinned to top")
                    .accessibilityIdentifier("pinnedTrackBadge")
            }
            if let tagBadgeText {
                Text(tagBadgeText)
                    .font(.caption)
                    .foregroundStyle(.teal)
                    .lineLimit(1)
                    .help(tagHelp ?? tagBadgeText)
                    .accessibilityLabel(tagHelp ?? tagBadgeText)
                    .accessibilityIdentifier("trackTagBadge")
            }
            if let renamedBadgeText {
                Text(renamedBadgeText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help(renamedHelp ?? renamedBadgeText)
                    .accessibilityLabel(renamedHelp ?? renamedBadgeText)
                    .accessibilityIdentifier("renamedTrackBadge")
            }
            if let ratingBadgeText {
                Text(ratingBadgeText)
                    .font(.caption)
                    .foregroundStyle(.yellow)
                    .lineLimit(1)
                    .fixedSize()
                    .help(ratingHelp ?? ratingBadgeText)
                    .accessibilityLabel(ratingHelp ?? ratingBadgeText)
                    .accessibilityIdentifier("trackRatingBadge")
            }
            if let colorLabelColor {
                Image(systemName: "circle.fill")
                    .foregroundStyle(colorLabelColor)
                    .help(colorLabelHelp ?? "Color label")
                    .accessibilityLabel(colorLabelHelp ?? "Color label")
                    .accessibilityIdentifier("trackColorLabelBadge")
            }
            if isFavorite {
                Image(systemName: "star.fill")
                    .foregroundStyle(.yellow)
                    .help("Favorite")
                    .accessibilityLabel("Favorite")
                    .accessibilityIdentifier("favoriteStar")
            }
            if let upNextPositionText {
                Text(upNextPositionText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
                    .accessibilityIdentifier("upNextPositionText")
            }
            if isFailed {
                if let failureReason {
                    Text(failureReason)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                }
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .help(failureReason.map { "Playback failed: \($0)" } ?? "Playback failed")
                    .accessibilityLabel(failureReason.map { "Playback failed: \($0)" } ?? "Playback failed")
            }
            Text(TimeFormatting.clock(track.duration))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .accessibilityIdentifier(isFailed ? "failedTrackRow" : "trackRow")
    }
}

struct ListeningStatusMenuButtons: View {
    @ObservedObject var model: PlayerViewModel
    let trackID: UUID

    var body: some View {
        if model.canMarkPlayed(trackID: trackID) {
            Button("Mark as Played") { model.markPlayed(trackID: trackID) }
        }
        if model.canMarkUnplayed(trackID: trackID) {
            Button("Mark as Unplayed") { model.markUnplayed(trackID: trackID) }
        }
    }
}
