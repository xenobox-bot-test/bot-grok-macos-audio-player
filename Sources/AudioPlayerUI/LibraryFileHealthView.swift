import AppKit
import SwiftUI
import AudioPlayerCore

struct LibraryFileHealthView: View {
    @ObservedObject var model: PlayerViewModel
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Library File Health")
                    .font(.title2)
                Spacer()
                Text(model.libraryFileHealthSummaryText)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("libraryFileHealthSummary")
                Button("Done", action: onClose)
                    .keyboardShortcut(.defaultAction)
            }
            .padding()

            VStack(spacing: 8) {
                HStack {
                    Picker("Filter", selection: $model.libraryFileHealthFilter) {
                        ForEach(LibraryFileHealthFilter.allCases) { filter in
                            Text(filter.title).tag(filter)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 160)
                    .accessibilityIdentifier("libraryFileHealthFilter")

                    TextField("Search tracks or paths", text: $model.libraryFileHealthSearchText)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("libraryFileHealthSearchField")

                    Button("Rescan") {
                        model.scanLibraryFileHealth()
                    }
                    .accessibilityIdentifier("libraryFileHealthRescanButton")
                }

                HStack {
                    Button("Remove All Broken", role: .destructive) {
                        model.removeAllBrokenLibraryTracks()
                    }
                    .disabled(!model.canRemoveAllBrokenLibraryTracks)
                    .accessibilityIdentifier("libraryFileHealthRemoveAllButton")

                    Button("Reset Ignored") {
                        model.resetIgnoredLibraryFileHealthWarnings()
                    }
                    .disabled(!model.canResetIgnoredLibraryFileHealth)
                    .accessibilityIdentifier("libraryFileHealthResetIgnoredButton")

                    Spacer()
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 8)

            if let error = model.libraryFileHealthErrorText {
                Text(error)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.bottom, 4)
                    .accessibilityIdentifier("libraryFileHealthError")
            }

            if let status = model.libraryFileHealthStatusText {
                Text(status)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.bottom, 4)
                    .accessibilityIdentifier("libraryFileHealthStatus")
            }

            List(model.visibleLibraryFileHealthEntries) { entry in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(entry.title)
                                .lineLimit(1)
                            if let show = entry.showName {
                                Text(show)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        Text(LibraryFileHealthInspector.statusLabel(for: entry))
                            .font(.caption)
                            .foregroundStyle(entry.status.isHealthy ? Color.secondary : Color.orange)
                        Text(entry.url.path)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    if !entry.status.isHealthy {
                        Button("Relink...") {
                            chooseReplacementFile(for: entry.trackID)
                        }
                        .accessibilityIdentifier("libraryFileHealthRelink-\(entry.trackID.uuidString)")

                        Button(entry.isIgnored ? "Restore" : "Ignore") {
                            model.setLibraryFileHealthIgnored(!entry.isIgnored, for: entry.trackID)
                        }
                        .accessibilityIdentifier("libraryFileHealthIgnore-\(entry.trackID.uuidString)")

                        Button("Remove", role: .destructive) {
                            model.removeBrokenTrackFromHealthInspector(trackID: entry.trackID)
                        }
                        .accessibilityIdentifier("libraryFileHealthRemove-\(entry.trackID.uuidString)")
                    }
                }
                .padding(.vertical, 2)
            }
            .accessibilityIdentifier("libraryFileHealthList")
        }
        .frame(minWidth: 720, minHeight: 500)
    }

    private func chooseReplacementFile(for trackID: UUID) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            model.relinkLibraryTrack(trackID: trackID, to: url)
        }
    }
}
