import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

struct RecordingComparisonLauncherButton: View {
    @ObservedObject var player: PlayerViewModel
    @State private var presented = false

    var body: some View {
        Button {
            player.chapterPlaylists.recordingComparisons.connect(player: player)
            presented = true
        } label: {
            Label("Compare Recordings", systemImage: "arrow.left.arrow.right")
        }
        .help("Align and compare two recordings of the same audio")
        .accessibilityIdentifier("openRecordingComparisons")
        .sheet(isPresented: $presented) {
            RecordingComparisonView(
                player: player,
                model: player.chapterPlaylists.recordingComparisons,
                close: { presented = false }
            )
        }
    }
}

private struct RecordingAnchorDraft: Identifiable {
    let id: UUID
    let comparisonID: UUID
    var timeA: String
    var timeB: String
    var label: String
}

private struct RecordingDifferenceDraft: Identifiable {
    let id: UUID
    let comparisonID: UUID
    var timeA: String
    var kind: RecordingDifferenceKind
    var note: String
    var resolved: Bool
}

private struct RecordingReplacement: Identifiable {
    let id = UUID()
    let comparisonID: UUID
    let side: RecordingSide
    let trackID: UUID
}

struct RecordingComparisonView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: RecordingComparisonModel
    let close: () -> Void

    @State private var showingCreate = false
    @State private var newName = ""
    @State private var newA: UUID?
    @State private var newB: UUID?
    @State private var name = ""
    @State private var hideResolved = false
    @State private var anchorDraft: RecordingAnchorDraft?
    @State private var differenceDraft: RecordingDifferenceDraft?
    @State private var replacement: RecordingReplacement?
    @State private var confirmingDelete = false
    @State private var confirmingRecovery = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Compare Recordings").font(.title2.weight(.semibold))
                Spacer()
                Button("Undo") { model.undo() }.disabled(!model.canUndo)
                Button("New Comparison") { showingCreate.toggle() }
                    .disabled(model.loadFailed || player.library.count < 2)
                Button("Done", action: close).keyboardShortcut(.cancelAction)
            }
            messages
            if showingCreate {
                creationPanel
            }
            HSplitView {
                List {
                    ForEach(model.state.comparisons) { comparison in
                        Button {
                            model.select(comparison.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(comparison.name)
                                    .fontWeight(model.state.selectedID == comparison.id ? .semibold : .regular)
                                Text("\(comparison.differences.filter { !$0.resolved }.count) open differences")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(minWidth: 190, idealWidth: 220, maxWidth: 280)

                detail.frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(16)
        .frame(minWidth: 800, idealWidth: 900, minHeight: 560, idealHeight: 660)
        .onAppear { name = model.state.selected?.name ?? "" }
        .onChange(of: model.state.selectedID) { _ in name = model.state.selected?.name ?? "" }
        .onChange(of: model.state.selected?.name) { value in name = value ?? "" }
        .sheet(item: $anchorDraft) { draft in
            RecordingAnchorEditor(draft: draft, model: model, close: { anchorDraft = nil })
        }
        .sheet(item: $differenceDraft) { draft in
            RecordingDifferenceEditor(draft: draft, model: model, close: { differenceDraft = nil })
        }
        .confirmationDialog(
            "Replace this recording?",
            isPresented: Binding<Bool>(
                get: { replacement != nil },
                set: { if !$0 { replacement = nil } }
            ),
            presenting: replacement
        ) { request in
            Button("Replace Recording", role: .destructive) {
                model.replaceRecording(request.comparisonID, side: request.side, with: request.trackID)
                replacement = nil
            }
            Button("Cancel", role: .cancel) { replacement = nil }
        } message: { request in
            Text(request.side == .a
                 ? "Replacing A clears alignment points and difference notes. You can undo this change."
                 : "Replacing B clears alignment points. You can undo this change.")
        }
        .confirmationDialog("Delete this comparison?", isPresented: $confirmingDelete) {
            Button("Delete Comparison", role: .destructive) {
                if let id = model.state.selectedID { model.delete(id) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Reset unreadable comparisons?", isPresented: $confirmingRecovery) {
            Button("Back Up and Reset", role: .destructive) { model.recoverUnreadableData() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The unreadable file will be kept as a backup.")
        }
    }

    @ViewBuilder
    private var messages: some View {
        if let error = model.errorText {
            HStack {
                Label(error, systemImage: "exclamationmark.triangle").foregroundColor(.red)
                Spacer()
                if model.loadFailed {
                    Button("Retry") { model.reload() }
                    Button("Recover…") { confirmingRecovery = true }
                } else {
                    Button("Dismiss") { model.dismissError() }
                }
            }
        }
        if let status = model.statusText {
            Text(status).font(.caption).foregroundColor(.secondary)
        }
    }

    private var creationPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Comparison name", text: $newName).textFieldStyle(.roundedBorder)
            HStack {
                libraryPicker("Recording A", selection: $newA)
                libraryPicker("Recording B", selection: $newB)
            }
            HStack {
                Spacer()
                Button("Cancel") { showingCreate = false }
                Button("Create") {
                    if let newA, let newB, model.create(name: newName, trackA: newA, trackB: newB) != nil {
                        showingCreate = false
                        newName = ""
                    }
                }
                .disabled(
                    newA == nil || newB == nil || newA == newB ||
                    newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                    model.loadFailed
                )
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private func libraryPicker(_ title: String, selection: Binding<UUID?>) -> some View {
        Picker(title, selection: selection) {
            Text("Choose Audio").tag(UUID?.none)
            ForEach(player.library) { track in
                Text(track.title).tag(Optional(track.id))
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let comparison = model.state.selected {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        TextField("Comparison name", text: $name).textFieldStyle(.roundedBorder)
                        Button("Rename") { model.rename(comparison.id, to: name) }
                            .disabled(name == comparison.name)
                        Button("Delete…", role: .destructive) { confirmingDelete = true }
                    }
                    HStack(alignment: .top, spacing: 12) {
                        recordingPanel(comparison, side: .a)
                        recordingPanel(comparison, side: .b)
                    }
                    playbackPanel(comparison)
                    Divider()
                    alignmentPanel(comparison)
                    Divider()
                    differencesPanel(comparison)
                    Divider()
                    HStack {
                        Picker("Preferred Recording", selection: Binding<RecordingSide?>(
                            get: { model.state.comparisons.first(where: { $0.id == comparison.id })?.preferred },
                            set: { model.setPreference($0, for: comparison.id) }
                        )) {
                            Text("Not Chosen").tag(RecordingSide?.none)
                            ForEach(RecordingSide.allCases) { side in
                                Text(side.title).tag(Optional(side))
                            }
                        }
                        Spacer()
                        Button("Export Report…") { exportReport(comparison) }
                    }
                }
                .padding(.leading, 10)
                .disabled(model.loadFailed)
            }
        } else {
            VStack(spacing: 10) {
                Image(systemName: "arrow.left.arrow.right").font(.largeTitle).foregroundColor(.secondary)
                Text("No Comparison Selected").font(.headline)
                Text("Choose two recordings to switch between corresponding moments and record their differences.")
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func recordingPanel(_ comparison: RecordingComparison, side: RecordingSide) -> some View {
        let track = model.track(comparison, side: side)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Recording \(side.title)").font(.headline)
                Spacer()
                Menu("Replace") {
                    ForEach(player.library.filter {
                        $0.id != comparison.trackA && $0.id != comparison.trackB
                    }) { candidate in
                        Button(candidate.title) {
                            replacement = RecordingReplacement(
                                comparisonID: comparison.id,
                                side: side,
                                trackID: candidate.id
                            )
                        }
                    }
                }
                .fixedSize()
            }
            Text(track?.title ?? comparison.title(for: side)).lineLimit(2)
            if let track {
                Text("Duration \(RecordingComparison.format(track.duration))")
                    .font(.caption).foregroundColor(.secondary)
            } else {
                Label("Removed from library", systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundColor(.orange)
            }
            Button(comparison.side == side && model.activeID == comparison.id
                   ? "Restart \(side.title)"
                   : "Listen to \(side.title)") {
                model.switchSide(comparison.id, to: side)
            }
            .disabled(track == nil)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(comparison.side == side ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.06))
        .cornerRadius(6)
    }

    private func playbackPanel(_ comparison: RecordingComparison) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if model.activeID == comparison.id {
                    Button(player.isPlaying ? "Pause" : "Resume") { model.togglePause() }
                    Button("Switch to \(comparison.side.opposite.title)") {
                        model.switchSide(comparison.id, to: comparison.side.opposite)
                    }
                    Button("Stop") { model.stop() }
                } else {
                    Button("Play from Saved Position") { model.resume(comparison.id) }
                    Button("Start from Beginning") { model.play(comparison.id, side: .a, at: 0) }
                }
                Spacer()
            }
            let time = model.activeID == comparison.id ? model.position : comparison.position
            let duration = model.track(comparison, side: comparison.side)?.duration ?? 0
            if model.activeID == comparison.id && duration > 0 {
                Slider(
                    value: Binding<Double>(
                        get: { min(max(0, model.position), duration) },
                        set: { model.seek(to: min(max(0, $0), max(0, duration - 0.01))) }
                    ),
                    in: 0...duration
                )
                .accessibilityLabel("Comparison playback position")
            }
            Text(positionDescription(comparison, time: time))
                .font(.caption).monospacedDigit().foregroundColor(.secondary)
        }
    }

    private func positionDescription(_ comparison: RecordingComparison, time: TimeInterval) -> String {
        let other: String
        do {
            let mapped = try comparison.mapped(time, from: comparison.side)
            if let track = model.track(comparison, side: comparison.side.opposite), mapped >= track.duration {
                other = "Outside recording"
            } else {
                other = RecordingComparison.format(mapped)
            }
        } catch {
            other = "Outside recording"
        }
        return "\(comparison.side.title) \(RecordingComparison.format(time))    \(comparison.side.opposite.title) \(other)"
    }

    private func alignmentPanel(_ comparison: RecordingComparison) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Alignment").font(.headline)
                Spacer()
                Button("Use Matching Chapters") { model.alignFromChapters(comparison.id) }
                Button("Add Alignment Point") { addAnchor(comparison) }
            }
            if comparison.anchors.isEmpty {
                Text("Both recordings use the same timeline. Add points to align recordings with different introductions or timing.")
                    .font(.caption).foregroundColor(.secondary)
            }
            ForEach(comparison.anchors) { anchor in
                HStack {
                    Text("A \(RecordingComparison.format(anchor.timeA))")
                    Text("B \(RecordingComparison.format(anchor.timeB))")
                    Text(anchor.label).foregroundColor(.secondary)
                    Spacer()
                    Button("Edit") {
                        anchorDraft = RecordingAnchorDraft(
                            id: anchor.id,
                            comparisonID: comparison.id,
                            timeA: RecordingComparison.format(anchor.timeA),
                            timeB: RecordingComparison.format(anchor.timeB),
                            label: anchor.label
                        )
                    }
                    Button {
                        model.removeAnchor(anchor.id, from: comparison.id)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .accessibilityLabel("Delete alignment point")
                }
                .monospacedDigit()
            }
        }
    }

    private func differencesPanel(_ comparison: RecordingComparison) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Differences").font(.headline)
                Spacer()
                Toggle("Hide Resolved", isOn: $hideResolved).toggleStyle(.checkbox)
                Button("Add Difference") { addDifference(comparison) }
            }
            ForEach(comparison.differences.filter { !hideResolved || !$0.resolved }) { difference in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Toggle("Resolved", isOn: Binding<Bool>(
                            get: {
                                model.state.comparisons.first(where: { $0.id == comparison.id })?
                                    .differences.first(where: { $0.id == difference.id })?.resolved ?? false
                            },
                            set: { model.setResolved($0, differenceID: difference.id, in: comparison.id) }
                        ))
                        .toggleStyle(.checkbox)
                        Text(difference.kind.title).font(.caption).foregroundColor(.secondary)
                        Spacer()
                        Button("Play A") { model.playDifference(difference.id, in: comparison.id, side: .a) }
                        Button("Play B") { model.playDifference(difference.id, in: comparison.id, side: .b) }
                        Button("Edit") {
                            differenceDraft = RecordingDifferenceDraft(
                                id: difference.id,
                                comparisonID: comparison.id,
                                timeA: RecordingComparison.format(difference.timeA),
                                kind: difference.kind,
                                note: difference.note,
                                resolved: difference.resolved
                            )
                        }
                        Button {
                            model.removeDifference(difference.id, from: comparison.id)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .accessibilityLabel("Delete difference note")
                    }
                    Text("A \(RecordingComparison.format(difference.timeA))")
                        .font(.caption).monospacedDigit().foregroundColor(.secondary)
                    Text(difference.note).textSelection(.enabled)
                }
                .padding(8)
                .background(Color.secondary.opacity(0.06))
                .cornerRadius(6)
            }
        }
    }

    private func addAnchor(_ comparison: RecordingComparison) {
        let time = model.activeID == comparison.id ? model.position : comparison.position
        let a = comparison.side == .a ? time : (try? comparison.mapped(time, from: .b))
        let b = comparison.side == .b ? time : (try? comparison.mapped(time, from: .a))
        anchorDraft = RecordingAnchorDraft(
            id: UUID(),
            comparisonID: comparison.id,
            timeA: RecordingComparison.format(a ?? 0),
            timeB: RecordingComparison.format(b ?? 0),
            label: ""
        )
    }

    private func addDifference(_ comparison: RecordingComparison) {
        let time = (try? model.currentReferenceTime(for: comparison.id)) ?? 0
        differenceDraft = RecordingDifferenceDraft(
            id: UUID(),
            comparisonID: comparison.id,
            timeA: RecordingComparison.format(time),
            kind: .content,
            note: "",
            resolved: false
        )
    }

    private func exportReport(_ comparison: RecordingComparison) {
        let panel = NSSavePanel()
        if let type = UTType(filenameExtension: "md") {
            panel.allowedContentTypes = [type]
        }
        let safe = comparison.name.components(separatedBy: CharacterSet(charactersIn: "/:")).joined(separator: "-")
        panel.nameFieldStringValue = "\(safe).md"
        if panel.runModal() == .OK, let url = panel.url {
            model.exportReport(comparison.id, to: url)
        }
    }
}

private struct RecordingAnchorEditor: View {
    @State var draft: RecordingAnchorDraft
    @ObservedObject var model: RecordingComparisonModel
    let close: () -> Void
    @State private var parseError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Alignment Point").font(.title2.weight(.semibold))
            Text("Enter the times at which the same moment occurs in each recording.")
                .foregroundColor(.secondary)
            TextField("Time in A", text: $draft.timeA)
            TextField("Time in B", text: $draft.timeB)
            TextField("Label", text: $draft.label)
            if let error = parseError ?? model.errorText {
                Text(error).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Save") {
                    do {
                        let original = model.state.comparisons.first(where: { $0.id == draft.comparisonID })?
                            .anchors.first(where: { $0.id == draft.id })
                        let anchor = RecordingAlignmentAnchor(
                            id: draft.id,
                            timeA: try recordingEditedTime(draft.timeA, original: original?.timeA),
                            timeB: try recordingEditedTime(draft.timeB, original: original?.timeB),
                            label: draft.label
                        )
                        parseError = nil
                        if model.saveAnchor(anchor, in: draft.comparisonID) { close() }
                    } catch {
                        parseError = error.localizedDescription
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 440)
    }
}

private struct RecordingDifferenceEditor: View {
    @State var draft: RecordingDifferenceDraft
    @ObservedObject var model: RecordingComparisonModel
    let close: () -> Void
    @State private var parseError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Recording Difference").font(.title2.weight(.semibold))
            TextField("Time in A", text: $draft.timeA).textFieldStyle(.roundedBorder)
            Picker("Type", selection: $draft.kind) {
                ForEach(RecordingDifferenceKind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            TextEditor(text: $draft.note)
                .frame(height: 120)
                .border(Color.secondary.opacity(0.3))
                .accessibilityLabel("Difference note")
            if let error = parseError ?? model.errorText {
                Text(error).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Save") {
                    do {
                        let difference = RecordingDifference(
                            id: draft.id,
                            timeA: try recordingEditedTime(
                                draft.timeA,
                                original: model.state.comparisons.first(where: { $0.id == draft.comparisonID })?
                                    .differences.first(where: { $0.id == draft.id })?.timeA
                            ),
                            kind: draft.kind,
                            note: draft.note,
                            resolved: draft.resolved
                        )
                        parseError = nil
                        if model.saveDifference(difference, in: draft.comparisonID) { close() }
                    } catch {
                        parseError = error.localizedDescription
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}

func recordingEditedTime(_ text: String, original: TimeInterval?) throws -> TimeInterval {
    if let original, text == RecordingComparison.format(original) { return original }
    return try RecordingComparison.parseTime(text)
}
