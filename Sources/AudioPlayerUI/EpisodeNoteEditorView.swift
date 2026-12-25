import SwiftUI
import AudioPlayerCore

public struct EpisodeNoteEditorView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.episodeNoteEditorTitle)
                .font(.headline)
                .lineLimit(2)
                .accessibilityIdentifier("episodeNoteEditorTitle")
            TextEditor(text: $model.episodeNoteDraft)
                .font(.body)
                .frame(minWidth: 420, minHeight: 220)
                .overlay(alignment: .topLeading) {
                    if model.episodeNoteDraft.isEmpty {
                        Text("Write notes for this episode")
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 8)
                            .allowsHitTesting(false)
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
                .accessibilityIdentifier("episodeNoteTextEditor")
                .onChange(of: model.episodeNoteDraft) { _ in
                    model.commitEpisodeNoteDraft()
                }
            if !model.episodeNoteDraftTimestamps.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Text("Jump to")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(model.episodeNoteDraftTimestamps, id: \.self) { time in
                            Button(model.episodeNoteTimestampLabel(time)) {
                                model.playEpisodeNoteTimestamp(time)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .accessibilityIdentifier("episodeNoteTimestampButton")
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                Button(model.episodeNoteTimestampButtonTitle) {
                    model.insertTimestampIntoEpisodeNoteDraft()
                }
                .accessibilityIdentifier("insertEpisodeNoteTimestampButton")
                Button("Copy Note") {
                    model.copyEpisodeNoteDraft()
                }
                .disabled(!model.canCopyEpisodeNoteDraft)
                .accessibilityIdentifier("copyEpisodeNoteButton")
                Button("Delete Note", role: .destructive) {
                    model.deleteEpisodeNoteDraft()
                }
                .disabled(!model.canDeleteEpisodeNoteDraft)
                .accessibilityIdentifier("deleteEpisodeNoteButton")
                Spacer()
                if let status = model.episodeNoteCopyStatus {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("episodeNoteCopyStatus")
                }
                Text(model.episodeNoteDraftCharacterCountText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Done") {
                    model.dismissEpisodeNoteEditor()
                }
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("episodeNoteDoneButton")
            }
        }
        .padding(16)
        .frame(minWidth: 480)
    }
}
