import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

struct ChapterArchiveLauncherButton: View {
    @ObservedObject var player: PlayerViewModel
    @State private var presented = false

    var body: some View {
        Button {
            player.chapterPlaylists.archive.connect(player: player)
            presented = true
        } label: {
            Label("Episode Archive", systemImage: "archivebox")
        }
        .help("Archive episodes while keeping notes and bookmarks")
        .accessibilityIdentifier("openChapterArchive")
        .sheet(isPresented: $presented) {
            ChapterArchiveView(
                player: player,
                model: player.chapterPlaylists.archive,
                close: { presented = false }
            )
        }
    }
}

struct ChapterArchiveView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: ChapterArchiveModel
    let close: () -> Void

    private enum Tab: String, CaseIterable, Identifiable {
        case scan = "Scan"
        case archive = "Archive"
        case history = "History"
        case rules = "Rules"
        var id: String { rawValue }
    }

    @State private var tab: Tab = .scan
    @State private var rules = ChapterArchiveRules()
    @State private var reason: ChapterArchiveReason?
    @State private var query = ""
    @State private var showProtected = true
    @State private var confirmingArchive = false
    @State private var confirmingRecovery = false
    @State private var showRule: ChapterArchiveShowRule?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Episode Archive").font(.title2.weight(.semibold))
                Spacer()
                Button("Done", action: close).keyboardShortcut(.cancelAction)
            }
            if let error = model.errorText {
                HStack {
                    Text(error).foregroundStyle(.red)
                    Spacer()
                    if model.loadFailed {
                        Button("Retry Reading") { model.reload() }
                        Button("Back Up and Reset…") { confirmingRecovery = true }
                    } else {
                        Button("Dismiss") { model.dismissError() }
                    }
                }
                .font(.caption)
            }
            if let status = model.statusText {
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
            Picker("View", selection: $tab) {
                ForEach(Tab.allCases) { value in
                    Text(value.rawValue).tag(value)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch tab {
            case .scan: scanView
            case .archive: archiveView
            case .history: historyView
            case .rules: rulesView
            }
        }
        .padding(16)
        .frame(minWidth: 780, idealWidth: 920, minHeight: 540, idealHeight: 680)
        .onAppear {
            model.connect(player: player)
            rules = model.state.rules
            if model.state.rules.scanOnOpen && !model.loadFailed {
                model.startScan()
            }
        }
        .onDisappear { model.cancelScan() }
        .confirmationDialog("Archive selected episodes?", isPresented: $confirmingArchive, titleVisibility: .visible) {
            Button("Archive \(model.selection.count) Episodes") { model.archiveSelected() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(model.state.rules.removeFromPlaylists
                 ? "Episodes will be hidden and removed from chapter playlists. Audio files, notes, and bookmarks will be kept, and you can restore the episodes later."
                 : "Episodes will be hidden from the library. Audio files, notes, bookmarks, and chapter playlists will be kept.")
        }
        .confirmationDialog("Reset unreadable episode archive?", isPresented: $confirmingRecovery, titleVisibility: .visible) {
            Button("Back Up and Reset", role: .destructive) { model.recoverUnreadableData() }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(item: $showRule) { rule in
            ChapterArchiveShowRuleEditor(
                rule: rule,
                exists: model.state.showRules.contains(where: { $0.id == rule.id }),
                model: model,
                close: { showRule = nil }
            )
        }
    }

    private func matches(_ title: String, _ show: String) -> Bool {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty || SmartChapterPlaylist.contains(title, text) || SmartChapterPlaylist.contains(show, text)
    }

    private var scanView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Search episodes", text: $query).textFieldStyle(.roundedBorder)
                Picker("Reason", selection: $reason) {
                    Text("All Reasons").tag(ChapterArchiveReason?.none)
                    ForEach(ChapterArchiveReason.allCases) { value in
                        Text(value.title).tag(Optional(value))
                    }
                }
                .frame(width: 240)
                Toggle("Show Protected", isOn: $showProtected)
                if model.isScanning {
                    Button("Cancel Scan") { model.cancelScan() }
                } else {
                    Button("Scan") { model.startScan() }
                        .disabled(model.loadFailed)
                }
            }
            if model.isScanning {
                ProgressView(value: Double(model.scannedCount), total: Double(max(1, model.scanTotal))) {
                    Text("Scanning \(model.scannedCount) of \(model.scanTotal)")
                        .font(.caption)
                }
            }
            let visible = model.candidates.filter { candidate in
                matches(candidate.title, candidate.show)
                    && (reason == nil || candidate.reasons.contains(where: { $0 == reason }))
                    && (showProtected || !candidate.isProtected)
            }
            if visible.isEmpty && !model.isScanning {
                Text(model.hasScanned ? "No episodes match these archive rules." : "Scan your library to find completed, old, duplicate, or damaged episodes.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(visible) { candidate in
                    HStack(alignment: .top, spacing: 10) {
                        Toggle("", isOn: Binding(
                            get: { model.selection.contains(candidate.id) },
                            set: { value in
                                if value != model.selection.contains(candidate.id) {
                                    model.toggleSelection(candidate.id)
                                }
                            }
                        ))
                        .labelsHidden()
                        .disabled(candidate.isProtected || model.loadFailed)
                        .accessibilityLabel("Select " + candidate.title)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(candidate.title).lineLimit(1)
                            Text(candidate.show + ", " + ByteCountFormatter.string(fromByteCount: candidate.size, countStyle: .file))
                                .font(.caption).foregroundStyle(.secondary)
                            Text(candidate.details.joined(separator: ". "))
                                .font(.caption).foregroundStyle(.secondary)
                            if candidate.isProtected {
                                Label(candidate.protection.joined(separator: ", "), systemImage: "lock")
                                    .font(.caption).foregroundStyle(.orange)
                            }
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 3) {
                            Text("\(candidate.noteCount) notes, \(candidate.bookmarkCount) bookmarks")
                                .font(.caption).foregroundStyle(.secondary)
                            if model.state.keptIDs.contains(candidate.id) {
                                Button("Stop Keeping") { model.setKept(candidate.id, kept: false) }
                            } else {
                                Button("Keep") { model.setKept(candidate.id, kept: true) }
                            }
                        }
                        .disabled(model.loadFailed)
                    }
                    .padding(.vertical, 3)
                }
            }
            HStack {
                Button("Select All") { model.selectAllEligible() }
                Button("Select None") { model.selection = [] }
                Spacer()
                Text("\(model.selection.count) selected").foregroundStyle(.secondary)
                Button("Archive Selected…") { confirmingArchive = true }
                    .disabled(model.selection.isEmpty || model.isScanning || model.loadFailed)
            }
        }
    }

    private var archiveView: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Search archived episodes", text: $query)
                .textFieldStyle(.roundedBorder)
            let visible = model.state.archived.filter { matches($0.title, $0.show) }
            if visible.isEmpty {
                Text(model.state.archived.isEmpty ? "No archived episodes." : "No archived episodes match your search.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(visible) { episode in
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(episode.notes) { note in
                                Text(note.timeLabel + "  " + note.text)
                                    .textSelection(.enabled)
                            }
                            ForEach(episode.bookmarks) { bookmark in
                                Label(SharedChapterPlaylist.timestamp(bookmark.time) + "  " + bookmark.title, systemImage: "bookmark")
                            }
                            if !episode.playlistEntries.isEmpty {
                                Text("Removed from: " + Array(Set(episode.playlistEntries.map { $0.playlistName })).sorted().joined(separator: ", "))
                                    .foregroundStyle(.secondary)
                            }
                            HStack {
                                Button("Recover Missing Notes") { model.restoreMissingNotes(episode.id) }
                                    .disabled(episode.notes.isEmpty || model.loadFailed)
                                Button("Export Notes…") { export(episode) }
                            }
                        }
                        .font(.caption)
                        .padding(.vertical, 4)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(episode.title)
                                Text("\(episode.show), archived \(episode.archivedAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption).foregroundStyle(.secondary)
                                if !FileManager.default.fileExists(atPath: episode.url.path) {
                                    Text("Audio file is missing").font(.caption).foregroundStyle(.orange)
                                }
                            }
                            Spacer()
                            Button("Restore") { model.restore([episode.id]) }
                                .disabled(model.loadFailed || model.isScanning)
                        }
                    }
                }
            }
        }
    }

    private var historyView: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.state.history.isEmpty {
                Text("No archive history.").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(model.state.history) { item in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.date.formatted(date: .abbreviated, time: .shortened)).font(.headline)
                            Text(item.titles.joined(separator: ", ")).lineLimit(3)
                            Text("\(item.trackIDs.count) archived, \(item.restoredIDs.count) restored")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !item.remainingIDs.isEmpty {
                            Button("Undo Archive") { model.restore(Set(item.remainingIDs)) }
                                .disabled(model.loadFailed || model.isScanning)
                        } else {
                            Text("Restored").foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 3)
                }
            }
            HStack {
                Spacer()
                Button("Clear Restored History") { model.clearRestoredHistory() }
                    .disabled(model.loadFailed || !model.state.history.contains(where: { $0.remainingIDs.isEmpty }))
            }
        }
    }

    private var rulesView: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    GroupBox("Find Episodes") {
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle("Completed episodes", isOn: $rules.includeCompleted)
                            Stepper("Wait \(rules.completedAfterDays) days after completion", value: $rules.completedAfterDays, in: 0...3650)
                                .disabled(!rules.includeCompleted)
                            Toggle("Old episodes", isOn: $rules.includeOld)
                            Stepper("Older than \(rules.oldAfterDays) days", value: $rules.oldAfterDays, in: 1...3650)
                                .disabled(!rules.includeOld)
                            Toggle("Duplicate audio files", isOn: $rules.includeDuplicates)
                            Toggle("Missing, damaged, or unsupported files", isOn: $rules.includeBroken)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(4)
                    }
                    GroupBox("Protection and Archiving") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("The episode currently open in the player is always protected.")
                                .font(.caption).foregroundStyle(.secondary)
                            Toggle("Protect favorites", isOn: $rules.protectFavorites)
                            Toggle("Protect episodes with open questions", isOn: $rules.protectOpenQuestions)
                            Toggle("Protect all episodes with notes or bookmarks", isOn: $rules.protectAnnotated)
                            Toggle("Protect episodes in progress", isOn: $rules.protectInProgress)
                            Stepper("Keep the latest \(rules.keepLatestPerShow) episodes of each show", value: $rules.keepLatestPerShow, in: 0...1000)
                            Toggle("Remove archived episodes from chapter playlists", isOn: $rules.removeFromPlaylists)
                            Toggle("Scan when opening the archive", isOn: $rules.scanOnOpen)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(4)
                    }
                    GroupBox("Shows") {
                        VStack(alignment: .leading, spacing: 8) {
                            if model.shows.isEmpty {
                                Text("No podcast shows in the library.").foregroundStyle(.secondary)
                            }
                            ForEach(model.shows) { show in
                                HStack {
                                    Text(show.name)
                                    Spacer()
                                    if let saved = model.state.showRules.first(where: { $0.id == show.id }) {
                                        Text(saved.keepAll ? "Keep all episodes" : "Completed: \(saved.completedAfterDays) days, old: \(saved.oldAfterDays) days")
                                            .font(.caption).foregroundStyle(.secondary)
                                    } else {
                                        Text("Default rules").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Button("Edit") { showRule = show }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(4)
                    }
                    if !model.state.keptIDs.isEmpty {
                        GroupBox("Episodes Marked to Keep") {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(model.state.keptIDs, id: \.self) { id in
                                    HStack {
                                        Text(player.batchTranscriptChapterTrack(id).map { player.displayTitle(for: $0) } ?? "Unavailable episode")
                                        Spacer()
                                        Button("Stop Keeping") { model.setKept(id, kept: false) }
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(4)
                        }
                    }
                }
            }
            .disabled(model.loadFailed || model.isScanning)
            HStack {
                Button("Reset to Defaults") { rules = ChapterArchiveRules() }
                Spacer()
                Button("Revert") { rules = model.state.rules }
                    .disabled(rules == model.state.rules)
                Button("Save Rules") { model.saveRules(rules) }
                    .disabled(model.loadFailed || model.isScanning || rules == model.state.rules)
            }
        }
    }

    private func export(_ episode: ChapterArchivedEpisode) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        let safe = episode.title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        panel.nameFieldStringValue = safe + ".md"
        if panel.runModal() == .OK, let url = panel.url {
            model.exportArchive(episode.id, to: url)
        }
    }
}

private struct ChapterArchiveShowRuleEditor: View {
    @State var rule: ChapterArchiveShowRule
    let exists: Bool
    @ObservedObject var model: ChapterArchiveModel
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(rule.name).font(.headline)
            Toggle("Keep all episodes of this show", isOn: $rule.keepAll)
            Stepper("Wait \(rule.completedAfterDays) days after completion", value: $rule.completedAfterDays, in: 0...3650)
                .disabled(rule.keepAll)
            Stepper("Older than \(rule.oldAfterDays) days", value: $rule.oldAfterDays, in: 1...3650)
                .disabled(rule.keepAll)
            if let error = model.errorText {
                Text(error).font(.caption).foregroundStyle(.red)
            }
            HStack {
                if exists {
                    Button("Use Default Rules") {
                        if model.removeShowRule(rule.id) { close() }
                    }
                }
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Save") {
                    if model.saveShowRule(rule) { close() }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}
