import SwiftUI
import AudioPlayerCore

public struct MiniPlayerSkipTrimView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(model.miniPlayerSkipTrimTitle)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(model.miniPlayerSkipTrimSummaryText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerSkipTrimSummary")
            }
            ForEach(MiniPlayerSkipDirection.allCases) { direction in
                HStack(spacing: 6) {
                    Text(direction.title)
                        .font(.caption)
                        .frame(width: 84, alignment: .leading)
                    ForEach(model.miniPlayerSkipTrimPresets, id: \.self) { seconds in
                        Button(SkipInterval.label(for: seconds)) {
                            _ = model.setMiniPlayerSkipSeconds(seconds, direction: direction)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(model.isMiniPlayerSkipSelected(seconds, direction: direction) ? Color.accentColor : Color.secondary)
                        .accessibilityIdentifier(direction == .backward ? "miniPlayerSkipBackPreset" : "miniPlayerSkipForwardPreset")
                    }
                }
            }
            Button(MiniPlayerSkipTrimText.resetSkipTitle) {
                _ = model.resetMiniPlayerSkipToSharedInterval()
            }
            .disabled(!model.canResetMiniPlayerSkipToSharedInterval)
            .accessibilityIdentifier("miniPlayerSkipTrimResetSkipButton")
            Divider()
            if let unavailable = model.miniPlayerTrimUnavailableText {
                Text(unavailable)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerSkipTrimUnavailable")
            } else {
                trimRow(title: "Intro Skip", intro: true)
                trimRow(title: "Outro Skip", intro: false)
                HStack(spacing: 8) {
                    Button(MiniPlayerSkipTrimText.setIntroNowTitle) {
                        _ = model.setMiniPlayerIntroSkipToNow()
                    }
                    .disabled(!model.canSetMiniPlayerIntroToNow)
                    .accessibilityIdentifier("miniPlayerSetIntroToNowButton")
                    Button(MiniPlayerSkipTrimText.setOutroNowTitle) {
                        _ = model.setMiniPlayerOutroSkipFromNow()
                    }
                    .disabled(!model.canSetMiniPlayerOutroFromNow)
                    .accessibilityIdentifier("miniPlayerSetOutroFromNowButton")
                }
                HStack(spacing: 8) {
                    Button(MiniPlayerSkipTrimText.clearIntroTitle) {
                        _ = model.clearMiniPlayerIntroSkip()
                    }
                    .disabled(!model.canClearMiniPlayerIntroSkip)
                    .accessibilityIdentifier("miniPlayerClearIntroButton")
                    Button(MiniPlayerSkipTrimText.clearOutroTitle) {
                        _ = model.clearMiniPlayerOutroSkip()
                    }
                    .disabled(!model.canClearMiniPlayerOutroSkip)
                    .accessibilityIdentifier("miniPlayerClearOutroButton")
                    Button(MiniPlayerSkipTrimText.clearTrimTitle) {
                        _ = model.clearMiniPlayerTrim()
                    }
                    .disabled(!model.canClearMiniPlayerTrim)
                    .accessibilityIdentifier("miniPlayerClearTrimButton")
                }
            }
            Text(model.miniPlayerPlayableRangeText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("miniPlayerPlayableRange")
            if let status = model.miniPlayerSkipTrimStatusText {
                HStack(spacing: 6) {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerSkipTrimPopoverStatus")
                    Spacer(minLength: 4)
                    Button {
                        model.dismissMiniPlayerSkipTrimStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .accessibilityIdentifier("miniPlayerSkipTrimPopoverDismissStatusButton")
                }
            }
        }
        .padding(12)
        .frame(width: 400)
        .accessibilityIdentifier("miniPlayerSkipTrimPopover")
    }

    private func trimRow(title: String, intro: Bool) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.caption)
                .frame(width: 84, alignment: .leading)
            ForEach(model.miniPlayerTrimPresets, id: \.self) { seconds in
                let selected = intro ? model.isMiniPlayerIntroPresetSelected(seconds) : model.isMiniPlayerOutroPresetSelected(seconds)
                Button(MiniPlayerSkipTrimText.trimPresetTitle(seconds)) {
                    if intro {
                        _ = model.setMiniPlayerIntroSkip(seconds)
                    } else {
                        _ = model.setMiniPlayerOutroSkip(seconds)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(selected ? Color.accentColor : Color.secondary)
                .accessibilityIdentifier(intro ? "miniPlayerIntroPreset" : "miniPlayerOutroPreset")
            }
        }
    }
}
