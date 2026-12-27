import SwiftUI
import AudioPlayerCore

struct SharedChapterBannerPanel: View {
    let pendingID: UUID
    @ObservedObject var model: SharedChapterBannerModel
    @ObservedObject var playlists: ChapterPlaylistModel
    @State private var newPlaylistName = ""
    @State private var creatingPlaylist = false
    @State private var skipRequest: Set<Int> = []
    @State private var confirmingSkip = false

    private var destinationBinding: Binding<SharedChapterBannerDestination> {
        Binding(
            get: { model.destination(for: pendingID) },
            set: { value in
                if case .newPlaylist = value {
                    creatingPlaylist = true
                } else {
                    creatingPlaylist = false
                    model.setDestination(value, for: pendingID)
                }
            }
        )
    }

    var body: some View {
        let rows = model.rows(for: pendingID)
        let available = rows.filter { !$0.held }
        let held = rows.filter { $0.held }
        let selected = Set(rows.filter { $0.selected && !$0.held }.map { $0.id })

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Picker("Preview", selection: Binding(
                    get: { model.state.previewLength },
                    set: { model.setPreviewLength($0) }
                )) {
                    ForEach(SharedChapterPreviewLength.allCases) { length in
                        Text(length.title).tag(length)
                    }
                }
                .frame(maxWidth: 230)
                Toggle("Resume listening after preview", isOn: Binding(
                    get: { model.state.resumeMainPlayback },
                    set: { model.setResumeMainPlayback($0) }
                ))
                .toggleStyle(.checkbox)
                Spacer()
                Button("Select Ready") { model.selectReady(in: pendingID) }
                    .disabled(!available.contains { $0.isReady })
                Button("Select Previewed") { model.selectReady(in: pendingID, onlyPreviewed: true) }
                    .disabled(!available.contains { $0.isReady && $0.previewed })
                Button("Clear Selection") { model.clearSelection(in: pendingID) }
                    .disabled(selected.isEmpty)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(available) { row in
                        chapterRow(row)
                    }
                    if !held.isEmpty {
                        HStack {
                            Text("Kept for Later")
                                .font(.caption.weight(.semibold))
                            Spacer()
                            Button("Release All") {
                                model.setHeld(false, chapters: Set(held.map { $0.id }), in: pendingID)
                            }
                            .buttonStyle(.borderless)
                        }
                        ForEach(held) { row in
                            chapterRow(row)
                        }
                    }
                }
            }
            .frame(height: min(260, CGFloat(max(1, rows.count)) * 46 + (held.isEmpty ? 0 : 24)))

            HStack(spacing: 10) {
                Picker("Add to", selection: destinationBinding) {
                    Text("Original Playlist").tag(SharedChapterBannerDestination.original)
                    ForEach(playlists.saved.playlists) { playlist in
                        Text(playlist.name).tag(SharedChapterBannerDestination.existing(playlist.id))
                    }
                    Text("New Playlist…").tag(SharedChapterBannerDestination.newPlaylist(""))
                    if case .newPlaylist(let name) = model.destination(for: pendingID), !name.isEmpty {
                        Text("New: \(name)").tag(SharedChapterBannerDestination.newPlaylist(name))
                    }
                }
                .frame(maxWidth: 280)
                Picker("Position", selection: Binding(
                    get: { model.state.addToEnd },
                    set: { model.setAddToEnd($0) }
                )) {
                    Text("Original Order").tag(false)
                    Text("End of Playlist").tag(true)
                }
                .frame(maxWidth: 230)
                Spacer()
                Button("Keep Selected for Later") {
                    model.setHeld(true, chapters: selected, in: pendingID)
                }
                .disabled(selected.isEmpty)
                Button("Skip Selected…") {
                    requestSkip(selected)
                }
                .disabled(selected.isEmpty)
                Button("Add \(selected.count) Selected") {
                    model.addSelected(from: pendingID, displayed: rows)
                }
                .buttonStyle(.borderedProminent)
                .disabled(selected.isEmpty || model.loadFailed || creatingPlaylist)
                .accessibilityIdentifier("addSelectedSharedChapters")
            }

            if creatingPlaylist {
                HStack {
                    TextField("New chapter playlist name", text: $newPlaylistName)
                        .textFieldStyle(.roundedBorder)
                    Button("Use New Playlist") {
                        model.setDestination(
                            .newPlaylist(newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines)),
                            for: pendingID
                        )
                        creatingPlaylist = false
                    }
                    .disabled(newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("Cancel") {
                        creatingPlaylist = false
                        model.setDestination(.original, for: pendingID)
                    }
                }
            }
        }
        .font(.callout)
        .controlSize(.small)
        .padding(8)
        .background(Color.secondary.opacity(0.06))
        .confirmationDialog(
            "Skip these shared chapters?",
            isPresented: $confirmingSkip,
            titleVisibility: .visible
        ) {
            Button("Skip \(skipRequest.count) \(skipRequest.count == 1 ? "Chapter" : "Chapters")", role: .destructive) {
                model.skip(skipRequest, from: pendingID)
                skipRequest = []
            }
            Button("Cancel", role: .cancel) {
                skipRequest = []
            }
        } message: {
            Text("Skipped chapters will not be imported. You can undo this change.")
        }
    }

    private func requestSkip(_ chapters: Set<Int>) {
        guard !chapters.isEmpty else { return }
        skipRequest = chapters
        confirmingSkip = true
    }

    private func chapterRow(_ row: SharedChapterBannerRow) -> some View {
        let playing = model.preview?.pendingID == pendingID && model.preview?.chapter == row.id
        return HStack(spacing: 8) {
            Toggle(isOn: Binding(
                get: { row.selected },
                set: { model.setSelected($0, chapter: row.id, in: pendingID) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(row.title).lineLimit(1)
                        if row.previewed {
                            Image(systemName: "headphones")
                                .foregroundStyle(.secondary)
                                .help("Previewed")
                        }
                        if row.duplicate {
                            Text("Already in playlist")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(detail(row))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .toggleStyle(.checkbox)
            .disabled(!row.isReady || row.held)
            Spacer()
            Button {
                if playing {
                    model.stopPreview()
                } else {
                    model.startPreview(chapter: row.id, in: pendingID)
                }
            } label: {
                Label(playing ? "Stop" : "Preview", systemImage: playing ? "stop.fill" : "play.fill")
            }
            .disabled(!row.isReady)
            .accessibilityIdentifier("previewSharedChapter-\(row.id)")
            Button(row.held ? "Release" : "Keep for Later") {
                model.setHeld(!row.held, chapters: [row.id], in: pendingID)
            }
            Button("Skip…") {
                requestSkip([row.id])
            }
        }
    }

    private func detail(_ row: SharedChapterBannerRow) -> String {
        guard let entry = row.entry else {
            return [row.episodeTitle, row.message].filter { !$0.isEmpty }.joined(separator: ". ")
        }
        let start = SharedChapterPlaylist.timestamp(entry.startTime)
        let end = SharedChapterPlaylist.timestamp(entry.endTime)
        return "\(row.episodeTitle), \(start)–\(end)"
    }
}

struct SharedChapterBannerFooter: View {
    @ObservedObject var alerts: PendingChapterAlertsModel
    @ObservedObject var model: SharedChapterBannerModel
    @State private var showsHeld = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let preview = model.preview {
                HStack(spacing: 8) {
                    Text("Previewing \(preview.title)")
                        .lineLimit(1)
                    ProgressView(value: preview.progress)
                        .frame(maxWidth: 180)
                    Text("\(SharedChapterPlaylist.timestamp(preview.position)) / \(SharedChapterPlaylist.timestamp(preview.end))")
                        .monospacedDigit()
                    Button(preview.paused ? "Continue" : "Pause") {
                        model.togglePreviewPause()
                    }
                    Button("Restart") {
                        model.seekPreview(to: preview.start)
                    }
                    Button("Stop Preview") {
                        model.stopPreview()
                    }
                    Spacer()
                }
            }
            if let error = model.errorText {
                HStack {
                    Text(error).foregroundStyle(.red)
                    Spacer()
                    if model.loadFailed {
                        Button("Back Up and Reset Choices") {
                            model.recoverUnreadableChoices()
                        }
                    } else {
                        Button("Close") { model.clearError() }
                    }
                }
            }
            if let status = model.statusText {
                HStack {
                    Text(status)
                    Spacer()
                    if model.canUndo {
                        Button("Undo") { model.undo() }
                            .accessibilityIdentifier("undoSharedChapterBannerChange")
                    }
                    Button("Done") { model.dismissMessages() }
                }
            }
            if !alerts.hiddenAlerts.isEmpty || !model.importsWithHeldChapters.isEmpty {
                HStack(spacing: 10) {
                    if !alerts.hiddenAlerts.isEmpty {
                        Button("Show \(alerts.hiddenAlerts.count) Hidden Shared Chapter \(alerts.hiddenAlerts.count == 1 ? "Notification" : "Notifications")") {
                            alerts.restoreHiddenNotifications()
                        }
                    }
                    if !model.importsWithHeldChapters.isEmpty {
                        Button(showsHeld ? "Hide Held Chapters" : "Held Shared Chapters") {
                            showsHeld.toggle()
                        }
                    }
                    Spacer()
                }
                .buttonStyle(.borderless)
            }
            if showsHeld {
                ForEach(model.importsWithHeldChapters) { pending in
                    heldGroup(pending)
                }
            }
        }
        .font(.caption)
        .padding(.horizontal, hasContent ? 12 : 0)
        .padding(.vertical, hasContent ? 4 : 0)
    }

    private var hasContent: Bool {
        model.preview != nil || model.errorText != nil || model.statusText != nil
            || !alerts.hiddenAlerts.isEmpty || !model.importsWithHeldChapters.isEmpty
    }

    private func heldGroup(_ pending: PendingChapterPlaylistImport) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(pending.originalPlaylistName).fontWeight(.semibold)
            ForEach(model.rows(for: pending.id).filter { $0.held }) { row in
                HStack {
                    Text("\(row.title) — \(row.episodeTitle)").lineLimit(1)
                    Spacer()
                    Button("Release") {
                        model.setHeld(false, chapters: [row.id], in: pending.id)
                        alerts.restore(pending.id)
                    }
                }
            }
        }
    }
}
