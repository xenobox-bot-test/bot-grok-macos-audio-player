import AppKit
import SwiftUI
import AudioPlayerCore

public struct DrivingModeView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    private var scale: CGFloat {
        CGFloat(model.drivingModeTextMultiplier)
    }

    public var body: some View {
        VStack(spacing: 18 * scale) {
            HStack {
                Label("Driving Mode", systemImage: "car.fill")
                    .font(.system(size: 18 * scale, weight: .semibold))
                Spacer()
                Button {
                    model.presentDrivingModeSettings()
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 22 * scale))
                }
                .buttonStyle(.plain)
                .help("Driving Mode Settings")
                .accessibilityIdentifier("drivingModeSettingsButton")
                Button {
                    _ = model.exitDrivingMode()
                } label: {
                    Label("Exit", systemImage: "xmark.circle.fill")
                        .font(.system(size: 20 * scale, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("exitDrivingModeButton")
            }

            if let warning = model.drivingModeRecoveryWarningText {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.orange)
                    Text(warning)
                        .font(.system(size: 13 * scale))
                    Spacer()
                    Button("Dismiss") { model.dismissDrivingModeRecoveryWarning() }
                        .buttonStyle(.borderless)
                }
                .padding(8)
                .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
            }

            Spacer(minLength: 0)

            HStack(alignment: .center, spacing: 28) {
                artwork
                VStack(alignment: .leading, spacing: 8) {
                    Text(model.drivingModeTitleText)
                        .font(.system(size: 40 * scale, weight: .bold))
                        .lineLimit(2)
                        .minimumScaleFactor(0.5)
                        .accessibilityIdentifier("drivingModeTitle")
                    Text(model.drivingModeSubtitleText)
                        .font(.system(size: 24 * scale))
                        .foregroundStyle(model.drivingModeSecondaryColor)
                        .lineLimit(1)
                        .accessibilityIdentifier("drivingModeSubtitle")
                }
                Spacer(minLength: 0)
            }

            VStack(spacing: 4) {
                Slider(
                    value: Binding(
                        get: { model.drivingModeProgressFraction },
                        set: { _ = model.drivingModeSeek(toProgress: $0) }
                    ),
                    in: 0...1
                )
                .disabled(!model.drivingModeCanSeek)
                .accessibilityIdentifier("drivingModeProgressSlider")
                HStack {
                    Text(model.drivingModeElapsedText)
                    Spacer()
                    Text(model.drivingModeRemainingText)
                }
                .font(.system(size: 20 * scale, weight: .medium).monospacedDigit())
                .foregroundStyle(model.drivingModeSecondaryColor)
            }

            HStack(spacing: 36 * scale) {
                transportButton(
                    symbol: "backward.end.fill",
                    title: "Previous",
                    size: 44,
                    identifier: "drivingModePreviousButton"
                ) { _ = model.drivingModePreviousTrack() }
                transportButton(
                    symbol: model.drivingModeBackwardSymbolName,
                    title: "Back \(model.drivingModeSettings.skipInterval.rawValue)s",
                    size: 60,
                    identifier: "drivingModeSkipBackwardButton"
                ) { _ = model.drivingModeSkipBackward() }
                transportButton(
                    symbol: model.drivingModePlayPauseSymbolName,
                    title: model.drivingModePlayPauseTitle,
                    size: 84,
                    identifier: "drivingModePlayPauseButton"
                ) { _ = model.drivingModeTogglePlayPause() }
                transportButton(
                    symbol: model.drivingModeForwardSymbolName,
                    title: "Forward \(model.drivingModeSettings.skipInterval.rawValue)s",
                    size: 60,
                    identifier: "drivingModeSkipForwardButton"
                ) { _ = model.drivingModeSkipForward() }
                transportButton(
                    symbol: "forward.end.fill",
                    title: "Next",
                    size: 44,
                    identifier: "drivingModeNextButton"
                ) { _ = model.drivingModeNextTrack() }
            }
            .disabled(model.currentTrack == nil)

            if model.drivingModeSettings.showsUpcomingTracks {
                upcoming
            }

            Spacer(minLength: 0)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(model.drivingModeForegroundColor)
        .tint(model.drivingModeControlTint)
        .background(model.drivingModeBackgroundColor)
        .accessibilityIdentifier("drivingModeScreen")
    }

    private var artwork: some View {
        Group {
            if let data = model.displayedCurrentTrackArtwork?.data, let image = NSImage(data: data) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(model.drivingModeSecondaryColor.opacity(0.18))
                    Image(systemName: model.currentTrack?.kind == .podcast ? "mic.fill" : "music.note")
                        .font(.system(size: 56 * scale))
                        .foregroundStyle(model.drivingModeSecondaryColor)
                }
            }
        }
        .frame(width: 150 * scale, height: 150 * scale)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var upcoming: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.drivingModeUpcomingSummaryText)
                .font(.system(size: 16 * scale, weight: .semibold))
                .foregroundStyle(model.drivingModeSecondaryColor)
            ForEach(model.drivingModeUpcomingTracks) { track in
                HStack {
                    Image(systemName: "text.line.first.and.arrowtriangle.forward")
                    Text(track.title)
                        .lineLimit(1)
                    Spacer()
                    Text(DrivingModeProgress.clock(track.duration))
                        .monospacedDigit()
                        .foregroundStyle(model.drivingModeSecondaryColor)
                }
                .font(.system(size: 18 * scale))
            }
        }
        .frame(maxWidth: 720, alignment: .leading)
        .accessibilityIdentifier("drivingModeUpcomingList")
    }

    private func transportButton(
        symbol: String,
        title: String,
        size: CGFloat,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: size * scale))
                    .frame(width: 96 * scale, height: 96 * scale)
                    .background(model.drivingModeControlTint.opacity(0.16), in: Circle())
                Text(title)
                    .font(.system(size: 15 * scale, weight: .medium))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(identifier)
    }
}

public struct DrivingModeSettingsView: View {
    @ObservedObject private var model: PlayerViewModel
    private let onClose: () -> Void

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Driving Mode")
                        .font(.title2.bold())
                    Text(model.drivingModeSummaryText)
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                        .accessibilityIdentifier("drivingModeSummary")
                }
                Spacer()
                Button("Done", action: onClose)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("closeDrivingModeSettingsButton")
            }

            Text("Driving Mode covers the window with large playback buttons, long skip jumps and the Up Next list so it is easy to use at a glance.")
                .font(.callout)
                .foregroundStyle(Color.secondary)

            GroupBox("Skip Buttons") {
                Picker("Skip", selection: Binding(
                    get: { model.drivingModeSettings.skipInterval },
                    set: { model.setDrivingModeSkipInterval($0) }
                )) {
                    ForEach(DrivingModeSkipInterval.allCases) { interval in
                        Text(interval.title).tag(interval)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("drivingModeSkipIntervalPicker")
                .padding(.top, 4)
            }

            GroupBox("Display") {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Text Size", selection: Binding(
                        get: { model.drivingModeSettings.textScale },
                        set: { model.setDrivingModeTextScale($0) }
                    )) {
                        ForEach(DrivingModeTextScale.allCases) { scale in
                            Text(scale.title).tag(scale)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("drivingModeTextScalePicker")

                    Toggle("High Contrast (white on black, yellow controls)", isOn: Binding(
                        get: { model.drivingModeSettings.usesHighContrast },
                        set: { model.setDrivingModeHighContrast($0) }
                    ))
                    .accessibilityIdentifier("drivingModeHighContrastToggle")

                    Toggle("Keep the Screen Awake in Driving Mode", isOn: Binding(
                        get: { model.drivingModeSettings.keepsScreenAwake },
                        set: { model.setDrivingModeKeepsScreenAwake($0) }
                    ))
                    .accessibilityIdentifier("drivingModeKeepAwakeToggle")
                }
                .padding(.top, 4)
            }

            GroupBox("Up Next") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Show Upcoming Tracks", isOn: Binding(
                        get: { model.drivingModeSettings.showsUpcomingTracks },
                        set: { model.setDrivingModeShowsUpcomingTracks($0) }
                    ))
                    .accessibilityIdentifier("drivingModeShowsUpcomingToggle")
                    Stepper(
                        "Upcoming tracks shown: \(model.drivingModeSettings.upcomingTrackLimit)",
                        value: Binding(
                            get: { model.drivingModeSettings.upcomingTrackLimit },
                            set: { model.setDrivingModeUpcomingTrackLimit($0) }
                        ),
                        in: DrivingModeSettings.upcomingTrackLimitRange
                    )
                    .disabled(!model.drivingModeSettings.showsUpcomingTracks)
                    .accessibilityIdentifier("drivingModeUpcomingLimitStepper")
                }
                .padding(.top, 4)
            }

            HStack {
                if model.isDrivingModeActive {
                    Button("Exit Driving Mode") {
                        _ = model.exitDrivingMode()
                        onClose()
                    }
                    .accessibilityIdentifier("settingsExitDrivingModeButton")
                } else {
                    Button("Start Driving Mode") {
                        _ = model.enterDrivingMode()
                    }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("startDrivingModeButton")
                }
                Button("Reset Settings") { _ = model.resetDrivingModePreferences() }
                    .disabled(!model.drivingModeSettings.hasCustomPreferences)
                    .accessibilityIdentifier("resetDrivingModeButton")
                Spacer()
                if let status = model.drivingModeStatusText {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                        .accessibilityIdentifier("drivingModeStatusText")
                }
            }
        }
        .padding(16)
        .frame(minWidth: 520, minHeight: 460)
        .accessibilityIdentifier("drivingModeSettingsSheet")
    }
}
