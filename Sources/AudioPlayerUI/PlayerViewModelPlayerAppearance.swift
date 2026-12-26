import SwiftUI
import AudioPlayerCore

extension PlayerViewModel {
    private func persistPlayerAppearanceSettings() {
        playerAppearanceStore?.savePlayerAppearanceSettings(playerAppearanceSettings)
    }

    private func updatePlayerAppearanceSettings(_ transform: (inout PlayerAppearanceSettings) -> Void) {
        var updated = playerAppearanceSettings
        transform(&updated)
        guard updated != playerAppearanceSettings else { return }
        playerAppearanceSettings = updated
        persistPlayerAppearanceSettings()
        playerAppearanceStatusText = playerAppearanceSettings.summary
    }

    public var playerAppearanceButtonTitle: String {
        playerAppearanceSettings.isStandard ? "Appearance" : "Appearance *"
    }

    public var playerAppearanceSummaryText: String {
        playerAppearanceSettings.summary
    }

    public var playerAppearancePreferredColorScheme: ColorScheme? {
        switch playerAppearanceSettings.theme {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    public var playerAppearanceAccentColor: Color? {
        switch playerAppearanceSettings.accent {
        case .system: return nil
        case .blue: return .blue
        case .purple: return .purple
        case .pink: return .pink
        case .red: return .red
        case .orange: return .orange
        case .yellow: return .yellow
        case .green: return .green
        case .teal: return .teal
        case .graphite: return .gray
        }
    }

    public func playerAppearanceSwatchColor(for accent: PlayerAppearanceAccent) -> Color {
        switch accent {
        case .system: return .accentColor
        case .blue: return .blue
        case .purple: return .purple
        case .pink: return .pink
        case .red: return .red
        case .orange: return .orange
        case .yellow: return .yellow
        case .green: return .green
        case .teal: return .teal
        case .graphite: return .gray
        }
    }

    public var playerAppearanceControlSize: ControlSize {
        switch playerAppearanceSettings.density {
        case .compact: return .small
        case .regular: return .regular
        case .spacious: return .large
        }
    }

    public var playerAppearanceDynamicTypeSize: DynamicTypeSize {
        switch playerAppearanceSettings.textSize {
        case .small: return .small
        case .standard: return .large
        case .large: return .xLarge
        case .extraLarge: return .xxLarge
        }
    }

    public var playerAppearanceRowVerticalPadding: CGFloat {
        switch playerAppearanceSettings.density {
        case .compact: return 0
        case .regular: return 2
        case .spacious: return 7
        }
    }

    public var playerAppearanceDisplayedLibraryTracks: [AudioTrack] {
        guard isLibraryGroupingActive else { return visibleTracks }
        return visibleShowGroups.flatMap { group in
            isShowGroupCollapsed(group.id) ? [] : group.tracks
        }
    }

    public func playerAppearanceRowBackground(for track: AudioTrack) -> Color {
        guard playerAppearanceSettings.usesAlternatingRowBackgrounds,
              let index = playerAppearanceDisplayedLibraryTracks.firstIndex(where: { $0.id == track.id }),
              index % 2 == 1 else {
            return .clear
        }
        return Color.primary.opacity(0.05)
    }

    public func presentPlayerAppearance() {
        isPlayerAppearancePresented = true
    }

    public func closePlayerAppearance() {
        isPlayerAppearancePresented = false
    }

    public func dismissPlayerAppearanceRecoveryWarning() {
        playerAppearanceRecoveryWarningText = nil
    }

    public func setPlayerAppearanceTheme(_ theme: PlayerAppearanceTheme) {
        updatePlayerAppearanceSettings { $0.theme = theme }
    }

    public func setPlayerAppearanceAccent(_ accent: PlayerAppearanceAccent) {
        updatePlayerAppearanceSettings { $0.accent = accent }
    }

    public func setPlayerAppearanceDensity(_ density: PlayerAppearanceDensity) {
        updatePlayerAppearanceSettings { $0.density = density }
    }

    public func setPlayerAppearanceTextSize(_ textSize: PlayerAppearanceTextSize) {
        updatePlayerAppearanceSettings { $0.textSize = textSize }
    }

    public func setPlayerAppearanceAlternatingRows(_ enabled: Bool) {
        updatePlayerAppearanceSettings { $0.usesAlternatingRowBackgrounds = enabled }
    }

    @discardableResult
    public func resetPlayerAppearance() -> Bool {
        guard !playerAppearanceSettings.isStandard else { return false }
        playerAppearanceSettings = .standard
        persistPlayerAppearanceSettings()
        playerAppearanceStatusText = "Appearance reset to defaults"
        return true
    }
}
