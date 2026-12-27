import SwiftUI
import AudioPlayerCore

public typealias AudioIntervalModel = AudioProjectModel<AudioIntervalProgram>

struct AudioIntervalLauncherButton: View {
    @ObservedObject var player: PlayerViewModel

    var body: some View {
        AudioProjectLauncherButton(
            player: player,
            model: player.audioIntervals,
            title: "Audio Intervals",
            systemImage: "timer",
            identifier: "openAudioIntervals"
        ) { close in
            AudioIntervalView(player: player, model: player.audioIntervals, close: close)
        }
    }
}

private struct AudioIntervalDraft: Identifiable {
    let id = UUID()
    let programID: UUID
    let kind: AudioIntervalKind
    let phase: AudioIntervalPhase
}

struct AudioIntervalView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: AudioIntervalModel
    let close: () -> Void

    @State private var newName = ""
    @State private var newTrackID: UUID?
    @State private var draft: AudioIntervalDraft?
    @State private var targetDuration = ""
    @State private var repairSourceID: UUID?
    @State private var replacementID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            AudioProjectHeader(model: model, title: "Audio Intervals", close: close)
            HStack {
                TextField("New interval program", text: $newName)
                    .textFieldStyle(.roundedBorder)
                AudioProjectTrackPicker(player: player, trackID: $newTrackID)
                    .frame(maxWidth: 320)
                Button("Create") {
                    do {
                        let track = try audioProjectTrack(player, newTrackID)
                        let program = try AudioIntervalProgram(name: newName, track: track)
                        if model.add(program) != nil { newName = "" }
                    } catch {
                        model.report(error)
                    }
                }
            }
            .disabled(model.loadFailed)
            Divider()
            if let program = model.state.selected {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        current(program)
                        Divider()
                        configuration(program)
                        Divider()
                        schedule(program)
                        Divider()
                        history(program)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .disabled(model.loadFailed)
            } else {
                Text("Create an audio program with warm-up, repeated work and rest intervals, and a cool-down.")
                    .foregroundColor(.secondary)
                Spacer()
            }
        }
        .padding(20)
        .frame(minWidth: 760, minHeight: 600)
        .sheet(item: $draft) { value in
            AudioIntervalEditor(player: player, model: model, draft: value, close: { draft = nil })
        }
        .onAppear {
            if newTrackID == nil { newTrackID = player.currentTrack?.id ?? player.library.first?.id }
        }
    }

    @ViewBuilder
    private func current(_ program: AudioIntervalProgram) -> some View {
        if let step = program.currentStep {
            HStack {
                Label(stepTitle(step, rounds: program.rounds), systemImage: step.kind.systemImage)
                    .font(.headline)
                Spacer()
                Text("\(AudioToolText.format(program.elapsedDuration)) elapsed, \(AudioToolText.format(program.remainingDuration)) remaining")
                    .monospacedDigit()
                    .foregroundColor(.secondary)
            }
            if !step.phase.instruction.isEmpty {
                Text(step.phase.instruction).font(.title3)
            }
            Text("\(step.phase.audio.sourceTitle), repetition \(program.cycleIndex + 1) of \(step.phase.cycleCount)")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        ProgressView(value: program.totalDuration > 0 ? min(1, program.elapsedDuration / program.totalDuration) : 0)
        AudioProjectTransport(model: model, project: program)
        HStack {
            Button("Previous Interval") { jump(program, to: program.stepIndex - 1) }
                .disabled(program.stepIndex == 0)
            Button("Skip Interval") {
                let active = model.activeID == program.id
                if model.edit(program.id, undo: false, { try $0.skipCurrent() }),
                   active, model.project(program.id)?.finished == false {
                    _ = model.play(program.id)
                }
            }
            .disabled(program.finished)
            Button("Restart Program") { _ = model.edit(program.id) { $0.resetProgress() } }
            Spacer()
            Toggle("Pause Between Intervals", isOn: Binding(
                get: { program.pauseBetweenSteps },
                set: { value in _ = model.edit(program.id) { $0.pauseBetweenSteps = value } }
            ))
        }
    }

    @ViewBuilder
    private func configuration(_ program: AudioIntervalProgram) -> some View {
        Text("Program").font(.headline)
        Text("Changing the program resets its current progress. Finished sessions remain in the history.")
            .font(.caption)
            .foregroundColor(.secondary)
        HStack {
            Stepper("Rounds: \(program.rounds)", value: Binding(
                get: { program.rounds },
                set: { value in
                    _ = model.edit(program.id) { try $0.setRounds(value, skipFinalRest: program.skipFinalRest) }
                }
            ), in: 1...50)
            Toggle("Skip Rest After Final Round", isOn: Binding(
                get: { program.skipFinalRest },
                set: { value in
                    _ = model.edit(program.id) { try $0.setRounds(program.rounds, skipFinalRest: value) }
                }
            ))
            .disabled(!program.rest.enabled)
        }
        ForEach(AudioIntervalKind.allCases) { kind in
            let phase = program[kind]
            HStack {
                Label(kind.title, systemImage: kind.systemImage).frame(width: 130, alignment: .leading)
                if phase.enabled {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(AudioToolText.format(phase.duration)), \(phase.audio.sourceTitle)")
                        if let reason = model.unavailableReason(phase.audio) {
                            Text(reason).font(.caption).foregroundColor(.orange)
                        }
                    }
                } else {
                    Text("Disabled").foregroundColor(.secondary)
                }
                Spacer()
                Button("Edit") {
                    draft = AudioIntervalDraft(programID: program.id, kind: kind, phase: phase)
                }
            }
        }
        HStack {
            TextField("Total duration", text: $targetDuration)
                .textFieldStyle(.roundedBorder)
                .frame(width: 150)
            Button("Scale Program to Duration") {
                do {
                    let target = try AudioToolText.parse(targetDuration)
                    _ = model.edit(program.id) { try $0.scaleDurations(to: target) }
                } catch {
                    model.report(error)
                }
            }
            Spacer()
            Button("Export Program…") {
                if let url = audioToolSavePanel(name: program.name, extension: "txt") {
                    _ = model.export(program.id, to: url) { $0.summaryData() }
                }
            }
        }
        GroupBox("Replace Audio") {
            HStack {
                Picker("Current Audio", selection: $repairSourceID) {
                    Text("Choose Audio").tag(UUID?.none)
                    ForEach(AudioIntervalKind.allCases) { kind in
                        if firstUse(kind, in: program) {
                            Text(program[kind].audio.sourceTitle).tag(Optional(program[kind].audio.trackID))
                        }
                    }
                }
                AudioProjectTrackPicker(player: player, trackID: $replacementID, title: "Replacement")
                Button("Replace") {
                    do {
                        guard let source = repairSourceID else {
                            throw AudioToolError.invalid("Choose the audio to replace")
                        }
                        let track = try audioProjectTrack(player, replacementID)
                        _ = model.edit(program.id) { try $0.replaceAudio(trackID: source, with: track) }
                    } catch {
                        model.report(error)
                    }
                }
                .disabled(repairSourceID == nil || replacementID == nil)
            }
            .padding(4)
        }
    }

    @ViewBuilder
    private func schedule(_ program: AudioIntervalProgram) -> some View {
        Text("Schedule").font(.headline)
        ForEach(program.steps) { step in
            HStack {
                Image(systemName: step.id == program.stepIndex ? "play.circle.fill" : step.kind.systemImage)
                    .foregroundColor(step.id == program.stepIndex ? .accentColor : .secondary)
                Text(stepTitle(step, rounds: program.rounds))
                Text(step.phase.instruction).foregroundColor(.secondary).lineLimit(1)
                Spacer()
                Text(AudioToolText.format(step.phase.duration)).monospacedDigit()
                Button("Start Here") {
                    if model.edit(program.id, undo: false, { try $0.jump(to: step.id) }) {
                        _ = model.play(program.id)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func history(_ program: AudioIntervalProgram) -> some View {
        Text("Finished Sessions").font(.headline)
        if program.history.isEmpty {
            Text("No finished sessions yet").foregroundColor(.secondary)
        }
        ForEach(program.history.reversed()) { record in
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(record.date, style: .date)
                    Text("\(record.completedSteps) completed, \(record.skippedSteps) skipped, \(AudioToolText.format(record.plannedDuration)) planned")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Picker("Effort", selection: Binding<Int>(
                    get: { record.effort ?? 0 },
                    set: { value in
                        if value > 0 {
                            _ = model.edit(program.id) { try $0.rate(record.id, effort: value) }
                        }
                    }
                )) {
                    Text("Not Rated").tag(0)
                    ForEach(1...10, id: \.self) { value in
                        Text("\(value)").tag(value)
                    }
                }
                .frame(width: 180)
                Button("Delete") {
                    _ = model.edit(program.id) { try $0.removeHistory(record.id) }
                }
            }
        }
    }

    private func firstUse(_ kind: AudioIntervalKind, in program: AudioIntervalProgram) -> Bool {
        for candidate in AudioIntervalKind.allCases {
            if program[candidate].audio.trackID == program[kind].audio.trackID {
                return candidate == kind
            }
        }
        return false
    }

    private func stepTitle(_ step: AudioIntervalStep, rounds: Int) -> String {
        if let round = step.round {
            return "\(step.kind.title), round \(round) of \(rounds)"
        }
        return step.kind.title
    }

    private func jump(_ program: AudioIntervalProgram, to index: Int) {
        let active = model.activeID == program.id
        if model.edit(program.id, undo: false, { try $0.jump(to: index) }), active {
            _ = model.play(program.id)
        }
    }
}

private struct AudioIntervalEditor: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: AudioIntervalModel
    let draft: AudioIntervalDraft
    let close: () -> Void

    @State private var enabled: Bool
    @State private var trackID: UUID?
    @State private var start: String
    @State private var end: String
    @State private var duration: String
    @State private var instruction: String
    @State private var error: String?

    init(player: PlayerViewModel, model: AudioIntervalModel, draft: AudioIntervalDraft,
         close: @escaping () -> Void) {
        self.player = player
        self.model = model
        self.draft = draft
        self.close = close
        _enabled = State(initialValue: draft.phase.enabled)
        _trackID = State(initialValue: draft.phase.audio.trackID)
        _start = State(initialValue: audioToolTimeField(draft.phase.audio.start))
        _end = State(initialValue: audioToolTimeField(draft.phase.audio.end))
        _duration = State(initialValue: audioToolTimeField(draft.phase.duration))
        _instruction = State(initialValue: draft.phase.instruction)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit \(draft.kind.title) Interval").font(.headline)
            Toggle("Include this interval", isOn: $enabled)
                .disabled(draft.kind == .work)
            AudioToolSegmentFields(player: player, trackID: $trackID, start: $start, end: $end)
            HStack {
                TextField("Interval duration", text: $duration).textFieldStyle(.roundedBorder)
                Button("Use Audio Segment Length") {
                    do {
                        let lower = try AudioToolText.parse(start)
                        let upper = try AudioToolText.parse(end)
                        guard upper > lower else {
                            throw AudioToolError.invalid("The end must be after the start")
                        }
                        duration = audioToolTimeField(upper - lower)
                    } catch {
                        self.error = error.localizedDescription
                    }
                }
            }
            Text("If the interval is longer than the selected audio, the audio repeats until the interval ends.")
                .font(.caption)
                .foregroundColor(.secondary)
            TextField("Instruction", text: $instruction).textFieldStyle(.roundedBorder)
            if let error {
                Text(error).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 640)
    }

    private func save() {
        do {
            let audio = try audioToolEditedSegment(player: player, original: draft.phase.audio,
                                                   trackID: trackID, start: start, end: end)
            let phase = AudioIntervalPhase(
                enabled: enabled,
                audio: audio,
                duration: try audioToolEditedTime(duration, original: draft.phase.duration),
                instruction: instruction
            )
            let kind = draft.kind
            if model.edit(draft.programID, { try $0.configure(kind, phase: phase) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the interval"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
