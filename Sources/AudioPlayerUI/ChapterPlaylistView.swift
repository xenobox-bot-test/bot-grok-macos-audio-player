import SwiftUI
import AudioPlayerCore

struct ChapterPlaylistButton: View {
    @ObservedObject var player: PlayerViewModel
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            Label("Chapter Playlists", systemImage: "list.star")
        }
        .buttonStyle(.borderless)
        .help("Build and play a sequence of chapters from different episodes")
        .accessibilityIdentifier("chapterPlaylistsButton")
        .sheet(isPresented: $isPresented) {
            ChapterPlaylistView(player: player, playlists: player.chapterPlaylists)
        }
    }
}

struct ChapterPlaylistAddMenu: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var playlists: ChapterPlaylistModel
    let chapter: Chapter

    var body: some View {
        Menu("Add to Chapter Playlist") {
            ForEach(playlists.saved.playlists) { playlist in
                Button(playlist.name) {
                    _ = playlists.addChapter(chapter, player: player, to: playlist.id)
                }
                .disabled(playlist.entries.contains {
                    $0.trackID == chapter.trackID && $0.chapterID == chapter.id
                })
            }
            if playlists.saved.playlists.isEmpty {
                Button("New Chapter Playlist") {
                    _ = playlists.addChapter(chapter, player: player)
                }
            }
        }
    }
}

struct ChapterPlaylistBanner: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var playlists: ChapterPlaylistModel
    @State private var isPresented = false

    var body: some View {
        Group {
            if let playlist = playlists.activePlaylist, let entry = playlists.activeEntry {
                HStack(spacing: 10) {
                    Image(systemName: "list.star")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(playlist.name): \(entry.title)")
                            .font(.callout.weight(.medium))
                            .lineLimit(1)
                        Text("Chapter \((playlists.activeIndex ?? 0) + 1) of \(playlist.entries.count), \(entry.episodeTitle)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    ChapterPlaylistTransport(playlists: playlists)
                    Button("Open") { isPresented = true }
                    Button("Stop") { playlists.stop() }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.bar)
                .accessibilityIdentifier("chapterPlaylistBanner")
            } else if playlists.canReturnToOrigin {
                HStack(spacing: 10) {
                    Text(playlists.statusText ?? "Chapter playlist stopped")
                        .font(.callout)
                        .lineLimit(1)
                    Spacer()
                    Button("Return to Previous Listening Position") {
                        playlists.stopAndReturn()
                    }
                    Button {
                        playlists.dismissReturn()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .help("Dismiss")
                    .accessibilityLabel("Dismiss")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.bar)
            }
        }
        .sheet(isPresented: $isPresented) {
            ChapterPlaylistView(player: player, playlists: playlists)
        }
    }
}

private struct ChapterPlaylistTransport: View {
    @ObservedObject var playlists: ChapterPlaylistModel

    var body: some View {
        HStack(spacing: 8) {
            Button {
                playlists.previous()
            } label: {
                Image(systemName: "backward.end.fill")
            }
            .help("Previous chapter")
            .accessibilityLabel("Previous chapter in playlist")

            Button {
                playlists.togglePause()
            } label: {
                Image(systemName: playlists.isPlaying ? "pause.fill" : "play.fill")
            }
            .help(playlists.isPlaying ? "Pause chapter playlist" : "Resume chapter playlist")
            .accessibilityLabel(playlists.isPlaying ? "Pause chapter playlist" : "Resume chapter playlist")

            Button {
                playlists.next()
            } label: {
                Image(systemName: "forward.end.fill")
            }
            .help("Next chapter")
            .accessibilityLabel("Next chapter in playlist")
        }
        .buttonStyle(.borderless)
    }
}

struct ChapterPlaylistView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var playlists: ChapterPlaylistModel
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var episodeFilter: UUID?
    @State private var selectedCandidates = Set<ChapterPlaylistCandidateID>()
    @State private var catalog: [ChapterPlaylistCandidate] = []
    @State private var newName = ""
    @State private var isNaming = false
    @State private var isRenaming = false
    @State private var confirmDelete = false
    @State private var editing: ChapterPlaylistEntry?

    private var visibleCandidates: [ChapterPlaylistCandidate] {
        catalog.filter {
            (episodeFilter == nil || $0.chapter.trackID == episodeFilter) && $0.matches(search)
        }
    }

    private var catalogKey: ChapterPlaylistCatalogKey {
        ChapterPlaylistCatalogKey(
            tracks: player.batchTranscriptChapterTracks,
            chapters: player.allKnownChapters,
            revision: playlists.catalogRevision
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if playlists.loadFailed {
                HStack {
                    Text("Saved chapter playlists could not be read.")
                    Spacer()
                    Button("Back Up and Reset") {
                        playlists.recoverUnreadablePlaylists()
                    }
                }
            }
            PendingChapterPlaylistBanner(player: player, playlists: playlists)
            if isNaming || isRenaming {
                namingBar
            }
            HSplitView {
                browser
                    .frame(minWidth: 340, idealWidth: 400)
                sequence
                    .frame(minWidth: 420, idealWidth: 500)
            }
            if playlists.isActive {
                Divider()
                nowPlaying
            }
            messages
        }
        .padding(16)
        .frame(minWidth: 820, idealWidth: 940, minHeight: 540, idealHeight: 640)
        .onAppear {
            refreshCatalog()
            playlists.startLoadingEmbeddedChapters(player: player)
        }
        .onChange(of: catalogKey) { _ in
            refreshCatalog()
        }
        .onDisappear {
            playlists.cancelLoadingEmbeddedChapters()
        }
        .sheet(item: $editing) { entry in
            ChapterPlaylistEntryEditor(entry: entry, playlists: playlists)
        }
        .confirmationDialog("Delete this chapter playlist?", isPresented: $confirmDelete) {
            Button("Delete Playlist", role: .destructive) {
                playlists.deleteSelected()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The original episodes and their chapters will remain unchanged.")
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("Chapter Playlists")
                .font(.title2.bold())
            if !playlists.saved.playlists.isEmpty {
                Picker("Playlist", selection: Binding(
                    get: { playlists.saved.selected?.id },
                    set: { if let id = $0 { playlists.select(id) } }
                )) {
                    ForEach(playlists.saved.playlists) { playlist in
                        Text(playlist.name).tag(Optional(playlist.id))
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 240)
                .accessibilityIdentifier("chapterPlaylistPicker")

                Menu {
                    Button("Rename") {
                        newName = playlists.saved.selected?.name ?? ""
                        isNaming = false
                        isRenaming = true
                    }
                    Button("Duplicate") {
                        _ = playlists.duplicateSelected()
                    }
                    Button("Sort in Library Order") {
                        playlists.sortByLibrary(player: player)
                    }
                    Divider()
                    Button("Delete Playlist", role: .destructive) {
                        confirmDelete = true
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .frame(width: 44)
                .help("Manage this chapter playlist")
            }
            Button {
                newName = ""
                isRenaming = false
                isNaming = true
            } label: {
                Label("New Playlist", systemImage: "plus")
            }
            .disabled(playlists.loadFailed)
            .accessibilityIdentifier("newChapterPlaylist")
            Spacer()
            ChapterPlaylistSharingButton(player: player, playlists: playlists)
            ChapterPlaylistAudioExportButton(player: player, playlists: playlists)
            Button("Undo") {
                playlists.undo()
            }
            .disabled(!playlists.canUndo)
            Button("Done") { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
    }

    private var namingBar: some View {
        HStack {
            TextField("Playlist name", text: $newName)
                .textFieldStyle(.roundedBorder)
                .onSubmit { submitName() }
                .accessibilityIdentifier("chapterPlaylistName")
            Button(isRenaming ? "Rename" : (selectedCandidates.isEmpty ? "Create" : "Create with Selected Chapters")) {
                submitName()
            }
            .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel") {
                isNaming = false
                isRenaming = false
                newName = ""
            }
        }
    }

    private func submitName() {
        if isRenaming {
            if playlists.rename(newName) {
                isRenaming = false
                newName = ""
            }
        } else {
            let chosen = catalog.filter { selectedCandidates.contains($0.id) }
            if playlists.create(name: newName, candidates: chosen) != nil {
                isNaming = false
                newName = ""
                selectedCandidates = []
            }
        }
    }

    private var browser: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Library Chapters")
                    .font(.headline)
                Spacer()
                if playlists.isLoadingChapters {
                    ProgressView()
                        .controlSize(.small)
                    Button("Stop Loading") {
                        playlists.cancelLoadingEmbeddedChapters()
                    }
                    .buttonStyle(.borderless)
                }
            }
            TextField("Search chapters, episodes, or artists", text: $search)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("chapterPlaylistSearch")
            Picker("Episode", selection: $episodeFilter) {
                Text("All Episodes").tag(UUID?.none)
                ForEach(player.batchTranscriptChapterTracks) { track in
                    Text(player.displayTitle(for: track)).tag(Optional(track.id))
                }
            }
            let visible = visibleCandidates
            if visible.isEmpty {
                VStack {
                    Spacer()
                    Text(catalog.isEmpty
                         ? "No chapters are available yet. Add chapters to an episode or generate them from its transcript."
                         : "No chapters match your search.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding()
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                List(visible) { candidate in
                    candidateRow(candidate)
                }
                .listStyle(.inset)
            }
            HStack {
                Button("Select Shown") {
                    selectedCandidates.formUnion(visible.filter { $0.isPlayable }.map { $0.id })
                }
                .disabled(!visible.contains { $0.isPlayable })
                Button("Clear") {
                    selectedCandidates = []
                }
                .disabled(selectedCandidates.isEmpty)
                Spacer()
                Button(selectedCandidates.isEmpty ? "Add Selected" : "Add Selected (\(selectedCandidates.count))") {
                    let chosen = catalog.filter { selectedCandidates.contains($0.id) }
                    if playlists.saved.selected == nil {
                        newName = "My Chapters"
                        isRenaming = false
                        isNaming = true
                    } else {
                        _ = playlists.add(chosen)
                        if playlists.errorText == nil {
                            selectedCandidates = []
                        }
                    }
                }
                .disabled(selectedCandidates.isEmpty || playlists.loadFailed)
                .accessibilityIdentifier("addSelectedPlaylistChapters")
            }
        }
        .padding(.trailing, 8)
    }

    private func candidateRow(_ candidate: ChapterPlaylistCandidate) -> some View {
        let included = playlists.saved.selected?.entries.contains {
            $0.trackID == candidate.chapter.trackID
                && ($0.chapterID == candidate.chapter.id
                    || abs($0.chapterStart - candidate.chapter.startTime) < 0.01)
        } ?? false
        return HStack(spacing: 8) {
            Toggle(isOn: Binding(
                get: { selectedCandidates.contains(candidate.id) },
                set: { selected in
                    if selected {
                        selectedCandidates.insert(candidate.id)
                    } else {
                        selectedCandidates.remove(candidate.id)
                    }
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(candidate.chapter.title)
                        .lineLimit(1)
                    Text(candidate.episodeTitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .toggleStyle(.checkbox)
            .disabled(!candidate.isPlayable)
            Spacer()
            if candidate.isPlayable, let end = candidate.endTime {
                Text(TimeFormatting.clock(end - candidate.chapter.startTime))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            } else {
                Text("Unavailable")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if included {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.secondary)
                    .help("Already in this playlist")
                    .accessibilityLabel("Already in this playlist")
            } else {
                Button {
                    _ = playlists.addChapter(candidate.chapter, player: player)
                } label: {
                    Image(systemName: "plus.circle")
                }
                .buttonStyle(.borderless)
                .disabled(!candidate.isPlayable || playlists.loadFailed)
                .help("Add to chapter playlist")
                .accessibilityLabel("Add \(candidate.chapter.title) to chapter playlist")
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var sequence: some View {
        if let playlist = playlists.saved.selected {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(playlist.name)
                            .font(.headline)
                            .lineLimit(1)
                        Text(summary(playlist))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                HStack {
                    if playlist.checkpoint != nil && playlists.activePlaylistID != playlist.id {
                        Button {
                            _ = playlists.start(player: player, playlistID: playlist.id, resume: true)
                        } label: {
                            Label("Resume", systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        Button("Play from Beginning") {
                            _ = playlists.start(player: player, playlistID: playlist.id)
                        }
                    } else {
                        Button {
                            _ = playlists.start(player: player, playlistID: playlist.id)
                        } label: {
                            Label("Play from Beginning", systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(playlist.entries.isEmpty)
                        .accessibilityIdentifier("playChapterPlaylist")
                    }
                    Spacer()
                }
                HStack(spacing: 16) {
                    Toggle("Repeat Playlist", isOn: Binding(
                        get: { playlist.repeats },
                        set: { playlists.setRepeats($0) }
                    ))
                    Toggle("Pause Between Chapters", isOn: Binding(
                        get: { playlist.pausesBetweenChapters },
                        set: { playlists.setPausesBetweenChapters($0) }
                    ))
                }
                .toggleStyle(.checkbox)
                if playlist.entries.isEmpty {
                    VStack {
                        Spacer()
                        Text("Add chapters from the library to build your listening sequence.")
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    List {
                        ForEach(Array(playlist.entries.enumerated()), id: \.element.id) { index, entry in
                            entryRow(entry, index: index, playlist: playlist)
                        }
                        .onMove { source, destination in
                            playlists.move(fromOffsets: source, toOffset: destination)
                        }
                    }
                    .listStyle(.inset)
                    Text("Drag chapters or use the arrows to change the listening order. Changes are saved automatically.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.leading, 8)
        } else {
            VStack(spacing: 12) {
                Spacer()
                Image(systemName: "list.star")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("Create a playlist from the chapters you want to hear")
                    .font(.headline)
                Text("Choose chapters across episodes, arrange them in any order, and listen without playing the rest of each episode.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("Create Chapter Playlist") {
                    newName = "My Chapters"
                    isNaming = true
                }
                .disabled(playlists.loadFailed)
                Spacer()
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
    }

    private func summary(_ playlist: ChapterPlaylist) -> String {
        let chapters = playlist.entries.count == 1 ? "1 chapter" : "\(playlist.entries.count) chapters"
        let episodes = playlist.episodeCount == 1 ? "1 episode" : "\(playlist.episodeCount) episodes"
        let duration = TimeFormatting.clock(playlist.listeningDuration(defaultRate: player.controller.rate.value))
        var text = "\(chapters) from \(episodes), \(duration) listening time"
        if playlist.checkpoint != nil {
            text += ", \(TimeFormatting.clock(playlist.remainingListeningDuration(defaultRate: player.controller.rate.value))) remaining"
        }
        return text
    }

    private func entryRow(_ entry: ChapterPlaylistEntry, index: Int, playlist: ChapterPlaylist) -> some View {
        let unavailable = playlists.unavailableReason(for: entry, player: player)
        let active = playlists.activePlaylistID == playlist.id && playlists.activeEntryID == entry.id
        let source = catalog.first {
            $0.chapter.trackID == entry.trackID && $0.chapter.id == entry.chapterID
        } ?? catalog.first {
            $0.chapter.trackID == entry.trackID && abs($0.chapter.startTime - entry.chapterStart) < 0.01
        }
        let changed = unavailable == nil && (source == nil
            || abs((source?.chapter.startTime ?? 0) - entry.chapterStart) > 0.01
            || abs((source?.endTime ?? 0) - entry.chapterEnd) > 0.01)
        return HStack(alignment: .center, spacing: 8) {
            Button {
                playlists.playEntry(entry.id, player: player)
            } label: {
                Image(systemName: active ? (playlists.isPlaying ? "speaker.wave.2.fill" : "pause.fill") : "play.circle")
            }
            .buttonStyle(.borderless)
            .disabled(unavailable != nil)
            .help("Play from this chapter")
            .accessibilityLabel("Play \(entry.title)")

            VStack(alignment: .leading, spacing: 2) {
                Text("\(index + 1). \(entry.title)")
                    .fontWeight(active ? .semibold : .regular)
                    .lineLimit(1)
                Text("\(entry.episodeTitle), \(TimeFormatting.clock(entry.startTime)) to \(TimeFormatting.clock(entry.endTime))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let unavailable {
                    Text(unavailable)
                        .font(.caption)
                        .foregroundStyle(.red)
                } else if changed {
                    HStack(spacing: 6) {
                        Text(source == nil ? "Original chapter removed; saved range retained" : "Original chapter changed")
                            .font(.caption)
                            .foregroundStyle(.orange)
                        if let source, source.isPlayable {
                            Button("Use Updated Chapter") {
                                playlists.refreshEntry(entry.id, player: player)
                            }
                            .buttonStyle(.borderless)
                            .font(.caption)
                        }
                    }
                }
                if entry.isTrimmed || entry.playbackRate != nil {
                    Text(details(entry))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            Button {
                playlists.move(entry.id, by: -1)
            } label: {
                Image(systemName: "chevron.up")
            }
            .disabled(index == 0)
            .help("Move up")
            .accessibilityLabel("Move \(entry.title) up")
            Button {
                playlists.move(entry.id, by: 1)
            } label: {
                Image(systemName: "chevron.down")
            }
            .disabled(index == playlist.entries.count - 1)
            .help("Move down")
            .accessibilityLabel("Move \(entry.title) down")
            Menu {
                Button("Edit Title, Range, and Speed") {
                    editing = entry
                }
                Button("Duplicate Chapter") {
                    playlists.duplicateEntry(entry.id)
                }
                Button("Move to Top") {
                    playlists.move(entry.id, to: 0)
                }
                .disabled(index == 0)
                Divider()
                Button("Remove from Playlist", role: .destructive) {
                    playlists.remove(entry.id)
                }
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .frame(width: 28)
            .accessibilityLabel("More actions for \(entry.title)")
        }
        .buttonStyle(.borderless)
        .padding(.vertical, 3)
    }

    private func details(_ entry: ChapterPlaylistEntry) -> String {
        var parts: [String] = []
        if entry.isTrimmed { parts.append("Trimmed") }
        if let rate = entry.playbackRate {
            parts.append(TimeFormatting.rateLabel(PlaybackRate(rate)))
        }
        return parts.joined(separator: ", ")
    }

    private var nowPlaying: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let entry = playlists.activeEntry, let playlist = playlists.activePlaylist {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.title)
                            .font(.headline)
                        Text("\(playlist.name), chapter \((playlists.activeIndex ?? 0) + 1) of \(playlist.entries.count)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    ChapterPlaylistTransport(playlists: playlists)
                    Button("Stop") { playlists.stop() }
                    Button("Stop and Return") { playlists.stopAndReturn() }
                        .help("Stop and return to where you were listening before this playlist")
                }
                HStack {
                    Text(TimeFormatting.clock(playlists.position - entry.startTime))
                        .font(.caption.monospacedDigit())
                    Slider(
                        value: Binding(
                            get: { min(entry.endTime, max(entry.startTime, playlists.position)) },
                            set: { _ = playlists.seek(to: $0) }
                        ),
                        in: entry.startTime...entry.endTime
                    )
                    .accessibilityLabel("Position in current playlist chapter")
                    Text(TimeFormatting.clock(entry.duration))
                        .font(.caption.monospacedDigit())
                }
            }
        }
    }

    @ViewBuilder
    private var messages: some View {
        if let error = playlists.errorText {
            Text(error)
                .font(.caption)
                .foregroundStyle(.red)
        } else if let status = playlists.statusText {
            Text(status)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        if !playlists.warnings.isEmpty {
            DisclosureGroup("Skipped chapters (\(playlists.warnings.count))") {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(playlists.warnings.enumerated()), id: \.offset) { _, warning in
                            Text(warning)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxHeight: 70)
            }
            .font(.caption)
        }
    }

    private func refreshCatalog() {
        catalog = playlists.candidates(player: player)
        let valid = Set(catalog.filter { $0.isPlayable }.map { $0.id })
        selectedCandidates.formIntersection(valid)
    }
}

private struct ChapterPlaylistCatalogKey: Equatable {
    let tracks: [AudioTrack]
    let chapters: [Chapter]
    let revision: Int
}

private struct ChapterPlaylistEntryEditor: View {
    let entry: ChapterPlaylistEntry
    @ObservedObject var playlists: ChapterPlaylistModel
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var start: String
    @State private var end: String
    @State private var rate: Float
    @State private var error: String?

    init(entry: ChapterPlaylistEntry, playlists: ChapterPlaylistModel) {
        self.entry = entry
        self.playlists = playlists
        _title = State(initialValue: entry.title)
        _start = State(initialValue: Self.format(entry.startTime))
        _end = State(initialValue: Self.format(entry.endTime))
        _rate = State(initialValue: entry.playbackRate ?? 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Edit Playlist Chapter")
                .font(.title3.bold())
            Text("\(entry.episodeTitle), original chapter \(Self.format(entry.chapterStart)) to \(Self.format(entry.chapterEnd))")
                .foregroundStyle(.secondary)
            TextField("Title", text: $title)
                .textFieldStyle(.roundedBorder)
            HStack {
                Text("Start")
                TextField("Start", text: $start)
                    .textFieldStyle(.roundedBorder)
                Text("End")
                TextField("End", text: $end)
                    .textFieldStyle(.roundedBorder)
            }
            Text("Enter times within the original episode, such as 12:30 or 1:02:30.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Picker("Playback Speed", selection: $rate) {
                Text("Use Player Speed").tag(Float(0))
                ForEach(speedOptions, id: \.self) { value in
                    Text(TimeFormatting.rateLabel(PlaybackRate(value))).tag(value)
                }
            }
            if let error {
                Text(error)
                    .foregroundStyle(.red)
                    .font(.caption)
            }
            HStack {
                Button("Reset Range") {
                    start = Self.format(entry.chapterStart)
                    end = Self.format(entry.chapterEnd)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { save() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private var speedOptions: [Float] {
        var values: [Float] = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]
        if let existing = entry.playbackRate, !values.contains(existing) {
            values.append(existing)
            values.sort()
        }
        return values
    }

    private func save() {
        guard let startValue = ChapterPlaylistState.parseTime(start),
              let endValue = ChapterPlaylistState.parseTime(end) else {
            error = "Enter valid start and end times"
            return
        }
        let adjustedStart = abs(startValue - entry.chapterStart) < 0.001 ? entry.chapterStart : startValue
        let adjustedEnd = abs(endValue - entry.chapterEnd) < 0.001 ? entry.chapterEnd : endValue
        if playlists.updateEntry(
            entry.id,
            title: title,
            start: adjustedStart,
            end: adjustedEnd,
            rate: rate == 0 ? nil : rate
        ) {
            dismiss()
        } else {
            error = playlists.errorText ?? "Could not save this chapter"
        }
    }

    private static func format(_ time: TimeInterval) -> String {
        let rounded = (time * 1000).rounded() / 1000
        let hours = Int(rounded / 3600)
        let minutes = Int((rounded - Double(hours * 3600)) / 60)
        let seconds = rounded - Double(hours * 3600 + minutes * 60)
        let secondText: String
        if abs(seconds - seconds.rounded()) < 0.0001 {
            secondText = String(format: "%02d", Int(seconds.rounded()))
        } else {
            var value = String(format: "%06.3f", locale: Locale(identifier: "en_US_POSIX"), seconds)
            while value.hasSuffix("0") { value.removeLast() }
            secondText = value
        }
        if hours > 0 {
            return String(format: "%d:%02d:", hours, minutes) + secondText
        }
        return "\(minutes):" + secondText
    }
}
