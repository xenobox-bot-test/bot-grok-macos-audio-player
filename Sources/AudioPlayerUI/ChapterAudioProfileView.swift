import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

struct ChapterAudioProfileMonitoring: ViewModifier {
    let player: PlayerViewModel

    func body(content: Content) -> some View {
        content
            .onAppear {
                player.chapterPlaylists.audioProfiles.startMonitoring(player: player)
            }
            .onDisappear {
                player.chapterPlaylists.audioProfiles.stopMonitoring()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                player.chapterPlaylists.audioProfiles.stopMonitoring()
            }
    }
}

struct ChapterAudioProfileLauncherButton: View {
    @ObservedObject var player: PlayerViewModel
    @State private var presented = false

    var body: some View {
        Button {
            player.chapterPlaylists.audioProfiles.connect(player: player)
            player.chapterPlaylists.audioProfiles.synchronize()
            presented = true
        } label: {
            Label("Chapter Audio", systemImage: "slider.horizontal.3")
        }
        .help("Save audio profiles for shows, episodes, and chapters")
        .accessibilityIdentifier("openChapterAudioProfiles")
        .sheet(isPresented: $presented) {
            ChapterAudioProfileView(
                player: player,
                model: player.chapterPlaylists.audioProfiles,
                close: { presented = false }
            )
        }
    }
}

struct ChapterAudioProfileView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: ChapterAudioProfileModel
    let close: () -> Void

    @State private var draft: ChapterAudioProfile?
    @State private var assignment: ChapterAudioAssignment?
    @State private var deleting: ChapterAudioProfile?
    @State private var confirmingRecovery = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Chapter Audio Profiles").font(.title2.weight(.semibold))
                Spacer()
                Toggle("Apply Automatically", isOn: Binding(
                    get: { model.state.automatic },
                    set: { model.setAutomatic($0) }
                ))
                .toggleStyle(.switch)
                .disabled(model.loadFailed)
                Button("Done", action: close).keyboardShortcut(.cancelAction)
            }
            if let error = model.errorText {
                HStack {
                    Text(error).foregroundStyle(.red)
                    Spacer()
                    if model.loadFailed {
                        Button("Retry Reading") { model.reload() }
                        Button("Back Up and Reset…") { confirmingRecovery = true }
                    } else {
                        if model.active != nil {
                            Button("Retry") { model.synchronize(force: true) }
                        }
                        Button("Dismiss") { model.dismissError() }
                    }
                }
                .font(.caption)
            }
            if let status = model.statusText {
                Text(status).font(.caption).foregroundStyle(.secondary)
            }

            current

            if draft != nil {
                ChapterAudioProfileEditor(
                    draft: Binding(get: { draft ?? ChapterAudioProfile(name: "") }, set: { draft = $0 }),
                    cancel: { draft = nil },
                    save: {
                        if let draft, model.saveProfile(draft) != nil {
                            self.draft = nil
                        }
                    }
                )
            } else if assignment != nil {
                ChapterAudioAssignmentEditor(
                    player: player,
                    model: model,
                    draft: Binding(
                        get: { assignment ?? ChapterAudioAssignment(profileID: UUID(), scope: .all) },
                        set: { assignment = $0 }
                    ),
                    cancel: { assignment = nil },
                    save: {
                        if let assignment, model.saveAssignment(assignment) != nil {
                            self.assignment = nil
                        }
                    }
                )
            } else {
                HSplitView {
                    profileList.frame(minWidth: 300, maxWidth: .infinity, maxHeight: .infinity)
                    assignmentList.frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity)
                }
            }

            HStack {
                Toggle("Keep speeds saved in chapter playlists", isOn: Binding(
                    get: { model.state.respectPlaylistSpeed },
                    set: { model.setRespectPlaylistSpeed($0) }
                ))
                .disabled(model.loadFailed)
                Spacer()
                if model.canUndoDeletion {
                    Button("Undo Delete") { model.undoDeletion() }
                }
                Button("Import…") { importProfiles() }
                    .disabled(model.loadFailed || draft != nil || assignment != nil)
                Button("Export…") { exportProfiles() }
                    .disabled(model.loadFailed || model.state.profiles.isEmpty)
            }
        }
        .padding(16)
        .frame(minWidth: 780, idealWidth: 920, minHeight: 540, idealHeight: 680)
        .confirmationDialog(
            "Delete this audio profile?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible,
            presenting: deleting
        ) { profile in
            Button("Delete", role: .destructive) {
                model.deleteProfile(profile.id)
                deleting = nil
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: { profile in
            Text("Assignments that use \(profile.name) will also be deleted.")
        }
        .confirmationDialog("Reset unreadable chapter audio profiles?", isPresented: $confirmingRecovery, titleVisibility: .visible) {
            Button("Back Up and Reset", role: .destructive) { model.recoverUnreadableData() }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var current: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(player.currentTrack.map { player.displayTitle(for: $0) } ?? "No episode is open")
                            .font(.headline)
                        if let active = model.active {
                            Text("\(active.profile.name) — \(active.sourceTitle)")
                            Text(summary(active.profile.settings))
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text(model.isSuspended ? "Original audio for this chapter" : "Original audio")
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if model.isAnalyzing {
                        ProgressView().controlSize(.small)
                        Text("Analyzing audio").font(.caption)
                    }
                    if model.active != nil {
                        Button("Use Original Audio") { model.suspendCurrentChapter() }
                    }
                    if model.isSuspended || model.temporaryProfileID != nil {
                        Button("Resume Automatic") { model.resumeAutomatic() }
                    }
                }
                if let gain = model.appliedGain {
                    Text(String(format: "Applied gain: %+.1f dB", gain))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let active = model.active, !active.alternatives.isEmpty {
                    DisclosureGroup("\(active.alternatives.count) other matching assignments") {
                        ForEach(active.alternatives) { other in
                            HStack {
                                Text(assignmentTitle(other))
                                Spacer()
                                Text(model.state.profiles.first(where: { $0.id == other.profileID })?.name ?? "Missing profile")
                            }
                            .font(.caption)
                        }
                    }
                    .font(.caption)
                }
            }
            .padding(4)
        }
    }

    private var profileList: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Profiles").font(.headline)
                Spacer()
                Menu("New Profile") {
                    Button("Custom") { draft = ChapterAudioProfile(name: "My Audio") }
                    Button("Clear Voice") {
                        var settings = ChapterAudioSettings()
                        settings.voiceBoost = true
                        settings.normalize = true
                        settings.skipSilence = true
                        draft = ChapterAudioProfile(name: "Clear Voice", settings: settings)
                    }
                    Button("Quiet Listening") {
                        var settings = ChapterAudioSettings()
                        settings.rate = 0.9
                        settings.voiceBoost = true
                        settings.treble = -3
                        settings.normalize = true
                        settings.targetLoudness = -23
                        draft = ChapterAudioProfile(name: "Quiet Listening", settings: settings)
                    }
                    Button("Quick Review") {
                        var settings = ChapterAudioSettings()
                        settings.rate = 1.5
                        settings.skipSilence = true
                        settings.silenceThreshold = -35
                        settings.minimumSilence = 0.3
                        draft = ChapterAudioProfile(name: "Quick Review", settings: settings)
                    }
                }
                .fixedSize()
                .disabled(model.loadFailed)
            }
            if model.state.profiles.isEmpty {
                Text("Create a profile to combine playback speed, silence skipping, voice boost, equalizer, and loudness.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(model.state.profiles) { profile in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(profile.name).font(.body.weight(.medium))
                        Text(summary(profile.settings)).font(.caption).foregroundStyle(.secondary)
                        HStack {
                            Button("Edit") { draft = profile }
                            Button("Use Now") { model.useTemporarily(profile.id) }
                                .disabled(player.currentTrack == nil)
                            Button("Assign") {
                                beginAssignment(profile.id)
                            }
                            Menu {
                                Button("Duplicate") { model.duplicateProfile(profile.id) }
                                Button("Delete…", role: .destructive) { deleting = profile }
                            } label: {
                                Image(systemName: "ellipsis")
                            }
                            .fixedSize()
                        }
                        .controlSize(.small)
                        .disabled(model.loadFailed)
                    }
                    .padding(.vertical, 3)
                }
            }
        }
        .padding(.trailing, 8)
    }

    private var assignmentList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Automatic Assignments").font(.headline)
            Text("Priority: specific chapter, chapter title, episode, show, then all episodes. Within the same type, higher priority wins.")
                .font(.caption).foregroundStyle(.secondary)
            if model.state.assignments.isEmpty {
                Text("Assign a profile to apply it automatically during playback.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(model.state.assignments) { item in
                    HStack {
                        Toggle("", isOn: Binding(
                            get: { item.enabled },
                            set: { model.setAssignmentEnabled(item.id, enabled: $0) }
                        ))
                        .labelsHidden()
                        .accessibilityLabel("Enable assignment")
                        VStack(alignment: .leading, spacing: 3) {
                            Text(assignmentTitle(item)).lineLimit(2)
                            Text((model.state.profiles.first(where: { $0.id == item.profileID })?.name ?? "Missing profile") + ", priority \(item.priority)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Edit") { assignment = item }
                        Button {
                            model.removeAssignment(item.id)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .help("Remove assignment")
                    }
                    .disabled(model.loadFailed)
                }
            }
        }
        .padding(.leading, 8)
    }

    private func beginAssignment(_ profileID: UUID) {
        if let track = player.currentTrack {
            if let key = ShowIdentity.key(for: track) {
                assignment = ChapterAudioAssignment(
                    profileID: profileID,
                    scope: .show,
                    trackID: track.id,
                    showKey: key,
                    label: ShowIdentity.name(for: track) ?? ""
                )
            } else {
                assignment = ChapterAudioAssignment(
                    profileID: profileID,
                    scope: .episode,
                    trackID: track.id,
                    label: player.displayTitle(for: track)
                )
            }
        } else {
            assignment = ChapterAudioAssignment(profileID: profileID, scope: .all, label: "All Episodes")
        }
    }

    private func assignmentTitle(_ item: ChapterAudioAssignment) -> String {
        switch item.scope {
        case .all:
            return "All Episodes"
        case .chapterTitle:
            return "Chapter title contains \"\(item.text)\"" + (item.showKey == nil ? "" : " in \(item.label)")
        case .episode:
            if let id = item.trackID, let track = player.batchTranscriptChapterTrack(id) {
                return "Episode: " + player.displayTitle(for: track)
            }
            return "Episode: " + item.label + " (unavailable)"
        case .chapter:
            if let id = item.trackID,
               let chapter = model.chapters(for: id).first(where: { $0.id == item.chapterID }) {
                return "Chapter: " + chapter.title
            }
            return "Chapter: " + item.label + " (unavailable)"
        case .show:
            return "Show: " + item.label
        }
    }

    private func summary(_ settings: ChapterAudioSettings) -> String {
        var parts = [String(format: "%.2gx", Double(settings.rate))]
        if settings.skipSilence {
            parts.append(String(format: "Skip silence below %.0f dB", settings.silenceThreshold))
        }
        if settings.voiceBoost { parts.append("Voice boost") }
        if settings.bass != 0 || settings.mid != 0 || settings.treble != 0 { parts.append("Custom EQ") }
        if settings.normalize { parts.append("Normalize loudness") }
        if settings.gain != 0 { parts.append(String(format: "%+.0f dB gain", settings.gain)) }
        return parts.joined(separator: ", ")
    }

    private func exportProfiles() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Chapter Audio Profiles.json"
        if panel.runModal() == .OK, let url = panel.url {
            model.exportProfiles(to: url)
        }
    }

    private func importProfiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            model.importProfiles(from: url)
        }
    }
}

private struct ChapterAudioProfileEditor: View {
    @Binding var draft: ChapterAudioProfile
    let cancel: () -> Void
    let save: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView {
                Form {
                    TextField("Profile name", text: $draft.name)
                    slider("Playback speed", value: Binding(
                        get: { Double(draft.settings.rate) },
                        set: { draft.settings.rate = Float($0) }
                    ), range: 0.5...2, step: 0.05, format: "%.2fx")
                    Section("Silence Skipping") {
                        Toggle("Skip silence", isOn: $draft.settings.skipSilence)
                        slider("Silence threshold", value: $draft.settings.silenceThreshold, range: -70 ... -20, step: 1, format: "%.0f dB")
                            .disabled(!draft.settings.skipSilence)
                        slider("Minimum silence", value: $draft.settings.minimumSilence, range: 0.2...5, step: 0.1, format: "%.1f sec")
                            .disabled(!draft.settings.skipSilence)
                    }
                    Section("Voice and Equalizer") {
                        Toggle("Boost voice", isOn: $draft.settings.voiceBoost)
                        slider("Bass", value: $draft.settings.bass, range: -12...12, step: 1, format: "%+.0f dB")
                        slider("Midrange", value: $draft.settings.mid, range: -12...12, step: 1, format: "%+.0f dB")
                        slider("Treble", value: $draft.settings.treble, range: -12...12, step: 1, format: "%+.0f dB")
                        Button("Reset Equalizer") {
                            draft.settings.bass = 0
                            draft.settings.mid = 0
                            draft.settings.treble = 0
                        }
                    }
                    Section("Loudness") {
                        Toggle("Normalize loudness", isOn: $draft.settings.normalize)
                        slider("Target loudness", value: $draft.settings.targetLoudness, range: -30 ... -10, step: 1, format: "%.0f dB")
                            .disabled(!draft.settings.normalize)
                        slider("Additional gain", value: $draft.settings.gain, range: -12...12, step: 1, format: "%+.0f dB")
                    }
                }
            }
            HStack {
                Spacer()
                Button("Cancel", action: cancel)
                Button("Save Profile", action: save).keyboardShortcut(.defaultAction)
            }
        }
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, format: String) -> some View {
        HStack {
            Text(title).frame(width: 130, alignment: .leading)
            Slider(value: value, in: range, step: step)
            Text(String(format: format, value.wrappedValue))
                .monospacedDigit()
                .frame(width: 80, alignment: .trailing)
        }
    }
}

private struct ChapterAudioAssignmentEditor: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: ChapterAudioProfileModel
    @Binding var draft: ChapterAudioAssignment
    let cancel: () -> Void
    let save: () -> Void

    private struct Show: Identifiable {
        let id: String
        let name: String
    }

    private var shows: [Show] {
        var seen = Set<String>()
        var result: [Show] = []
        for track in model.episodes {
            if let key = ShowIdentity.key(for: track), seen.insert(key).inserted {
                result.append(Show(id: key, name: ShowIdentity.name(for: track) ?? key))
            }
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Form {
                Picker("Profile", selection: $draft.profileID) {
                    ForEach(model.state.profiles) { profile in
                        Text(profile.name).tag(profile.id)
                    }
                }
                Picker("Apply to", selection: Binding(
                    get: { draft.scope },
                    set: { changeScope($0) }
                )) {
                    ForEach(ChapterAudioScope.allCases) { scope in
                        Text(scope.title).tag(scope)
                    }
                }
                if draft.scope == .episode || draft.scope == .chapter {
                    Picker("Episode", selection: Binding(
                        get: { draft.trackID },
                        set: { selectEpisode($0) }
                    )) {
                        Text("Choose Episode").tag(UUID?.none)
                        ForEach(model.episodes) { track in
                            Text(player.displayTitle(for: track)).tag(Optional(track.id))
                        }
                    }
                }
                if draft.scope == .chapter {
                    Picker("Chapter", selection: Binding(
                        get: { draft.chapterID },
                        set: { id in
                            draft.chapterID = id
                            draft.label = model.chapters(for: draft.trackID).first(where: { $0.id == id })?.title ?? ""
                        }
                    )) {
                        Text("Choose Chapter").tag(UUID?.none)
                        ForEach(model.chapters(for: draft.trackID)) { chapter in
                            Text(chapter.title).tag(Optional(chapter.id))
                        }
                    }
                }
                if draft.scope == .chapterTitle {
                    TextField("Chapter title contains", text: $draft.text)
                }
                if draft.scope == .show || draft.scope == .chapterTitle {
                    Picker("Show", selection: Binding(
                        get: { draft.showKey },
                        set: { key in
                            draft.showKey = key
                            draft.label = shows.first(where: { $0.id == key })?.name ?? ""
                        }
                    )) {
                        Text(draft.scope == .show ? "Choose Show" : "All Shows").tag(String?.none)
                        ForEach(shows) { show in
                            Text(show.name).tag(Optional(show.id))
                        }
                    }
                }
                Stepper("Priority: \(draft.priority)", value: $draft.priority, in: -10...10)
                Toggle("Enabled", isOn: $draft.enabled)
            }
            Spacer()
            HStack {
                Spacer()
                Button("Cancel", action: cancel)
                Button("Save Assignment", action: save).keyboardShortcut(.defaultAction)
            }
        }
    }

    private func changeScope(_ scope: ChapterAudioScope) {
        draft.scope = scope
        let trackID = draft.trackID ?? player.currentTrack?.id
        draft.showKey = nil
        draft.chapterID = nil
        draft.label = ""
        switch scope {
        case .episode, .chapter:
            selectEpisode(trackID)
        case .show:
            if let trackID, let track = player.batchTranscriptChapterTrack(trackID) {
                draft.showKey = ShowIdentity.key(for: track)
                draft.label = ShowIdentity.name(for: track) ?? ""
            }
        case .chapterTitle, .all:
            break
        }
    }

    private func selectEpisode(_ id: UUID?) {
        draft.trackID = id
        draft.chapterID = nil
        if let id, let track = player.batchTranscriptChapterTrack(id) {
            draft.label = draft.scope == .episode ? player.displayTitle(for: track) : ""
        } else {
            draft.label = ""
        }
    }
}
