import Foundation
import AudioPlayerCore

@MainActor
public extension SpeakerShadowingModel {
    func learningReport(days: Int = 7) throws -> ShadowingLearningReport {
        guard let player else {
            throw SpeakerMapError.invalid("Open Speaker Shadowing Practice before viewing learning progress")
        }
        guard !storage.loadFailed, !sourceFailed else {
            throw SpeakerMapError.invalid("Recover saved data before viewing learning progress")
        }
        return try ShadowingLearningAnalyzer.report(
            state: storage.saved,
            map: player.speakerMap.saved,
            tracks: tracks,
            aliases: player.speakerSearch.storage.saved,
            at: now(),
            calendar: reviewCalendar,
            dayCount: days
        )
    }

    @discardableResult
    func startFocusedPractice(
        scope: ShadowingPracticeScope = .all,
        days: Int = 7,
        limit: Int = 10,
        omitted: Set<ShadowingReviewKey> = []
    ) -> Bool {
        guard canUseDailyReview() else { return false }
        if let session = dailyReview.session, !session.isFinished {
            storage.errorText = "Resume or end the saved review session before starting focused practice"
            return false
        }
        do {
            let report = try learningReport(days: days)
            let settings = dailyReview.settings
            let plan = try report.plan(scope: scope, limit: limit, settings: settings, omitted: omitted)
            guard !plan.items.isEmpty else {
                throw SpeakerMapError.invalid("There are no available cards for this focused practice. Choose another speaker or episode, or include more cards")
            }
            let title: String
            switch scope {
            case .all:
                title = "All cards needing practice"
            case .speaker:
                title = report.speakers.first(where: { $0.scope == scope })?.title ?? "Selected speaker"
            case .episode:
                title = report.episodes.first(where: { $0.scope == scope })?.title ?? "Selected episode"
            }
            var session = ShadowingReviewSession(items: plan.items, startedAt: now(), settings: settings)
            session.focusedTitle = title
            session.focusedID = UUID()
            session.focusedBaseTitle = title
            session.focusedRound = 1
            session.focusedResults = []
            let savedSession = session
            let saved = storage.change("Started focused practice", recordUndo: false) { state in
                state.archiveCurrentFocusedSession()
                state.review.session = savedSession
                state.review.lastUndo = nil
            }
            guard saved else { return false }
            stop()
            return playReviewSession()
        } catch {
            storage.errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func exportLearningReport(days: Int = 7, to url: URL) -> Bool {
        guard canUseDailyReview(), let player else { return false }
        do {
            let report = try learningReport(days: days)
            return storage.export(
                report.markdown(calendar: reviewCalendar),
                to: url,
                tracks: tracks,
                speakerMap: player.speakerMap
            )
        } catch {
            storage.errorText = error.localizedDescription
            return false
        }
    }
}
