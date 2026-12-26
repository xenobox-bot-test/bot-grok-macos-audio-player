import SwiftUI
import AudioPlayerCore

public struct MiniPlayerSegmentLoopView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(MiniPlayerSegmentLoopText.title)
                    .font(.headline)
                Spacer(minLength: 8)
                Text(model.miniPlayerSegmentLoopRangeText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerSegmentLoopRange")
            }
            HStack(spacing: 8) {
                Button(model.miniPlayerSegmentLoopStartButtonTitle) {
                    _ = model.markMiniPlayerSegmentLoopStart()
                }
                .disabled(!model.canMarkMiniPlayerSegmentLoop)
                .accessibilityIdentifier("miniPlayerSegmentLoopSetStartButton")
                Button(model.miniPlayerSegmentLoopEndButtonTitle) {
                    _ = model.markMiniPlayerSegmentLoopEnd()
                }
                .disabled(!model.canMarkMiniPlayerSegmentLoopEnd)
                .accessibilityIdentifier("miniPlayerSegmentLoopSetEndButton")
            }
            Divider()
            HStack(spacing: 8) {
                ForEach(MiniPlayerSegmentLoopMath.recentChoices, id: \.self) { seconds in
                    Button(MiniPlayerSegmentLoopText.recentTitle(seconds: seconds)) {
                        _ = model.loopMiniPlayerRecentSeconds(seconds)
                    }
                    .disabled(!model.canMarkMiniPlayerSegmentLoop)
                    .accessibilityIdentifier("miniPlayerSegmentLoopRecent\(Int(seconds))Button")
                }
            }
            Button(MiniPlayerSegmentLoopText.currentChapterTitle) {
                _ = model.loopMiniPlayerCurrentChapter()
            }
            .disabled(!model.canLoopMiniPlayerCurrentChapter)
            .accessibilityIdentifier("miniPlayerSegmentLoopChapterButton")
            Divider()
            Toggle(isOn: Binding(
                get: { model.isMiniPlayerSegmentLoopSwitchOn },
                set: { _ = model.setMiniPlayerSegmentLoopEnabled($0) }
            )) {
                Text(MiniPlayerSegmentLoopText.enabledTitle)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .disabled(!model.canToggleMiniPlayerSegmentLoop)
            .accessibilityIdentifier("miniPlayerSegmentLoopEnabledToggle")
            HStack(spacing: 8) {
                Button(MiniPlayerSegmentLoopText.jumpToStartTitle) {
                    _ = model.jumpToMiniPlayerSegmentLoopStart()
                }
                .disabled(!model.canJumpToMiniPlayerSegmentLoopStart)
                .accessibilityIdentifier("miniPlayerSegmentLoopJumpButton")
                Button(MiniPlayerSegmentLoopText.clearTitle) {
                    _ = model.clearMiniPlayerSegmentLoop()
                }
                .disabled(!model.hasMiniPlayerSegmentLoopMarks)
                .accessibilityIdentifier("miniPlayerSegmentLoopClearButton")
            }
            if let status = model.miniPlayerSegmentLoopStatusText {
                HStack(spacing: 6) {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerSegmentLoopPopoverStatus")
                    Spacer(minLength: 4)
                    Button {
                        model.dismissMiniPlayerSegmentLoopStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .accessibilityIdentifier("miniPlayerSegmentLoopPopoverDismissStatusButton")
                }
            }
        }
        .padding(12)
        .frame(width: 320)
        .accessibilityIdentifier("miniPlayerSegmentLoopPopover")
    }
}
