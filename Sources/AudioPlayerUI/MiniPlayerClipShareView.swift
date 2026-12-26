import SwiftUI
import AudioPlayerCore

public struct MiniPlayerClipShareView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(MiniPlayerClipShareText.title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Picker("Format", selection: styleBinding) {
                    ForEach(model.miniPlayerClipShareStyles) { style in
                        Text(style.title).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 170)
                .accessibilityIdentifier("miniPlayerClipShareStylePicker")
            }
            if let citation = model.miniPlayerClipShareTimestampCitation {
                HStack(spacing: 6) {
                    Text(citation)
                        .font(.caption)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerClipShareTimestampPreview")
                    Spacer(minLength: 4)
                    Button(MiniPlayerClipShareText.copyTimestampTitle) {
                        _ = model.copyMiniPlayerTimestampCitation()
                    }
                    .controlSize(.small)
                    .accessibilityIdentifier("miniPlayerCopyTimestampButton")
                }
            } else {
                Text(MiniPlayerClipShareText.needsTrack)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerClipShareNoTrack")
            }
            Divider()
            HStack(spacing: 6) {
                ForEach(model.miniPlayerClipShareWindows) { window in
                    Button(window.title) {
                        _ = model.selectMiniPlayerClipWindow(window)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(model.isMiniPlayerClipWindowSelected(window) ? Color.accentColor : Color.secondary)
                    .disabled(!model.miniPlayerClipShareHasTrack)
                    .accessibilityIdentifier("miniPlayerClipWindow_" + window.rawValue)
                }
            }
            HStack(spacing: 6) {
                Text(model.miniPlayerClipWindow.title)
                    .font(.caption.weight(.semibold))
                Text(model.miniPlayerClipSharePreviewText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerClipSharePreview")
            }
            if let clipCitation = model.miniPlayerClipShareClipCitation {
                Text(clipCitation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .accessibilityIdentifier("miniPlayerClipShareClipCitation")
            }
            HStack(spacing: 6) {
                Button(MiniPlayerClipShareText.copyClipTitle) {
                    _ = model.copyMiniPlayerClipCitation()
                }
                .controlSize(.small)
                .disabled(model.miniPlayerClipShareRange == nil)
                .accessibilityIdentifier("miniPlayerCopyClipRangeButton")
                Button(MiniPlayerClipShareText.saveClipTitle) {
                    _ = model.saveMiniPlayerClip()
                }
                .controlSize(.small)
                .disabled(model.miniPlayerClipShareRange == nil)
                .accessibilityIdentifier("miniPlayerSaveClipButton")
                Button(MiniPlayerClipShareText.previewTitle) {
                    _ = model.previewMiniPlayerClipFromStart()
                }
                .controlSize(.small)
                .disabled(model.miniPlayerClipShareRange == nil)
                .accessibilityIdentifier("miniPlayerPreviewClipButton")
            }
            if !model.miniPlayerClipShareSavedClips.isEmpty {
                Divider()
                Text(MiniPlayerClipShareText.savedClipsTitle)
                    .font(.caption.weight(.semibold))
                ForEach(model.miniPlayerClipShareSavedClips) { clip in
                    Button {
                        _ = model.jumpToMiniPlayerSavedClip(clip.id)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "scissors")
                            Text(model.miniPlayerClipShareSavedClipText(clip))
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("miniPlayerSavedClipRow")
                }
            }
            if let status = model.miniPlayerClipShareStatusText {
                HStack(spacing: 6) {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerClipSharePopoverStatus")
                    Spacer(minLength: 4)
                    Button {
                        model.dismissMiniPlayerClipShareStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .accessibilityIdentifier("miniPlayerClipSharePopoverDismissStatusButton")
                }
            }
        }
        .padding(12)
        .frame(width: 440)
        .accessibilityIdentifier("miniPlayerClipSharePopover")
    }

    private var styleBinding: Binding<MiniPlayerClipShareStyle> {
        Binding(
            get: { model.miniPlayerClipShareStyle },
            set: { _ = model.selectMiniPlayerClipShareStyle($0) }
        )
    }
}
