import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

public struct SpeakerMapView: View {
    @ObservedObject private var model: PlayerViewModel
    @ObservedObject private var speakerMap: SpeakerMapModel
    private let onClose: () -> Void

    @State private var liveSpeaker = ""
    @State private var continueUnlabeled = false
    @State private var confirmsRecovery = false
    @State private var confirmsClear = false
    @State private var renamingSpeaker: String?
    @State private var newSpeakerName = ""
    @State private var splittingTurn: SpeakerTurn?
    @State private var splitTime = ""
    @State private var splitSpeaker = ""

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.speakerMap = model.speakerMap
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            messages
            Divider()
            if speakerMap.draft != nil {
                editor
            } else if let preview = speakerMap.importPreview {
                importView(preview)
            } else if speakerMap.selectedTrack != nil {
                episodeContent
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "person.wave.2").font(.largeTitle)
                    Text("Add an episode to your library to map its speakers")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            missingEpisodes
            if let status = speakerMap.statusText {
                Text(status).font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(18)
        .frame(minWidth: 860, idealWidth: 1000, minHeight: 620, idealHeight: 720)
        .onAppear {
            speakerMap.open(player: model)
            liveSpeaker = ""
        }
        .onDisappear { speakerMap.close() }
        .interactiveDismissDisabled(speakerMap.draft != nil || speakerMap.liveMark != nil)
        .confirmationDialog("Recover the saved speaker map?", isPresented: $confirmsRecovery) {
            Button("Recover", role: .destructive) { _ = speakerMap.recover() }
        } message: {
            Text("Unreadable speaker data will be kept in a backup file.")
        }
        .confirmationDialog("Clear all speaker turns for this episode?", isPresented: $confirmsClear) {
            Button("Clear Speaker Turns", role: .destructive) { _ = speakerMap.clearSelectedEpisode() }
        } message: {
            Text("You can undo this change while the speaker map is open.")
        }
        .sheet(isPresented: Binding(
            get: { renamingSpeaker != nil },
            set: { if !$0 { renamingSpeaker = nil } }
        )) {
            renameEditor
        }
        .sheet(item: $splittingTurn) { turn in
            splitEditor(turn)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Speaker Map", systemImage: "person.wave.2").font(.title2.bold())
                Spacer()
                Button("Undo") { _ = speakerMap.undo() }
                    .disabled(!speakerMap.canEdit || speakerMap.undoStack.isEmpty)
                Menu("More") {
                    Button("Export Markdown…") { exportMarkdown() }
                        .disabled(speakerMap.selectedTrack == nil || speakerMap.turns.isEmpty || speakerMap.loadFailed)
                    Button("Clear This Episode…", role: .destructive) { confirmsClear = true }
                        .disabled(!speakerMap.canEdit || speakerMap.turns.isEmpty)
                }
                .fixedSize()
                Button("Done") {
                    speakerMap.close()
                    onClose()
                }
                .keyboardShortcut(.cancelAction)
                .disabled(speakerMap.draft != nil || speakerMap.liveMark != nil)
            }
            Picker("Episode", selection: Binding<UUID?>(
                get: { speakerMap.selectedTrackID },
                set: { _ = speakerMap.selectTrack($0) }
            )) {
                if speakerMap.selectedTrackID == nil {
                    Text("Choose an episode").tag(Optional<UUID>.none)
                }
                ForEach(speakerMap.tracks) { track in
                    Text(track.title).tag(Optional(track.id))
                }
            }
            .disabled(speakerMap.draft != nil || speakerMap.liveMark != nil)
        }
    }

    @ViewBuilder
    private var messages: some View {
        if let error = speakerMap.errorText {
            HStack {
                Label(error, systemImage: "exclamationmark.triangle").foregroundColor(.red)
                Spacer()
                if speakerMap.loadFailed {
                    Button("Retry") { speakerMap.reload() }
                    Button("Recover") { confirmsRecovery = true }
                } else {
                    Button("Dismiss") { speakerMap.dismissError() }
                }
            }
        }
    }

    private var episodeContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            actions
            liveControls
            if !speakerMap.turns.isEmpty {
                timeline
                playbackControls
                HStack(alignment: .top, spacing: 12) {
                    speakerList.frame(width: 260)
                    Divider()
                    turnList
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "person.2.wave.2").font(.largeTitle).foregroundColor(.secondary)
                    Text("No speakers mapped for this episode").font(.headline)
                    Text("Import a transcript with speaker labels, add a time range, or mark speakers while listening.")
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var actions: some View {
        HStack {
            Button {
                _ = speakerMap.beginNew()
            } label: {
                Label("Add Speaker Turn", systemImage: "plus")
            }
            Button("Preview Episode Transcript") {
                _ = speakerMap.prepareImport(continueUnlabeled: continueUnlabeled)
            }
            Button("Choose Transcript…") { chooseTranscript() }
            Toggle("Assign unlabeled lines to the previous speaker", isOn: $continueUnlabeled)
                .toggleStyle(.checkbox)
            Spacer()
        }
        .disabled(!speakerMap.canEdit)
    }

    private var liveControls: some View {
        HStack {
            if let mark = speakerMap.liveMark {
                Label("Marking \(mark.speaker) since \(SpeakerMapTime.format(mark.start))", systemImage: "record.circle")
                    .foregroundColor(.red)
                Spacer()
                Button("Finish Marking") { _ = speakerMap.finishLiveMark() }
                    .buttonStyle(.borderedProminent)
                Button("Cancel") { speakerMap.cancelLiveMark() }
            } else {
                TextField("Speaker to mark while listening", text: $liveSpeaker)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 320)
                Button("Start Marking") { _ = speakerMap.beginLiveMark(speaker: liveSpeaker) }
                    .disabled(!speakerMap.canEdit || liveSpeaker.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.currentTrack?.id != speakerMap.selectedTrackID)
                Spacer()
                if model.currentTrack?.id == speakerMap.selectedTrackID {
                    Text("Current time \(SpeakerMapTime.format(model.currentTime))")
                        .monospacedDigit()
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    private var timelineLength: Double {
        max(speakerMap.selectedTrack?.duration ?? 0, speakerMap.turns.last?.end ?? 0, 1)
    }

    private func color(for key: String) -> Color {
        let palette: [Color] = [.blue, .orange, .green, .purple, .pink, .teal, .indigo, .brown]
        let index = speakerMap.speakers.firstIndex(where: { $0.id == key }) ?? 0
        return palette[index % palette.count]
    }

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.12))
                    ForEach(speakerMap.turns) { turn in
                        Button {
                            _ = speakerMap.playTurn(turn.id)
                        } label: {
                            Rectangle()
                                .fill(color(for: turn.speakerKey))
                                .opacity(speakerMap.excludedSpeakers.contains(turn.speakerKey) ? 0.2 : 0.9)
                        }
                        .buttonStyle(.plain)
                        .frame(width: max(1, geometry.size.width * CGFloat(turn.duration / timelineLength)))
                        .offset(x: geometry.size.width * CGFloat(turn.start / timelineLength))
                        .help("\(turn.speaker): \(SpeakerMapTime.format(turn.start))–\(SpeakerMapTime.format(turn.end))")
                        .accessibilityLabel("Play \(turn.speaker) at \(SpeakerMapTime.format(turn.start))")
                        .disabled(speakerMap.liveMark != nil)
                    }
                    if model.currentTrack?.id == speakerMap.selectedTrackID, model.currentTime.isFinite {
                        Rectangle()
                            .fill(Color.primary)
                            .frame(width: 2)
                            .offset(x: geometry.size.width * CGFloat(min(max(0, model.currentTime / timelineLength), 1)))
                            .allowsHitTesting(false)
                    }
                }
                .clipped()
            }
            .frame(height: 32)
            HStack {
                Text("0:00")
                Spacer()
                Text(SpeakerMapTime.format(timelineLength))
            }
            .font(.caption2)
            .foregroundColor(.secondary)
        }
    }

    private var playbackControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button {
                    _ = speakerMap.playIncluded()
                } label: {
                    Label("Play Included Speakers", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(speakerMap.includedTurns.isEmpty || speakerMap.liveMark != nil)
                Button("From Current Time") {
                    _ = speakerMap.playIncluded(fromCurrentTime: true)
                }
                .disabled(speakerMap.includedTurns.isEmpty || speakerMap.liveMark != nil || model.currentTrack?.id != speakerMap.selectedTrackID)
                Spacer()
                Text("\(speakerMap.includedTurns.count) turns · \(SpeakerMapTime.format(speakerMap.includedTurns.reduce(0.0) { $0 + $1.duration }))")
                    .foregroundColor(.secondary)
            }
            if let active = speakerMap.activeTurn {
                HStack {
                    Label("\(active.speaker) · \(speakerMap.playbackIndex + 1) of \(speakerMap.playbackQueue.count)", systemImage: "waveform")
                    Spacer()
                    Button(model.isPlaying ? "Pause" : "Resume") { speakerMap.togglePlaybackPause() }
                    Button(speakerMap.playbackIndex + 1 < speakerMap.playbackQueue.count ? "Next Turn" : "Finish") {
                        speakerMap.nextTurn()
                    }
                    Button("Stop") { speakerMap.stopPlayback() }
                }
                .padding(8)
                .background(Color.accentColor.opacity(0.1))
                .cornerRadius(6)
            }
        }
    }

    private var speakerList: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Speakers").font(.headline)
                Spacer()
                Button("Include All") { speakerMap.showAllSpeakers() }
                    .disabled(speakerMap.excludedSpeakers.isEmpty)
            }
            Text("Uncheck speakers to skip their turns.")
                .font(.caption)
                .foregroundColor(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(speakerMap.speakers) { speaker in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Toggle(isOn: Binding(
                                    get: { !speakerMap.excludedSpeakers.contains(speaker.id) },
                                    set: { included in
                                        if included == speakerMap.excludedSpeakers.contains(speaker.id) {
                                            speakerMap.toggleSpeaker(speaker.id)
                                        }
                                    }
                                )) {
                                    HStack(spacing: 5) {
                                        Circle().fill(color(for: speaker.id)).frame(width: 8, height: 8)
                                        Text(speaker.speaker).lineLimit(1)
                                    }
                                }
                                .toggleStyle(.checkbox)
                                Spacer()
                                Button {
                                    newSpeakerName = speaker.speaker
                                    renamingSpeaker = speaker.speaker
                                } label: {
                                    Image(systemName: "pencil")
                                }
                                .buttonStyle(.borderless)
                                .help("Rename or merge speaker")
                                .accessibilityLabel("Rename \(speaker.speaker)")
                                .disabled(!speakerMap.canEdit)
                            }
                            ProgressView(value: speaker.share)
                                .tint(color(for: speaker.id))
                            Text("\(SpeakerMapTime.format(speaker.duration)) · \(Int((speaker.share * 100).rounded()))% · \(speaker.turnCount) turns")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .padding(.trailing, 4)
            }
        }
    }

    private var turnList: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Search speakers and transcript text", text: $speakerMap.search)
                .textFieldStyle(.roundedBorder)
            if speakerMap.visibleTurns.isEmpty {
                Text("No speaker turns match these filters")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(speakerMap.visibleTurns) { turn in
                            turnRow(turn)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func turnRow(_ turn: SpeakerTurn) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                _ = speakerMap.playTurn(turn.id)
            } label: {
                Image(systemName: "play.circle.fill").font(.title2)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Play \(turn.speaker)")
            .disabled(speakerMap.liveMark != nil)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(turn.speaker).font(.headline)
                    Text("\(SpeakerMapTime.format(turn.start))–\(SpeakerMapTime.format(turn.end))")
                        .font(.caption.monospacedDigit())
                        .foregroundColor(.secondary)
                }
                if !turn.text.isEmpty {
                    Text(turn.text).lineLimit(4).textSelection(.enabled)
                }
            }
            Spacer()
            Menu {
                Button("Edit…") { _ = speakerMap.edit(turn.id) }
                Button("Split…") {
                    if model.currentTrack?.id == turn.trackID,
                       model.currentTime - turn.start >= 0.1,
                       turn.end - model.currentTime >= 0.1 {
                        splitTime = SpeakerMapTime.format(model.currentTime)
                    } else {
                        splitTime = SpeakerMapTime.format((turn.start + turn.end) / 2)
                    }
                    splitSpeaker = turn.speaker
                    splittingTurn = turn
                }
                Divider()
                Button("Delete", role: .destructive) { _ = speakerMap.delete(turn.id) }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .fixedSize()
            .disabled(!speakerMap.canEdit)
            .accessibilityLabel("Edit speaker turn")
        }
        .padding(10)
        .background(speakerMap.activeTurn?.id == turn.id ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.06))
        .cornerRadius(6)
    }

    private func draftBinding(_ keyPath: WritableKeyPath<SpeakerTurnDraft, String>) -> Binding<String> {
        Binding(
            get: { speakerMap.draft?[keyPath: keyPath] ?? "" },
            set: { speakerMap.draft?[keyPath: keyPath] = $0 }
        )
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Speaker Turn").font(.headline)
            HStack {
                TextField("Speaker name", text: draftBinding(\.speaker))
                    .textFieldStyle(.roundedBorder)
                if !speakerMap.speakers.isEmpty {
                    Menu("Existing Speakers") {
                        ForEach(speakerMap.speakers) { speaker in
                            Button(speaker.speaker) { speakerMap.draft?.speaker = speaker.speaker }
                        }
                    }
                    .fixedSize()
                }
            }
            HStack {
                Text("Start").frame(width: 45, alignment: .leading)
                TextField("0:00", text: draftBinding(\.startText)).textFieldStyle(.roundedBorder)
                Button("Use Current Time") { speakerMap.useCurrentTime(forEnd: false) }
                    .disabled(model.currentTrack?.id != speakerMap.draft?.trackID)
            }
            HStack {
                Text("End").frame(width: 45, alignment: .leading)
                TextField("0:10", text: draftBinding(\.endText)).textFieldStyle(.roundedBorder)
                Button("Use Current Time") { speakerMap.useCurrentTime(forEnd: true) }
                    .disabled(model.currentTrack?.id != speakerMap.draft?.trackID)
            }
            Text("Enter seconds, minutes:seconds, or hours:minutes:seconds.")
                .font(.caption).foregroundColor(.secondary)
            Text("Transcript or notes").font(.subheadline)
            TextEditor(text: draftBinding(\.text))
                .font(.body)
                .border(Color.secondary.opacity(0.25))
            HStack {
                Spacer()
                Button("Cancel") { speakerMap.cancelDraft() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { _ = speakerMap.saveDraft() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    private func importView(_ preview: SpeakerImportPreview) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Import Preview").font(.headline)
            Text("\(preview.turns.count) new turns · \(preview.skippedCues) skipped transcript lines · \(preview.preservedTurns) existing turns kept")
                .foregroundColor(.secondary)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(preview.turns) { turn in
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(SpeakerMapTime.format(turn.start))–\(SpeakerMapTime.format(turn.end))  \(turn.speaker)")
                                .font(.headline)
                            if !turn.text.isEmpty {
                                Text(turn.text).foregroundColor(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(Color.secondary.opacity(0.06))
                        .cornerRadius(6)
                    }
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { speakerMap.cancelImport() }
                Button("Import \(preview.turns.count) Turns") { _ = speakerMap.applyImport() }
                    .buttonStyle(.borderedProminent)
                    .disabled(preview.turns.isEmpty || !speakerMap.canEdit)
            }
        }
    }

    private var renameEditor: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Rename \(renamingSpeaker ?? "Speaker")").font(.headline)
            TextField("Speaker name", text: $newSpeakerName)
                .textFieldStyle(.roundedBorder)
            Text("All turns by this speaker in this episode will be renamed. Enter another speaker's name to merge them.")
                .font(.caption).foregroundColor(.secondary)
            if let error = speakerMap.errorText {
                Text(error).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("Cancel") { renamingSpeaker = nil }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    if let speaker = renamingSpeaker, speakerMap.rename(speaker, to: newSpeakerName) {
                        renamingSpeaker = nil
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private func splitEditor(_ turn: SpeakerTurn) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Split \(turn.speaker)'s Turn").font(.headline)
            Text("\(SpeakerMapTime.format(turn.start))–\(SpeakerMapTime.format(turn.end))")
                .foregroundColor(.secondary)
            TextField("Split time", text: $splitTime).textFieldStyle(.roundedBorder)
            TextField("Speaker after the split", text: $splitSpeaker).textFieldStyle(.roundedBorder)
            if let error = speakerMap.errorText {
                Text(error).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("Cancel") {
                    splittingTurn = nil
                    speakerMap.dismissError()
                }
                .keyboardShortcut(.cancelAction)
                Button("Split") {
                    if speakerMap.split(turn.id, timeText: splitTime, secondSpeaker: splitSpeaker) {
                        splittingTurn = nil
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    @ViewBuilder
    private var missingEpisodes: some View {
        if !speakerMap.missingTrackIDs.isEmpty {
            DisclosureGroup("Speaker data for \(speakerMap.missingTrackIDs.count) missing episodes") {
                ScrollView {
                    VStack(alignment: .leading) {
                        ForEach(speakerMap.missingTrackIDs, id: \.self) { id in
                            HStack {
                                Text("\(speakerMap.saved.turns(for: id).count) turns · \(speakerMap.saved.turns(for: id).first?.speaker ?? "Unknown speaker")")
                                Spacer()
                                Button("Remove", role: .destructive) { _ = speakerMap.removeMissing(id) }
                                    .disabled(!speakerMap.canEdit)
                            }
                        }
                    }
                }
                .frame(maxHeight: 90)
            }
        }
    }

    private func chooseTranscript() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = ["srt", "vtt"].compactMap { UTType(filenameExtension: $0) }
        if panel.runModal() == .OK, let url = panel.url {
            _ = speakerMap.prepareImport(file: url, continueUnlabeled: continueUnlabeled)
        }
    }

    private func exportMarkdown() {
        let panel = NSSavePanel()
        if let type = UTType(filenameExtension: "md") {
            panel.allowedContentTypes = [type]
        }
        let title = (speakerMap.selectedTrack?.title ?? "Episode")
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        panel.nameFieldStringValue = "\(title) - Speaker Map.md"
        if panel.runModal() == .OK, let url = panel.url {
            _ = speakerMap.export(to: url)
        }
    }
}
