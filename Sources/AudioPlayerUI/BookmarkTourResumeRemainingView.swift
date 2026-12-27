import SwiftUI
import AudioPlayerCore

struct BookmarkTourResumeRemainingView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var tours: BookmarkTourModel
    @ObservedObject var autoplay: BookmarkTourAutoplayModel
    let recap: BookmarkTourSessionRecap
    let showsStops: Bool
    let blockedReason: String?
    let onResumed: () -> Void

    @State private var error: String?

    init(
        player: PlayerViewModel,
        tours: BookmarkTourModel,
        recap: BookmarkTourSessionRecap,
        showsStops: Bool,
        blockedReason: String? = nil,
        onResumed: @escaping () -> Void
    ) {
        self.player = player
        self.tours = tours
        self.autoplay = tours.autoplay
        self.recap = recap
        self.showsStops = showsStops
        self.blockedReason = blockedReason
        self.onResumed = onResumed
    }

    private var plan: BookmarkTourRemainingStops {
        recap.remainingStops(in: tours.saved.tour(recap.tourID))
    }

    private func title(_ stop: BookmarkTourRecapStop) -> String {
        player.bookmarkStore.bookmark(id: stop.id)?.title ?? stop.title
    }

    var body: some View {
        let remaining = plan
        let tour = tours.saved.tour(recap.tourID)
        let seconds = remaining.stops.reduce(0.0) { total, stop in
            let full = Double(tour?.autoplaySeconds(for: stop.id) ?? 0)
            guard let tour,
                  let entry = player.allBookmarksEntries.first(where: { $0.id == stop.id }) else {
                return total + full
            }
            let track = (player.library + player.controller.queue).first { $0.id == entry.trackID }
            let restored = stop.positionResume(
                bookmarkTime: entry.bookmark.time,
                leadIn: tour.leadIn,
                duration: track?.duration ?? 0,
                defaultSeconds: full
            )
            return total + (restored?.remainingSeconds ?? full)
        }
        let hasSavedPosition = remaining.stops.contains { $0.hasSavedPosition }
        let audioProblem = remaining.stops.compactMap { stop -> String? in
            guard let problem = tours.recapPlaybackProblem(stop.id, player: player) else { return nil }
            return "\(title(stop)): \(problem)"
        }.first
        let blocked: String? = {
            if tours.loadFailed {
                return "Recover saved bookmark tours before starting autoplay"
            }
            if autoplay.isActive {
                return "Stop the current autoplay before resuming remaining stops"
            }
            if autoplay.hasRetainedBreakReview {
                return "Save or discard the unsaved break note before starting autoplay"
            }
            return blockedReason
        }()

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(remaining.stops.count) remaining \(remaining.stops.count == 1 ? "stop" : "stops")")
                        .font(.headline)
                    if remaining.canResume {
                        Text("Up to \(AllBookmarksLog.clock(seconds.rounded(.up))) of audio. " + (
                            hasSavedPosition
                                ? "An unfinished stop continues from where it stopped."
                                : "An unfinished stop starts again from its bookmark."
                        ))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                Spacer()
                Button {
                    resume(from: nil)
                } label: {
                    Label("Resume Remaining Stops", systemImage: "play.fill")
                }
                .disabled(!remaining.canResume || blocked != nil || audioProblem != nil)
            }
            if let reason = remaining.unavailableReason {
                Text(reason)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            if let missing = remaining.missingDescription {
                Text(missing)
                    .font(.caption)
                    .foregroundColor(.orange)
            }
            if remaining.canResume, let audioProblem {
                Text("Cannot resume autoplay. \(audioProblem). Restore the audio or remove unavailable stops from the tour.")
                    .font(.caption)
                    .foregroundColor(.red)
            }
            if remaining.canResume, let blocked {
                Text(blocked)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            if showsStops && remaining.canResume {
                ForEach(Array(remaining.stops.enumerated()), id: \.element.id) { position, stop in
                    let unavailable = blocked != nil || remaining.stops.dropFirst(position).contains {
                        tours.recapPlaybackProblem($0.id, player: player) != nil
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("\(position + 1). \(title(stop))")
                                .lineLimit(1)
                            Spacer()
                            Text(stop.playback.title)
                                .font(.caption)
                                .foregroundColor(.secondary)
                            if position > 0 && !stop.hasSavedPosition {
                                Button("Resume from Here") {
                                    resume(from: stop.id)
                                }
                                .disabled(unavailable)
                                .accessibilityLabel("Resume from \(title(stop))")
                            }
                        }
                        if let description = stop.savedPositionDescription, let paused = stop.pausedAtTime {
                            HStack {
                                Text(description)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Spacer()
                                Button("Continue from \(AllBookmarksLog.clock(paused))") {
                                    resume(from: stop.id)
                                }
                                .disabled(unavailable)
                                .accessibilityLabel("Continue \(title(stop)) from \(AllBookmarksLog.clock(paused))")
                                Button("Restart Stop from Beginning") {
                                    resume(from: stop.id, restartFromBeginning: true)
                                }
                                .disabled(unavailable)
                                .accessibilityLabel("Restart \(title(stop)) from beginning")
                            }
                        }
                    }
                }
            }
            if let error {
                Text(error)
                    .font(.caption)
                    .foregroundColor(.red)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(6)
        .onChange(of: recap.id) { _ in error = nil }
    }

    private func resume(from startID: UUID?, restartFromBeginning: Bool = false) {
        error = nil
        if autoplay.resumeRemainingStops(
            from: recap,
            startingAt: startID,
            restartFromBeginning: restartFromBeginning,
            player: player
        ) {
            onResumed()
        } else {
            error = autoplay.continuationError ?? "Could not resume autoplay"
        }
    }
}

struct BookmarkTourRecapSheet: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var tours: BookmarkTourModel
    let tourID: UUID
    var sessionID: UUID? = nil
    let onClose: () -> Void
    let onFollowUpCreated: () -> Void

    @State private var resumedTour: BookmarkTour?

    @ViewBuilder
    var body: some View {
        if let resumedTour {
            BookmarkTourAutoplayView(player: player, tours: tours, tour: resumedTour)
        } else {
            BookmarkTourSessionRecapView(
                player: player,
                tours: tours,
                tourID: tourID,
                onClose: onClose,
                onFollowUpCreated: onFollowUpCreated,
                initialSessionID: sessionID,
                onResumed: {
                    resumedTour = tours.saved.tour(tourID)
                }
            )
        }
    }
}
