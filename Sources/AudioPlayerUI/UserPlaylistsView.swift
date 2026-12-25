import SwiftUI
import AppKit
import UniformTypeIdentifiers
import AudioPlayerCore

enum LibrarySidebarSelection: Hashable {
    case section(LibrarySection)
    case playlist(UUID)
    case trackTag(String)
    case smartPlaylist(UUID)
    case podcastInbox
    case podcastSubscription(UUID)
    case savedSearch(UUID)
    case audioClips
    case hiddenTracks
    case listenLater
    case renamedTracks
    case listeningReminders
    case episodeLinks
    case listeningProfiles
    case timeBudgets
}

enum UserPlaylistNameEditorTarget: Identifiable, Equatable {
    case create(trackID: UUID?)
    case rename(playlistID: UUID)
    case saveQueue

    var id: String {
        switch self {
        case .create(let trackID): return "create-\(trackID?.uuidString ?? "none")"
        case .rename(let playlistID): return "rename-\(playlistID.uuidString)"
        case .saveQueue: return "save-queue"
        }
    }
}

struct UserPlaylistsSidebarSection: View {
    @ObservedObject var model: PlayerViewModel
    @Binding var nameEditor: UserPlaylistNameEditorTarget?
    @Binding var playlistPendingDeletion: UUID?

    var body: some View {
        Section("Playlists") {
            ForEach(model.userPlaylists) { playlist in
                Label(model.userPlaylistSidebarTitle(playlist), systemImage: "music.note.list")
                    .tag(LibrarySidebarSelection.playlist(playlist.id))
                    .contextMenu {
                        Button("Play Playlist") { model.playUserPlaylist(playlist.id) }
                            .disabled(model.userPlaylistTracks(playlist).isEmpty)
                        Button("Add Playlist to Queue") { model.addUserPlaylistToQueue(playlist.id) }
                            .disabled(model.userPlaylistTracks(playlist).isEmpty)
                        Button("Load Playlist into Queue") { model.loadUserPlaylistIntoQueue(playlist.id) }
                            .disabled(!model.canLoadUserPlaylistIntoQueue(playlist.id))
                        Divider()
                        Button("Export Playlist as M3U…") { PlaylistTransferPanels.exportPlaylist(playlist.id, model: model) }
                            .disabled(!model.canExportUserPlaylist(playlist.id))
                        Button("Copy Playlist as M3U") { model.copyUserPlaylistAsM3U(playlist.id) }
                            .disabled(!model.canExportUserPlaylist(playlist.id))
                        Divider()
                        Button("Duplicate Playlist") { model.duplicateUserPlaylist(playlist.id) }
                        Menu("Merge into Playlist") {
                            ForEach(model.userPlaylistMergeTargets(for: playlist.id)) { target in
                                Button(target.name) { model.mergeUserPlaylist(playlist.id, into: target.id) }
                            }
                        }
                        .disabled(!model.canMergeUserPlaylistIntoAnyOther(playlist.id))
                        Divider()
                        Button("Rename Playlist") { nameEditor = .rename(playlistID: playlist.id) }
                        Button("Delete Playlist", role: .destructive) { playlistPendingDeletion = playlist.id }
                    }
                    .accessibilityIdentifier("userPlaylistSidebarRow")
            }
            Button {
                nameEditor = .create(trackID: nil)
            } label: {
                Label("New Playlist", systemImage: "plus")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("newUserPlaylistButton")
            Button {
                PlaylistTransferPanels.importPlaylist(model: model)
            } label: {
                Label("Import Playlist…", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("importUserPlaylistButton")
            if let status = model.playlistTransferStatusText {
                HStack(alignment: .firstTextBaseline) {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("playlistTransferStatus")
                    Spacer()
                    Button {
                        model.clearPlaylistTransferStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.plain)
                    .help("Dismiss playlist status")
                }
            }
        }
    }
}

enum PlaylistTransferPanels {
    static var playlistContentTypes: [UTType] {
        PlaylistM3U.fileExtensions.compactMap { UTType(filenameExtension: $0) }
    }

    @MainActor
    static func exportPlaylist(_ playlistID: UUID, model: PlayerViewModel) {
        guard model.canExportUserPlaylist(playlistID) else { return }
        let panel = NSSavePanel()
        let types = playlistContentTypes
        if !types.isEmpty {
            panel.allowedContentTypes = types
        }
        panel.nameFieldStringValue = model.suggestedM3UFileName(for: playlistID)
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.saveUserPlaylistAsM3U(playlistID, to: url)
    }

    @MainActor
    static func importPlaylist(model: PlayerViewModel) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Import"
        let types = playlistContentTypes
        if !types.isEmpty {
            panel.allowedContentTypes = types
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.importUserPlaylist(from: url)
    }
}

struct UserPlaylistNameForm: View {
    @ObservedObject var model: PlayerViewModel
    let target: UserPlaylistNameEditorTarget
    let onFinished: () -> Void
    @State private var nameText: String

    init(model: PlayerViewModel, target: UserPlaylistNameEditorTarget, onFinished: @escaping () -> Void) {
        self.model = model
        self.target = target
        self.onFinished = onFinished
        if case .rename(let playlistID) = target {
            _nameText = State(initialValue: model.userPlaylist(id: playlistID)?.name ?? "")
        } else if case .saveQueue = target {
            _nameText = State(initialValue: model.suggestedQueuePlaylistName)
        } else {
            _nameText = State(initialValue: "")
        }
    }

    private var editedPlaylistID: UUID? {
        if case .rename(let playlistID) = target { return playlistID }
        return nil
    }

    private var title: String {
        if case .saveQueue = target { return "Save Queue as Playlist" }
        return editedPlaylistID == nil ? "New Playlist" : "Rename Playlist"
    }

    private var canSave: Bool {
        model.canUseUserPlaylistName(nameText, excluding: editedPlaylistID)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
            TextField("Playlist name", text: $nameText)
                .textFieldStyle(.roundedBorder)
                .onSubmit(save)
                .accessibilityIdentifier("userPlaylistNameField")
            if UserPlaylist.normalizedName(nameText) != nil, !canSave {
                Text("A playlist with this name already exists")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onFinished)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
        }
        .padding(16)
        .frame(minWidth: 320)
    }

    private func save() {
        guard canSave else { return }
        switch target {
        case .create(let trackID):
            if let id = model.createUserPlaylist(named: nameText, adding: trackID) {
                model.selectUserPlaylist(id: id)
            }
        case .rename(let playlistID):
            model.renameUserPlaylist(id: playlistID, to: nameText)
        case .saveQueue:
            model.saveQueueAsPlaylist(named: nameText)
        }
        onFinished()
    }
}

struct AddToUserPlaylistMenu: View {
    @ObservedObject var model: PlayerViewModel
    let trackID: UUID
    @Binding var nameEditor: UserPlaylistNameEditorTarget?

    var body: some View {
        Menu("Add to Playlist") {
            ForEach(model.userPlaylists) { playlist in
                Button(playlist.name) { model.addTrack(trackID, toUserPlaylist: playlist.id) }
                    .disabled(model.userPlaylistContains(trackID: trackID, playlistID: playlist.id))
            }
            if !model.userPlaylists.isEmpty {
                Divider()
            }
            Button("New Playlist with This Track") { nameEditor = .create(trackID: trackID) }
        }
    }
}

struct UserPlaylistTrackMenuButtons: View {
    @ObservedObject var model: PlayerViewModel
    let trackID: UUID

    var body: some View {
        if let playlistID = model.selectedPlaylistID {
            Divider()
            Button("Move Up in Playlist") { model.moveTrack(trackID, inUserPlaylist: playlistID, direction: .up) }
                .disabled(!model.canMoveTrack(trackID, inUserPlaylist: playlistID, direction: .up))
            Button("Move Down in Playlist") { model.moveTrack(trackID, inUserPlaylist: playlistID, direction: .down) }
                .disabled(!model.canMoveTrack(trackID, inUserPlaylist: playlistID, direction: .down))
            Button("Remove from Playlist") { model.removeTrack(trackID, fromUserPlaylist: playlistID) }
        }
    }
}

struct UserPlaylistActionBar: View {
    @ObservedObject var model: PlayerViewModel
    let playlist: UserPlaylist
    @Binding var nameEditor: UserPlaylistNameEditorTarget?
    @Binding var playlistPendingDeletion: UUID?

    var body: some View {
        HStack {
            Text(playlistSummary)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Play Playlist") { model.playUserPlaylist(playlist.id) }
                .disabled(model.userPlaylistTracks(playlist).isEmpty)
                .accessibilityIdentifier("playUserPlaylistButton")
            Button("Add Playlist to Queue") { model.addUserPlaylistToQueue(playlist.id) }
                .disabled(model.userPlaylistTracks(playlist).isEmpty)
                .accessibilityIdentifier("addUserPlaylistToQueueButton")
            Button("Load into Queue") { model.loadUserPlaylistIntoQueue(playlist.id) }
                .disabled(!model.canLoadUserPlaylistIntoQueue(playlist.id))
                .help("Replaces the queue with this playlist and keeps the playing track")
                .accessibilityIdentifier("loadUserPlaylistIntoQueueButton")
            Menu("Export") {
                Button("Save as M3U…") { PlaylistTransferPanels.exportPlaylist(playlist.id, model: model) }
                Button("Copy as M3U") { model.copyUserPlaylistAsM3U(playlist.id) }
            }
            .disabled(!model.canExportUserPlaylist(playlist.id))
            .accessibilityIdentifier("exportUserPlaylistMenu")
            Button("Duplicate") { model.duplicateUserPlaylist(playlist.id) }
                .accessibilityIdentifier("duplicateUserPlaylistButton")
            Menu("Merge into") {
                ForEach(model.userPlaylistMergeTargets(for: playlist.id)) { target in
                    Button(target.name) { model.mergeUserPlaylist(playlist.id, into: target.id) }
                }
            }
            .disabled(!model.canMergeUserPlaylistIntoAnyOther(playlist.id))
            .accessibilityIdentifier("mergeUserPlaylistMenu")
            Button("Rename") { nameEditor = .rename(playlistID: playlist.id) }
                .accessibilityIdentifier("renameUserPlaylistButton")
            Button("Delete Playlist", role: .destructive) { playlistPendingDeletion = playlist.id }
                .accessibilityIdentifier("deleteUserPlaylistButton")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var playlistSummary: String {
        let tracks = model.userPlaylistTracks(playlist)
        let total = tracks.reduce(0) { $0 + $1.duration }
        let countText = tracks.count == 1 ? "1 track" : "\(tracks.count) tracks"
        let summary = "\(playlist.name): \(countText), \(TimeFormatting.clock(total))"
        guard let status = model.playlistTransferStatusText else { return summary }
        return "\(summary). \(status)"
    }
}
