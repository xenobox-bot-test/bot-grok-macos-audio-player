import Foundation
import SwiftUI
import AudioPlayerCore

extension TrackColorLabel {
    public var displayColor: Color {
        switch self {
        case .red: return .red
        case .orange: return .orange
        case .yellow: return .yellow
        case .green: return .green
        case .blue: return .blue
        case .purple: return .purple
        case .gray: return .gray
        }
    }
}

extension PlayerViewModel {
    public var trackColorLabelChoices: [TrackColorLabel] {
        TrackColorLabel.allCases
    }

    public var trackColorLabelFilterChoices: [TrackColorLabelFilter] {
        TrackColorLabelFilter.choices
    }

    public func trackColorLabel(for trackID: UUID) -> TrackColorLabel? {
        TrackColorLabelLog.color(for: trackID, in: trackColorLabelSettings.assignments)
    }

    public func trackColorLabelName(for color: TrackColorLabel) -> String {
        TrackColorLabelLog.name(for: color, in: trackColorLabelSettings.customNames)
    }

    public func trackColorLabelDisplayColor(for trackID: UUID) -> Color? {
        trackColorLabel(for: trackID)?.displayColor
    }

    public func trackColorLabelHelp(for trackID: UUID) -> String? {
        guard let color = trackColorLabel(for: trackID) else { return nil }
        return "Color label: \(trackColorLabelName(for: color))"
    }

    public func trackColorLabelChoiceTitle(_ color: TrackColorLabel, for trackID: UUID) -> String {
        let name = trackColorLabelName(for: color)
        return trackColorLabel(for: trackID) == color ? "\(name) (Current)" : name
    }

    private func trackIsKnown(_ trackID: UUID) -> Bool {
        library.contains(where: { $0.id == trackID }) || controller.queue.contains(where: { $0.id == trackID })
    }

    @discardableResult
    public func setTrackColorLabel(_ color: TrackColorLabel, for trackID: UUID) -> Bool {
        guard trackIsKnown(trackID) else {
            trackColorLabelErrorText = "That track is no longer in the library"
            touch()
            return false
        }
        guard trackColorLabel(for: trackID) != color else { return false }
        var settings = trackColorLabelSettings
        settings.assignments = TrackColorLabelLog.setting(color, for: trackID, in: settings.assignments)
        trackColorLabelSettings = settings
        trackColorLabelErrorText = nil
        trackColorLabelStatusText = "Labeled \(trackTitle(for: trackID)) as \(trackColorLabelName(for: color))"
        persistTrackColorLabelSettings()
        touch()
        return true
    }

    public func canClearTrackColorLabel(for trackID: UUID) -> Bool {
        trackColorLabel(for: trackID) != nil
    }

    @discardableResult
    public func clearTrackColorLabel(for trackID: UUID) -> Bool {
        guard let color = trackColorLabel(for: trackID) else { return false }
        var settings = trackColorLabelSettings
        settings.assignments = TrackColorLabelLog.clearing(trackID, in: settings.assignments)
        trackColorLabelSettings = settings
        trackColorLabelErrorText = nil
        trackColorLabelStatusText = "Removed the \(trackColorLabelName(for: color)) label from \(trackTitle(for: trackID))"
        persistTrackColorLabelSettings()
        touch()
        return true
    }

    private func trackTitle(for trackID: UUID) -> String {
        if let track = (library + controller.queue).first(where: { $0.id == trackID }) {
            return displayTitle(for: track)
        }
        return "track"
    }

    private var knownTrackIDs: Set<UUID> {
        Set(library.map(\.id) + controller.queue.map(\.id))
    }

    public var labeledTrackCount: Int {
        let known = knownTrackIDs
        return trackColorLabelSettings.assignments.filter { known.contains($0.trackID) }.count
    }

    public var canClearAllTrackColorLabels: Bool {
        !trackColorLabelSettings.assignments.isEmpty
    }

    @discardableResult
    public func clearAllTrackColorLabels() -> Bool {
        guard canClearAllTrackColorLabels else { return false }
        let count = trackColorLabelSettings.assignments.count
        var settings = trackColorLabelSettings
        settings.assignments = []
        trackColorLabelSettings = settings
        trackColorLabelErrorText = nil
        trackColorLabelStatusText = count == 1 ? "Cleared 1 color label" : "Cleared \(count) color labels"
        persistTrackColorLabelSettings()
        touch()
        return true
    }

    @discardableResult
    public func renameTrackColorLabel(_ color: TrackColorLabel, to raw: String) -> Bool {
        let updatedNames = TrackColorLabelLog.renaming(color, to: raw, in: trackColorLabelSettings.customNames)
        guard updatedNames != trackColorLabelSettings.customNames else { return false }
        var settings = trackColorLabelSettings
        settings.customNames = updatedNames
        trackColorLabelSettings = settings
        trackColorLabelErrorText = nil
        let name = trackColorLabelName(for: color)
        trackColorLabelStatusText = name == color.defaultName
            ? "\(color.defaultName) uses its default name again"
            : "Renamed \(color.defaultName) to \(name)"
        persistTrackColorLabelSettings()
        touch()
        return true
    }

    public var hasCustomTrackColorLabelNames: Bool {
        !trackColorLabelSettings.customNames.isEmpty
    }

    @discardableResult
    public func resetTrackColorLabelNames() -> Bool {
        guard hasCustomTrackColorLabelNames else { return false }
        var settings = trackColorLabelSettings
        settings.customNames = [:]
        trackColorLabelSettings = settings
        trackColorLabelStatusText = "Color labels use their default names again"
        persistTrackColorLabelSettings()
        touch()
        return true
    }

    public var libraryColorLabelFilter: TrackColorLabelFilter {
        trackColorLabelSettings.filter
    }

    public var isLibraryColorLabelFilterActive: Bool {
        libraryColorLabelFilter.isActive
    }

    public func libraryColorLabelFilterTitle(_ filter: TrackColorLabelFilter) -> String {
        switch filter {
        case .anyLabel: return "Any Color Label"
        case .unlabeled: return "No Color Label"
        case .color(let color): return trackColorLabelName(for: color)
        }
    }

    public var libraryColorLabelFilterMenuTitle: String {
        isLibraryColorLabelFilterActive ? "Color: " + libraryColorLabelFilterTitle(libraryColorLabelFilter) : "Color Label"
    }

    public func libraryColorLabelFilterCount(_ filter: TrackColorLabelFilter) -> Int {
        let candidates = tracksMatchingFiltersExceptDuration
            .filter { libraryDurationFilter.includes(duration: $0.duration) }
            .filter { libraryRatingFilter.includes(stars: ratingStars(for: $0.id)) }
        return TrackColorLabelLog.filtered(candidates, by: filter, assignments: trackColorLabelSettings.assignments).count
    }

    public func libraryColorLabelFilterOptionTitle(_ filter: TrackColorLabelFilter) -> String {
        libraryColorLabelFilterTitle(filter) + " (" + String(libraryColorLabelFilterCount(filter)) + ")"
    }

    @discardableResult
    public func setLibraryColorLabelFilter(_ filter: TrackColorLabelFilter) -> Bool {
        guard filter != libraryColorLabelFilter else { return false }
        var settings = trackColorLabelSettings
        settings.filter = filter
        trackColorLabelSettings = settings
        persistTrackColorLabelSettings()
        touch()
        return true
    }

    @discardableResult
    public func resetLibraryColorLabelFilter() -> Bool {
        setLibraryColorLabelFilter(.anyLabel)
    }

    func tracksMatchingColorLabelFilter(_ tracks: [AudioTrack]) -> [AudioTrack] {
        TrackColorLabelLog.filtered(tracks, by: libraryColorLabelFilter, assignments: trackColorLabelSettings.assignments)
    }

    public var libraryColorLabelFilterEmptyText: String? {
        guard isLibraryColorLabelFilterActive, visibleTracks.isEmpty else { return nil }
        switch libraryColorLabelFilter {
        case .unlabeled: return "No tracks without a color label"
        case .color(let color): return "No tracks labeled \(trackColorLabelName(for: color))"
        case .anyLabel: return nil
        }
    }

    public func presentTrackColorLabelNamesEditor() {
        isTrackColorLabelNamesEditorPresented = true
    }

    public func dismissTrackColorLabelNamesEditor() {
        isTrackColorLabelNamesEditorPresented = false
    }

    public func dismissTrackColorLabelRecoveryWarning() {
        trackColorLabelRecoveryWarningText = nil
    }

    private func persistTrackColorLabelSettings() {
        trackColorLabelStore?.saveTrackColorLabelSettings(trackColorLabelSettings)
    }
}
