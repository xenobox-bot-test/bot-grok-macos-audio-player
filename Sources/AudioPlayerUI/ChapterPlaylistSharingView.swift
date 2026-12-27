import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

private enum ChapterPlaylistSharingMode: String, Identifiable {
    case share
    case importPlaylist

    var id: String { rawValue }
}

struct ChapterPlaylistSharingButton: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var playlists: ChapterPlaylistModel
    @State private var mode: ChapterPlaylistSharingMode?

    var body: some View {
        Menu {
            Button("Share Playlist…") {
                mode = .share
            }
            .disabled(playlists.saved.selected?.entries.isEmpty ?? true)
            Button("Import Shared Playlist…") {
                mode = .importPlaylist
            }
            .disabled(playlists.loadFailed)
        } label: {
            Label("Share", systemImage: "person.2")
        }
        .fixedSize()
        .help("Share this chapter playlist or import one from another listener")
        .accessibilityIdentifier("shareChapterPlaylist")
        .sheet(item: $mode) { selected in
            switch selected {
            case .share:
                if let playlist = playlists.saved.selected {
                    ChapterPlaylistShareView(player: player, playlists: playlists, playlistID: playlist.id)
                }
            case .importPlaylist:
                ChapterPlaylistImportView(
                    player: player,
                    playlists: playlists,
                    importer: ChapterPlaylistImportModel(player: player, playlists: playlists)
                )
            }
        }
    }
}

struct ChapterPlaylistShareView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var playlists: ChapterPlaylistModel
    let playlistID: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var options = ChapterPlaylistShareOptions()
    @State private var errorText: String?
    @State private var statusText: String?

    private var playlist: ChapterPlaylist? {
        playlists.saved.playlists.first { $0.id == playlistID }
    }

    private var generated: Result<SharedChapterPlaylist, Error> {
        Result {
            try playlists.makeSharedPlaylist(playlistID: playlistID, options: options, player: player)
        }
    }

    private var generatedText: Result<String, Error> {
        generated.flatMap { shared in Result { try shared.encodedText() } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Share Chapter Playlist")
                .font(.title2.bold())
            Text("Share chapter details without sending audio files, folder locations, or your listening history. The recipient connects these chapters to episodes in their own library.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let playlist {
                Text(playlist.name).font(.headline)
                HStack {
                    Button("Select All") { options.excludedEntryIDs = [] }
                    Button("Select None") {
                        options.excludedEntryIDs = Set(playlist.entries.map { $0.id })
                    }
                    Spacer()
                    Text("\(playlist.entries.filter { !options.excludedEntryIDs.contains($0.id) }.count) of \(playlist.entries.count) chapters")
                        .foregroundStyle(.secondary)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(playlist.entries) { entry in
                            Toggle(isOn: Binding(
                                get: { !options.excludedEntryIDs.contains(entry.id) },
                                set: { included in
                                    if included {
                                        options.excludedEntryIDs.remove(entry.id)
                                    } else {
                                        options.excludedEntryIDs.insert(entry.id)
                                    }
                                    statusText = nil
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.title)
                                    Text("\(entry.episodeTitle), \(SharedChapterPlaylist.timestamp(entry.startTime)) to \(SharedChapterPlaylist.timestamp(entry.endTime))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .toggleStyle(.checkbox)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                }
                .frame(minHeight: 150, maxHeight: 240)
                .background(Color.secondary.opacity(0.06))

                Toggle("Include playback speeds", isOn: $options.includePlaybackRates)
                Toggle("Include my current listening position", isOn: $options.includeListeningPosition)
                    .disabled(playlist.checkpoint == nil && playlists.activePlaylistID != playlistID)
                TextField("Message for the recipient (optional)", text: $options.message, axis: .vertical)
                    .lineLimit(2...4)
                    .textFieldStyle(.roundedBorder)
            }

            switch generatedText {
            case .success(let text):
                DisclosureGroup("Preview Shared Text") {
                    ScrollView {
                        Text(text)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 120)
                }
            case .failure(let error):
                Text(error.localizedDescription)
                    .foregroundStyle(.red)
            }

            if let errorText {
                Text(errorText).foregroundStyle(.red)
            }
            if let statusText {
                Text(statusText).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            HStack {
                Button("Copy Text") {
                    do {
                        let text = try currentShared().encodedText()
                        NSPasteboard.general.clearContents()
                        if NSPasteboard.general.setString(text, forType: .string) {
                            errorText = nil
                            statusText = "Copied the shared chapter playlist"
                        } else {
                            errorText = "Could not copy the shared chapter playlist"
                        }
                    } catch {
                        errorText = error.localizedDescription
                    }
                }
                .disabled(!isValid)
                .accessibilityIdentifier("copySharedChapterPlaylist")

                if case .success(let text) = generatedText {
                    ShareLink(item: text) {
                        Label("Send…", systemImage: "square.and.arrow.up")
                    }
                }
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save File…") { saveFile() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!isValid)
                    .accessibilityIdentifier("saveSharedChapterPlaylist")
            }
        }
        .padding(18)
        .frame(minWidth: 560, idealWidth: 620, minHeight: 480, idealHeight: 560)
    }

    private var isValid: Bool {
        if case .success = generatedText { return true }
        return false
    }

    private func currentShared() throws -> SharedChapterPlaylist {
        try playlists.makeSharedPlaylist(playlistID: playlistID, options: options, player: player)
    }

    private func saveFile() {
        do {
            let shared = try currentShared()
            let panel = NSSavePanel()
            panel.title = "Save Shared Chapter Playlist"
            panel.prompt = "Save"
            panel.allowedContentTypes = [.plainText]
            panel.canCreateDirectories = true
            panel.nameFieldStringValue = ChapterPlaylistAudioPlan.safeFileName(shared.name) + " Shared Chapters.txt"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            let protected = player.batchTranscriptChapterTracks.contains {
                $0.url.standardizedFileURL.resolvingSymlinksInPath() == url.standardizedFileURL.resolvingSymlinksInPath()
            }
            guard !protected else {
                throw ChapterPlaylistError.invalid("Choose a different file so your audio remains unchanged")
            }
            try shared.write(to: url)
            errorText = nil
            statusText = "Saved \(url.lastPathComponent)"
        } catch {
            errorText = error.localizedDescription
        }
    }
}

struct ChapterPlaylistImportView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var playlists: ChapterPlaylistModel
    @StateObject private var importer: ChapterPlaylistImportModel
    @Environment(\.dismiss) private var dismiss

    init(player: PlayerViewModel, playlists: ChapterPlaylistModel, importer: @autoclosure @escaping () -> ChapterPlaylistImportModel) {
        self.player = player
        self.playlists = playlists
        _importer = StateObject(wrappedValue: importer())
    }

    private struct LibraryKey: Equatable {
        let tracks: [AudioTrack]
        let chapters: [Chapter]
        let revision: Int
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Import Shared Chapter Playlist")
                    .font(.title2.bold())
                Spacer()
                if importer.shared != nil {
                    Button("Check Library Again") {
                        importer.refreshLibrary()
                    }
                }
            }
            if importer.shared == nil {
                input
            } else {
                preview
            }
            if let error = importer.errorText {
                Text(error).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let status = importer.statusText {
                Text(status).foregroundStyle(.secondary)
            }
            footer
        }
        .padding(18)
        .frame(minWidth: 700, idealWidth: 780, minHeight: 540, idealHeight: 640)
        .onChange(of: LibraryKey(
            tracks: player.batchTranscriptChapterTracks,
            chapters: player.allKnownChapters,
            revision: playlists.catalogRevision
        )) { _ in
            importer.refreshLibrary()
        }
    }

    private var input: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Open a shared playlist file or paste the text another listener sent you.")
                .foregroundStyle(.secondary)
            HStack {
                Button("Open File…") { openFile() }
                    .accessibilityIdentifier("openSharedChapterPlaylist")
                Button("Paste from Clipboard") {
                    if let text = NSPasteboard.general.string(forType: .string) {
                        importer.inputText = text
                        _ = importer.preview()
                    }
                }
                Spacer()
            }
            TextEditor(text: $importer.inputText)
                .font(.system(.body, design: .monospaced))
                .border(Color.secondary.opacity(0.25))
                .accessibilityLabel("Shared chapter playlist text")
                .accessibilityIdentifier("sharedChapterPlaylistInput")
            HStack {
                Spacer()
                Button("Preview Import") {
                    _ = importer.preview()
                }
                .disabled(importer.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("previewSharedChapterPlaylist")
            }
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            guard providers.count == 1 else { return false }
            Task { @MainActor in
                let urls = await LibraryDropReader.fileURLs(from: providers)
                if let url = urls.first {
                    _ = importer.open(url)
                }
            }
            return true
        }
    }

    @ViewBuilder
    private var preview: some View {
        if let shared = importer.shared {
            VStack(alignment: .leading, spacing: 10) {
                if !shared.message.isEmpty {
                    Text(shared.message)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                destinationControls(shared)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(shared.episodes) { episode in
                            SharedEpisodeImportSection(importer: importer, shared: shared, episode: episode)
                            Divider()
                        }
                    }
                    .padding(.trailing, 6)
                }
            }
        }
    }

    private func destinationControls(_ shared: SharedChapterPlaylist) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("Save to", selection: $importer.destination) {
                    Text("New Playlist").tag(SharedChapterImportDestination.newPlaylist)
                    ForEach(playlists.saved.playlists) { playlist in
                        Text("Add to \(playlist.name)")
                            .tag(SharedChapterImportDestination.existingPlaylist(playlist.id))
                    }
                }
                .frame(maxWidth: 340)
                if importer.destination == .newPlaylist {
                    TextField("Playlist name", text: $importer.name)
                        .textFieldStyle(.roundedBorder)
                }
            }
            if !importer.deferredChapters.isEmpty {
                Label(
                    "\(importer.deferredChapters.count) \(importer.deferredChapters.count == 1 ? "chapter" : "chapters") will wait in Pending Imports until you add the missing episodes",
                    systemImage: "clock"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if importer.destination == .newPlaylist {
                let trimmed = importer.name.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty || trimmed.count > 120 {
                    Text("Enter a playlist name of 1 to 120 characters")
                        .font(.caption).foregroundStyle(.red)
                } else if playlists.saved.playlists.contains(where: { $0.name.lowercased() == trimmed.lowercased() }) {
                    Text("A chapter playlist with this name already exists")
                        .font(.caption).foregroundStyle(.red)
                }
                if shared.checkpoint != nil {
                    Toggle("Start from the sender's listening position", isOn: $importer.restorePosition)
                }
            } else {
                Toggle("Skip chapters already in the destination playlist", isOn: $importer.skipDuplicates)
            }
        }
    }

    private var footer: some View {
        HStack {
            if let plan = importer.plan {
                VStack(alignment: .leading, spacing: 3) {
                    Text(importSummary(plan))
                        .font(.callout)
                    HStack {
                        if plan.unresolvedCount > 0 {
                            Button("Save Unmatched for Later") {
                                importer.deferUnresolved()
                            }
                            .accessibilityIdentifier("deferUnmatchedSharedChapters")
                            Button("Skip Unmatched Chapters") {
                                importer.skipUnresolved()
                            }
                        }
                        if plan.skippedCount > importer.deferredChapters.count {
                            Button("Save Skipped for Later") {
                                importer.deferSkipped()
                            }
                        }
                        if plan.skippedCount > 0 {
                            Button("Restore Skipped") {
                                importer.restoreSkipped()
                            }
                        }
                        Button("Use Different Playlist") {
                            importer.inputText = ""
                        }
                    }
                    .controlSize(.small)
                }
            }
            Spacer()
            Button("Cancel") { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button(deferredOnly ? "Save for Later" : "Import") {
                if importer.save() != nil { dismiss() }
            }
            .disabled(!importer.canImport)
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("confirmSharedChapterPlaylistImport")
            if !deferredOnly {
                Button("Import and Play") {
                    if importer.save(play: true) != nil { dismiss() }
                }
                .disabled(!importer.canImport)
            }
        }
    }

    private var deferredOnly: Bool {
        importer.plan?.entries.isEmpty == true && !importer.deferredChapters.isEmpty
    }

    private func importSummary(_ plan: SharedChapterImportPlan) -> String {
        let deferred = importer.deferredChapters.count
        var text = "\(plan.entries.count) ready, \(plan.unresolvedCount) need attention, \(plan.skippedCount - deferred) skipped"
        if deferred > 0 {
            text += ", \(deferred) for later"
        }
        return text
    }

    private func openFile() {
        let panel = NSOpenPanel()
        panel.title = "Open Shared Chapter Playlist"
        panel.prompt = "Open"
        panel.allowedContentTypes = [.plainText, .json, .text]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            _ = importer.open(url)
        }
    }
}

private struct SharedEpisodeImportSection: View {
    @ObservedObject var importer: ChapterPlaylistImportModel
    let shared: SharedChapterPlaylist
    let episode: SharedChapterEpisode
    @State private var choosing = false

    private var match: SharedEpisodeMatch? {
        importer.matches[episode.id]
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
                    SharedEpisodePicker(
                        importer: importer,
                        episode: episode,
                        close: { choosing = false }
                    )
                }
                Menu {
                    Button("Match Automatically") {
                        importer.useAutomaticMatch(for: episode.id)
                    }
                    Button("Save This Episode for Later") {
                        importer.deferEpisode(episode.id)
                    }
                    Button("Skip This Episode") {
                        importer.chooseEpisode(nil, for: episode.id)
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .frame(width: 40)
            }

            if let local = importer.localEpisode(for: episode.id) {
                Label("\(local.displayTitle) — \(match?.reason ?? "")", systemImage: "checkmark.circle")
                    .foregroundStyle(.green)
                if let warning = SharedChapterPlaylistMatcher.durationWarning(episode, local: local) {
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                HStack {
                    Text("Time adjustment (seconds)")
                        .font(.caption)
                    TextField("0", text: Binding(
                        get: { importer.offsetTexts[episode.id] ?? "" },
                        set: { importer.setOffsetText($0, for: episode.id) }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 80)
                    .help("Use a positive or negative number if your copy of the episode starts at a different time")
                    if ChapterPlaylistImportModel.parseOffset(importer.offsetTexts[episode.id] ?? "") == nil {
                        Text("Enter a number of seconds")
                            .font(.caption).foregroundStyle(.red)
                    } else {
                        Text("Shifts the shared times when this copy has a different introduction")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            } else {
                Label(
                    match?.reason ?? "Choose an episode",
                    systemImage: match?.kind == .skipped ? "forward.end" : "exclamationmark.triangle"
                )
                .foregroundStyle(match?.kind == .skipped ? Color.secondary : Color.orange)
            }

            ForEach(shared.chapters.filter { $0.episode == episode.id }) { chapter in
                chapterRow(chapter)
            }
        }
    }

    private func chapterRow(_ chapter: SharedChapter) -> some View {
        let resolution = importer.plan?.resolutions.first { $0.id == chapter.id }
        let choice = importer.choices[chapter.id] ?? SharedChapterChoice()
        return HStack(alignment: .top, spacing: 8) {
            Toggle(isOn: Binding(
                get: { !choice.skipped && match?.kind != .skipped },
                set: { importer.setSkipped(!$0, chapter: chapter.id) }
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
                    Text(resolution.message)
                        .font(.caption)
                        .foregroundStyle(!resolution.skipped && resolution.entry == nil ? Color.orange : Color.secondary)
                        .multilineTextAlignment(.trailing)
                }
            }
            Button {
                importer.setDeferred(!choice.deferred, chapter: chapter.id)
            } label: {
                Image(systemName: choice.deferred ? "clock.fill" : "clock")
            }
            .buttonStyle(.borderless)
            .help(choice.deferred ? "Import this chapter now" : "Save this chapter for later")
            .accessibilityLabel(choice.deferred ? "Import \(chapter.title) now" : "Save \(chapter.title) for later")

            if let local = importer.localEpisode(for: chapter.episode), match?.kind != .skipped {
                Menu {
                    Button("Align with Matching Chapter") {
                        importer.setTiming(.alignWithChapter, chapter: chapter.id)
                    }
                    Button("Use Shared Time Range") {
                        importer.setTiming(.originalTime, chapter: chapter.id)
                    }
                    if !local.chapters.isEmpty {
                        Divider()
                        ForEach(local.chapters.filter { $0.isPlayable }) { candidate in
                            Button("\(candidate.chapter.title) (\(SharedChapterPlaylist.timestamp(candidate.chapter.startTime)))") {
                                importer.setTiming(.chosenChapter(candidate.chapter.id), chapter: chapter.id)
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
        }
        .padding(.leading, 8)
    }
}

private struct SharedEpisodePicker: View {
    @ObservedObject var importer: ChapterPlaylistImportModel
    let episode: SharedChapterEpisode
    let close: () -> Void
    @State private var query = ""

    private var ordered: [ChapterPlaylistLocalEpisode] {
        let suggestions = importer.matches[episode.id]?.suggestions ?? []
        var result: [ChapterPlaylistLocalEpisode] = []
        for id in suggestions {
            if let local = importer.library.first(where: { $0.id == id }) {
                result.append(local)
            }
        }
        let suggested = Set(result.map { $0.id })
        result.append(contentsOf: importer.library.filter { !suggested.contains($0.id) })
        return result.filter { $0.matches(query) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Choose Your Episode").font(.headline)
            TextField("Search episodes, artists, or files", text: $query)
                .textFieldStyle(.roundedBorder)
            if ordered.isEmpty {
                Text(importer.library.isEmpty ? "Add audio to your library first" : "No episodes match your search")
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(ordered) { local in
                            Button {
                                importer.chooseEpisode(local.id, for: episode.id)
                                close()
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(local.displayTitle)
                                        Text(details(local))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if importer.matches[episode.id]?.trackID == local.id {
                                        Image(systemName: "checkmark")
                                    } else if importer.matches[episode.id]?.suggestions.contains(local.id) == true {
                                        Text("Suggested")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .contentShape(Rectangle())
                                .padding(5)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 420, height: 360)
    }

    private func details(_ local: ChapterPlaylistLocalEpisode) -> String {
        var parts: [String] = []
        if let artist = local.track.artist { parts.append(artist) }
        parts.append(local.track.url.lastPathComponent)
        parts.append(SharedChapterPlaylist.timestamp(local.duration))
        return parts.joined(separator: ", ")
    }
}
