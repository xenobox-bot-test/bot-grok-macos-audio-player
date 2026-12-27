import Foundation
import AudioPlayerCore

@MainActor
public extension BookmarkTourModel {
    func followUpPlan(
        for sourceID: UUID,
        options: BookmarkTourFollowUpOptions,
        player: PlayerViewModel
    ) -> BookmarkTourFollowUpPlan? {
        guard let source = saved.tour(sourceID) else { return nil }
        return BookmarkTourFollowUpPlan(stops: stops(for: source, player: player), options: options)
    }

    @discardableResult
    func createFollowUp(
        from source: BookmarkTour,
        name: String,
        options: BookmarkTourFollowUpOptions,
        expectedIDs: [UUID],
        playImmediately: Bool,
        player: PlayerViewModel
    ) -> UUID? {
        var created: UUID?
        let date = now()
        let success = change("Created follow-up bookmark tour") { state in
            created = try state.createFollowUp(
                from: source,
                name: name,
                options: options,
                stops: stops(for: source, player: player),
                expectedIDs: expectedIDs,
                at: date
            )
        }
        guard success, let created else { return nil }
        if playImmediately && !resume(created, player: player) {
            errorText = "Follow-up tour saved, but playback could not start. "
                + (errorText ?? "Try playing a stop again")
        }
        return created
    }

    @discardableResult
    func selectRelatedTour(_ id: UUID) -> Bool {
        change(nil) { state in
            guard state.tour(id) != nil else {
                throw BookmarkTourError.invalid("This bookmark tour no longer exists")
            }
            state.selectedTourID = id
        }
    }
}
