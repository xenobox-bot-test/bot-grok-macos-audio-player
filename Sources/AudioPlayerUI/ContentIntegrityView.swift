import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

public struct ContentIntegrityView: View {
    @ObservedObject private var model: PlayerViewModel
    @ObservedObject private var integrity: ContentIntegrityModel
    private let onClose: () -> Void
    @State private var pendingAcceptance: ContentIntegrityEntry?

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.integrity = model.contentIntegrity
        self.onClose = onClose
    }

    private var titles: [UUID: String] {
        var result: [UUID: String] = [:]
        for track in model.portableToolTracks {
            result[track.id] = model.displayTitle(for: track)
        }
        return result
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Content Integrity").font(.headline)
                Spacer()
                Button("Close", action: onClose)
                    .keyboardShortcut(.cancelAction)
            }
            Text("Compare audio files with saved SHA-256 baselines to find changes, even when the file size stays the same.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            controls
            Divider()
            content
            messages
        }
        .padding(14)
        .frame(width: 560, height: 600)
        .alert(
            "Accept Current Content?",
            isPresented: Binding(
                get: { pendingAcceptance != nil },
                set: { if !$0 { pendingAcceptance = nil } }
            ),
            presenting: pendingAcceptance
        ) { entry in
            Button("Accept Current Content") {
                integrity.startSavingBaselines(id: entry.id, tracks: model.portableToolTracks, now: model.currentDate())
                pendingAcceptance = nil
            }
            Button("Cancel", role: .cancel) { pendingAcceptance = nil }
        } message: { entry in
            Text("Replace the saved baseline for \(entry.title) with the content currently on disk.")
        }
        .accessibilityIdentifier("contentIntegrityView")
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button("Scan Library") {
                    integrity.startScan(tracks: model.portableToolTracks, titles: titles, now: model.currentDate())
                }
                .disabled(model.portableToolTracks.isEmpty)
                .accessibilityIdentifier("contentIntegrityScan")
                Button("Save New Baselines (\(integrity.unrecordedCount))") {
                    integrity.startSavingBaselines(tracks: model.portableToolTracks, now: model.currentDate())
                }
                .disabled(integrity.unrecordedCount == 0)
                .accessibilityIdentifier("contentIntegritySaveBaselines")
                Spacer()
                Button("Export CSV", action: exportReport)
                    .disabled(integrity.visibleEntries.isEmpty)
            }
            HStack {
                Picker("Show", selection: Binding(
                    get: { integrity.saved.filter },
                    set: { integrity.setFilter($0) }
                )) {
                    ForEach(ContentIntegrityFilter.allCases) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                TextField("Search", text: $integrity.searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
            }
            HStack {
                if let date = integrity.saved.lastScan {
                    Text("Last scan: \(date.formatted(date: .abbreviated, time: .shortened))")
                    Text("\(integrity.attentionCount) need attention")
                } else {
                    Text("Scan the library, then save baselines for the files you want to monitor.")
                }
                Spacer()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            let orphaned = integrity.orphanedBaselineCount(tracks: model.portableToolTracks)
            if orphaned > 0 {
                HStack {
                    Text("\(orphaned) saved baselines belong to removed audio files")
                        .font(.caption)
                    Spacer()
                    Button("Remove Unused Data") {
                        _ = integrity.removeOrphanedData(tracks: model.portableToolTracks)
                    }
                }
            }
        }
        .disabled(integrity.isBusy || integrity.loadFailed)
    }

    private var content: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                if integrity.visibleEntries.isEmpty {
                    Text(integrity.saved.entries.isEmpty ? "No scan results" : "No audio files match this filter")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(integrity.visibleEntries) { entry in
                    row(entry)
                    Divider()
                }
            }
        }
    }

    private func row(_ entry: ContentIntegrityEntry) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top) {
                Image(systemName: icon(for: entry.status))
                    .foregroundStyle(entry.status.needsAttention ? Color.orange : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title).font(.body.weight(.medium)).lineLimit(1)
                    Text(entry.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
                Spacer()
                Text(entry.status.title)
                    .font(.caption)
                    .foregroundStyle(entry.status.needsAttention ? Color.orange : Color.secondary)
            }
            if let detail = entry.detail {
                Text(detail).font(.caption).foregroundStyle(.red)
            }
            DisclosureGroup("Details") {
                VStack(alignment: .leading, spacing: 3) {
                    if let baseline = integrity.saved.baseline(for: entry.id) {
                        Text("Saved \(baseline.recordedAt.formatted(date: .abbreviated, time: .shortened)), \(bytes(baseline.fingerprint.byteCount))")
                        Text(baseline.fingerprint.sha256).textSelection(.enabled)
                        if baseline.path != entry.path {
                            Text("Previous location: \(baseline.path)").textSelection(.enabled)
                        }
                    }
                    if let current = entry.current {
                        Text("Current: \(bytes(current.byteCount))")
                        Text(current.sha256).textSelection(.enabled)
                    }
                }
                .font(.caption.monospaced())
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.caption)

            HStack {
                if entry.status == .unrecorded {
                    Button("Save Baseline") {
                        integrity.startSavingBaselines(id: entry.id, tracks: model.portableToolTracks, now: model.currentDate())
                    }
                }
                if entry.status == .changed || entry.status == .relocated {
                    Button("Accept Current Content") {
                        pendingAcceptance = entry
                    }
                }
                if integrity.canRestore(entry) {
                    Button("Restore from Backup Folder") {
                        restore(entry)
                    }
                }
                Spacer()
                if FileManager.default.fileExists(atPath: entry.path) {
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: entry.path)])
                    }
                }
                if integrity.saved.baseline(for: entry.id) != nil {
                    Button("Forget Baseline") {
                        _ = integrity.removeBaseline(id: entry.id)
                    }
                }
            }
            .controlSize(.small)
            .disabled(integrity.isBusy || integrity.loadFailed)
        }
    }

    private var messages: some View {
        VStack(alignment: .leading, spacing: 6) {
            if integrity.isBusy {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(integrity.isCancelling ? "Cancelling…" : "Working…")
                    Spacer()
                    if integrity.canCancel {
                        Button("Cancel") { integrity.cancel() }
                            .disabled(integrity.isCancelling)
                    }
                }
            }
            if let error = integrity.errorText {
                HStack(alignment: .top) {
                    Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if integrity.loadFailed {
                        Button("Retry or Reset Saved Data") { _ = integrity.recover() }
                            .help("Retry reading saved data. If it is still unreadable, keep a backup and reset it")
                    } else {
                        Button("Dismiss") { integrity.dismissError() }
                    }
                }
            }
            if let status = integrity.statusText {
                Text(status).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let preserved = integrity.lastPreservedFile {
                Button("Show Previous File in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([preserved])
                }
            }
        }
        .font(.caption)
    }

    private func restore(_ entry: ContentIntegrityEntry) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Find and Restore"
        panel.message = "Choose a backup folder. Only a file matching the saved original content will be restored."
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        integrity.startRestore(id: entry.id, from: folder, player: model)
    }

    private func exportReport() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "Content Integrity.csv"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        _ = integrity.exportReport(to: url, tracks: model.portableToolTracks)
    }

    private func icon(for status: ContentIntegrityStatus) -> String {
        switch status {
        case .unchanged: return "checkmark.circle"
        case .unrecorded: return "circle.dashed"
        case .changed: return "exclamationmark.triangle"
        case .missing: return "questionmark.folder"
        case .unreadable: return "xmark.octagon"
        case .relocated: return "folder"
        }
    }

    private func bytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }
}
