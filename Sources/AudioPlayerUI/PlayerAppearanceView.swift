import SwiftUI
import AudioPlayerCore

public struct PlayerAppearanceView: View {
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
                    Text("Appearance")
                        .font(.title2.bold())
                    Text(model.playerAppearanceSummaryText)
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                        .accessibilityIdentifier("playerAppearanceSummary")
                }
                Spacer()
                Button("Done", action: onClose)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("closePlayerAppearanceButton")
            }

            if let warning = model.playerAppearanceRecoveryWarningText {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.orange)
                    Text(warning)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { model.dismissPlayerAppearanceRecoveryWarning() }
                        .buttonStyle(.borderless)
                }
                .padding(8)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            GroupBox("Theme") {
                Picker("Theme", selection: Binding(
                    get: { model.playerAppearanceSettings.theme },
                    set: { model.setPlayerAppearanceTheme($0) }
                )) {
                    ForEach(PlayerAppearanceTheme.allCases) { theme in
                        Text(theme.title).tag(theme)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("playerAppearanceThemePicker")
                .padding(.top, 4)
            }

            GroupBox("Accent Color") {
                HStack(spacing: 10) {
                    ForEach(PlayerAppearanceAccent.allCases) { accent in
                        let selected = model.playerAppearanceSettings.accent == accent
                        Button {
                            model.setPlayerAppearanceAccent(accent)
                        } label: {
                            Circle()
                                .fill(model.playerAppearanceSwatchColor(for: accent))
                                .frame(width: 22, height: 22)
                                .overlay {
                                    Circle()
                                        .strokeBorder(selected ? Color.primary : Color.clear, lineWidth: 2)
                                        .padding(-3)
                                }
                        }
                        .buttonStyle(.plain)
                        .help(accent.title)
                        .accessibilityLabel(accent.title)
                        .accessibilityIdentifier("playerAppearanceAccent_\(accent.rawValue)")
                    }
                    Spacer()
                    Text(model.playerAppearanceSettings.accent.title)
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                }
                .padding(.top, 4)
            }

            GroupBox("Layout") {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Density", selection: Binding(
                        get: { model.playerAppearanceSettings.density },
                        set: { model.setPlayerAppearanceDensity($0) }
                    )) {
                        ForEach(PlayerAppearanceDensity.allCases) { density in
                            Text(density.title).tag(density)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("playerAppearanceDensityPicker")

                    Picker("Text Size", selection: Binding(
                        get: { model.playerAppearanceSettings.textSize },
                        set: { model.setPlayerAppearanceTextSize($0) }
                    )) {
                        ForEach(PlayerAppearanceTextSize.allCases) { size in
                            Text(size.title).tag(size)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("playerAppearanceTextSizePicker")

                    Toggle("Alternating Row Backgrounds in the Library", isOn: Binding(
                        get: { model.playerAppearanceSettings.usesAlternatingRowBackgrounds },
                        set: { model.setPlayerAppearanceAlternatingRows($0) }
                    ))
                    .accessibilityIdentifier("playerAppearanceAlternatingRowsToggle")
                }
                .padding(.top, 4)
            }

            GroupBox("Preview") {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(["Morning News", "Evening Story", "Weekend Mix"].enumerated()), id: \.offset) { index, title in
                        HStack {
                            Image(systemName: index == 0 ? "play.circle.fill" : "music.note")
                            Text(title)
                            Spacer()
                            Text("12:00")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(Color.secondary)
                        }
                        .padding(.vertical, model.playerAppearanceRowVerticalPadding)
                        .padding(.horizontal, 6)
                        .background(
                            model.playerAppearanceSettings.usesAlternatingRowBackgrounds && index % 2 == 1
                                ? Color.primary.opacity(0.05)
                                : Color.clear
                        )
                    }
                    Button("Sample Button") {}
                        .padding(.top, 4)
                }
                .padding(.top, 4)
                .accessibilityIdentifier("playerAppearancePreview")
            }

            HStack {
                Button("Reset to Defaults") { _ = model.resetPlayerAppearance() }
                    .disabled(model.playerAppearanceSettings.isStandard)
                    .accessibilityIdentifier("resetPlayerAppearanceButton")
                Spacer()
                if let status = model.playerAppearanceStatusText {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                        .accessibilityIdentifier("playerAppearanceStatusText")
                }
            }
        }
        .padding(16)
        .frame(minWidth: 520, minHeight: 520)
        .accessibilityIdentifier("playerAppearanceSheet")
    }
}

private struct PlayerAppearanceAccentModifier: ViewModifier {
    let color: Color?

    func body(content: Content) -> some View {
        if let color {
            content.tint(color)
        } else {
            content
        }
    }
}

extension View {
    public func playerAppearanceAccent(_ color: Color?) -> some View {
        modifier(PlayerAppearanceAccentModifier(color: color))
    }
}
