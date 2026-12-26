import SwiftUI
import AudioPlayerCore

public struct LibraryBulkSelectionView: View {
    @ObservedObject private var model: PlayerViewModel
    private let onClose: () -> Void

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    private let columns = [GridItem(.adaptive(minimum: 170), spacing: 8)]

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Library Bulk Selection")
                        .font(.title2.bold())
                    Text("Select several episodes in the library and apply one action to all of them, with undo")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done", action: onClose)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("closeLibraryBulkSelectionButton")
            }

            if let warning = model.libraryBulkSelectionRecoveryWarningText {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(warning)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { model.dismissLibraryBulkSelectionRecoveryWarning() }
                        .buttonStyle(.borderless)
                }
            }

            HStack {
                Toggle("Selection mode", isOn: Binding(
                    get: { model.isLibraryBulkSelecting },
                    set: { model.setLibraryBulkSelecting($0) }
                ))
                .toggleStyle(.switch)
                .accessibilityIdentifier("libraryBulkSelectingToggle")
                Spacer()
                Button("Select All Visible") { model.selectAllVisibleTracksForBulkSelection() }
                    .accessibilityIdentifier("bulkSelectAllVisibleButton")
                Button("Clear Selection") { model.clearLibraryBulkSelection() }
                    .disabled(model.libraryBulkSelectedTracks.isEmpty)
            }

            Text(model.libraryBulkSelectionSummaryText)
                .font(.headline)
                .accessibilityIdentifier("libraryBulkSelectionSummaryText")

            List(model.visibleTracks) { track in
                HStack {
                    Button {
                        model.toggleLibraryBulkSelection(trackID: track.id)
                    } label: {
                        Image(systemName: model.libraryBulkSelectionSymbol(for: track.id))
                    }
                    .buttonStyle(.borderless)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.displayTitle(for: track))
                        Text(model.displayArtist(for: track))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let badge = model.listeningStatusBadgeText(for: track.id) {
                        Text(badge)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(LibraryShowGrouping.durationText(track.duration))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    model.toggleLibraryBulkSelection(trackID: track.id)
                }
            }
            .listStyle(.inset)
            .frame(minHeight: 180)

            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                ForEach(LibraryBulkAction.allCases) { action in
                    Button(action.title) { model.performLibraryBulkAction(action) }
                        .disabled(model.libraryBulkSelectedTracks.isEmpty)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("bulkAction-\(action.rawValue)")
                }
            }

            HStack {
                Button(model.libraryBulkUndoTitle) { model.undoLibraryBulkAction() }
                    .disabled(!model.canUndoLibraryBulkAction)
                    .accessibilityIdentifier("undoLibraryBulkActionButton")
                Spacer()
                Button("Clear Recent Actions") { model.clearLibraryBulkRecentActions() }
                    .disabled(model.libraryBulkRecentActionsNewestFirst.isEmpty)
            }

            if let error = model.libraryBulkSelectionErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("libraryBulkSelectionErrorText")
            } else if let status = model.libraryBulkSelectionStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("libraryBulkSelectionStatusText")
            }

            if !model.libraryBulkRecentActionsNewestFirst.isEmpty {
                GroupBox("Recent Bulk Actions") {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(model.libraryBulkRecentActionsNewestFirst.enumerated()), id: \.offset) { _, text in
                            Text(text)
                                .font(.caption)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
                }
            }
        }
        .padding(16)
        .frame(minWidth: 620, minHeight: 600)
        .accessibilityIdentifier("libraryBulkSelectionSheet")
    }
}
