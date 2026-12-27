import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

struct SpeakerToolMessages<Value: StudyPersistedState>: View {
    @ObservedObject var storage: SpeakerToolStorage<Value>
    @ObservedObject var speakerMap: SpeakerMapModel
    let recover: () -> Void
    @State private var confirmsRecovery = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if speakerMap.loadFailed {
                HStack {
                    Text("The speaker map could not be read. Open Speaker Map to recover it.")
                        .foregroundColor(.red)
                    Spacer()
                    Button("Retry") { speakerMap.reload() }
                }
            }
            if let error = storage.errorText {
                HStack {
                    Text(error).foregroundColor(.red).textSelection(.enabled)
                    Spacer()
                    if storage.loadFailed {
                        Button("Recover…") { confirmsRecovery = true }
                    } else {
                        Button("Dismiss") { storage.dismissError() }
                    }
                }
            }
        }
        .confirmationDialog("Recover saved data?", isPresented: $confirmsRecovery) {
            Button("Recover", role: .destructive) { recover() }
        } message: {
            Text("Unreadable data will be kept in a backup file.")
        }
    }
}

struct SpeakerSequenceControls: View {
    @ObservedObject var playback: SpeakerSequencePlayer
    let tracks: [AudioTrack]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let turn = playback.active {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(turn.speaker) — \(tracks.first(where: { $0.id == turn.trackID })?.title ?? "Missing episode")")
                            .font(.headline)
                        Text("Turn \(playback.index + 1) of \(playback.queue.count) · \(SpeakerMapTime.format(turn.start))–\(SpeakerMapTime.format(turn.end))")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("Previous") { playback.previous() }
                    Button(playback.isPlaying ? "Pause" : "Play") { playback.togglePause() }
                        .disabled(playback.waiting)
                    Button("Next") { playback.next() }
                    Button("Stop") { playback.stop() }
                }
            }
            if let error = playback.errorText {
                Text(error).foregroundColor(.red)
            } else if let status = playback.statusText {
                Text(status).font(.caption).foregroundColor(.secondary)
            }
            if !playback.warnings.isEmpty {
                DisclosureGroup("Skipped \(playback.warnings.count) unavailable turns") {
                    ScrollView {
                        VStack(alignment: .leading) {
                            ForEach(Array(playback.warnings.enumerated()), id: \.offset) { item in
                                Text(item.element).font(.caption).foregroundColor(.orange)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 90)
                }
            }
        }
    }
}

@MainActor
enum SpeakerToolExportPanel {
    static func choose(name: String) -> URL? {
        let panel = NSSavePanel()
        if let type = UTType(filenameExtension: "md") {
            panel.allowedContentTypes = [type]
        }
        panel.nameFieldStringValue = name + ".md"
        return panel.runModal() == .OK ? panel.url : nil
    }
}
