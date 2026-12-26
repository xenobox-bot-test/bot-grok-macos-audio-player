import SwiftUI
import AudioPlayerCore

public struct SpeedBoostControl: View {
    @ObservedObject var model: PlayerViewModel
    @State private var isHeld = false

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        HStack(spacing: 4) {
            Label(model.speedBoostButtonTitle, systemImage: "hare.fill")
                .font(.caption.weight(model.isSpeedBoostActive ? .bold : .regular))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    Capsule().fill(model.isSpeedBoostActive ? Color.accentColor.opacity(0.35) : Color.secondary.opacity(0.12))
                )
                .contentShape(Capsule())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in
                            guard !isHeld else { return }
                            isHeld = true
                            model.beginSpeedBoost()
                        }
                        .onEnded { _ in
                            isHeld = false
                            model.endSpeedBoost()
                        }
                )
                .onDisappear {
                    if isHeld {
                        isHeld = false
                        model.endSpeedBoost()
                    }
                }
                .help(model.speedBoostHelp)
                .accessibilityIdentifier("speedBoostHoldButton")
            Menu {
                ForEach(model.speedBoostRateOptions, id: \.self) { option in
                    Button {
                        model.setSpeedBoostRate(option)
                    } label: {
                        if PlaybackRate(option) == model.speedBoostRate {
                            Label(SpeedBoostPolicy.rateLabel(PlaybackRate(option)), systemImage: "checkmark")
                        } else {
                            Text(SpeedBoostPolicy.rateLabel(PlaybackRate(option)))
                        }
                    }
                }
            } label: {
                Text(SpeedBoostPolicy.rateLabel(model.speedBoostRate))
                    .font(.caption)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Speed used while Hold to Speed Up is pressed")
            .accessibilityIdentifier("speedBoostRateMenu")
            if let status = model.speedBoostStatus, !model.isSpeedBoostActive {
                Text(status)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .accessibilityIdentifier("speedBoostStatusText")
            }
        }
    }
}
