import SwiftUI
import AudioPlayerCore

struct ListenerToolShell<Project: AudioProject, Content: View>: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: AudioProjectModel<Project>
    let title: String
    let introduction: String
    let close: () -> Void
    let make: (String, AudioTrack) throws -> Project
    @ViewBuilder let content: (Project) -> Content

    @State private var newName = ""
    @State private var newTrackID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            AudioProjectHeader(model: model, title: title, close: close)
            if model.loadFailed {
                HStack {
                    Text("If only some saved projects are damaged, you can keep the readable ones.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    Button("Recover Readable Projects") { _ = model.salvageUnreadableData() }
                }
            }
            HStack {
                TextField("New project name", text: $newName)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { create() }
                AudioProjectTrackPicker(player: player, trackID: $newTrackID, title: "Episode")
                    .frame(maxWidth: 320)
                Button("Create") { create() }
            }
            .disabled(model.loadFailed)
            Divider()
            if model.state.projects.isEmpty {
                Text(introduction)
                    .foregroundColor(.secondary)
                Spacer()
            } else {
                HStack(alignment: .top, spacing: 12) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(model.state.projects) { project in
                                Button {
                                    model.select(project.id)
                                } label: {
                                    Text(project.name)
                                        .lineLimit(2)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(6)
                                        .background(model.state.selectedID == project.id
                                                    ? Color.accentColor.opacity(0.18) : Color.clear)
                                        .cornerRadius(5)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(width: 160)
                    Divider()
                    if let project = model.state.selected {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 12) {
                                content(project)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .id(project.id)
                    } else {
                        Text("Select a project").foregroundColor(.secondary)
                        Spacer()
                    }
                }
                .disabled(model.loadFailed)
            }
        }
        .padding(20)
        .frame(minWidth: 860, minHeight: 620)
        .onAppear {
            if newTrackID == nil {
                newTrackID = player.currentTrack?.id ?? player.library.first?.id
            }
        }
    }

    private func create() {
        do {
            let track = try audioProjectTrack(player, newTrackID)
            let project = try make(newName, track)
            if model.add(project) != nil { newName = "" }
        } catch {
            model.report(error)
        }
    }
}

struct ListenerEpisodeControls<Project: AudioProject>: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: AudioProjectModel<Project>
    let project: Project
    let duration: TimeInterval
    let position: TimeInterval
    let replace: (inout Project, AudioTrack, Bool) throws -> Void

    @State private var seekText = ""
    @State private var replacementID: UUID?
    @State private var removeOutOfRange = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Go to time", text: $seekText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 120)
                    .onSubmit { go() }
                Button("Go") { go() }
                Button("Back 10 Seconds") {
                    _ = model.seek(project.id, to: max(0, min(position, duration) - 10))
                }
                Button("Forward 10 Seconds") {
                    let target = min(max(0, duration - 0.01), position + 10)
                    _ = model.seek(project.id, to: target)
                }
                Spacer()
            }
            DisclosureGroup("Replace Episode Audio") {
                HStack {
                    AudioProjectTrackPicker(player: player, trackID: $replacementID, title: "Replacement")
                    Toggle("Remove entries beyond the end", isOn: $removeOutOfRange)
                    Button("Replace") {
                        do {
                            let track = try audioProjectTrack(player, replacementID)
                            let remove = removeOutOfRange
                            _ = model.edit(project.id) { try replace(&$0, track, remove) }
                        } catch {
                            model.report(error)
                        }
                    }
                    .disabled(replacementID == nil)
                }
                .padding(.top, 4)
            }
        }
    }

    private func go() {
        do {
            let time = try AudioToolText.parse(seekText)
            _ = model.seek(project.id, to: time)
        } catch {
            model.report(error)
        }
    }
}
