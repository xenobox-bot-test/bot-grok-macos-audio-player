import AppKit
import SwiftUI
import AudioPlayerCore

public struct PortableBundleView: View {
    @ObservedObject private var model: PlayerViewModel
    @ObservedObject private var bundle: PortableBundleModel
    private let onClose: () -> Void
    @State private var folderName = ""
    @State private var limitText = "0"
    @State private var search = ""
    @State private var localError: String?

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.bundle = model.portableBundles
        self.onClose = onClose
    }

    private var tracks: [AudioTrack] { model.portableToolTracks }

    private var visibleTracks: [AudioTrack] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return tracks }
        return tracks.filter {
            model.displayTitle(for: $0).localizedCaseInsensitiveContains(query)
                || $0.displayArtist.localizedCaseInsensitiveContains(query)
                || ($0.album ?? "").localizedCaseInsensitiveContains(query)
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Portable Audio Bundle").font(.headline)
                Spacer()
                Button("Close", action: onClose)
                    .keyboardShortcut(.cancelAction)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    settings
                    Divider()
                    selection
                    Divider()
                    preview
                    Divider()
                    history
                }
                .padding(.trailing, 4)
            }
            messages
        }
        .padding(14)
        .frame(width: 540, height: 620)
        .onAppear { syncDrafts() }
        .onChange(of: bundle.loadFailed) { failed in
            if !failed { syncDrafts() }
        }
        .accessibilityIdentifier("portableBundleView")
    }

    private func syncDrafts() {
        folderName = bundle.saved.options.folderName
        limitText = String(bundle.saved.options.maximumMegabytes)
    }

    private func option<Value>(_ keyPath: WritableKeyPath<PortableBundleOptions, Value>) -> Binding<Value> {
        Binding(
            get: { bundle.saved.options[keyPath: keyPath] },
            set: { value in
                var options = bundle.saved.options
                options[keyPath: keyPath] = value
                _ = bundle.updateOptions(options)
            }
        )
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Copy audio and transcripts into a new folder with a playlist. Original files stay where they are.")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("Bundle folder name", text: $folderName)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("portableBundleName")
            Toggle("Group files by show", isOn: option(\.groupByShow))
            Toggle("Include transcript files", isOn: option(\.includeTranscripts))
            Toggle("Skip unavailable audio files", isOn: option(\.skipUnavailable))
            HStack {
                Text("Size limit in MB")
                TextField("0", text: $limitText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 90)
                Text("0 means no limit")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .disabled(bundle.isBusy || bundle.loadFailed)
    }

    private var selection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Episodes").font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(bundle.selectedIDs.count) selected")
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button("Current") {
                    bundle.select(model.currentTrack.map { [$0] } ?? [])
                }
                .disabled(model.currentTrack == nil)
                Button("Queue") { bundle.select(model.queue) }
                    .disabled(model.queue.isEmpty)
                Button("Favorites") { bundle.select(model.favoriteTracks) }
                    .disabled(model.favoriteTracks.isEmpty)
                Button("All") { bundle.select(tracks) }
                    .disabled(tracks.isEmpty)
                Button("Clear") { bundle.select([]) }
                    .disabled(bundle.selectedIDs.isEmpty)
            }
            TextField("Search episodes", text: $search)
                .textFieldStyle(.roundedBorder)
            if tracks.isEmpty {
                Text("Import audio files to create a portable bundle")
                    .foregroundStyle(.secondary)
            } else if visibleTracks.isEmpty {
                Text("No episodes match your search")
                    .foregroundStyle(.secondary)
            } else {
                LazyVStack(alignment: .leading, spacing: 5) {
                    ForEach(visibleTracks) { track in
                        Toggle(isOn: Binding(
                            get: { bundle.selectedIDs.contains(track.id) },
                            set: { selected in
                                if selected != bundle.selectedIDs.contains(track.id) {
                                    bundle.toggle(track.id)
                                }
                            }
                        )) {
                            HStack {
                                Text(model.displayTitle(for: track)).lineLimit(1)
                                Spacer()
                                Text(TimeFormatting.clock(track.duration))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .toggleStyle(.checkbox)
                    }
                }
            }
            if !bundle.selectedIDs.isEmpty {
                DisclosureGroup("Bundle Order") {
                    ForEach(Array(bundle.selectedIDs.enumerated()), id: \.element) { index, id in
                        HStack {
                            Text("\(index + 1).")
                                .monospacedDigit()
                            Text(model.displayTitle(forTrackID: id) ?? "Unavailable episode")
                                .lineLimit(1)
                            Spacer()
                            Button {
                                bundle.move(id, by: -1)
                            } label: {
                                Image(systemName: "arrow.up")
                            }
                            .disabled(index == 0)
                            .help("Move up")
                            Button {
                                bundle.move(id, by: 1)
                            } label: {
                                Image(systemName: "arrow.down")
                            }
                            .disabled(index == bundle.selectedIDs.count - 1)
                            .help("Move down")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
        .disabled(bundle.isBusy || bundle.loadFailed)
    }

    private var draftsChanged: Bool {
        folderName.trimmingCharacters(in: .whitespacesAndNewlines) != bundle.saved.options.folderName
            || Int(limitText.trimmingCharacters(in: .whitespacesAndNewlines)) != bundle.saved.options.maximumMegabytes
    }

    private func prepare() {
        localError = nil
        do {
            let name = try PortableAudioBundle.validatedFolderName(folderName)
            guard let limit = Int(limitText.trimmingCharacters(in: .whitespacesAndNewlines)),
                  (0...1_000_000).contains(limit) else {
                throw PortableBundleError.invalidSizeLimit
            }
            var options = bundle.saved.options
            options.folderName = name
            options.maximumMegabytes = limit
            guard bundle.updateOptions(options) else { return }
            folderName = name
            _ = bundle.prepare(tracks: tracks, title: { model.displayTitle(for: $0) })
        } catch {
            localError = error.localizedDescription
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Preview").font(.subheadline.weight(.semibold))
                Spacer()
                Button("Preview Bundle", action: prepare)
                    .disabled(bundle.isBusy || bundle.loadFailed || bundle.selectedIDs.isEmpty)
                    .accessibilityIdentifier("portableBundlePreview")
            }
            if let plan = bundle.plan {
                Text("\(plan.folderName): \(plan.items.count) audio files, \(byteText(plan.totalBytes))")
                ForEach(plan.items) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.audioPath).font(.caption)
                        if let transcript = item.transcriptPath {
                            Text(transcript).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                ForEach(plan.unavailable) { issue in
                    Label("\(issue.title): \(issue.reason)", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                ForEach(plan.transcriptWarnings) { issue in
                    Label("\(issue.title): \(issue.reason)", systemImage: "doc.badge.ellipsis")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if draftsChanged {
                    Text("Settings changed. Preview the bundle again before copying.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Button("Choose Destination and Copy", action: chooseDestination)
                    .disabled(bundle.isBusy || bundle.loadFailed || draftsChanged || plan.blockingError != nil)
                    .accessibilityIdentifier("portableBundleExport")
            } else {
                Text("Preview the selected episodes to see file names and total size.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Previous Bundles").font(.subheadline.weight(.semibold))
                Spacer()
                Button("Verify Another Bundle") {
                    if let folder = chooseFolder(prompt: "Verify") {
                        bundle.startVerification(folder)
                    }
                }
                .disabled(bundle.isBusy)
            }
            if bundle.saved.history.isEmpty {
                Text("No bundles created yet").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(bundle.saved.history) { record in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(record.name).lineLimit(1)
                        Text("\(record.trackCount) audio files, \(byteText(record.byteCount)), \(record.createdAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if record.skippedCount > 0 {
                            Text("\(record.skippedCount) unavailable files skipped")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("Verify") { bundle.startVerification(record.folder) }
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([record.folder])
                    }
                    .disabled(!FileManager.default.fileExists(atPath: record.folder.path))
                    Button {
                        _ = bundle.removeHistory(record.id)
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .help("Remove from history without deleting the bundle")
                    .disabled(bundle.loadFailed)
                }
                .disabled(bundle.isBusy)
            }
            if let report = bundle.verification {
                Text("Verification: \(report.folder.lastPathComponent)")
                    .font(.subheadline.weight(.semibold))
                ForEach(report.entries) { entry in
                    HStack(alignment: .top) {
                        Image(systemName: entry.status == .intact ? "checkmark.circle" : "exclamationmark.triangle")
                            .foregroundStyle(entry.status == .intact ? Color.green : Color.orange)
                        VStack(alignment: .leading) {
                            Text(entry.path).font(.caption)
                            if let detail = entry.detail {
                                Text(detail).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Text(entry.status.title).font(.caption)
                    }
                }
            }
        }
    }

    private var messages: some View {
        VStack(alignment: .leading, spacing: 6) {
            if bundle.isBusy {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(bundle.isCancelling ? "Cancelling…" : "Working…")
                    Spacer()
                    Button("Cancel") { bundle.cancel() }
                        .disabled(bundle.isCancelling)
                }
            }
            if let error = localError ?? bundle.errorText {
                HStack(alignment: .top) {
                    Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if bundle.loadFailed {
                        Button("Retry or Reset Saved Settings") {
                            if bundle.recover() { syncDrafts() }
                        }
                        .help("Retry reading saved settings. If they are still unreadable, keep a backup and reset them")
                    } else {
                        Button("Dismiss") {
                            localError = nil
                            bundle.dismissError()
                        }
                    }
                }
            }
            if let status = bundle.statusText {
                Text(status).foregroundStyle(.secondary)
            }
        }
        .font(.caption)
    }

    private func chooseFolder(prompt: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = prompt
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    private func chooseDestination() {
        guard let folder = chooseFolder(prompt: "Copy Here") else { return }
        bundle.startExport(
            tracks: tracks,
            to: folder,
            now: model.currentDate(),
            title: { model.displayTitle(for: $0) }
        )
    }

    private func byteText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
