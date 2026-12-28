import SwiftUI
import AudioPlayerCore

public typealias PodcastVersionAlignmentModel = AudioProjectModel<PodcastVersionAlignmentProject>

struct PodcastVersionAlignmentView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastVersionAlignmentModel
    let close: () -> Void

    @State private var editor: VersionAlignmentDraft?
    @State private var offsetText = ""
    @State private var conversionText = ""
    @State private var conversionResult: String?
    @State private var conversionError: String?
    @State private var batchText = ""

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Version Alignment",
            introduction: "Match moments between the original and revised versions of an episode, mark removed sections, and transfer markers to the revised version.",
            close: close,
            make: { try PodcastVersionAlignmentProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
            }
            Divider()
            revision(project)
            Divider()
            removedSections(project)
            Divider()
            converter(project)
            Divider()
            markerList(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project,
                canExportText: project.hasEntries,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $editor) { value in
            VersionAlignmentEditor(draft: value, model: model, close: { editor = nil })
        }
        .onChange(of: projectSelection) { _ in
            conversionResult = nil
            conversionError = nil
        }
    }

    private var projectSelection: UUID? { model.state.selectedID }

    private func mappingProblem(_ project: PodcastVersionAlignmentProject, _ marker: PodcastVersionMarker) -> String {
        do {
            _ = try project.revisedTime(for: marker.position)
            return ""
        } catch {
            return error.localizedDescription
        }
    }

    private func revision(_ project: PodcastVersionAlignmentProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Revised version: \(project.revisedTitle)").font(.headline)
                Text(AudioToolText.format(project.revisedDuration)).foregroundColor(.secondary)
                Spacer()
                Menu("Use Library Episode") {
                    ForEach(player.library.filter { $0.duration >= 0.1 }) { track in
                        Button(track.title) {
                            _ = model.edit(project.id) { try $0.useLibraryVersion(track) }
                        }
                    }
                }
                .fixedSize()
                Button("Edit Duration…") {
                    editor = VersionAlignmentDraft(
                        projectID: project.id, kind: .revision, entryID: UUID(),
                        title: project.revisedTitle, first: String(project.revisedDuration), second: ""
                    )
                }
            }
            HStack {
                Text("Synchronization Anchors").font(.headline)
                Spacer()
                if project.anchors.isEmpty {
                    Button("Anchor Beginning and End") {
                        _ = model.edit(project.id) { try $0.addEndpointAnchors() }
                    }
                }
                Button("Add Anchor") {
                    editor = VersionAlignmentDraft(
                        projectID: project.id, kind: .anchor, entryID: UUID(), title: "",
                        first: String(project.position),
                        second: String((try? project.revisedTime(for: project.position)) ?? min(project.position, project.revisedDuration))
                    )
                }
                .disabled(project.anchors.count >= 100)
            }
            if project.anchors.isEmpty {
                Text("Pair matching moments in the original and revised episodes.").foregroundColor(.secondary)
            }
            ForEach(project.anchors) { anchor in
                HStack {
                    Text(anchor.label)
                    Spacer()
                    Text("\(AudioToolText.format(anchor.original)) → \(AudioToolText.format(anchor.revised))")
                        .monospacedDigit()
                    Button("Edit…") {
                        editor = VersionAlignmentDraft(
                            projectID: project.id, kind: .anchor, entryID: anchor.id, title: anchor.label,
                            first: String(anchor.original), second: String(anchor.revised)
                        )
                    }
                    Button("Delete", role: .destructive) {
                        _ = model.edit(project.id) { try $0.removeAnchor(anchor.id) }
                    }
                }
            }
            HStack {
                TextField("Offset in seconds", text: $offsetText)
                    .textFieldStyle(.roundedBorder).frame(width: 160)
                Button("Shift Revised Anchors") {
                    let cleaned = AudioToolText.clean(offsetText)
                    guard let offset = Double(cleaned), offset.isFinite else {
                        conversionError = "Enter an offset in seconds, such as 5 or -5"
                        return
                    }
                    conversionError = nil
                    _ = model.edit(project.id) { try $0.shiftRevisedAnchors(by: offset) }
                }
                .disabled(project.anchors.isEmpty)
            }
            ForEach(project.unusualIntervals()) { interval in
                Label("Timing between \(interval.first.label) and \(interval.second.label) differs by \(String(format: "%.0f", (interval.rate - 1) * 100))%",
                      systemImage: "exclamationmark.triangle")
                    .foregroundColor(.orange)
            }
        }
    }

    private func removedSections(_ project: PodcastVersionAlignmentProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Removed Sections").font(.headline)
                Spacer()
                Button("Add Removed Section") {
                    let start = min(project.position, max(0, project.audio.end - 0.1))
                    editor = VersionAlignmentDraft(
                        projectID: project.id, kind: .cut, entryID: UUID(), title: "",
                        first: String(start), second: String(min(project.audio.end, start + 5))
                    )
                }
                .disabled(project.cuts.count >= 100)
            }
            if project.cuts.isEmpty {
                Text("Mark sections of the original episode that are absent from the revised version.")
                    .foregroundColor(.secondary)
            }
            ForEach(project.cuts) { cut in
                HStack {
                    Text(cut.label)
                    Spacer()
                    Text("\(AudioToolText.format(cut.start)) to \(AudioToolText.format(cut.end))").monospacedDigit()
                    Button("Edit…") {
                        editor = VersionAlignmentDraft(
                            projectID: project.id, kind: .cut, entryID: cut.id, title: cut.label,
                            first: String(cut.start), second: String(cut.end)
                        )
                    }
                    Button("Delete", role: .destructive) {
                        _ = model.edit(project.id) { try $0.removeCut(cut.id) }
                    }
                }
            }
        }
    }

    private func converter(_ project: PodcastVersionAlignmentProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Convert a Timestamp").font(.headline)
            HStack {
                TextField("Time", text: $conversionText)
                    .textFieldStyle(.roundedBorder).frame(width: 140)
                Button("Original to Revised") { convert(project, reverse: false) }
                Button("Revised to Original") { convert(project, reverse: true) }
                Button("Use Current Position") {
                    conversionText = String(project.position)
                }
            }
            if let conversionResult {
                Text(conversionResult).monospacedDigit()
            }
            if let conversionError {
                Text(conversionError).foregroundColor(.red)
            }
        }
    }

    private func convert(_ project: PodcastVersionAlignmentProject, reverse: Bool) {
        do {
            let time = try AudioToolText.parse(conversionText)
            if reverse {
                let original = try project.originalTime(for: time)
                conversionResult = "Revised \(AudioToolText.format(time)) corresponds to original \(AudioToolText.format(original))"
            } else {
                let revised = try project.revisedTime(for: time)
                conversionResult = "Original \(AudioToolText.format(time)) corresponds to revised \(AudioToolText.format(revised))"
            }
            conversionError = nil
        } catch {
            conversionResult = nil
            conversionError = error.localizedDescription
        }
    }

    private func markerList(_ project: PodcastVersionAlignmentProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Markers to Transfer").font(.headline)
                Spacer()
                Button("Add Marker") {
                    editor = VersionAlignmentDraft(
                        projectID: project.id, kind: .marker, entryID: UUID(), title: "",
                        first: String(min(project.position, max(0, project.audio.end - 0.1))), second: ""
                    )
                }
                .disabled(project.markers.count >= 200)
            }
            if project.markers.isEmpty {
                Text("Add markers to calculate their positions in the revised episode.").foregroundColor(.secondary)
            }
            ForEach(project.markers) { marker in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(marker.title).font(.headline)
                        if let mapped = try? project.revisedTime(for: marker.position) {
                            Text("\(AudioToolText.format(marker.position)) → \(AudioToolText.format(mapped))")
                                .font(.caption).monospacedDigit()
                        } else {
                            Text("\(AudioToolText.format(marker.position)): \(mappingProblem(project, marker))")
                                .font(.caption).foregroundColor(.orange)
                        }
                    }
                    Spacer()
                    Button("Play") {
                        if model.edit(project.id, undo: false, { try $0.select(marker.id) }) {
                            _ = model.play(project.id)
                        }
                    }
                    .disabled(project.cut(at: marker.position) != nil)
                    Button("Edit…") {
                        editor = VersionAlignmentDraft(
                            projectID: project.id, kind: .marker, entryID: marker.id,
                            title: marker.title, first: String(marker.position), second: ""
                        )
                    }
                    Button("Delete", role: .destructive) {
                        _ = model.edit(project.id) { try $0.removeMarker(marker.id) }
                    }
                }
                .padding(8)
                .background(Color.secondary.opacity(0.08))
                .cornerRadius(6)
            }
            DisclosureGroup("Add Several Markers") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Enter one marker per line as time | title.").foregroundColor(.secondary)
                    TextEditor(text: $batchText).frame(minHeight: 90)
                    Button("Add Markers") {
                        let text = batchText
                        if model.edit(project.id, { try $0.addMarkers(from: text) }) {
                            batchText = ""
                        }
                    }
                    .disabled(AudioToolText.clean(batchText).isEmpty)
                }
            }
        }
    }
}

private enum VersionAlignmentKind: Equatable {
    case revision
    case anchor
    case cut
    case marker

    var heading: String {
        switch self {
        case .revision: return "Revised Episode"
        case .anchor: return "Synchronization Anchor"
        case .cut: return "Removed Section"
        case .marker: return "Marker"
        }
    }
}

private struct VersionAlignmentDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let kind: VersionAlignmentKind
    let entryID: UUID
    var title: String
    var first: String
    var second: String
}

private struct VersionAlignmentEditor: View {
    @ObservedObject var model: PodcastVersionAlignmentModel
    let close: () -> Void
    @State private var draftValue: VersionAlignmentDraft
    @State private var failureText: String?

    init(draft: VersionAlignmentDraft, model: PodcastVersionAlignmentModel, close: @escaping () -> Void) {
        self.model = model
        self.close = close
        _draftValue = State(initialValue: draft)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(draftValue.kind.heading).font(.title2).bold()
            TextField("Title", text: $draftValue.title)
            TextField(firstLabel, text: $draftValue.first)
            if draftValue.kind == .anchor || draftValue.kind == .cut {
                TextField(draftValue.kind == .anchor ? "Time in revised episode" : "End in original episode",
                          text: $draftValue.second)
            }
            if let failureText { Text(failureText).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { saveDraft() }.keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 480)
    }

    private var firstLabel: String {
        switch draftValue.kind {
        case .revision: return "Duration of revised episode"
        case .cut: return "Start in original episode"
        case .anchor, .marker: return "Time in original episode"
        }
    }

    private func saveDraft() {
        do {
            let value = draftValue
            let first = try AudioToolText.parse(value.first)
            let second = value.kind == .anchor || value.kind == .cut ? try AudioToolText.parse(value.second) : 0
            let success = model.edit(value.projectID) { project in
                switch value.kind {
                case .revision:
                    try project.configureRevised(title: value.title, duration: first)
                case .anchor:
                    try project.saveAnchor(PodcastVersionAnchor(id: value.entryID, label: value.title, original: first, revised: second))
                case .cut:
                    try project.saveCut(PodcastVersionCut(id: value.entryID, label: value.title, start: first, end: second))
                case .marker:
                    try project.saveMarker(PodcastVersionMarker(id: value.entryID, title: value.title, position: first))
                }
            }
            if success {
                close()
            } else {
                failureText = model.errorText ?? "Could not save this entry"
            }
        } catch {
            failureText = error.localizedDescription
        }
    }

}

