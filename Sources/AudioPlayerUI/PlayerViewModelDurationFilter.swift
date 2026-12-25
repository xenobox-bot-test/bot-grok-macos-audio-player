import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var libraryDurationFilterMenuTitle: String {
        guard libraryDurationFilter.isActive else { return "Length" }
        return "Length: " + libraryDurationFilter.title
    }

    public var isLibraryDurationFilterActive: Bool {
        libraryDurationFilter.isActive
    }

    public func libraryDurationFilterOptionTitle(_ filter: LibraryDurationFilter) -> String {
        filter.title + " (" + String(libraryDurationFilterCount(filter)) + ")"
    }

    public func libraryDurationFilterCount(_ filter: LibraryDurationFilter) -> Int {
        filter.filtered(tracksMatchingFiltersExceptDuration).count
    }

    @discardableResult
    public func setLibraryDurationFilter(_ filter: LibraryDurationFilter) -> Bool {
        guard filter != libraryDurationFilter else { return false }
        libraryDurationFilter = filter
        persistPlaybackPreferences()
        touch()
        return true
    }

    @discardableResult
    public func resetLibraryDurationFilter() -> Bool {
        setLibraryDurationFilter(.anyLength)
    }
}
