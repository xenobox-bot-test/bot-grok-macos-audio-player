import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

struct LibraryBackupLauncherButton: View {
    @ObservedObject var player: PlayerViewModel
    @State private var presented = false

    var body: some View {
        Button {
            player.chapterPlaylists.libraryBackup.connect(player: player)
            presented = true
        } label: {
            Label("Backup & Restore", systemImage: "externaldrive.badge.timemachine")
        }
        .help("Back up, compare, migrate, and restore your podcast library data")
        .accessibilityIdentifier("openLibraryBackup")
        .sheet(isPresented: $presented) {
            LibraryBackupView(player: player, model: player.chapterPlaylists.libraryBackup, close: { presented = false })
        }
    }
}

struct LibraryBackupView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: LibraryBackupModel
    let close: () -> Void

    @State private var newName = "Podcast Library Backup"
    @State private var renameText = ""
    @State private var renaming: LibraryBackupListing?
    @State private var deleting: LibraryBackupListing?
    @State private var confirmingRestore = false
    @State private var showSettings = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Library Backup & Restore").font(.title2.weight(.semibold))
                Spacer()
                Button("Import Backup", action: importBackup)
                Button {
                    showSettings.toggle()
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
                Button("Done", action: close).keyboardShortcut(.cancelAction)
            }
            messages
            if showSettings {
                LibraryBackupSettingsView(model: model)
                Divider()
            }
            HSplitView {
                sidebar
                    .frame(minWidth: 270, idealWidth: 310, maxWidth: 420)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if let archive = model.selectedArchive {
                            restoreContent(archive)
                        } else {
                            createContent
                        }
                    }
                    .padding(.leading, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minWidth: 430)
            }
        }
        .padding(18)
        .frame(minWidth: 820, minHeight: 600)
        .onAppear { model.refresh() }
        .alert("Restore this backup?", isPresented: $confirmingRestore) {
            Button("Cancel", role: .cancel) {}
            Button("Restore", role: .destructive) { model.restore() }
        } message: {
            Text("The selected sections will be changed as shown in the preview. A safety backup of the current readable data will be created first.")
        }
        .alert(
            "Delete this backup?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { listing in
            Button("Cancel", role: .cancel) { deleting = nil }
            Button("Delete", role: .destructive) {
                model.delete(listing.id)
                deleting = nil
            }
        } message: { _ in
            Text("Only this backup will be deleted. Your current library will not change.")
        }
        .sheet(item: $renaming) { listing in
            VStack(alignment: .leading, spacing: 12) {
                Text("Rename Backup").font(.headline)
                TextField("Backup name", text: $renameText)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Spacer()
                    Button("Cancel") { renaming = nil }
                    Button("Save") {
                        model.rename(listing.id, to: renameText)
                        renaming = nil
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(20)
            .frame(width: 380)
        }
    }

    @ViewBuilder
    private var messages: some View {
        if let error = model.errorText {
            HStack(alignment: .top) {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                Spacer()
                Button("Dismiss") { model.dismissMessages() }
            }
        }
        if model.needsRecovery {
            Button("Recover Interrupted Restore") { model.recoverInterruptedRestore() }
        }
        if model.preferencesFailed {
            Button("Reset Unreadable Backup Settings") { model.resetPreferences() }
        }
        if let status = model.statusText {
            Text(status).font(.callout).foregroundStyle(.secondary)
        }
        if !model.isAvailable {
            Text("Library storage is not available.").foregroundStyle(.orange)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                model.clearSelection()
            } label: {
                Label("New Backup", systemImage: "plus.circle")
            }
            if model.undoBackupID != nil {
                Button {
                    model.prepareUndo()
                } label: {
                    Label("Preview Undo of Last Restore", systemImage: "arrow.uturn.backward")
                }
            }
            Divider()
            if model.listings.isEmpty {
                Text("No backups yet").foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(model.listings) { listing in
                            listingRow(listing)
                        }
                    }
                }
            }
        }
        .padding(.trailing, 8)
    }

    private func listingRow(_ listing: LibraryBackupListing) -> some View {
        Button {
            model.select(listing.id)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(listing.archive?.name ?? "Damaged Backup")
                        .fontWeight(.medium)
                        .lineLimit(1)
                    Spacer()
                    if listing.archive?.automatic == true {
                        Image(systemName: "clock.arrow.circlepath")
                            .help("Automatic backup")
                    }
                }
                Text(listing.modifiedAt, format: .dateTime.year().month().day().hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let problem = listing.problem {
                    Text(problem).font(.caption).foregroundStyle(.red).lineLimit(3)
                } else if let archive = listing.archive {
                    Text("\(archive.entries.count) sections")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(model.selectedArchive?.id == listing.id ? Color.accentColor.opacity(0.16) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let archive = listing.archive {
                Button("Export…") { exportBackup(archive) }
                Button("Rename…") {
                    renameText = archive.name
                    renaming = listing
                }
            }
            Button("Delete…", role: .destructive) { deleting = listing }
        }
    }

    private var createContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Create a Backup").font(.title3.weight(.semibold))
            Text("Backups include saved chapter data and settings. Original audio files are not copied.")
                .foregroundStyle(.secondary)
            TextField("Backup name", text: $newName)
                .textFieldStyle(.roundedBorder)
            HStack {
                Button("Select All") { model.backupSelection = Set(LibraryBackupSection.allCases) }
                Button("Select None") { model.backupSelection = [] }
            }
            ForEach(LibraryBackupSection.allCases) { section in
                Toggle(section.title, isOn: Binding(
                    get: { model.backupSelection.contains(section) },
                    set: { enabled in
                        if enabled { model.backupSelection.insert(section) }
                        else { model.backupSelection.remove(section) }
                    }
                ))
            }
            HStack {
                Button("Create Backup") {
                    if let id = model.createBackup(name: newName) {
                        model.select(id)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(
                    !model.isAvailable || model.backupSelection.isEmpty ||
                    newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                )
                Button("Remember Selection") { model.rememberBackupSelection() }
            }
        }
    }

    @ViewBuilder
    private func restoreContent(_ archive: LibraryBackupArchive) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(archive.name).font(.title3.weight(.semibold))
                Text("Created \(archive.createdAt.formatted(date: .abbreviated, time: .shortened))")
                    .foregroundStyle(.secondary)
                Label("Integrity verified", systemImage: "checkmark.shield")
                    .foregroundStyle(.green)
                if model.migrated {
                    Text("This version 1 backup was converted to the current format.")
                        .font(.caption)
                }
            }
            HStack {
                Button("Export…") { exportBackup(archive) }
                Button("Rename…") {
                    renameText = archive.name
                    renaming = model.listings.first { $0.id == archive.id }
                }
                Button("Verify Again") { model.select(archive.id) }
            }
            Divider()
            Text("Sections to Restore").font(.headline)
            ForEach(archive.sections) { section in
                Toggle(section.title, isOn: Binding(
                    get: { model.restoreSelection.contains(section) },
                    set: { enabled in
                        if enabled { model.restoreSelection.insert(section) }
                        else { model.restoreSelection.remove(section) }
                    }
                ))
            }
            Picker("Restore method", selection: $model.mode) {
                ForEach(LibraryBackupMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            if model.mode == .replace {
                Text("Replacing removes current items in the selected sections that are not in the backup.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if !model.missingEpisodes.isEmpty {
                migrationContent
            }
            if model.hasActiveChapterPlayback {
                HStack {
                    Text("Stop chapter playback before restoring.").foregroundStyle(.orange)
                    Button("Stop Chapter Playback") { model.stopChapterPlayback() }
                }
            }
            HStack {
                Button("Preview Changes") { model.previewRestore() }
                    .disabled(model.restoreSelection.isEmpty || model.needsRecovery)
                Spacer()
                if model.plan != nil {
                    Button("Restore Selected Sections") { confirmingRestore = true }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.needsRecovery)
                }
            }
            if let plan = model.plan {
                preview(plan)
            }
        }
    }

    private var migrationContent: some View {
        GroupBox("Move to Episodes in This Library") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Some episodes from this backup are not in your library. Choose the corresponding episodes to move their saved data.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Match Episodes Automatically") { model.suggestEpisodeMapping() }
                ForEach(model.missingEpisodes) { episode in
                    Picker(episode.title, selection: Binding<UUID?>(
                        get: { model.mapping[episode.id] },
                        set: { value in
                            if let value { model.mapping[episode.id] = value }
                            else { model.mapping.removeValue(forKey: episode.id) }
                        }
                    )) {
                        Text("Keep Original Episode").tag(UUID?.none)
                        ForEach(migrationTargets) { track in
                            Text(player.displayTitle(for: track)).tag(Optional(track.id))
                        }
                    }
                }
            }
            .padding(4)
        }
    }

    private var migrationTargets: [AudioTrack] {
        let existing = Set(model.sourceEpisodes.map { $0.id })
        return model.tracks.filter { !existing.contains($0.id) }
    }

    @ViewBuilder
    private func preview(_ plan: LibraryBackupPlan) -> some View {
        ForEach(Array(plan.warnings.enumerated()), id: \.offset) { warning in
            Label(warning.element, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
        }
        ForEach(plan.sections) { section in
            DisclosureGroup {
                if section.differences.isEmpty {
                    Text("No changes").foregroundStyle(.secondary)
                } else {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(section.differences.prefix(200)) { difference in
                            HStack(alignment: .top) {
                                Text(difference.kind.rawValue)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(color(difference.kind))
                                    .frame(width: 65, alignment: .leading)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(difference.label)
                                    Text(difference.detail).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        if section.differences.count > 200 {
                            Text("\(section.differences.count - 200) more changes")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } label: {
                HStack {
                    Text(section.section.title).fontWeight(.medium)
                    Spacer()
                    Text("\(section.differences.count) changes").foregroundStyle(.secondary)
                }
            }
        }
    }

    private func color(_ kind: LibraryBackupDifference.Kind) -> Color {
        switch kind {
        case .added: return .green
        case .removed: return .red
        case .changed: return .orange
        }
    }

    private func importBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            model.importBackup(from: url)
        }
    }

    private func exportBackup(_ archive: LibraryBackupArchive) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        let safe = archive.name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        panel.nameFieldStringValue = safe + ".json"
        if panel.runModal() == .OK, let url = panel.url {
            model.exportBackup(archive.id, to: url)
        }
    }
}

private struct LibraryBackupSettingsView: View {
    @ObservedObject var model: LibraryBackupModel
    @State private var draft = LibraryBackupPreferences()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Create automatic backups when the app starts or this screen opens", isOn: $draft.automaticBackupEnabled)
            HStack {
                Stepper("Every \(draft.automaticIntervalDays) days", value: $draft.automaticIntervalDays, in: 1...90)
                    .disabled(!draft.automaticBackupEnabled)
                Stepper("Keep \(draft.keepAutomaticBackups) automatic backups", value: $draft.keepAutomaticBackups, in: 1...100)
            }
            Picker("Default restore method", selection: $draft.defaultMode) {
                ForEach(LibraryBackupMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            HStack {
                Text("Manual backups are kept until you delete them.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Save Settings") {
                    var next = model.preferences
                    next.automaticBackupEnabled = draft.automaticBackupEnabled
                    next.automaticIntervalDays = draft.automaticIntervalDays
                    next.keepAutomaticBackups = draft.keepAutomaticBackups
                    next.defaultMode = draft.defaultMode
                    model.savePreferences(next)
                }
                .disabled(model.preferencesFailed)
            }
        }
        .onAppear { draft = model.preferences }
    }
}
