import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

struct AudioProjectLauncherButton<Content: View, Project: AudioProject>: View {
    @ObservedObject var player: PlayerViewModel
    let model: AudioProjectModel<Project>
    let title: String
    let systemImage: String
    let identifier: String
    let content: (@escaping () -> Void) -> Content
    @State private var presented = false

    var body: some View {
        Button {
            model.connect(player: player)
            presented = true
        } label: {
            Label(title, systemImage: systemImage)
        }
        .help(title)
        .accessibilityIdentifier(identifier)
        .sheet(isPresented: $presented) {
            content({ presented = false })
        }
    }
}

struct AudioProjectHeader<Project: AudioProject>: View {
    @ObservedObject var model: AudioProjectModel<Project>
    let title: String
    let close: () -> Void
    @State private var renameText = ""
    @State private var renaming = false
    @State private var deleting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.title2).bold()
                Spacer()
                Button("Undo") { model.undo() }.disabled(!model.canUndo)
                Button("Done") {
                    model.stop()
                    close()
                }
                .keyboardShortcut(.cancelAction)
            }
            if !model.state.projects.isEmpty {
                HStack {
                    Picker("Project", selection: Binding<UUID?>(
                        get: { model.state.selectedID },
                        set: { if let id = $0 { model.select(id) } }
                    )) {
                        ForEach(model.state.projects) { project in
                            Text(project.name).tag(Optional(project.id))
                        }
                    }
                    Button("Rename…") {
                        renameText = model.state.selected?.name ?? ""
                        renaming = true
                    }
                    Button("Delete…", role: .destructive) { deleting = true }
                }
                .disabled(model.loadFailed)
            }
            AudioToolMessages(
                error: model.errorText,
                status: model.statusText,
                loadFailed: model.loadFailed,
                retry: { model.reload() },
                recover: { _ = model.recoverUnreadableData() },
                dismiss: { model.dismissError() }
            )
        }
        .alert("Rename Project", isPresented: $renaming) {
            TextField("Name", text: $renameText)
            Button("Save") {
                if let id = model.state.selectedID { _ = model.rename(id, to: renameText) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete this project?", isPresented: $deleting) {
            Button("Delete", role: .destructive) {
                if let id = model.state.selectedID { _ = model.delete(id) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The audio files in your library will not be deleted.")
        }
    }
}

struct AudioProjectTransport<Project: AudioProject>: View {
    @ObservedObject var model: AudioProjectModel<Project>
    let project: Project
    @State private var scrubPosition: Double?

    private var cursor: AudioProjectCursor? {
        try? project.playbackCursor()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if model.activeID == project.id {
                    Button(model.isPlaying ? "Pause" : "Resume") { model.togglePause() }
                    Button("Stop") { model.stop() }
                } else {
                    Button("Play") { _ = model.play(project.id) }
                }
                if let cursor {
                    Text("\(AudioToolText.format(cursor.position)) / \(AudioToolText.format(cursor.segment.end))")
                        .monospacedDigit()
                        .foregroundColor(.secondary)
                }
                Spacer()
            }
            if let cursor {
                Slider(
                    value: Binding<Double>(
                        get: {
                            min(max(scrubPosition ?? cursor.position, cursor.segment.start), cursor.segment.end)
                        },
                        set: { value in scrubPosition = value }
                    ),
                    in: cursor.segment.start...max(cursor.segment.end, cursor.segment.start + 0.1),
                    onEditingChanged: { editing in
                        guard !editing, let value = scrubPosition else { return }
                        scrubPosition = nil
                        let upper = max(cursor.segment.start, cursor.segment.end - 0.01)
                        _ = model.seek(project.id, to: min(max(value, cursor.segment.start), upper))
                    }
                )
                .accessibilityLabel("Playback position")
                if let reason = model.unavailableReason(cursor.segment) {
                    Label(reason, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            }
        }
        .disabled(model.loadFailed)
    }
}

struct AudioProjectTrackPicker: View {
    @ObservedObject var player: PlayerViewModel
    @Binding var trackID: UUID?
    var title = "Audio"

    var body: some View {
        Picker(title, selection: $trackID) {
            Text("Choose Audio").tag(UUID?.none)
            ForEach(player.library) { track in
                Text(track.title).tag(Optional(track.id))
            }
        }
    }
}

@MainActor
func audioProjectOpenPanel(extensions: [String]) -> URL? {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = extensions.compactMap { UTType(filenameExtension: $0) }
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    return panel.runModal() == .OK ? panel.url : nil
}

@MainActor
func audioProjectTrack(_ player: PlayerViewModel, _ id: UUID?) throws -> AudioTrack {
    guard let id, let track = player.library.first(where: { $0.id == id }) else {
        throw AudioToolError.invalid("Choose audio from the library")
    }
    return track
}
