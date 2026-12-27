import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

struct ChapterPlaylistAudioExportButton: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var playlists: ChapterPlaylistModel
    @State private var exporter: ChapterPlaylistAudioExportModel?
    @State private var presented = false

    var body: some View {
        Button {
            guard let playlist = playlists.saved.selected else { return }
            exporter = ChapterPlaylistAudioExportModel(playlist: playlist, player: player)
            presented = true
        } label: {
            Label("Export Audio", systemImage: "square.and.arrow.up")
        }
        .disabled(playlists.saved.selected?.entries.isEmpty ?? true)
        .help("Save this chapter playlist as audio to listen to on another device")
        .accessibilityIdentifier("exportChapterPlaylistAudio")
        .sheet(isPresented: $presented, onDismiss: {
            exporter?.close()
            exporter = nil
        }) {
            if let exporter {
                ChapterPlaylistAudioExportView(exporter: exporter, playlists: playlists)
            }
        }
    }
}

struct ChapterPlaylistAudioExportView: View {
    @ObservedObject var exporter: ChapterPlaylistAudioExportModel
    @ObservedObject var playlists: ChapterPlaylistModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Export Chapter Playlist Audio")
                        .font(.title2.bold())
                    Text(exporter.playlist.name)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button("Check Files Again") {
                    exporter.reloadPlaylist()
                }
                .disabled(exporter.isExporting)
            }

            if exporter.sourcePlaylistChanged {
                HStack {
                    Label("The saved playlist changed after this export window opened.", systemImage: "info.circle")
                    Spacer()
                    Button("Use Updated Playlist") {
                        exporter.reloadPlaylist()
                    }
                    .disabled(exporter.isExporting)
                }
                .font(.callout)
            }

            HStack(alignment: .top, spacing: 16) {
                chapterSelection
                    .frame(minWidth: 300, maxWidth: .infinity)
                settings
                    .frame(width: 310)
            }
            .disabled(exporter.isExporting)

            Divider()
            summary
            status
            HStack {
                Button("Save Chapter List") {
                    saveChapterList()
                }
                .disabled(exporter.isPreparing || exporter.isExporting || (exporter.plan?.segments.isEmpty ?? true))
                Spacer()
                if exporter.isExporting {
                    Button("Cancel Export") {
                        exporter.cancelExport()
                    }
                    .accessibilityIdentifier("cancelChapterPlaylistExport")
                } else {
                    Button("Close") {
                        exporter.close()
                        dismiss()
                    }
                    .keyboardShortcut(.cancelAction)
                }
                Button("Export") {
                    chooseDestination()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!exporter.canExport)
                .accessibilityIdentifier("confirmChapterPlaylistExport")
            }
        }
        .padding(18)
        .frame(minWidth: 720, idealWidth: 780, minHeight: 540, idealHeight: 600)
        .onAppear {
            exporter.prepare()
        }
        .onChange(of: exporter.options) { _ in
            exporter.prepare()
        }
        .onDisappear {
            exporter.close()
        }
        .interactiveDismissDisabled(exporter.isExporting)
    }

    private var chapterSelection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Chapters to Export")
                    .font(.headline)
                Spacer()
                Button("Select All") {
                    exporter.options.excludedEntryIDs = []
                }
                Button("Select None") {
                    exporter.options.excludedEntryIDs = Set(exporter.playlist.entries.map { $0.id })
                }
            }
            List(exporter.entriesInScope()) { entry in
                chapterRow(entry)
            }
            .listStyle(.inset)
        }
    }

    private func chapterRow(_ entry: ChapterPlaylistEntry) -> some View {
        let included = !exporter.options.excludedEntryIDs.contains(entry.id)
        let issue = exporter.plan?.issues.first(where: { $0.id == entry.id })
        let segment = exporter.plan?.segments.first(where: { $0.id == entry.id })
        return HStack(alignment: .top, spacing: 8) {
            Toggle(isOn: Binding(
                get: { included },
                set: { exporter.setIncluded($0, entryID: entry.id) }
            )) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.title)
                        .lineLimit(1)
                    Text(entry.episodeTitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let issue {
                        Label(issue.reason, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .toggleStyle(.checkbox)
            Spacer()
            if let segment {
                VStack(alignment: .trailing, spacing: 3) {
                    if exporter.options.layout == .combined {
                        Text(TimeFormatting.clock(segment.outputStart))
                            .monospacedDigit()
                    }
                    Text("Length \(TimeFormatting.clock(segment.duration))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
        .padding(.vertical, 3)
    }

    private var settings: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Export Settings")
                    .font(.headline)
                Picker("Save as", selection: $exporter.options.layout) {
                    ForEach(ChapterPlaylistAudioLayout.allCases) { layout in
                        Text(layout.title).tag(layout)
                    }
                }
                Picker("Format", selection: $exporter.options.format) {
                    ForEach(ChapterPlaylistAudioFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
                Picker("Range", selection: $exporter.options.remainingOnly) {
                    Text("Entire playlist").tag(false)
                    Text("From saved listening position").tag(true)
                        .disabled(exporter.playlist.checkpoint == nil)
                }
                if exporter.playlist.checkpoint == nil {
                    Text("Play this playlist to save a listening position.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Divider()
                Toggle("Apply saved chapter speeds", isOn: $exporter.options.applyChapterSpeeds)
                Text(exporter.options.applyChapterSpeeds
                     ? "Chapters with a saved speed keep that speed without changing voice pitch. Other chapters use normal speed."
                     : "All chapters are exported at their original speed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle("Balance volume between chapters", isOn: $exporter.options.balanceVolume)
                Divider()
                if exporter.options.layout == .combined {
                    Stepper(
                        "Pause between chapters: \(String(format: "%.1f", exporter.options.pauseSeconds)) s",
                        value: $exporter.options.pauseSeconds,
                        in: 0...10,
                        step: 0.5
                    )
                }
                Stepper(
                    "Fade each chapter: \(String(format: "%.1f", exporter.options.fadeSeconds)) s",
                    value: $exporter.options.fadeSeconds,
                    in: 0...3,
                    step: 0.5
                )
                Divider()
                Toggle("Skip unavailable chapters", isOn: $exporter.options.skipUnavailable)
                Text("Your original episodes and saved playlist remain unchanged.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.trailing, 6)
        }
    }

    @ViewBuilder
    private var summary: some View {
        if exporter.isPreparing {
            HStack {
                ProgressView().controlSize(.small)
                Text("Checking audio files")
            }
        } else if let plan = exporter.plan {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(plan.segments.count) \(plan.segments.count == 1 ? "chapter" : "chapters"), \(TimeFormatting.clock(plan.duration)), approximately \(ByteCountFormatter.string(fromByteCount: plan.estimatedBytes, countStyle: .file))")
                    .font(.callout.weight(.medium))
                    .accessibilityIdentifier("chapterPlaylistExportSummary")
                if !plan.issues.isEmpty {
                    Text(plan.options.skipUnavailable
                         ? "Unavailable chapters will be left out of this export."
                         : "Some chapters are unavailable. Exclude them or turn on Skip unavailable chapters.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else if plan.segments.isEmpty {
                    Text("Select at least one chapter to export.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        if exporter.isExporting {
            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: exporter.progress)
                Text("\(exporter.statusText ?? "Exporting audio") \(Int(exporter.progress * 100))%")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else if let status = exporter.statusText {
            Text(status)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        if let error = exporter.errorText {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let result = exporter.result {
            HStack {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([result.destination])
                }
                if result.audio.count == 1 {
                    ShareLink(item: result.audio[0].url) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                } else {
                    Menu("Share") {
                        ForEach(result.audio) { audio in
                            ShareLink(audio.title, item: audio.url)
                        }
                    }
                    .fixedSize()
                }
                Spacer()
                Button(exporter.libraryTrackIDs.isEmpty ? "Add to Library" : "Added to Library") {
                    _ = exporter.addToLibrary()
                }
                .disabled(!exporter.libraryTrackIDs.isEmpty)
                .accessibilityIdentifier("addExportedChapterPlaylistToLibrary")
                Button("Play") {
                    exporter.playExported()
                }
            }
        }
    }

    private func chooseDestination() {
        guard let plan = exporter.plan, exporter.canExport else { return }
        switch plan.options.layout {
        case .combined:
            let panel = NSSavePanel()
            panel.title = "Export Chapter Playlist Audio"
            panel.prompt = "Export"
            panel.canCreateDirectories = true
            if let type = UTType(filenameExtension: plan.options.format.fileExtension) {
                panel.allowedContentTypes = [type]
            }
            panel.nameFieldStringValue = plan.suggestedFileName
            if panel.runModal() == .OK, let url = panel.url {
                _ = exporter.export(to: url)
            }
        case .separate:
            let panel = NSOpenPanel()
            panel.title = "Choose Where to Save Chapter Audio"
            panel.message = "A new folder named \(plan.suggestedFileName) will contain one audio file for each chapter."
            panel.prompt = "Export Here"
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.canCreateDirectories = true
            panel.allowsMultipleSelection = false
            if panel.runModal() == .OK, let folder = panel.url {
                let manager = FileManager.default
                var destination = folder.appendingPathComponent(plan.suggestedFileName, isDirectory: true)
                var number = 2
                while manager.fileExists(atPath: destination.path) {
                    destination = folder.appendingPathComponent("\(plan.suggestedFileName) \(number)", isDirectory: true)
                    number += 1
                }
                _ = exporter.export(to: destination)
            }
        }
    }

    private func saveChapterList() {
        guard let plan = exporter.plan else { return }
        let panel = NSSavePanel()
        panel.title = "Save Chapter List"
        panel.allowedContentTypes = [.plainText]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = ChapterPlaylistAudioPlan.safeFileName(plan.name) + " Chapters.txt"
        if panel.runModal() == .OK, let url = panel.url {
            _ = exporter.saveChapterList(to: url)
        }
    }
}
