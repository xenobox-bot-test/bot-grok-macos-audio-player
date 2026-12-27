import SwiftUI
import AudioPlayerCore

struct BookmarkTourAutoplayView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var tours: BookmarkTourModel
    @ObservedObject var autoplay: BookmarkTourAutoplayModel
    @Environment(\.dismiss) private var dismiss

    @State private var original: BookmarkTour
    @State private var settings: BookmarkTourAutoplaySettings
    @State private var durations: [UUID: Int]
    @State private var error: String?
    @State private var showsRecap = false
    @State private var recoveredRecap: BookmarkTourSessionRecap?

    init(player: PlayerViewModel, tours: BookmarkTourModel, tour: BookmarkTour) {
        self.player = player
        self.tours = tours
        self.autoplay = tours.autoplay
        _original = State(initialValue: tour)
        _settings = State(initialValue: tour.autoplaySettings)
        _durations = State(initialValue: Self.customDurations(tour))
    }

    private static func customDurations(_ tour: BookmarkTour) -> [UUID: Int] {
        var result: [UUID: Int] = [:]
        for item in tour.items {
            if let seconds = item.autoplaySeconds {
                result[item.bookmarkID] = seconds
            }
        }
        return result
    }

    private var current: BookmarkTour? { tours.saved.tour(original.id) }

    private var hasChanges: Bool {
        settings != original.autoplaySettings || durations != Self.customDurations(original)
    }

    private var isStale: Bool {
        hasChanges && current != original
    }

    @ViewBuilder
    var body: some View {
        if showsRecap {
            BookmarkTourSessionRecapView(
                player: player,
                tours: tours,
                tourID: recoveredRecap?.tourID ?? original.id,
                onClose: {
                    recoveredRecap = nil
                    showsRecap = false
                },
                onFollowUpCreated: { dismiss() },
                initialSessionID: recoveredRecap?.id,
                onResumed: {
                    error = nil
                    if let recoveredRecap, recoveredRecap.tourID != original.id,
                       let resumed = tours.saved.tour(recoveredRecap.tourID) {
                        load(resumed)
                    }
                    recoveredRecap = nil
                    showsRecap = false
                },
                resumeBlockedReason: hasChanges
                    ? "Save or discard your changes before starting autoplay."
                    : nil
            )
        } else {
            autoplayContent
        }
    }

    private var autoplayContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Autoplay: \(current?.name ?? original.name)").font(.title2)
                Spacer()
                Button("Close") {
                    autoplay.stop()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            Text("Each stop plays for its saved amount of audio, including the lead-in, and then moves to the next stop. Closing this window stops autoplay.")
                .font(.caption)
                .foregroundColor(.secondary)

            if current == nil {
                Text("This bookmark tour no longer exists").foregroundColor(.red)
            }

            BookmarkTourRecoveryBanner(
                player: player,
                tours: tours,
                resumeBlockedReason: hasChanges
                    ? "Save or discard your changes before starting autoplay."
                    : nil,
                openRecap: { recap in
                    recoveredRecap = recap
                    showsRecap = true
                },
                onResumed: { id in
                    error = nil
                    if id != original.id, let resumed = tours.saved.tour(id) {
                        load(resumed)
                    }
                }
            )

            playbackControls

            if let error {
                Text(error).foregroundColor(.red)
            }
            if isStale {
                HStack {
                    Text("The tour changed while you were editing. Discard your changes to load the latest settings.")
                        .foregroundColor(.red)
                    Spacer()
                    Button("Discard Changes") { resetDraft() }
                }
            }

            if autoplay.hasRetainedBreakReview {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Unsaved break note").font(.headline)
                    TextEditor(text: $autoplay.breakNote)
                        .frame(height: 55)
                        .border(Color.secondary.opacity(0.3))
                    if let reviewError = autoplay.breakReviewError {
                        Text(reviewError).font(.caption).foregroundColor(.red)
                    }
                    HStack {
                        Button("Save Unsaved Review") { autoplay.saveBreakReview() }
                        Button("Discard Unsaved Review") { autoplay.discardRetainedBreakReview() }
                    }
                }
            }

            if !autoplay.isOnBreak {
                generalSettings
                    .disabled(autoplay.isActive || current == nil || tours.loadFailed)
            }

            List {
                if let current {
                    ForEach(tours.stops(for: current, player: player)) { stop in
                        stopRow(stop)
                    }
                }
            }

            HStack {
                Text("Total saved audio time: \(AllBookmarksLog.clock(totalSeconds))")
                    .font(.caption)
                    .foregroundColor(.secondary)
                if settings.breakDuration > 0 {
                    Text("Breaks: \(AllBookmarksLog.clock(totalBreakSeconds))")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button("Discard Changes") { resetDraft() }
                    .disabled(!hasChanges || autoplay.isActive)
                Button("Save Autoplay Settings") { save() }
                    .disabled(!hasChanges || isStale || autoplay.isActive || current == nil || tours.loadFailed)
            }
        }
        .padding(20)
        .frame(minWidth: 680, minHeight: 600)
        .onChange(of: current) { value in
            if let value, !hasChanges {
                load(value)
            }
        }
        .onDisappear {
            autoplay.stop()
        }
    }

    private var totalSeconds: TimeInterval {
        guard let current else { return 0 }
        return current.items.reduce(0) { total, item in
            if settings.onlyUnreviewed && item.status != .pending && item.listenAgain != true {
                return total
            }
            return total + Double(durations[item.bookmarkID] ?? settings.defaultSeconds)
        }
    }

    private var totalBreakSeconds: TimeInterval {
        guard let current else { return 0 }
        let count = current.items.filter {
            !settings.onlyUnreviewed || $0.status == .pending || $0.listenAgain == true
        }.count
        return Double(max(0, count - 1) * settings.breakDuration)
    }

    private var breakControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(autoplay.phase == .restPaused ? "Break paused" : "Break for notes")
                    .font(.headline)
                if let id = autoplay.currentStopID, let current,
                   let stop = tours.stops(for: current, player: player).first(where: { $0.id == id }) {
                    Text(stop.title).lineLimit(1)
                }
                Spacer()
                Text("\(Int(autoplay.remaining.rounded(.up))) seconds remaining")
                    .monospacedDigit()
                    .accessibilityLabel("Break time remaining: \(Int(autoplay.remaining.rounded(.up))) seconds")
            }
            ProgressView(value: min(autoplay.breakElapsed, autoplay.breakLimit), total: max(1, autoplay.breakLimit))
            if let next = autoplay.nextStopID, let current,
               let stop = tours.stops(for: current, player: player).first(where: { $0.id == next }) {
                Text("Next: \(stop.title)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            TextEditor(text: $autoplay.breakNote)
                .frame(height: 70)
                .border(Color.secondary.opacity(0.3))
                .accessibilityLabel("Note for the finished stop")
            HStack {
                Picker("Review status", selection: $autoplay.breakStatus) {
                    ForEach(BookmarkTourItemStatus.allCases) { status in
                        Text(status.title).tag(status)
                    }
                }
                .frame(width: 240)
                Toggle("Listen again", isOn: $autoplay.breakListenAgain)
                    .toggleStyle(.checkbox)
                Spacer()
                Text("\(autoplay.breakNote.trimmingCharacters(in: .whitespacesAndNewlines).count) / 1,000")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Button("Save Review") { autoplay.saveBreakReview() }
                    .disabled(!autoplay.hasUnsavedBreakReview)
            }
            if let reviewError = autoplay.breakReviewError {
                Text(reviewError).font(.caption).foregroundColor(.red)
            }
            Text("Unsaved review changes are saved automatically when the break ends.")
                .font(.caption)
                .foregroundColor(.secondary)
            HStack {
                if autoplay.phase == .restPaused {
                    Button("Resume Break") { autoplay.resumeBreak() }
                } else {
                    Button("Pause Break") { autoplay.pauseBreak() }
                }
                Button("Add 10 Seconds to Break") { autoplay.extendBreak(by: 10) }
                    .disabled(!autoplay.canExtend)
                Button("Play Next Stop Now") { autoplay.continueAfterBreak() }
                Spacer()
                Button("Stop Autoplay") { autoplay.stop() }
            }
        }
    }

    private var playbackControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            if autoplay.isActive && autoplay.resumedFromSessionID != nil {
                Text("Resumed remaining stops from a previous session")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            if autoplay.isOnBreak {
                breakControls
            } else if autoplay.isActive {
                HStack {
                    Text("Stop \(autoplay.index + 1) of \(autoplay.stopIDs.count)")
                        .font(.headline)
                    if let id = autoplay.currentStopID, let current,
                       let stop = tours.stops(for: current, player: player).first(where: { $0.id == id }) {
                        Text(stop.title).lineLimit(1)
                    }
                    Spacer()
                    Text("\(Int(autoplay.remaining.rounded(.up))) seconds remaining")
                        .monospacedDigit()
                }
                ProgressView(value: min(autoplay.elapsed, autoplay.limit), total: max(1, autoplay.limit))
                HStack {
                    if autoplay.phase == .paused {
                        Button("Resume Autoplay") { autoplay.resume() }
                    } else {
                        Button("Pause Autoplay") { autoplay.pause() }
                    }
                    Button("Add 10 Seconds") { autoplay.extend(by: 10) }
                        .disabled(!autoplay.canExtend)
                    Button(autoplay.index + 1 == autoplay.stopIDs.count ? "Skip and Finish" : "Skip to Next Stop") {
                        autoplay.skip()
                    }
                    Spacer()
                    Button("Stop Autoplay") { autoplay.stop() }
                }
            } else {
                HStack {
                    Button("Autoplay from Current Stop") { start(fromBeginning: false) }
                    Button("Autoplay from Beginning") { start(fromBeginning: true) }
                    Spacer()
                }
                .disabled(hasChanges || current == nil || current?.items.isEmpty == true || tours.loadFailed || autoplay.hasRetainedBreakReview)
                if hasChanges {
                    Text("Save or discard your changes before starting autoplay.")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            if let message = autoplay.message {
                Text(message)
                    .font(.caption)
                    .foregroundColor(autoplay.phase == .interrupted ? .red : .secondary)
            }
            if !autoplay.isActive {
                if let recap = autoplay.lastRecap, recap.tourID == original.id {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Session recap: \(recap.outcome.title)").font(.headline)
                                Text("\(AllBookmarksLog.clock(recap.totalListeningSeconds)) listened. Notes changed: \(recap.noteChanges.count). Listen again: \(recap.listenAgainStops.count).")
                                    .font(.caption).foregroundColor(.secondary)
                                if tours.recaps.unsaved.contains(where: { $0.id == recap.id }) {
                                    Text("This recap could not be saved. Open it to retry or export it.")
                                        .font(.caption).foregroundColor(.red)
                                }
                            }
                            Spacer()
                            Button("View Session Recap") { showsRecap = true }
                        }
                        BookmarkTourResumeRemainingView(
                            player: player,
                            tours: tours,
                            recap: recap,
                            showsStops: false,
                            blockedReason: hasChanges
                                ? "Save or discard your changes before starting autoplay."
                                : nil,
                            onResumed: {
                                error = nil
                                showsRecap = false
                            }
                        )
                        .id(recap.id)
                    }
                } else {
                    Button("Session History…") { showsRecap = true }
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(6)
    }

    private var generalSettings: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Stepper(
                    "Default time: \(settings.defaultSeconds) seconds",
                    value: $settings.defaultSeconds,
                    in: BookmarkTourAutoplaySettings.allowedSeconds,
                    step: 5
                )
                Spacer()
                Button("Use Default for All Stops") { durations = [:] }
                    .disabled(durations.isEmpty)
            }
            Stepper(
                settings.breakDuration == 0
                    ? "Break between stops: Off"
                    : "Break between stops: \(settings.breakDuration) seconds",
                value: $settings.breakDuration,
                in: BookmarkTourAutoplaySettings.allowedBreakSeconds,
                step: 5
            )
            Text("Audio pauses during each break so you can write notes. There is no break after the last stop, and skipping a stop goes directly to the next one.")
                .font(.caption)
                .foregroundColor(.secondary)
            Toggle("Only play stops that are not reviewed or marked to listen again", isOn: $settings.onlyUnreviewed)
                .toggleStyle(.checkbox)
            Picker("When a stop ends", selection: $settings.completion) {
                ForEach(BookmarkTourAutoplayCompletion.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            if settings.completion == .updateReviewStatus {
                Text("Completing a stop also clears its Listen again mark. Stopping early leaves the unfinished stop unchanged.")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
    }

    private func stopRow(_ stop: BookmarkTourStop) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("\(stop.position). \(stop.title)")
                    .font(autoplay.isActive && autoplay.currentStopID == stop.id ? .body.bold() : .body)
                    .lineLimit(1)
                if autoplay.isActive && autoplay.currentStopID == stop.id {
                    Text(autoplay.isOnBreak ? "On break" : "Playing now").font(.caption).foregroundColor(.accentColor)
                }
                Spacer()
                Text(stop.item.status.title).font(.caption).foregroundColor(.secondary)
                Toggle("Custom time", isOn: Binding(
                    get: { durations[stop.id] != nil },
                    set: { enabled in
                        if enabled {
                            durations[stop.id] = settings.defaultSeconds
                        } else {
                            durations.removeValue(forKey: stop.id)
                        }
                    }
                ))
                .toggleStyle(.checkbox)
                .disabled(autoplay.isActive || tours.loadFailed)

                if durations[stop.id] != nil {
                    Stepper(
                        "\(durations[stop.id] ?? settings.defaultSeconds) seconds",
                        value: Binding(
                            get: { durations[stop.id] ?? settings.defaultSeconds },
                            set: { durations[stop.id] = $0 }
                        ),
                        in: BookmarkTourAutoplaySettings.allowedSeconds,
                        step: 5
                    )
                    .frame(width: 150)
                    .disabled(autoplay.isActive || tours.loadFailed)
                } else {
                    Text("\(settings.defaultSeconds) seconds")
                        .foregroundColor(.secondary)
                        .frame(width: 150, alignment: .leading)
                }
            }
            if let problem = stop.problem {
                Text(problem).font(.caption).foregroundColor(.red)
            }
        }
        .padding(.vertical, 2)
    }

    private func load(_ tour: BookmarkTour) {
        original = tour
        settings = tour.autoplaySettings
        durations = Self.customDurations(tour)
    }

    private func resetDraft() {
        if let current {
            load(current)
        }
        error = nil
    }

    private func save() {
        if autoplay.save(settings, durations: durations, for: original) {
            if let current { load(current) }
            error = nil
        } else {
            error = tours.errorText ?? autoplay.message ?? "Could not save autoplay settings"
        }
    }

    private func start(fromBeginning: Bool) {
        guard !hasChanges, let current else { return }
        error = nil
        _ = autoplay.start(current.id, fromBeginning: fromBeginning, player: player)
    }
}
