import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

public struct PodcastMusicDiscoveriesView: View {
    @ObservedObject private var model: PlayerViewModel
    @ObservedObject private var music: PodcastMusicDiscoveriesModel
    private let onClose: () -> Void
    @State private var captureNotes = ""
    @State private var referenceTrack: UUID?
    @State private var referenceTime = "0:00"
    @State private var mergeTarget: UUID?
    @State private var exportFormat: PodcastMusicExportFormat = .markdown
    @State private var confirmsDelete = false
    @State private var confirmsRecovery = false
    @State private var pendingRestore: URL?
    @State private var confirmsRestore = false

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.music = model.podcastMusicDiscoveries
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading) {
                    Text("Music Discovered in Podcasts").font(.title2.bold())
                    Text("\(music.unidentifiedCount) unidentified songs").font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                Button("Undo") { _ = music.undo() }
                    .disabled(music.undoStack.isEmpty || music.loadFailed)
                Button("Done", action: onClose)
                    .keyboardShortcut(.cancelAction)
                    .disabled(music.draft != nil)
            }
            if let error = music.errorText {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundColor(.red)
                    Spacer()
                    if music.loadFailed {
                        Button("Retry") { music.reload() }
                        Button("Recover") { confirmsRecovery = true }
                    } else {
                        Button("Dismiss") { music.dismissError() }
                    }
                }
            }
            HStack {
                TextField("Describe the music you hear now", text: $captureNotes)
                    .textFieldStyle(.roundedBorder)
                Button("Capture Current Moment") {
                    if music.captureCurrent(notes: captureNotes) { captureNotes = "" }
                }
                .disabled(model.currentTrack == nil)
                Button("New Discovery") {
                    _ = music.beginNew(trackID: referenceTrack, timeText: referenceTime)
                }
                .disabled(referenceTrack == nil)
            }
            .disabled(music.draft != nil || music.loadFailed)
            filters
            Divider()
            HSplitView {
                discoveryList.frame(minWidth: 230, idealWidth: 280)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if let draft = music.draft {
                            editor(draft)
                        } else if let item = music.selected {
                            detail(item)
                        } else {
                            Text("Capture music you hear in a podcast, then identify it and organize it into collections")
                                .foregroundColor(.secondary)
                                .padding()
                            referencePicker
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                }
                .frame(minWidth: 400)
            }
            Divider()
            HStack {
                Text("\(music.visible.count) of \(music.saved.discoveries.count) discoveries")
                    .foregroundColor(.secondary)
                if let status = music.statusText {
                    Text(status).foregroundColor(.secondary).lineLimit(1)
                }
                Spacer()
                Button("Restore Backup…") { chooseRestore() }
                    .disabled(music.draft != nil || music.loadFailed)
                Picker("Export", selection: $exportFormat) {
                    ForEach(PodcastMusicExportFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
                .frame(width: 240)
                Button("Export…") { exportMusic() }
                    .disabled(music.loadFailed)
            }
        }
        .padding(16)
        .frame(minWidth: 800, idealWidth: 960, minHeight: 560, idealHeight: 680)
        .onAppear {
            music.open(player: model)
            if referenceTrack == nil {
                referenceTrack = model.currentTrack?.id ?? model.portableToolTracks.first?.id
            }
        }
        .interactiveDismissDisabled(music.draft != nil)
        .confirmationDialog("Delete this music discovery?", isPresented: $confirmsDelete) {
            Button("Delete", role: .destructive) {
                if let id = music.selectedID { _ = music.delete(id) }
            }
        }
        .confirmationDialog("Recover saved music discoveries?", isPresented: $confirmsRecovery) {
            Button("Preserve Unreadable Data and Recover", role: .destructive) { _ = music.recover() }
        } message: {
            Text("Unreadable data will be copied to a backup before starting an empty list")
        }
        .confirmationDialog("Replace music discoveries with this backup?", isPresented: $confirmsRestore) {
            Button("Replace Music Discoveries", role: .destructive) {
                if let url = pendingRestore { _ = music.restoreBackup(from: url) }
                pendingRestore = nil
            }
            Button("Cancel", role: .cancel) { pendingRestore = nil }
        }
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Search songs, artists, notes or episodes", text: $music.filter.query)
                    .textFieldStyle(.roundedBorder)
                Button("Clear Filters") { music.filter = PodcastMusicFilter() }
            }
            HStack {
                Picker("Status", selection: $music.filter.status) {
                    Text("All").tag(PodcastMusicStatus?.none)
                    ForEach(PodcastMusicStatus.allCases) { status in
                        Text(status.title).tag(Optional(status))
                    }
                }
                Picker("Genre", selection: $music.filter.genre) {
                    Text("All Genres").tag(String?.none)
                    ForEach(music.saved.genres, id: \.self) { genre in
                        Text(genre).tag(Optional(genre))
                    }
                }
                Picker("Collection", selection: $music.filter.collection) {
                    Text("All Collections").tag(String?.none)
                    ForEach(music.saved.collections, id: \.self) { collection in
                        Text(collection).tag(Optional(collection))
                    }
                }
                Picker("Sort", selection: $music.filter.sort) {
                    ForEach(PodcastMusicSort.allCases) { sort in
                        Text(sort.title).tag(sort)
                    }
                }
            }
            HStack {
                Toggle("Favorites", isOn: $music.filter.favoritesOnly)
                Toggle("Current Episode", isOn: Binding(
                    get: { music.filter.currentEpisode != nil },
                    set: { music.filter.currentEpisode = $0 ? model.currentTrack?.id : nil }
                ))
                .disabled(model.currentTrack == nil && music.filter.currentEpisode == nil)
            }
            .toggleStyle(.checkbox)
        }
    }

    private var discoveryList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                if music.visible.isEmpty {
                    Text(music.saved.discoveries.isEmpty ? "No music discovered yet" : "No music matches these filters")
                        .foregroundColor(.secondary).padding(8)
                }
                ForEach(music.visible) { item in
                    Button {
                        music.select(item.id)
                        mergeTarget = nil
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(item.displayTitle).font(.headline)
                                Spacer()
                                if item.favorite {
                                    Image(systemName: "star.fill").foregroundColor(.yellow)
                                }
                            }
                            if !item.artist.isEmpty {
                                Text(item.artist).font(.subheadline)
                            }
                            Text("\(item.status.title), \(item.occurrences.count) references")
                                .font(.caption).foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(music.selectedID == item.id ? Color.accentColor.opacity(0.15) : Color.clear)
                        .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                    .disabled(music.draft != nil)
                }
            }
        }
    }

    private func field<Value>(_ path: WritableKeyPath<PodcastMusicDiscovery, Value>, _ fallback: Value) -> Binding<Value> {
        Binding(
            get: { music.draft?[keyPath: path] ?? fallback },
            set: { music.draft?[keyPath: path] = $0 }
        )
    }

    private func editor(_ draft: PodcastMusicDiscovery) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Song title", text: field(\.title, ""))
            TextField("Artist", text: field(\.artist, ""))
            HStack {
                TextField("Genre", text: field(\.genre, ""))
                TextField("Collection", text: field(\.collection, ""))
            }
            Picker("Status", selection: field(\.status, PodcastMusicStatus.unidentified)) {
                ForEach(PodcastMusicStatus.allCases) { status in
                    Text(status.title).tag(status)
                }
            }
            Toggle("Favorite", isOn: field(\.favorite, false))
            Text("Notes").font(.headline)
            TextEditor(text: field(\.notes, ""))
                .frame(minHeight: 90)
                .border(Color.secondary.opacity(0.3))
            Picker("Local music", selection: Binding<UUID?>(
                get: { music.draft?.localTrackID },
                set: { music.draft?.localTrackID = $0 }
            )) {
                Text("Not Linked").tag(UUID?.none)
                if let id = draft.localTrackID, !music.tracks.contains(where: { $0.id == id && $0.kind == .music }) {
                    Text(music.tracks.first(where: { $0.id == id })?.title ?? "Unavailable track").tag(Optional(id))
                }
                ForEach(music.tracks.filter { $0.kind == .music }) { track in
                    Text(track.title + " — " + track.displayArtist).tag(Optional(track.id))
                }
            }
            let matches = PodcastMusicState.localMatches(for: draft, tracks: music.tracks)
            if !matches.isEmpty {
                HStack {
                    Text("Matching local music").foregroundColor(.secondary)
                    ForEach(matches.prefix(3)) { track in
                        Button(track.title) { music.draft?.localTrackID = track.id }
                    }
                }
            }
            references(draft)
            referencePicker
            referenceButtons(draft.id)
            HStack {
                Spacer()
                Button("Cancel") { music.draft = nil }
                Button("Save") { _ = music.saveDraft() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(music.loadFailed)
            }
        }
        .textFieldStyle(.roundedBorder)
    }

    private func detail(_ item: PodcastMusicDiscovery) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(item.displayTitle).font(.title.bold()).textSelection(.enabled)
                Spacer()
                Button {
                    _ = music.toggleFavorite(item.id)
                } label: {
                    Image(systemName: item.favorite ? "star.fill" : "star")
                }
                .help(item.favorite ? "Remove from favorites" : "Add to favorites")
            }
            if !item.artist.isEmpty {
                Text(item.artist).font(.title3)
            }
            Text(item.status.title).foregroundColor(.secondary)
            if !item.genre.isEmpty { Text("Genre: " + item.genre) }
            if !item.collection.isEmpty { Text("Collection: " + item.collection) }
            if !item.notes.isEmpty {
                Text(item.notes).textSelection(.enabled)
            }
            HStack {
                Button("Edit") { music.beginEditing(item.id) }
                Button("Play Local Music") { _ = music.playLocal(item) }
                    .disabled(!music.isAvailable(item.localTrackID))
                if item.status == .dismissed {
                    Button("Restore") {
                        _ = music.setStatus(item.title.isEmpty ? .unidentified : .identified, for: item.id)
                    }
                } else {
                    Button("Dismiss Discovery") { _ = music.setStatus(.dismissed, for: item.id) }
                }
                Button("Delete", role: .destructive) { confirmsDelete = true }
            }
            let matches = PodcastMusicState.localMatches(for: item, tracks: music.tracks)
            if item.localTrackID == nil && !matches.isEmpty {
                ForEach(matches) { track in
                    Button("Link Local Track: " + track.title) {
                        _ = music.linkLocalTrack(track.id, to: item.id)
                    }
                }
            } else if item.localTrackID != nil {
                HStack {
                    Text(music.tracks.first(where: { $0.id == item.localTrackID }).map { "Linked to " + $0.title } ?? "Linked local music is unavailable")
                        .foregroundColor(.secondary)
                    Button("Unlink") { _ = music.linkLocalTrack(nil, to: item.id) }
                }
            }
            Divider()
            references(item)
            referencePicker
            referenceButtons(item.id)
            if music.saved.discoveries.count > 1 {
                Divider()
                HStack {
                    Picker("Merge this discovery into", selection: $mergeTarget) {
                        Text("Choose a discovery").tag(UUID?.none)
                        ForEach(music.saved.discoveries.filter { $0.id != item.id }) { other in
                            Text(other.displayTitle + (other.artist.isEmpty ? "" : " — " + other.artist))
                                .tag(Optional(other.id))
                        }
                    }
                    Button("Merge") {
                        if let target = mergeTarget, music.merge(item.id, into: target) {
                            mergeTarget = nil
                        }
                    }
                    .disabled(mergeTarget == nil)
                }
            }
        }
    }

    private func references(_ item: PodcastMusicDiscovery) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Heard In").font(.headline)
            ForEach(item.occurrences) { source in
                HStack {
                    VStack(alignment: .leading) {
                        Text(source.episodeTitle)
                        Text(source.show + ", " + PodcastGlossaryText.timestamp(source.timestamp))
                            .font(.caption).foregroundColor(.secondary)
                        if !music.isAvailable(source.trackID) {
                            Text("Episode unavailable").font(.caption).foregroundColor(.orange)
                        }
                    }
                    Spacer()
                    Button {
                        _ = music.play(source)
                    } label: {
                        Image(systemName: "play.circle")
                    }
                    .help("Play this moment")
                    .disabled(!music.isAvailable(source.trackID))
                    Button {
                        _ = music.removeReference(source.id, from: item.id)
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .help("Remove reference")
                    .disabled(item.occurrences.count <= 1)
                }
            }
        }
    }

    private var referencePicker: some View {
        Picker("Episode", selection: $referenceTrack) {
            Text("Choose an episode").tag(UUID?.none)
            ForEach(music.tracks) { track in
                Text(track.title).tag(Optional(track.id))
            }
        }
    }

    private func referenceButtons(_ id: UUID) -> some View {
        HStack {
            TextField("Time", text: $referenceTime)
                .textFieldStyle(.roundedBorder)
                .frame(width: 100)
            Button("Add Reference") {
                _ = music.addReference(to: id, trackID: referenceTrack, timeText: referenceTime)
            }
            .disabled(referenceTrack == nil)
            Button("Add Current Moment") {
                _ = music.addReference(to: id, trackID: model.currentTrack?.id, timeText: nil)
            }
            .disabled(model.currentTrack == nil)
        }
    }

    private func exportMusic() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Podcast Music Discoveries." + exportFormat.fileExtension
        if let type = UTType(filenameExtension: exportFormat.fileExtension) {
            panel.allowedContentTypes = [type]
        }
        if panel.runModal() == .OK, let url = panel.url {
            _ = music.export(to: url, format: exportFormat)
        }
    }

    private func chooseRestore() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            pendingRestore = url
            confirmsRestore = true
        }
    }
}
