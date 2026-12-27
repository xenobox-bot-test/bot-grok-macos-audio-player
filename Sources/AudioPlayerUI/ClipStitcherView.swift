import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

public struct ClipStitcherView: View {
    @ObservedObject private var model: PlayerViewModel
    @ObservedObject private var stitcher: ClipStitcherModel
    private let onClose: () -> Void
    @State private var newTitle = ""
    @State private var confirmsDelete = false
    @State private var editingID: UUID?
    @State private var editTitle = ""
    @State private var editStart = ""
    @State private var editEnd = ""
    @State private var editGain = 1.0
    @State private var editTransition = ""
    @State private var splitTime = ""
    @State private var customTrackID: UUID?
    @State private var customTitle = ""
    @State private var customStart = "0"
    @State private var customEnd = "15"
    @State private var settingsTitle = ""
    @State private var transition: StitchTransition = .crossfade
    @State private var transitionSeconds = 0.5
    @State private var maximumMinutes = 30.0
    @State private var exportFormat: StitchExportFormat = .manifest

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.stitcher = model.clipStitcher
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Clip Stitcher").font(.headline)
                Spacer()
                Button("Undo") { _ = stitcher.undo() }
                    .disabled(stitcher.undoStack.isEmpty || stitcher.loadFailed)
                Button("Close") {
                    stitcher.stopPreview()
                    onClose()
                }
                .keyboardShortcut(.cancelAction)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    projects
                    if let project = stitcher.project {
                        Divider()
                        settings()
                        Divider()
                        timeline(project)
                        Divider()
                        sourceList
                        Divider()
                        customClip
                        Divider()
                        exports
                    } else {
                        Text("Create a reel, then combine bookmarks and transcript quotes from different episodes.")
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.trailing, 4)
                .disabled(stitcher.loadFailed)
            }
            messages
        }
        .padding(14)
        .frame(width: 680, height: 720)
        .onAppear {
            stitcher.open(player: model)
            customTrackID = model.currentTrack?.id ?? model.portableToolTracks.first?.id
            loadSettings()
        }
        .onDisappear { stitcher.stopPreview() }
        .onChange(of: stitcher.saved.selectedProjectID) { _ in
            editingID = nil
            loadSettings()
        }
        .onChange(of: stitcher.project) { _ in
            loadSettings()
        }
        .confirmationDialog("Delete this reel?", isPresented: $confirmsDelete) {
            Button("Delete Reel", role: .destructive) { _ = stitcher.deleteProject() }
            Button("Cancel", role: .cancel) {}
        }
        .accessibilityIdentifier("clipStitcherView")
    }

    private var projects: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if !stitcher.saved.projects.isEmpty {
                    Picker("Reel", selection: Binding<UUID?>(
                        get: { stitcher.saved.selectedProjectID },
                        set: { if let id = $0 { _ = stitcher.selectProject(id) } }
                    )) {
                        ForEach(stitcher.saved.projects) { project in
                            Text(project.title).tag(Optional(project.id))
                        }
                    }
                    Button("Duplicate") { _ = stitcher.duplicateProject() }
                    Button(role: .destructive) {
                        confirmsDelete = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .help("Delete this reel")
                }
                Spacer()
                Button("Import Manifest", action: importManifest)
            }
            HStack {
                TextField("New reel title", text: $newTitle)
                    .textFieldStyle(.roundedBorder)
                Button("Create Reel") {
                    if stitcher.createProject(newTitle) {
                        newTitle = ""
                    }
                }
                .disabled(newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private func settings() -> some View {
        DisclosureGroup("Reel Settings") {
            VStack(alignment: .leading, spacing: 8) {
                TextField("Reel title", text: $settingsTitle)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Picker("Transition", selection: $transition) {
                        ForEach(StitchTransition.allCases) { value in
                            Text(value.title).tag(value)
                        }
                    }
                    TextField("Seconds", value: $transitionSeconds, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 70)
                    Text("seconds")
                }
                HStack {
                    Text("Maximum length")
                    TextField("Minutes", value: $maximumMinutes, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 70)
                    Text("minutes")
                    Spacer()
                    Button("Save Settings") {
                        _ = stitcher.updateSettings(
                            title: settingsTitle,
                            transition: transition,
                            seconds: transitionSeconds,
                            maximumMinutes: maximumMinutes
                        )
                    }
                }
            }
            .padding(.top, 4)
        }
    }

    private func timeline(_ project: StitchProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Timeline (\(project.clips.count) clips)").font(.subheadline.weight(.semibold))
                Spacer()
                if let manifest = stitcher.manifest {
                    Text(ClipStitchPlanner.timestamp(manifest.totalDuration))
                        .font(.caption.monospacedDigit())
                }
                if stitcher.previewClipID != nil {
                    Button("Stop Preview") { stitcher.stopPreview() }
                } else {
                    Button("Preview Reel") { _ = stitcher.preview() }
                        .disabled(project.clips.isEmpty)
                }
            }
            if project.clips.isEmpty {
                Text("Add clips from the sources below.").font(.caption).foregroundStyle(.secondary)
            }
            let issues = stitcher.issues
            if !issues.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(issues) { issue in
                        Label(issue.message, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                    HStack {
                        Button("Trim Clips to Episode Length") {
                            _ = stitcher.repair(removeUnavailable: false)
                        }
                        .disabled(!issues.contains { $0.kind == .outOfBounds })
                        Button("Remove Unavailable Clips") {
                            _ = stitcher.repair(removeUnavailable: true)
                        }
                    }
                }
                .font(.caption)
            }
            if let error = stitcher.planningError, issues.isEmpty {
                Text(error).font(.caption).foregroundStyle(.orange)
            }
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(Array(project.clips.enumerated()), id: \.element.id) { index, clip in
                    clipRow(clip, index: index, count: project.clips.count)
                    Divider()
                }
            }
            if project.clips.count > 1 {
                Button("Merge Overlapping Adjacent Clips") { _ = stitcher.mergeAdjacent() }
            }
        }
    }

    private func clipRow(_ clip: StitchClip, index: Int, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("\(index + 1).").monospacedDigit().foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(clip.title).font(.body.weight(.medium)).lineLimit(2)
                    Text("\(clip.trackTitle)  \(ClipStitchPlanner.timestamp(clip.start)) – \(ClipStitchPlanner.timestamp(clip.end))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    if let planned = stitcher.manifest?.timeline.first(where: { $0.id == clip.id }) {
                        Text("Reel: \(ClipStitchPlanner.timestamp(planned.outputStart))  Volume: \(Int((clip.gain * 100).rounded()))%  Crossfade in: \(String(format: "%.2f", planned.crossfadeIn)) s")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    _ = stitcher.preview(from: clip.id, single: true)
                } label: {
                    Image(systemName: stitcher.previewClipID == clip.id ? "speaker.wave.2.fill" : "play")
                }
                .help("Preview this clip")
                Button {
                    _ = stitcher.moveClip(clip.id, by: -1)
                } label: {
                    Image(systemName: "arrow.up")
                }
                .disabled(index == 0)
                .help("Move clip up")
                Button {
                    _ = stitcher.moveClip(clip.id, by: 1)
                } label: {
                    Image(systemName: "arrow.down")
                }
                .disabled(index == count - 1)
                .help("Move clip down")
                Menu {
                    Button("Edit Clip") { beginEditing(clip) }
                    Menu("Link to Another Episode") {
                        ForEach(model.portableToolTracks) { track in
                            Button(model.displayTitle(for: track)) {
                                _ = stitcher.relinkClip(clip.id, to: track.id)
                            }
                        }
                    }
                    Button("Remove Clip", role: .destructive) {
                        if stitcher.removeClip(clip.id), editingID == clip.id {
                            editingID = nil
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .frame(width: 36)
            }
            if editingID == clip.id {
                clipEditor(clip)
            }
        }
    }

    private func clipEditor(_ clip: StitchClip) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Clip title", text: $editTitle)
                .textFieldStyle(.roundedBorder)
            HStack {
                TextField("Start", text: $editStart)
                Text("to")
                TextField("End", text: $editEnd)
                TextField("Transition (default)", text: $editTransition)
            }
            .textFieldStyle(.roundedBorder)
            HStack {
                Text("Volume")
                Slider(value: $editGain, in: 0...2, step: 0.05)
                Text("\(Int((editGain * 100).rounded()))%")
                    .frame(width: 48)
            }
            HStack {
                Spacer()
                Button("Cancel") { editingID = nil }
                Button("Save Clip") {
                    if stitcher.updateClip(
                        clip.id,
                        title: editTitle,
                        start: editStart,
                        end: editEnd,
                        gain: editGain,
                        transition: editTransition
                    ) {
                        editingID = nil
                    }
                }
            }
            HStack {
                TextField("Split at source time", text: $splitTime)
                    .textFieldStyle(.roundedBorder)
                Button("Split Clip") {
                    if stitcher.splitClip(clip.id, at: splitTime) {
                        editingID = nil
                    }
                }
                .disabled(splitTime.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 5).fill(Color.secondary.opacity(0.08)))
    }

    private var sourceList: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Bookmarks and Transcript Quotes").font(.subheadline.weight(.semibold))
                Spacer()
                Button("Reload Sources") { stitcher.reloadCandidates() }
            }
            TextField("Search sources", text: $stitcher.search)
                .textFieldStyle(.roundedBorder)
            if stitcher.visibleCandidates.isEmpty {
                Text("No matching sources. Add bookmarks or a transcript, or create a custom clip.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(stitcher.visibleCandidates) { candidate in
                    Toggle(isOn: Binding(
                        get: { stitcher.selectedCandidates.contains(candidate.id) },
                        set: { _ in stitcher.toggleCandidate(candidate.id) }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(candidate.clip.title).lineLimit(2)
                            Text("\(candidate.clip.kind.title)  \(candidate.clip.trackTitle)  \(ClipStitchPlanner.timestamp(candidate.clip.start))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.checkbox)
                }
            }
            HStack {
                Button("Select Visible") {
                    stitcher.selectedCandidates.formUnion(stitcher.visibleCandidates.map(\.id))
                }
                .disabled(stitcher.visibleCandidates.isEmpty)
                Button("Clear Selection") { stitcher.selectedCandidates = [] }
                    .disabled(stitcher.selectedCandidates.isEmpty)
                Spacer()
                Button("Add Selected (\(stitcher.selectedCandidates.count))") {
                    _ = stitcher.addSelected()
                }
                .disabled(stitcher.selectedCandidates.isEmpty)
            }
        }
    }

    private var customClip: some View {
        DisclosureGroup("Add Custom Clip") {
            VStack(alignment: .leading, spacing: 6) {
                Picker("Episode", selection: $customTrackID) {
                    Text("Choose an episode").tag(UUID?.none)
                    ForEach(model.portableToolTracks) { track in
                        Text(model.displayTitle(for: track)).tag(Optional(track.id))
                    }
                }
                TextField("Clip title", text: $customTitle)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    TextField("Start", text: $customStart)
                    Text("to")
                    TextField("End", text: $customEnd)
                }
                .textFieldStyle(.roundedBorder)
                Button("Add Clip") {
                    if let customTrackID,
                       stitcher.addCustom(trackID: customTrackID, title: customTitle, start: customStart, end: customEnd) {
                        customTitle = ""
                    }
                }
                .disabled(customTrackID == nil || customTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.top, 4)
        }
    }

    private var exports: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Export").font(.subheadline.weight(.semibold))
            HStack {
                Picker("Format", selection: $exportFormat) {
                    ForEach(StitchExportFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
                Button("Export") { exportReel() }
                    .disabled(stitcher.project?.clips.isEmpty != false || stitcher.isRendering)
            }
            if stitcher.isRendering {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Rendering audio")
                    Spacer()
                    Button("Cancel Export") { stitcher.cancelRendering() }
                }
            }
            if let path = stitcher.project?.lastExportPath {
                HStack {
                    Text("Last export: \(URL(fileURLWithPath: path).lastPathComponent)")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                    }
                    .disabled(!FileManager.default.fileExists(atPath: path))
                }
            }
        }
    }

    private var messages: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let error = stitcher.errorText {
                HStack(alignment: .top) {
                    Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if stitcher.loadFailed {
                        Button("Retry or Reset Saved Data") { _ = stitcher.recover() }
                    } else {
                        Button("Dismiss") { stitcher.dismissError() }
                    }
                }
            }
            if let status = stitcher.statusText {
                Text(status).foregroundStyle(.secondary)
            }
        }
        .font(.caption)
    }

    private func loadSettings() {
        guard let project = stitcher.project else { return }
        settingsTitle = project.title
        transition = project.transition
        transitionSeconds = project.transitionSeconds
        maximumMinutes = project.maximumDuration / 60
    }

    private func beginEditing(_ clip: StitchClip) {
        editingID = clip.id
        editTitle = clip.title
        editStart = ClipStitchPlanner.timestamp(clip.start)
        editEnd = ClipStitchPlanner.timestamp(clip.end)
        editGain = clip.gain
        editTransition = clip.incomingTransition.map { String($0) } ?? ""
        splitTime = ""
    }

    private func exportReel() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: exportFormat.fileExtension) ?? .data]
        let title = stitcher.project?.title ?? "Highlight Reel"
        let safe = title.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.newlines)).joined(separator: "-")
        panel.nameFieldStringValue = "\(safe).\(exportFormat.fileExtension)"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        _ = stitcher.export(to: url, format: exportFormat)
    }

    private func importManifest() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        _ = stitcher.importManifest(from: url)
    }
}
