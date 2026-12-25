import SwiftUI
import AudioPlayerCore

struct RenamedTracksSidebarSection: View {
    @ObservedObject var model: PlayerViewModel
    @Binding var resetAllPending: Bool

    var body: some View {
        Section("Renamed") {
            Label(model.renamedTracksSidebarTitle, systemImage: "pencil")
                .tag(LibrarySidebarSelection.renamedTracks)
                .help("Tracks you gave your own title or artist")
                .contextMenu {
                    Button("Restore All Original Names", role: .destructive) { resetAllPending = true }
                        .disabled(!model.canResetAllCustomTrackNames)
                }
                .accessibilityIdentifier("renamedTracksSidebarRow")
        }
    }
}

struct RenamedTracksActionBar: View {
    @ObservedObject var model: PlayerViewModel
    @Binding var resetAllPending: Bool

    var body: some View {
        HStack {
            Text(model.renamedTracksSummaryText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("renamedTracksSummaryText")
            Picker("Sort Renamed Tracks", selection: Binding(
                get: { model.customTrackNameSortOrder },
                set: { model.setCustomTrackNameSortOrder($0) }
            )) {
                ForEach(CustomTrackNameSortOrder.allCases) { order in
                    Text(order.title).tag(order)
                }
            }
            .fixedSize()
            .accessibilityIdentifier("customTrackNameSortPicker")
            Spacer()
            if let error = model.customTrackNameErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("customTrackNameErrorText")
            } else if let status = model.customTrackNameStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("customTrackNameStatusText")
            }
            if model.customTrackNameErrorText != nil || model.customTrackNameStatusText != nil {
                Button {
                    model.clearCustomTrackNameStatus()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.plain)
                .help("Dismiss")
            }
            Button("Restore Shown") { model.resetVisibleCustomTrackNames() }
                .disabled(model.visibleTracks.isEmpty)
                .help("Restores the original names of the tracks shown in this list")
                .accessibilityIdentifier("restoreShownCustomNamesButton")
            Button("Restore All") { resetAllPending = true }
                .disabled(!model.canResetAllCustomTrackNames)
                .accessibilityIdentifier("restoreAllCustomNamesButton")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

struct CustomTrackNameMenuButtons: View {
    @ObservedObject var model: PlayerViewModel
    let trackID: UUID

    var body: some View {
        Button(model.customTrackNameMenuTitle(for: trackID)) { model.presentCustomTrackNameEditor(for: trackID) }
            .accessibilityIdentifier("renameTrackButton")
        if model.hasCustomTrackName(for: trackID) {
            Button("Restore Original Name") { model.resetCustomTrackName(for: trackID) }
                .accessibilityIdentifier("restoreOriginalNameButton")
        }
    }
}

struct CustomTrackNameEditorView: View {
    @ObservedObject var model: PlayerViewModel
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Rename Track")
                .font(.headline)
            if let original = model.customTrackNameEditorOriginalText {
                Text(original)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("customTrackNameOriginalText")
            }
            TextField("Title", text: $model.customTrackNameTitleDraft)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("customTrackNameTitleField")
            TextField("Artist", text: $model.customTrackNameArtistDraft)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("customTrackNameArtistField")
            Text("Leave a field empty or unchanged to keep the original")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let message = problem ?? model.customTrackNameErrorText ?? model.customTrackNameDraftProblem {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("customTrackNameEditorProblem")
            }
            HStack {
                if let id = model.customTrackNameEditorTrackID {
                    Button("Restore Original Name") {
                        model.resetCustomTrackName(for: id)
                    }
                    .disabled(!model.canResetCustomTrackName(for: id))
                }
                Spacer()
                Button("Cancel", role: .cancel) { model.dismissCustomTrackNameEditor() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    if !model.saveCustomTrackNameDraft() {
                        problem = model.customTrackNameErrorText
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(model.customTrackNameDraftProblem != nil)
                .accessibilityIdentifier("customTrackNameSaveButton")
            }
        }
        .padding(20)
        .frame(minWidth: 400)
    }
}
