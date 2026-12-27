import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

private struct PendingChapterLibraryKey: Equatable {
    let tracks: [AudioTrack]
    let chapters: [Chapter]
    let revision: Int
    let pending: [PendingChapterPlaylistImport]
}

struct PendingChapterPlaylistBanner: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var playlists: ChapterPlaylistModel
    @State private var showing = false
    @State private var ready = 0

    private var key: PendingChapterLibraryKey {
        PendingChapterLibraryKey(
            tracks: player.batchTranscriptChapterTracks,
            chapters: player.allKnownChapters,
            revision: playlists.catalogRevision,
            pending: playlists.pendingChapterImports
        )
    }

    var body: some View {
        let count = playlists.pendingChapterImports.reduce(0) { $0 + $1.pendingChapters.count }
        Group {
            if count > 0 {
              VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: ready > 0 ? "checkmark.circle.fill" : "clock")
                        .foregroundStyle(ready > 0 ? Color.green : Color.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(count) shared \(count == 1 ? "chapter is" : "chapters are") waiting to be imported")
                            .font(.callout.weight(.medium))
                        Text(ready > 0
                             ? "\(ready) \(ready == 1 ? "chapter is" : "chapters are") now available in your library"
                             : "Add the missing episodes to your library to continue")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(ready > 0 ? "Review and Continue…" : "View Pending…") {
                        showing = true
                    }
                    .disabled(playlists.loadFailed)
                    .accessibilityIdentifier("openPendingChapterImports")
                }
                .padding(10)
                PendingChapterAlertSettings(alerts: playlists.pendingAlerts)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
              }
                .background(Color.secondary.opacity(0.08))
                .cornerRadius(8)
            }
        }
        .onAppear { updateReady() }
        .onChange(of: key) { _ in updateReady() }
        .sheet(isPresented: $showing) {
            PendingChapterPlaylistImportsView(player: player, playlists: playlists)
        }
    }

    private func updateReady() {
        ready = playlists.readyPendingChapterCount(player: player)
    }
}

struct PendingChapterPlaylistImportsView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var playlists: ChapterPlaylistModel
    @Environment(\.dismiss) private var dismiss
    @State private var selectedID: UUID?

    init(player: PlayerViewModel, playlists: ChapterPlaylistModel, initialSelection: UUID? = nil) {
        _player = ObservedObject(wrappedValue: player)
        _playlists = ObservedObject(wrappedValue: playlists)
        _selectedID = State(initialValue: initialSelection)
    }

    private var selected: PendingChapterPlaylistImport? {
        if let selectedID, let pending = playlists.pendingChapterImports.first(where: { $0.id == selectedID }) {
            return pending
        }
        return playlists.pendingChapterImports.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Pending Shared Chapters")
                    .font(.title2.bold())
                Spacer()
                Button("Undo") { playlists.undo() }
                    .disabled(!playlists.canUndo)
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            if let selected {
                if playlists.pendingChapterImports.count > 1 {
                    Picker("Shared playlist", selection: Binding(
                        get: { selected.id },
                        set: { selectedID = $0 }
                    )) {
                        ForEach(playlists.pendingChapterImports) { pending in
                            Text("\(pending.shared.name) (\(pending.pendingChapters.count) waiting)")
                                .tag(pending.id)
                        }
                    }
                }
                PendingChapterPlaylistDetail(
                    player: player,
                    playlists: playlists,
                    model: PendingChapterPlaylistImportModel(
                        pendingID: selected.id, player: player, playlists: playlists
                    )
                )
                .id(selected.id)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.circle")
                        .font(.largeTitle)
                        .foregroundStyle(.green)
                    Text("No shared chapters are waiting")
                        .font(.headline)
                    if let status = playlists.statusText {
                        Text(status).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(18)
        .frame(minWidth: 720, idealWidth: 800, minHeight: 540, idealHeight: 640)
    }
}

private struct PendingChapterPlaylistDetail: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var playlists: ChapterPlaylistModel
    @StateObject private var model: PendingChapterPlaylistImportModel
    @State private var confirmDiscard = false

    init(
        player: PlayerViewModel,
        playlists: ChapterPlaylistModel,
        model: @autoclosure @escaping () -> PendingChapterPlaylistImportModel
    ) {
        self.player = player
        self.playlists = playlists
        _model = StateObject(wrappedValue: model())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let pending = playlists.pendingChapterImports.first(where: { $0.id == model.pendingID }) {
                destination(pending)
                if !pending.shared.message.isEmpty {
                    Text(pending.shared.message)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .lineLimit(3)
                }
                HStack {
                    Button("Add Audio Files…") { openAudio() }
                        .disabled(model.isImportingAudio)
                        .accessibilityIdentifier("addAudioForPendingChapters")
                    Button("Copy Missing Episode List") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(pending.missingEpisodeList, forType: .string)
                    }
                    Spacer()
                    if model.isImportingAudio || playlists.isLoadingChapters {
                        ProgressView().controlSize(.small)
                    }
                    Button("Check Library Again") { model.refreshLibrary() }
                }
                Text("You can also drop audio files or folders here to add them to your library.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(pending.pendingEpisodes) { episode in
                            PendingEpisodeSection(model: model, pending: pending, episode: episode)
                            Divider()
                        }
                    }
                    .padding(.trailing, 6)
                }
                options
                messages
                footer(pending)
            } else {
                VStack {
                    Text(model.statusText ?? playlists.statusText ?? "This import is no longer pending")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onChange(of: PendingChapterLibraryKey(
            tracks: player.batchTranscriptChapterTracks,
            chapters: player.allKnownChapters,
            revision: playlists.catalogRevision,
            pending: playlists.pendingChapterImports
        )) { _ in
            model.refreshLibrary()
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            guard !model.isImportingAudio else { return false }
            Task { @MainActor in
                let urls = await LibraryDropReader.fileURLs(from: providers)
                await model.addAudio(from: urls)
            }
            return true
        }
        .confirmationDialog("Discard all remaining chapters from this import?", isPresented: $confirmDiscard) {
            Button("Discard Remaining Chapters", role: .destructive) {
                model.discard()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Chapters already added to your playlist will remain. You can undo this change.")
        }
    }

    private func destination(_ pending: PendingChapterPlaylistImport) -> some View {
        HStack {
            if let playlist = playlists.saved.playlists.first(where: { $0.id == pending.playlistID }) {
                Label("Add to \(playlist.name)", systemImage: "list.star")
                    .font(.headline)
            } else {
                Label("\(pending.originalPlaylistName) was deleted. Choose another destination", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            Spacer()
            Menu("Change Destination") {
                Button("New Playlist") {
                    model.move(to: .newPlaylist)
                }
                if !playlists.saved.playlists.isEmpty {
                    Divider()
                    ForEach(playlists.saved.playlists) { playlist in
                        Button(playlist.name) {
                            model.move(to: .existingPlaylist(playlist.id))
                        }
                        .disabled(playlist.id == pending.playlistID)
                    }
                }
            }
            .fixedSize()
        }
    }

    private var options: some View {
        HStack(spacing: 18) {
            Picker("Placement", selection: $model.placement) {
                Text("Original shared order").tag(PendingChapterPlacement.originalOrder)
                Text("End of playlist").tag(PendingChapterPlacement.end)
            }
            .frame(maxWidth: 320)
            Toggle("Skip duplicates", isOn: $model.skipDuplicates)
            Spacer()
        }
    }

    @ViewBuilder
    private var messages: some View {
        if let error = model.errorText {
            Text(error).foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let status = model.statusText {
            Text(status).foregroundStyle(.secondary)
        }
    }

    private func footer(_ pending: PendingChapterPlaylistImport) -> some View {
        HStack {
            Button("Discard Remaining…", role: .destructive) {
                confirmDiscard = true
            }
            Spacer()
            let ready = model.plan?.entries.count ?? 0
            Text("\(ready) of \(pending.pendingChapters.count) ready")
                .foregroundStyle(.secondary)
            Button("Add Ready Chapters") {
                _ = model.save()
            }
            .disabled(!model.canImport)
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("confirmPendingChapterImport")
            Button("Add and Play") {
                _ = model.save(play: true)
            }
            .disabled(!model.canImport)
        }
    }

    private func openAudio() {
        let panel = NSOpenPanel()
        panel.title = "Add Missing Episodes"
        panel.prompt = "Add to Library"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = AudioImportPanel.supportedContentTypes + [.folder]
        if panel.runModal() == .OK {
            let urls = panel.urls
            Task { @MainActor in
                await model.addAudio(from: urls)
            }
        }
    }
}

private struct PendingEpisodeSection: View {
    @ObservedObject var model: PendingChapterPlaylistImportModel
    let pending: PendingChapterPlaylistImport
    let episode: SharedChapterEpisode
    @State private var choosing = false

    private var match: SharedEpisodeMatch? {
        model.matches[episode.id]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(episode.title).font(.headline)
                    if !episode.artist.isEmpty {
                        Text(episode.artist).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button(match?.trackID == nil ? "Choose Episode…" : "Change Episode…") {
                    choosing = true
                }
                .popover(isPresented: $choosing) {
                    PendingEpisodePicker(model: model, episode: episode, close: { choosing = false })
                }
                Menu {
                    Button("Match Automatically") {
                        model.useAutomaticMatch(for: episode.id)
                    }
                    Button("Keep This Episode for Later") {
                        model.chooseEpisode(nil, for: episode.id)
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .frame(width: 40)
            }
            if let local = model.localEpisode(for: episode.id) {
                Label("\(local.displayTitle) — \(match?.reason ?? "")", systemImage: "checkmark.circle")
                    .foregroundStyle(.green)
                if let warning = SharedChapterPlaylistMatcher.durationWarning(episode, local: local) {
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                HStack {
                    Text("Time adjustment (seconds)").font(.caption)
                    TextField("0", text: Binding(
                        get: { model.offsetTexts[episode.id] ?? "" },
                        set: { model.setOffsetText($0, for: episode.id) }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 80)
                    if ChapterPlaylistImportModel.parseOffset(model.offsetTexts[episode.id] ?? "") == nil {
                        Text("Enter a number of seconds")
                            .font(.caption).foregroundStyle(.red)
                    }
                }
            } else {
                Label(match?.reason ?? "Waiting for this episode", systemImage: "clock")
                    .foregroundStyle(.orange)
            }
            ForEach(pending.shared.chapters.filter {
                $0.episode == episode.id && pending.pendingChapters.contains($0.id)
            }) { chapter in
                chapterRow(chapter)
            }
        }
    }

    private func chapterRow(_ chapter: SharedChapter) -> some View {
        let resolution = model.plan?.resolutions.first { $0.id == chapter.id }
        let choice = model.choices[chapter.id] ?? SharedChapterChoice()
        return HStack(alignment: .top, spacing: 8) {
            Toggle(isOn: Binding(
                get: { !choice.skipped },
                set: { model.setKeptForLater(!$0, chapter: chapter.id) }
            )) {
                Text("\(chapter.id + 1). \(chapter.title)")
            }
            .toggleStyle(.checkbox)
            .disabled(match?.kind == .skipped)
            .frame(minWidth: 180, alignment: .leading)

            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                if let entry = resolution?.entry {
                    Text("\(SharedChapterPlaylist.timestamp(entry.startTime)) to \(SharedChapterPlaylist.timestamp(entry.endTime))")
                        .monospacedDigit()
                } else {
                    Text("Shared: \(SharedChapterPlaylist.timestamp(chapter.startTime)) to \(SharedChapterPlaylist.timestamp(chapter.endTime))")
                        .foregroundStyle(.secondary)
                }
                if let resolution {
                    Text(resolution.skipped ? "Keep for later" : resolution.message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
            }
            if let local = model.localEpisode(for: chapter.episode) {
                Menu {
                    Button("Align with Matching Chapter") {
                        model.setTiming(.alignWithChapter, chapter: chapter.id)
                    }
                    Button("Use Shared Time Range") {
                        model.setTiming(.originalTime, chapter: chapter.id)
                    }
                    if !local.chapters.isEmpty {
                        Divider()
                        ForEach(local.chapters.filter { $0.isPlayable }) { candidate in
                            Button("\(candidate.chapter.title) (\(SharedChapterPlaylist.timestamp(candidate.chapter.startTime)))") {
                                model.setTiming(.chosenChapter(candidate.chapter.id), chapter: chapter.id)
                            }
                        }
                    }
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                .frame(width: 40)
                .help("Choose how to locate this chapter")
                .disabled(choice.skipped)
            }
            Button {
                model.discard(chapter.id)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help("Remove this chapter from pending imports")
            .accessibilityLabel("Discard \(chapter.title)")
        }
        .padding(.leading, 8)
    }
}

private struct PendingEpisodePicker: View {
    @ObservedObject var model: PendingChapterPlaylistImportModel
    let episode: SharedChapterEpisode
    let close: () -> Void
    @State private var query = ""

    private var ordered: [ChapterPlaylistLocalEpisode] {
        let suggestions = model.matches[episode.id]?.suggestions ?? []
        var result = suggestions.compactMap { id in model.library.first { $0.id == id } }
        let suggested = Set(result.map { $0.id })
        result.append(contentsOf: model.library.filter { !suggested.contains($0.id) })
        return result.filter { $0.matches(query) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Choose Your Episode").font(.headline)
            TextField("Search episodes, artists, or files", text: $query)
                .textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if ordered.isEmpty {
                        Text("No episodes match").foregroundStyle(.secondary)
                    }
                    ForEach(ordered) { local in
                        Button {
                            model.chooseEpisode(local.id, for: episode.id)
                            close()
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(local.displayTitle)
                                Text(local.track.url.lastPathComponent)
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(5)
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 420, height: 360)
    }
}
