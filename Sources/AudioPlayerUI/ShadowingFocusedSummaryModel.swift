import Foundation
import AudioPlayerCore

@MainActor
public extension SpeakerShadowingModel {
    func focusedSummary(_ identifier: String) throws -> ShadowingFocusedSummary {
        guard let player else {
            throw SpeakerMapError.invalid("Open Speaker Shadowing Practice before viewing focused practice results")
        }
        guard !storage.loadFailed, !sourceFailed else {
            throw SpeakerMapError.invalid("Recover saved data before viewing focused practice results")
        }
        return try storage.saved.focusedSummary(
            identifier: identifier,
            map: player.speakerMap.saved,
            tracks: tracks,
            at: now()
        )
    }

    @discardableResult
    func finishFocusedPracticeEarly() -> Bool {
        guard canUseDailyReview() else { return false }
        guard let session = dailyReview.session, session.focusedTitle != nil, !session.isFinished else {
            storage.errorText = "There is no unfinished focused practice"
            return false
        }
        let saved = storage.change("Finished focused practice early. Saved ratings were kept", recordUndo: false) { state in
            guard var current = state.review.session, current == session else {
                throw SpeakerMapError.invalid("The focused practice session changed")
            }
            current.focusedStoppedAt = current.position
            current.position = current.items.count
            state.review.session = current
            state.review.lastUndo = ShadowingReviewUndo(
                action: "finishing focused practice",
                changes: [],
                previousSession: session,
                recordID: nil
            )
        }
        if saved { stop() }
        return saved
    }

    @discardableResult
    func setFocusedFollowUpCard(_ key: ShadowingReviewKey, included: Bool, summary identifier: String) -> Bool {
        guard canUseDailyReview() else { return false }
        return storage.change(nil, recordUndo: false) { state in
            try state.updateFocusedSession(identifier) { session in
                guard session.isFinished else {
                    throw SpeakerMapError.invalid("Finish this focused practice before choosing follow-up cards")
                }
                guard session.items.contains(where: { $0.key == key }) else {
                    throw SpeakerMapError.invalid("This card was not part of the focused practice")
                }
                var excluded = session.focusedFollowUpExcluded ?? []
                excluded.removeAll { $0 == key }
                if !included { excluded.append(key) }
                session.focusedFollowUpExcluded = excluded
            }
        }
    }

    @discardableResult
    func setFocusedFollowUpRepetitions(_ repetitions: Int, summary identifier: String) -> Bool {
        guard canUseDailyReview() else { return false }
        return storage.change(nil, recordUndo: false) { state in
            guard (1...5).contains(repetitions) else {
                throw SpeakerMapError.invalid("Choose between 1 and 5 repetitions")
            }
            try state.updateFocusedSession(identifier) { session in
                guard session.isFinished else {
                    throw SpeakerMapError.invalid("Finish this focused practice before changing follow-up repetitions")
                }
                session.focusedFollowUpRepetitions = repetitions
            }
        }
    }

    @discardableResult
    func startFocusedFollowUp(_ identifier: String) -> Bool {
        guard canUseDailyReview() else { return false }
        if let session = dailyReview.session, !session.isFinished {
            storage.errorText = "Resume or end the saved review session before starting another focused practice"
            return false
        }
        do {
            let summary = try focusedSummary(identifier)
            var settings = dailyReview.settings
            settings.repetitions = summary.repetitions
            let plan = try summary.followUpPlan(settings: settings)
            guard !plan.items.isEmpty else {
                throw SpeakerMapError.invalid("There are no selected cards available for another focused practice")
            }
            var session = ShadowingReviewSession(items: plan.items, startedAt: now(), settings: settings)
            session.focusedTitle = "Follow-up: " + summary.baseTitle
            session.focusedID = UUID()
            session.focusedBaseTitle = summary.baseTitle
            session.focusedRound = summary.round == Int.max ? Int.max : summary.round + 1
            session.focusedResults = []
            let savedSession = session
            let saved = storage.change("Started follow-up focused practice", recordUndo: false) { state in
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
    func deleteFocusedSummary(_ identifier: String) -> Bool {
        guard !storage.loadFailed else {
            storage.errorText = "Recover the saved data before making changes"
            return false
        }
        return storage.change("Removed saved focused practice summary", recordUndo: false) { state in
            guard var archive = state.review.focusedArchive,
                  archive.contains(where: { $0.focusedIdentifier == identifier }) else {
                throw SpeakerMapError.invalid("This saved focused practice summary is no longer available")
            }
            archive.removeAll { $0.focusedIdentifier == identifier }
            state.review.focusedArchive = archive
        }
    }

    @discardableResult
    func exportFocusedSummary(_ identifier: String, to url: URL) -> Bool {
        guard canUseDailyReview(), let player else { return false }
        do {
            let summary = try focusedSummary(identifier)
            return storage.export(
                summary.markdown(tracks: tracks),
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
