import SwiftUI
import AudioPlayerCore

struct ReviewClipArchiveView: View {
    @ObservedObject var replay: ReviewReplayModel
    @StateObject private var model: ReviewClipArchiveModel
    @State private var confirmDelete = false
    @State private var editing: ReviewArchivedClip?
    let onClose: () -> Void

    init(replay: ReviewReplayModel, library: ReviewNotesLibraryModel, onClose: @escaping () -> Void) {
        self.replay = replay
        self.onClose = onClose
        _model = StateObject(wrappedValue: ReviewClipArchiveModel(replay: replay, library: library))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Label("Clip Archive", systemImage: "archivebox").font(.title3.bold())
                    Text("Move clips out of active playlists and restore them later with their notes and recall history.")
                        .font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                Button("Undo") { model.undo() }
                    .disabled(!model.canModify || replay.undoStack.isEmpty)
                Button("Redo") { model.redo() }
                    .disabled(!model.canModify || replay.redoStack.isEmpty)
                Button("Done") { onClose() }
            }
            if let error = model.errorText {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundColor(.red)
                    Spacer()
                    Button("Dismiss") { model.dismissError() }
                }
            }
            if let status = model.statusText {
                Text(status).font(.caption).foregroundColor(.secondary)
            }
            HSplitView {
                activePanel.frame(minWidth: 300, idealWidth: 340)
                archivePanel.frame(minWidth: 440)
            }
            Divider()
            HStack {
                TextField("Default archive folder", text: $model.defaultFolder)
                    .textFieldStyle(.roundedBorder).frame(maxWidth: 240)
                Toggle("Reset playback progress when restoring", isOn: $model.resetProgress)
                Spacer()
                Button("Save Preferences") { _ = model.savePreferences() }
                    .disabled(!model.canModify)
            }
        }
        .padding()
        .frame(minWidth: 860, minHeight: 600)
        .alert("Delete Archived Clips?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { _ = model.deleteSelected() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The selected clips will be removed from the archive. You can use Undo to recover them.")
        }
        .sheet(item: $editing) { item in
            ReviewArchivedClipEditor(item: item, model: model) {
                editing = nil
            }
        }
    }

    private var activePanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Active Clips").font(.headline)
            TextField("Search active clips", text: $model.activeSearch).textFieldStyle(.roundedBorder)
            HStack {
                Button("Select Completed") { model.selectCompleted() }
                Button("Clear Selection") { model.activeSelection.removeAll() }
                    .disabled(model.activeSelection.isEmpty)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if model.activeEntries.isEmpty {
                        Text("No active clips found").foregroundColor(.secondary)
                    }
                    ForEach(model.activeEntries) { entry in
                        Toggle(isOn: Binding(
                            get: { model.activeSelection.contains(entry.id) },
                            set: { _ in model.toggleActive(entry.id) }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.clip.title).lineLimit(2)
                                Text(entry.playlistTitle + " / " + entry.clip.status.rawValue)
                                    .font(.caption).foregroundColor(.secondary)
                            }
                        }
                        .toggleStyle(.checkbox)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            Divider()
            TextField("Archive folder (optional)", text: $model.folder).textFieldStyle(.roundedBorder)
            TextField("Archive note (optional)", text: $model.reason).textFieldStyle(.roundedBorder)
            HStack {
                Button("Archive Selected (\(model.activeSelection.count))") { _ = model.archiveSelected() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canModify || model.activeSelection.isEmpty)
                Button("Move Archived Here") { _ = model.moveSelectedToFolder() }
                    .help("Move selected archived clips to the archive folder above")
                    .disabled(!model.canModify || model.archiveSelection.isEmpty)
            }
        }
        .padding(.trailing, 8)
    }

    private var folderBinding: Binding<String> {
        Binding(
            get: {
                guard let filter = model.folderFilter else { return "all" }
                return filter.isEmpty ? "none" : "folder:" + filter
            },
            set: { value in
                if value == "all" {
                    model.folderFilter = nil
                } else if value == "none" {
                    model.folderFilter = ""
                } else if value.hasPrefix("folder:") {
                    model.folderFilter = String(value.dropFirst(7))
                }
            }
        )
    }

    private var archivePanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Archived Clips (\(model.archive.clips.count))").font(.headline)
                Spacer()
                Picker("Folder", selection: folderBinding) {
                    Text("All Folders").tag("all")
                    Text("No Folder").tag("none")
                    ForEach(model.archive.folders, id: \.self) { folder in
                        Text(folder).tag("folder:" + folder)
                    }
                }
                .frame(maxWidth: 240)
            }
            if let filter = model.folderFilter, !filter.isEmpty {
                HStack {
                    TextField("New folder name", text: $model.renameFolderText).textFieldStyle(.roundedBorder)
                    Button("Rename Folder") { _ = model.renameFolder() }
                        .disabled(!model.canModify)
                }
            }
            TextField("Search archived clips, notes, or episodes", text: $model.archiveSearch)
                .textFieldStyle(.roundedBorder)
            HStack {
                Button("Select Visible") { model.archiveSelection = Set(model.archivedClips.map(\.id)) }
                    .disabled(model.archivedClips.isEmpty)
                Button("Clear Selection") { model.archiveSelection.removeAll() }
                    .disabled(model.archiveSelection.isEmpty)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if model.archivedClips.isEmpty {
                        Text("No archived clips found").foregroundColor(.secondary)
                    }
                    ForEach(model.archivedClips) { item in
                        HStack(alignment: .top) {
                            Toggle(isOn: Binding(
                                get: { model.archiveSelection.contains(item.id) },
                                set: { _ in model.toggleArchived(item.id) }
                            )) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.clip.title).font(.subheadline.bold())
                                    Text(item.clip.source.episodeTitle + " / " + ReviewReplayTime.format(item.clip.start) + " to " + ReviewReplayTime.format(item.clip.end))
                                        .font(.caption).foregroundColor(.secondary)
                                    Text("From " + item.originalPlaylistTitle + (item.folder.isEmpty ? "" : " / Folder: " + item.folder))
                                        .font(.caption).foregroundColor(.secondary)
                                    if !item.reason.isEmpty {
                                        Text(item.reason).font(.caption).lineLimit(3)
                                    }
                                    Text(item.archivedAt, style: .date).font(.caption2).foregroundColor(.secondary)
                                }
                            }
                            .toggleStyle(.checkbox)
                            Spacer()
                            Button("Edit") { editing = item }
                                .disabled(!model.canModify)
                        }
                        .padding(6)
                        .background(Color.secondary.opacity(0.05))
                        .cornerRadius(5)
                    }
                }
            }
            Divider()
            Picker("Restore To", selection: $model.destinationMode) {
                ForEach(ReviewArchiveDestinationMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            if model.destinationMode == .existing {
                Picker("Playlist", selection: $model.destinationPlaylistID) {
                    Text("Choose a Playlist").tag(UUID?.none)
                    ForEach(replay.saved.playlists) { playlist in
                        Text(playlist.title).tag(Optional(playlist.id))
                    }
                }
            } else if model.destinationMode == .new {
                TextField("New playlist name", text: $model.newPlaylistTitle).textFieldStyle(.roundedBorder)
            } else {
                Text("Deleted original playlists will be recreated. Duplicate clips remain in the archive.")
                    .font(.caption).foregroundColor(.secondary)
            }
            HStack {
                Button("Restore Selected (\(model.archiveSelection.count))") { _ = model.restoreSelected() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canModify || model.archiveSelection.isEmpty)
                Spacer()
                Button("Delete Selected", role: .destructive) { confirmDelete = true }
                    .disabled(!model.canModify || model.archiveSelection.isEmpty)
            }
        }
        .padding(.leading, 8)
    }
}

private struct ReviewArchivedClipEditor: View {
    let item: ReviewArchivedClip
    @ObservedObject var model: ReviewClipArchiveModel
    let onClose: () -> Void
    @State private var folder: String
    @State private var reason: String

    init(item: ReviewArchivedClip, model: ReviewClipArchiveModel, onClose: @escaping () -> Void) {
        self.item = item
        self.model = model
        self.onClose = onClose
        _folder = State(initialValue: item.folder)
        _reason = State(initialValue: item.reason)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(item.clip.title).font(.headline)
            TextField("Archive folder", text: $folder).textFieldStyle(.roundedBorder)
            Text("Archive Note").font(.subheadline)
            TextEditor(text: $reason).frame(minHeight: 120).border(Color.secondary.opacity(0.2))
            if let error = model.errorText {
                Text(error).foregroundColor(.red).font(.caption)
            }
            HStack {
                Spacer()
                Button("Cancel") { onClose() }
                Button("Save") {
                    if model.update(item.id, folder: folder, reason: reason) { onClose() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canModify)
            }
        }
        .padding()
        .frame(width: 460)
    }
}
