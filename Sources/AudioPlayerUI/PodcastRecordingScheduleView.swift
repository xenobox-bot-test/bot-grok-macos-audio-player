import SwiftUI
import AudioPlayerCore

public typealias PodcastRecordingScheduleModel = AudioProjectModel<PodcastRecordingScheduleProject>

private enum RecordingScheduleEntry {
    case participant(PodcastRecordingParticipant)
    case availability(UUID)
    case session(PodcastRecordingSession)
}

private struct RecordingScheduleDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let entry: RecordingScheduleEntry
}

private struct RecordingScheduleDeletion: Identifiable {
    let id = UUID()
    let projectID: UUID
    let entry: RecordingScheduleEntry
}

struct PodcastRecordingScheduleView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastRecordingScheduleModel
    let close: () -> Void

    @State private var draft: RecordingScheduleDraft?
    @State private var deletion: RecordingScheduleDeletion?
    @State private var sessionMinutes = 60
    @State private var preferAttendance = false
    @State private var hidePast = false

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Recording Schedule",
            introduction: "Collect host and guest availability across time zones, find common recording times, and book sessions.",
            close: close,
            make: { try PodcastRecordingScheduleProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
            }
            Divider()
            participantList(project)
            Divider()
            suggestions(project)
            Divider()
            sessionList(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project,
                canExportText: project.hasEntries,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $draft) { value in
            RecordingScheduleEditor(draft: value, model: model, close: { draft = nil })
        }
        .confirmationDialog("Delete this entry?", isPresented: Binding<Bool>(
            get: { deletion != nil },
            set: { if !$0 { deletion = nil } }
        ), presenting: deletion) { value in
            Button("Delete", role: .destructive) {
                _ = model.edit(value.projectID) { project in
                    switch value.entry {
                    case .participant(let participant): try project.removeParticipant(participant.id)
                    case .session(let session): try project.removeSession(session.id)
                    case .availability: break
                    }
                }
                deletion = nil
            }
            Button("Cancel", role: .cancel) { deletion = nil }
        }
    }

    private func open(_ project: PodcastRecordingScheduleProject, _ entry: RecordingScheduleEntry) {
        draft = RecordingScheduleDraft(projectID: project.id, entry: entry)
    }

    private func participantList(_ project: PodcastRecordingScheduleProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Participants").font(.headline)
                Spacer()
                Button("Add Participant") {
                    open(project, .participant(PodcastRecordingParticipant()))
                }
                .disabled(project.participants.count >= 30)
            }
            if project.participants.isEmpty {
                Text("Add the hosts and guests who will record this episode.").foregroundColor(.secondary)
            }
            ForEach(project.participants) { participant in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(participant.name).font(.headline)
                        Text(participant.required ? "Required" : "Optional")
                            .font(.caption).foregroundColor(.secondary)
                        Text(participant.timeZoneID).font(.caption).foregroundColor(.secondary)
                        Spacer()
                        Button("Add Availability…") { open(project, .availability(participant.id)) }
                            .disabled(participant.availability.count >= 100)
                        Button("Edit…") { open(project, .participant(participant)) }
                        Button("Delete", role: .destructive) {
                            deletion = RecordingScheduleDeletion(projectID: project.id, entry: .participant(participant))
                        }
                    }
                    if participant.availability.isEmpty {
                        Text("No availability added.").font(.caption).foregroundColor(.secondary)
                    }
                    ForEach(participant.availability) { window in
                        HStack {
                            Text("\(participant.localTime(window.start)) to \(participant.localTime(window.end))")
                                .font(.caption)
                            Spacer()
                            Button("Remove") {
                                _ = model.edit(project.id) {
                                    try $0.removeAvailability(window.id, from: participant.id)
                                }
                            }
                        }
                    }
                }
                .padding(8)
                .background(Color.secondary.opacity(0.08))
                .cornerRadius(6)
            }
        }
    }

    private func suggestions(_ project: PodcastRecordingScheduleProject) -> some View {
        let slots = (try? project.suggestSlots(
            minutes: sessionMinutes, after: hidePast ? Date() : nil, preferAttendance: preferAttendance
        )) ?? []
        return VStack(alignment: .leading, spacing: 8) {
            Text("Available Recording Times").font(.headline)
            HStack {
                Stepper("Session: \(sessionMinutes) minutes", value: $sessionMinutes, in: 5...720, step: 5)
                Spacer()
                Stepper("Break: \(project.bufferMinutes) minutes", value: Binding<Int>(
                    get: { project.bufferMinutes },
                    set: { minutes in _ = model.edit(project.id) { try $0.setBuffer(minutes) } }
                ), in: 0...120, step: 5)
            }
            HStack {
                Toggle("Prefer times with more attendees", isOn: $preferAttendance)
                Toggle("Hide past times", isOn: $hidePast)
            }
            if slots.isEmpty {
                Text("No time fits all required participants for this session length.").foregroundColor(.secondary)
            }
            ForEach(slots.prefix(20)) { slot in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(slot.start.formatted(date: .abbreviated, time: .shortened)
                             + " to " + slot.end.formatted(date: .omitted, time: .shortened))
                        Text(project.participants.filter { slot.attendees.contains($0.id) }
                            .map { $0.name }.joined(separator: ", "))
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("Book…") {
                        open(project, .session(PodcastRecordingSession(
                            title: "Recording", start: slot.start, end: slot.end,
                            audioStart: 0, audioEnd: min(project.audio.end, 5)
                        )))
                    }
                    .disabled(project.sessions.count >= 100)
                }
            }
            if slots.count > 20 {
                Text("Showing 20 of \(slots.count) available times.").font(.caption).foregroundColor(.secondary)
            }
        }
    }

    private func sessionList(_ project: PodcastRecordingScheduleProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Recording Sessions").font(.headline)
                Spacer()
                Button("Add Session…") {
                    let start = Date()
                    open(project, .session(PodcastRecordingSession(
                        start: start, end: start.addingTimeInterval(Double(sessionMinutes) * 60),
                        audioStart: 0, audioEnd: min(project.audio.end, 5)
                    )))
                }
                .disabled(project.participants.isEmpty || project.sessions.count >= 100)
                Button("Export Calendar…") {
                    if let url = audioToolSavePanel(name: project.name, extension: "ics") {
                        _ = model.export(project.id, to: url) { $0.calendarData() }
                    }
                }
                .disabled(!project.sessions.contains(where: { $0.status != .cancelled }))
            }
            if project.sessions.isEmpty {
                Text("Book an available time or add a session manually.").foregroundColor(.secondary)
            }
            ForEach(project.sessions) { session in
                sessionRow(project, session)
            }
        }
    }

    private func sessionRow(_ project: PodcastRecordingScheduleProject, _ session: PodcastRecordingSession) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(session.title).font(.headline)
                Spacer()
                Text(session.status.title).foregroundColor(.secondary)
            }
            Text(session.start.formatted(date: .abbreviated, time: .shortened)
                 + " to " + session.end.formatted(date: .abbreviated, time: .shortened))
            if !session.location.isEmpty {
                Text(session.location).foregroundColor(.secondary)
            }
            DisclosureGroup("Local times") {
                ForEach(project.attendees(from: session.start, to: session.end)) { participant in
                    Text("\(participant.name): \(participant.localTime(session.start))")
                        .font(.caption)
                }
            }
            HStack {
                Text("Audio \(AudioToolText.format(session.audioStart)) to \(AudioToolText.format(session.audioEnd))")
                    .font(.caption).foregroundColor(.secondary)
                Spacer()
                Button("Play") {
                    if model.edit(project.id, undo: false, { try $0.selectSession(session.id) }) {
                        _ = model.play(project.id)
                    }
                }
                .disabled(session.status == .cancelled)
                if session.status == .scheduled {
                    Button("Edit…") { open(project, .session(session)) }
                    Button("Complete") {
                        _ = model.edit(project.id) { try $0.setSessionStatus(session.id, to: .completed) }
                    }
                    Button("Cancel Session") {
                        _ = model.edit(project.id) { try $0.setSessionStatus(session.id, to: .cancelled) }
                    }
                } else if session.status == .cancelled {
                    Button("Restore") {
                        _ = model.edit(project.id) { try $0.setSessionStatus(session.id, to: .scheduled) }
                    }
                }
                Button("Delete", role: .destructive) {
                    deletion = RecordingScheduleDeletion(projectID: project.id, entry: .session(session))
                }
            }
        }
        .padding(8)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }
}

private struct RecordingScheduleEditor: View {
    let draft: RecordingScheduleDraft
    @ObservedObject var model: PodcastRecordingScheduleModel
    let close: () -> Void

    @State private var participantValue: PodcastRecordingParticipant
    @State private var sessionValue: PodcastRecordingSession
    @State private var availabilityStart: Date
    @State private var availabilityEnd: Date
    @State private var repeatWeeks = 0
    @State private var audioStartText: String
    @State private var audioEndText: String
    @State private var failureText: String?

    init(draft: RecordingScheduleDraft, model: PodcastRecordingScheduleModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        let now = Date()
        var participant = PodcastRecordingParticipant()
        var session = PodcastRecordingSession(start: now, end: now.addingTimeInterval(3600))
        switch draft.entry {
        case .participant(let value): participant = value
        case .session(let value): session = value
        case .availability: break
        }
        _participantValue = State(initialValue: participant)
        _sessionValue = State(initialValue: session)
        _availabilityStart = State(initialValue: now)
        _availabilityEnd = State(initialValue: now.addingTimeInterval(3600))
        _audioStartText = State(initialValue: String(session.audioStart))
        _audioEndText = State(initialValue: String(session.audioEnd))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch draft.entry {
            case .participant:
                Text("Participant").font(.title2).bold()
                TextField("Name", text: $participantValue.name)
                Toggle("Required for every recording session", isOn: $participantValue.required)
                Picker("Time zone", selection: $participantValue.timeZoneID) {
                    ForEach(timeZones, id: \.self) { zone in
                        Text(zone).tag(zone)
                    }
                }
            case .availability(let participantID):
                Text("Availability").font(.title2).bold()
                Text(model.project(draft.projectID)?.participants.first(where: { $0.id == participantID })?.name ?? "")
                Text("Enter times in your Mac's time zone.").foregroundColor(.secondary)
                DatePicker("Start", selection: $availabilityStart)
                DatePicker("End", selection: $availabilityEnd)
                Stepper("Repeat for \(repeatWeeks) additional weeks", value: $repeatWeeks, in: 0...12)
            case .session:
                Text("Recording Session").font(.title2).bold()
                TextField("Title", text: $sessionValue.title)
                DatePicker("Start", selection: $sessionValue.start)
                DatePicker("End", selection: $sessionValue.end)
                TextField("Location", text: $sessionValue.location)
                HStack {
                    TextField("Audio start", text: $audioStartText)
                    Text("to")
                    TextField("Audio end", text: $audioEndText)
                }
            }
            if let failureText { Text(failureText).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { saveEntry() }.keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 500)
    }

    private var timeZones: [String] {
        var zones = TimeZone.knownTimeZoneIdentifiers
        if !zones.contains(participantValue.timeZoneID) {
            zones.append(participantValue.timeZoneID)
        }
        return zones.sorted()
    }

    private func saveEntry() {
        do {
            let success: Bool
            switch draft.entry {
            case .participant:
                let participant = participantValue
                success = model.edit(draft.projectID) { try $0.saveParticipant(participant) }
            case .availability(let participantID):
                let start = availabilityStart
                let end = availabilityEnd
                let weeks = repeatWeeks
                success = model.edit(draft.projectID) {
                    try $0.addAvailability(participantID, start: start, end: end, repeatWeeks: weeks)
                }
            case .session:
                var session = sessionValue
                session.audioStart = try AudioToolText.parse(audioStartText)
                session.audioEnd = try AudioToolText.parse(audioEndText)
                let saved = session
                success = model.edit(draft.projectID) { try $0.saveSession(saved) }
            }
            if success {
                close()
            } else {
                failureText = model.errorText ?? "Could not save this entry"
            }
        } catch {
            failureText = error.localizedDescription
        }
    }
}
