import SwiftUI
import AudioPlayerCore

public struct TrackAudioInspectorView: View {
    @ObservedObject private var model: PlayerViewModel
    private let onClose: () -> Void

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Audio Info")
                        .font(.title2.weight(.semibold))
                    if let details = model.trackAudioInspectorDetails {
                        Text(details.title)
                            .font(.headline)
                            .accessibilityIdentifier("trackAudioInspectorTitle")
                        Text(details.artist)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let details = model.trackAudioInspectorDetails {
                    Text(details.formatName)
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.accentColor.opacity(0.16))
                        .clipShape(Capsule())
                        .accessibilityIdentifier("trackAudioInspectorFormatBadge")
                }
            }

            if let message = model.trackAudioInspectorAvailabilityMessage {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("trackAudioInspectorAvailabilityMessage")
            }

            if let details = model.trackAudioInspectorDetails {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                    row("Format", details.formatName, "trackAudioInspectorFormat")
                    row("Sample Rate", details.sampleRateText, "trackAudioInspectorSampleRate")
                    row("Channels", details.channelLayoutText, "trackAudioInspectorChannels")
                    row("Bit Depth", details.bitDepthText, "trackAudioInspectorBitDepth")
                    row("Bitrate", details.bitrateText, "trackAudioInspectorBitrate")
                    row("Duration", details.durationText, "trackAudioInspectorDuration")
                    row("File Size", details.fileSizeText, "trackAudioInspectorFileSize")
                    if let modified = model.trackAudioInspectorModifiedText {
                        row("Modified", modified, "trackAudioInspectorModified")
                    }
                    row("File Name", details.fileName, "trackAudioInspectorFileName")
                    GridRow(alignment: .top) {
                        Text("Path")
                            .foregroundStyle(.secondary)
                        Text(details.path)
                            .textSelection(.enabled)
                            .lineLimit(3)
                            .truncationMode(.middle)
                            .accessibilityIdentifier("trackAudioInspectorPath")
                    }
                }
                .font(.callout)
            } else {
                Text("This track is no longer in the library")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("trackAudioInspectorMissingTrack")
            }

            if let status = model.trackAudioInspectorStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("trackAudioInspectorStatus")
            }

            HStack {
                Button("Copy Path") { model.copyTrackAudioInspectorPath() }
                    .disabled(model.trackAudioInspectorDetails == nil)
                    .accessibilityIdentifier("trackAudioInspectorCopyPathButton")
                Button("Copy Audio Info") { model.copyTrackAudioInspectorSummary() }
                    .disabled(model.trackAudioInspectorDetails == nil)
                    .accessibilityIdentifier("trackAudioInspectorCopySummaryButton")
                Button("Show in Finder") { model.revealTrackAudioInspectorFileInFinder() }
                    .disabled(!model.canRevealTrackAudioInspectorFile)
                    .accessibilityIdentifier("trackAudioInspectorRevealButton")
                Button("Refresh") { model.refreshTrackAudioInspector() }
                    .disabled(model.trackAudioInspectorDetails == nil)
                    .accessibilityIdentifier("trackAudioInspectorRefreshButton")
                Spacer()
                Button("Done") { onClose() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("trackAudioInspectorDoneButton")
            }
        }
        .padding(20)
        .frame(minWidth: 460)
    }

    private func row(_ label: String, _ value: String, _ identifier: String) -> some View {
        GridRow {
            Text(label)
                .foregroundStyle(.secondary)
            Text(value)
                .textSelection(.enabled)
                .accessibilityIdentifier(identifier)
        }
    }
}
