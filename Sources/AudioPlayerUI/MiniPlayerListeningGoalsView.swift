import SwiftUI
import AudioPlayerCore

public struct MiniPlayerListeningGoalsView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(MiniPlayerListeningGoalsText.title)
                    .font(.headline)
                Spacer(minLength: 8)
                Button(MiniPlayerListeningGoalsText.copyTitle) {
                    _ = model.copyMiniPlayerGoalsSummary()
                }
                .controlSize(.small)
                .accessibilityIdentifier("miniPlayerGoalsCopyButton")
                Button(MiniPlayerListeningGoalsText.resetSessionTitle) {
                    _ = model.resetMiniPlayerGoalsSession()
                }
                .controlSize(.small)
                .disabled(!model.miniPlayerGoalsCanResetSession)
                .accessibilityIdentifier("miniPlayerGoalsResetSessionButton")
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(model.miniPlayerGoalsTodayProgressText)
                        .font(.subheadline.monospacedDigit())
                        .accessibilityIdentifier("miniPlayerGoalsTodayProgress")
                    Spacer(minLength: 8)
                    Text(model.miniPlayerGoalsHeadlineText)
                        .font(.caption.weight(model.miniPlayerGoalsIsReached ? .semibold : .regular))
                        .foregroundStyle(model.miniPlayerGoalsIsReached ? Color.green : Color.secondary)
                        .accessibilityIdentifier("miniPlayerGoalsHeadline")
                }
                ProgressView(value: model.miniPlayerGoalsProgressFraction)
                    .progressViewStyle(.linear)
                    .tint(model.miniPlayerGoalsIsReached ? Color.green : Color.accentColor)
                    .accessibilityIdentifier("miniPlayerGoalsProgressBar")
            }
            HStack(spacing: 6) {
                Button(MiniPlayerListeningGoalsText.stepDownTitle) {
                    _ = model.stepMiniPlayerGoalsGoal(up: false)
                }
                .controlSize(.small)
                .disabled(!model.miniPlayerGoalsCanStepDown)
                .accessibilityIdentifier("miniPlayerGoalsStepDownButton")
                ForEach(model.miniPlayerGoalsPresets, id: \.self) { minutes in
                    Button(model.miniPlayerGoalsPresetLabel(minutes)) {
                        _ = model.selectMiniPlayerGoalsPreset(minutes)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(model.isMiniPlayerGoalsPresetSelected(minutes) ? Color.accentColor : Color.secondary)
                    .accessibilityIdentifier("miniPlayerGoalsPreset_\(minutes)")
                }
                Button(MiniPlayerListeningGoalsText.stepUpTitle) {
                    _ = model.stepMiniPlayerGoalsGoal(up: true)
                }
                .controlSize(.small)
                .disabled(!model.miniPlayerGoalsCanStepUp)
                .accessibilityIdentifier("miniPlayerGoalsStepUpButton")
            }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                statLine(symbol: "flame", text: model.miniPlayerGoalsStreakText, identifier: "miniPlayerGoalsStreak")
                if let goalStreak = model.miniPlayerGoalsGoalStreakText {
                    statLine(symbol: "target", text: goalStreak, identifier: "miniPlayerGoalsGoalStreak")
                }
                if let weekMet = model.miniPlayerGoalsWeekMetText {
                    statLine(symbol: "calendar", text: weekMet, identifier: "miniPlayerGoalsWeekMet")
                }
                statLine(symbol: "checkmark.circle", text: model.miniPlayerGoalsCompletedText, identifier: "miniPlayerGoalsCompleted")
                statLine(symbol: "calendar.badge.clock", text: model.miniPlayerGoalsWeekText, identifier: "miniPlayerGoalsWeek")
            }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                statLine(symbol: "hare", text: model.miniPlayerGoalsSessionSummaryText, identifier: "miniPlayerGoalsSession")
                HStack(spacing: 12) {
                    Text(model.miniPlayerGoalsSpeedSavedText)
                        .accessibilityIdentifier("miniPlayerGoalsSpeedSaved")
                    Text(model.miniPlayerGoalsSkippedText)
                        .accessibilityIdentifier("miniPlayerGoalsSkipped")
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }
            if let status = model.miniPlayerGoalsStatusText {
                HStack(spacing: 6) {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerGoalsPopoverStatus")
                    Spacer(minLength: 4)
                    Button {
                        model.dismissMiniPlayerGoalsStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .accessibilityIdentifier("miniPlayerGoalsPopoverDismissStatusButton")
                }
            }
        }
        .padding(12)
        .frame(width: 440)
        .accessibilityIdentifier("miniPlayerGoalsPopover")
    }

    private func statLine(symbol: String, text: String, identifier: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: 16)
            Text(text)
                .font(.caption.monospacedDigit())
                .accessibilityIdentifier(identifier)
        }
    }
}
