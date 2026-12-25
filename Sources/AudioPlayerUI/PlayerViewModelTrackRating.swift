import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    func ratingStars(for trackID: UUID) -> Int? {
        TrackRatingLog.stars(for: trackID, in: trackRatings)
    }

    public func trackRating(for trackID: UUID) -> Int? {
        ratingStars(for: trackID)
    }

    public func trackRatingBadgeText(for trackID: UUID) -> String? {
        guard let stars = ratingStars(for: trackID) else { return nil }
        return TrackRatingLog.badgeText(stars: stars)
    }

    public func trackRatingHelp(for trackID: UUID) -> String? {
        guard let stars = ratingStars(for: trackID) else { return nil }
        return "Rated \(TrackRatingLog.starsText(stars))"
    }

    public var trackRatingChoices: [Int] {
        TrackRatingLog.starChoices
    }

    public func trackRatingChoiceTitle(stars: Int, for trackID: UUID) -> String {
        TrackRatingLog.choiceTitle(stars: stars, current: ratingStars(for: trackID))
    }

    public func isTrackRatingSelected(stars: Int, for trackID: UUID) -> Bool {
        ratingStars(for: trackID) == stars
    }

    @discardableResult
    public func setTrackRating(_ stars: Int, for trackID: UUID) -> Bool {
        guard TrackRatingLog.isValid(stars) else {
            trackRatingErrorText = "Choose a rating from 1 to 5 stars"
            touch()
            return false
        }
        guard library.contains(where: { $0.id == trackID }) || controller.queue.contains(where: { $0.id == trackID }) else {
            trackRatingErrorText = "That track is no longer in the library"
            touch()
            return false
        }
        guard ratingStars(for: trackID) != stars else { return false }
        trackRatings = TrackRatingLog.setting(stars, for: trackID, in: trackRatings)
        trackRatingErrorText = nil
        persistTrackRatings()
        touch()
        return true
    }

    @discardableResult
    public func clearTrackRating(for trackID: UUID) -> Bool {
        guard ratingStars(for: trackID) != nil else { return false }
        trackRatings = TrackRatingLog.clearing(trackID, in: trackRatings)
        trackRatingErrorText = nil
        persistTrackRatings()
        touch()
        return true
    }

    public func canClearTrackRating(for trackID: UUID) -> Bool {
        ratingStars(for: trackID) != nil
    }

    public var ratedTrackCount: Int {
        let present = Set(library.map(\.id) + controller.queue.map(\.id))
        return trackRatings.filter { present.contains($0.trackID) }.count
    }

    public var canClearAllTrackRatings: Bool {
        !trackRatings.isEmpty
    }

    @discardableResult
    public func clearAllTrackRatings() -> Bool {
        guard !trackRatings.isEmpty else { return false }
        trackRatings = []
        trackRatingErrorText = nil
        persistTrackRatings()
        touch()
        return true
    }

    public var libraryRatingFilterMenuTitle: String {
        libraryRatingFilter.isActive ? "Rating: " + libraryRatingFilter.title : "Rating"
    }

    public var isLibraryRatingFilterActive: Bool {
        libraryRatingFilter.isActive
    }

    public func libraryRatingFilterOptionTitle(_ filter: LibraryRatingFilter) -> String {
        filter.title + " (" + String(libraryRatingFilterCount(filter)) + ")"
    }

    public func libraryRatingFilterCount(_ filter: LibraryRatingFilter) -> Int {
        let candidates = tracksMatchingFiltersExceptDuration
            .filter { libraryDurationFilter.includes(duration: $0.duration) }
        return filter.filtered(candidates) { ratingStars(for: $0) }.count
    }

    @discardableResult
    public func setLibraryRatingFilter(_ filter: LibraryRatingFilter) -> Bool {
        guard filter != libraryRatingFilter else { return false }
        libraryRatingFilter = filter
        persistPlaybackPreferences()
        touch()
        return true
    }

    @discardableResult
    public func resetLibraryRatingFilter() -> Bool {
        setLibraryRatingFilter(.anyRating)
    }

    public var libraryRatingFilterEmptyText: String? {
        guard libraryRatingFilter.isActive, visibleTracks.isEmpty else { return nil }
        return "No tracks match \(libraryRatingFilter.title)"
    }

    private func persistTrackRatings() {
        libraryStore?.saveTrackRatings(trackRatings)
    }

    func dropTrackRatingsNoLongerPresent() {
        let present = Set(library.map(\.id) + controller.queue.map(\.id))
        let kept = TrackRatingLog.keeping(trackIDs: present, in: trackRatings)
        guard kept != trackRatings else { return }
        trackRatings = kept
        persistTrackRatings()
    }
}
