import SwiftUI
import AudioPlayerCore

struct TrackColorLabelMenu: View {
    @ObservedObject var model: PlayerViewModel
    let trackID: UUID

    var body: some View {
        Menu("Color Label") {
            ForEach(model.trackColorLabelChoices) { color in
                Button {
                    model.setTrackColorLabel(color, for: trackID)
                } label: {
                    if model.trackColorLabel(for: trackID) == color {
                        Label(model.trackColorLabelChoiceTitle(color, for: trackID), systemImage: "checkmark")
                    } else {
                        Label(model.trackColorLabelChoiceTitle(color, for: trackID), systemImage: "circle.fill")
                    }
                }
            }
            Divider()
            Button("Remove Color Label") { model.clearTrackColorLabel(for: trackID) }
                .disabled(!model.canClearTrackColorLabel(for: trackID))
        }
        .accessibilityIdentifier("trackColorLabelMenu")
    }
}

struct TrackColorLabelFilterMenu: View {
    @ObservedObject var model: PlayerViewModel

    var body: some View {
        Menu(model.libraryColorLabelFilterMenuTitle) {
            ForEach(model.trackColorLabelFilterChoices) { filter in
                Button {
                    model.setLibraryColorLabelFilter(filter)
                } label: {
                    if model.libraryColorLabelFilter == filter {
                        Label(model.libraryColorLabelFilterOptionTitle(filter), systemImage: "checkmark")
                    } else {
                        Text(model.libraryColorLabelFilterOptionTitle(filter))
                    }
                }
            }
            Divider()
            Button("Show Any Color Label") { model.resetLibraryColorLabelFilter() }
                .disabled(!model.isLibraryColorLabelFilterActive)
            Button("Rename Color Labels…") { model.presentTrackColorLabelNamesEditor() }
            Button("Clear All Color Labels", role: .destructive) { model.clearAllTrackColorLabels() }
                .disabled(!model.canClearAllTrackColorLabels)
        }
        .fixedSize()
        .help("Shows only tracks with the chosen color label")
        .accessibilityIdentifier("libraryColorLabelFilterMenu")
    }
}

struct TrackColorLabelStatusView: View {
    @ObservedObject var model: PlayerViewModel

    var body: some View {
        if let warning = model.trackColorLabelRecoveryWarningText {
            HStack(spacing: 6) {
                Text(warning)
                    .font(.caption)
                    .foregroundStyle(.orange)
                Button("Dismiss") { model.dismissTrackColorLabelRecoveryWarning() }
                    .font(.caption)
            }
            .accessibilityIdentifier("trackColorLabelRecoveryWarning")
        }
        if let error = model.trackColorLabelErrorText {
            Text(error)
                .font(.caption)
                .foregroundStyle(.red)
                .accessibilityIdentifier("trackColorLabelError")
        } else if let status = model.trackColorLabelStatusText, model.isLibraryColorLabelFilterActive || model.labeledTrackCount > 0 {
            Text(status)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .accessibilityIdentifier("trackColorLabelStatus")
        }
    }
}

struct TrackColorLabelNamesEditorView: View {
    @ObservedObject var model: PlayerViewModel
    @State private var drafts: [String: String] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Rename Color Labels")
                .font(.headline)
            Text("Give each color a name that matches how you sort episodes, like Commute or Interview.")
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(model.trackColorLabelChoices) { color in
                HStack(spacing: 8) {
                    Image(systemName: "circle.fill")
                        .foregroundStyle(color.displayColor)
                    Text(color.defaultName)
                        .frame(width: 60, alignment: .leading)
                    TextField(color.defaultName, text: draftBinding(for: color))
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("trackColorLabelNameField-\(color.rawValue)")
                    Button("Save") {
                        model.renameTrackColorLabel(color, to: drafts[color.rawValue] ?? "")
                        drafts[color.rawValue] = model.trackColorLabelName(for: color)
                    }
                    .disabled((drafts[color.rawValue] ?? "") == model.trackColorLabelName(for: color))
                }
            }
            if let status = model.trackColorLabelStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button("Use Default Names") {
                    model.resetTrackColorLabelNames()
                    loadDrafts()
                }
                .disabled(!model.hasCustomTrackColorLabelNames)
                Spacer()
                Button("Done") { model.dismissTrackColorLabelNamesEditor() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear { loadDrafts() }
        .accessibilityIdentifier("trackColorLabelNamesEditor")
    }

    private func draftBinding(for color: TrackColorLabel) -> Binding<String> {
        Binding(
            get: { drafts[color.rawValue] ?? model.trackColorLabelName(for: color) },
            set: { drafts[color.rawValue] = $0 }
        )
    }

    private func loadDrafts() {
        var loaded: [String: String] = [:]
        for color in model.trackColorLabelChoices {
            loaded[color.rawValue] = model.trackColorLabelName(for: color)
        }
        drafts = loaded
    }
}
