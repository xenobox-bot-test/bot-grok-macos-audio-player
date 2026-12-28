import SwiftUI
import AudioPlayerCore

public typealias OralHistoryArchiveModel = AudioProjectModel<OralHistoryProject>

fileprivate struct OralHistoryDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let testimony: OralHistoryTestimony
}

struct OralHistoryArchiveView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: OralHistoryArchiveModel
    let close: () -> Void

    @State private var draft: OralHistoryDraft?
    @State private var releaseYear = ""
    @State private var splitTime = ""
    @State private var renamedNarrator = ""
    @State private var search = ""
    @State private var withdrawNarrator: String?

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Oral History Archive",
            introduction: "Organize recorded memories by narrator and historical year. Record each narrator's consent, set embargoes, and share only the testimonies that are cleared.",
            close: close,
            make: { try OralHistoryProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                controls(project)
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
                Text("Replacing the audio resets consent for every remaining testimony. Shared playback and exports exclude restricted testimonies and any overlapping audio.")
                    .font(.caption).foregroundColor(.secondary)
            }
            Divider()
            narratorSection(project)
            Divider()
            testimonySection(project)
            Divider()
            Text("JSON and CSV exports contain only shareable testimonies and omit private notes. Imported testimonies require new consent.")
                .font(.caption).foregroundColor(.secondary)
            ListenerDocumentTransfer(
                model: model, project: project, canExportText: project.sharedDuration > 0,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $draft) { value in
            OralHistoryEditor(draft: value, model: model, close: { draft = nil })
        }
        .confirmationDialog("Withdraw consent for all testimonies by this narrator?",
                            isPresented: Binding<Bool>(
                                get: { withdrawNarrator != nil },
                                set: { if !$0 { withdrawNarrator = nil } }
                            ), presenting: withdrawNarrator) { narrator in
            Button("Withdraw Consent", role: .destructive) {
                if let id = model.state.selectedID {
                    _ = model.edit(id) { try $0.withdrawConsent(for: narrator) }
                }
                withdrawNarrator = nil
            }
            Button("Cancel", role: .cancel) { withdrawNarrator = nil }
        }
    }

    private func controls(_ project: OralHistoryProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Playback", selection: Binding<OralHistoryMode>(
                get: { project.mode },
                set: { mode in
                    _ = model.edit(project.id) {
                        try $0.configure(mode: mode, releaseYear: $0.releaseYear, narrator: $0.narratorFilter)
                    }
                }
            )) {
                ForEach(OralHistoryMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            HStack {
                Picker("Narrator", selection: Binding<String?>(
                    get: { project.narratorFilter },
                    set: { narrator in
                        _ = model.edit(project.id) {
                            try $0.configure(mode: $0.mode, releaseYear: $0.releaseYear, narrator: narrator)
                        }
                    }
                )) {
                    Text("All Narrators").tag(String?.none)
                    ForEach(project.narrators) { narrator in
                        Text(narrator.name).tag(Optional(narrator.name))
                    }
                }
                TextField("Release year", text: $releaseYear, prompt: Text(String(project.releaseYear)))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)
                Button("Apply Release Year") {
                    guard let year = Int(AudioToolText.clean(releaseYear)) else {
                        model.report(AudioToolError.invalid("Enter the release year as a whole number"))
                        return
                    }
                    if model.edit(project.id, {
                        try $0.configure(mode: $0.mode, releaseYear: year, narrator: $0.narratorFilter)
                    }) {
                        releaseYear = ""
                    }
                }
            }
            HStack {
                Text("Release year \(String(project.releaseYear)): \(project.shareableTestimonies.count) of \(project.testimonies.count) testimonies cleared, \(AudioToolText.format(project.sharedDuration)) shareable")
                    .foregroundColor(.secondary)
                Spacer()
                Button("Start Over") { _ = model.edit(project.id) { $0.restart() } }
            }
            if project.playbackSegments.isEmpty {
                Label("No audio matches this playback mode", systemImage: "exclamationmark.circle")
                    .foregroundColor(.orange)
            }
        }
    }

    @ViewBuilder
    private func narratorSection(_ project: OralHistoryProject) -> some View {
        if !project.narrators.isEmpty {
            DisclosureGroup("Narrators") {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("New name for a narrator", text: $renamedNarrator)
                        .textFieldStyle(.roundedBorder)
                    Text("Renaming a narrator resets consent for that narrator's testimonies.")
                        .font(.caption).foregroundColor(.secondary)
                    ForEach(project.narrators) { narrator in
                        HStack {
                            Text(narrator.name).bold()
                            Text("\(narrator.count) testimonies, \(narrator.shareable) cleared, \(AudioToolText.format(narrator.duration))")
                                .font(.caption).foregroundColor(.secondary)
                            Spacer()
                            Button("Rename") {
                                let name = renamedNarrator
                                if model.edit(project.id, { try $0.renameNarrator(narrator.name, to: name) }) {
                                    renamedNarrator = ""
                                }
                            }
                            .disabled(AudioToolText.clean(renamedNarrator).isEmpty)
                            Button("Withdraw Consent", role: .destructive) {
                                withdrawNarrator = narrator.name
                            }
                        }
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    private func visible(_ project: OralHistoryProject) -> [OralHistoryTestimony] {
        let query = AudioToolText.clean(search)
        guard !query.isEmpty else { return project.chronology }
        return project.chronology.filter {
            $0.title.localizedCaseInsensitiveContains(query) ||
            $0.narrator.localizedCaseInsensitiveContains(query) ||
            $0.location.localizedCaseInsensitiveContains(query) ||
            $0.summary.localizedCaseInsensitiveContains(query) ||
            String($0.year).contains(query)
        }
    }

    @ViewBuilder
    private func testimonySection(_ project: OralHistoryProject) -> some View {
        HStack {
            Text("Historical Chronology").font(.headline)
            TextField("Search testimonies", text: $search)
                .textFieldStyle(.roundedBorder)
            Button("Add Testimony") {
                let start = project.position < project.audio.end - 0.1 ? project.position : project.audio.start
                let year = Calendar(identifier: .gregorian).component(.year, from: Date())
                draft = OralHistoryDraft(
                    projectID: project.id,
                    testimony: OralHistoryTestimony(
                        narrator: project.narratorFilter ?? "", year: year,
                        start: start, end: min(project.audio.end, start + 5)
                    )
                )
            }
        }
        HStack {
            TextField("Split at time", text: $splitTime)
                .textFieldStyle(.roundedBorder)
                .frame(width: 160)
            Spacer()
        }
        let items = visible(project)
        if items.isEmpty {
            Text(project.testimonies.isEmpty ? "No testimonies recorded." : "No testimonies match this search.")
                .foregroundColor(.secondary)
        }
        ForEach(items) { testimony in
            row(testimony, project: project)
        }
    }

    private func row(_ testimony: OralHistoryTestimony, project: OralHistoryProject) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(String(testimony.year)).bold().monospacedDigit()
                Text(testimony.title).bold()
                Spacer()
                Label(testimony.isShareable(in: project.releaseYear) ? "Shareable" : "Restricted",
                      systemImage: testimony.isShareable(in: project.releaseYear) ? "checkmark.shield" : "lock")
                    .foregroundColor(.secondary)
            }
            Text([testimony.narrator, testimony.location,
                  "\(AudioToolText.format(testimony.start)) to \(AudioToolText.format(testimony.end))"]
                .filter { !$0.isEmpty }.joined(separator: ", "))
                .font(.caption).foregroundColor(.secondary)
            if !testimony.summary.isEmpty {
                Text(testimony.summary).textSelection(.enabled)
            }
            Text(consentText(testimony)).font(.caption)
            if !testimony.privateNote.isEmpty {
                Text("Private note: \(testimony.privateNote)")
                    .font(.caption).foregroundColor(.secondary)
            }
            HStack {
                Button("Play") {
                    if model.edit(project.id, undo: false, { try $0.select(testimony.id) }) {
                        _ = model.play(project.id)
                    }
                }
                .disabled(project.mode == .shared && project.sharedRanges(for: testimony).isEmpty)
                Button("Edit…") {
                    draft = OralHistoryDraft(projectID: project.id, testimony: testimony)
                }
                Button("Split") {
                    do {
                        let time = try AudioToolText.parse(splitTime)
                        if model.edit(project.id, { try $0.split(testimony.id, at: time) }) {
                            splitTime = ""
                        }
                    } catch {
                        model.report(error)
                    }
                }
                Spacer()
                Button("Delete", role: .destructive) {
                    _ = model.edit(project.id) { try $0.remove(testimony.id) }
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private func consentText(_ testimony: OralHistoryTestimony) -> String {
        if let embargo = testimony.embargoYear {
            return "Consent: \(testimony.consent.title), available from \(String(embargo))"
        }
        return "Consent: \(testimony.consent.title)"
    }
}

private struct OralHistoryEditor: View {
    let draft: OralHistoryDraft
    @ObservedObject var model: OralHistoryArchiveModel
    let close: () -> Void

    @State private var testimony: OralHistoryTestimony
    @State private var start: String
    @State private var end: String
    @State private var year: String
    @State private var embargo: String
    @State private var error: String?

    init(draft: OralHistoryDraft, model: OralHistoryArchiveModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _testimony = State(initialValue: draft.testimony)
        _start = State(initialValue: String(draft.testimony.start))
        _end = State(initialValue: String(draft.testimony.end))
        _year = State(initialValue: String(draft.testimony.year))
        _embargo = State(initialValue: draft.testimony.embargoYear.map { String($0) } ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Oral History Testimony").font(.title2).bold()
            TextField("Title", text: $testimony.title).textFieldStyle(.roundedBorder)
            HStack {
                TextField("Narrator", text: $testimony.narrator).textFieldStyle(.roundedBorder)
                TextField("Historical year", text: $year).textFieldStyle(.roundedBorder).frame(width: 120)
            }
            TextField("Location", text: $testimony.location).textFieldStyle(.roundedBorder)
            HStack {
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                Text("to")
                TextField("End", text: $end).textFieldStyle(.roundedBorder)
            }
            Text("Summary")
            TextEditor(text: $testimony.summary)
                .frame(minHeight: 65)
                .border(Color.secondary.opacity(0.3))
            Text("Private note")
            TextEditor(text: $testimony.privateNote)
                .frame(minHeight: 50)
                .border(Color.secondary.opacity(0.3))
            Picker("Consent", selection: Binding<OralHistoryConsent>(
                get: { testimony.consent },
                set: { value in
                    testimony.consent = value
                    if value != .publicNamed && value != .publicAnonymous {
                        embargo = ""
                    }
                }
            )) {
                ForEach(OralHistoryConsent.allCases) { consent in
                    Text(consent.title).tag(consent)
                }
            }
            if testimony.consent == .publicNamed || testimony.consent == .publicAnonymous {
                TextField("Optional embargo: first year sharing is allowed", text: $embargo)
                    .textFieldStyle(.roundedBorder)
            }
            if let error {
                Text(error).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560)
    }

    private func save() {
        do {
            var value = testimony
            value.start = try AudioToolText.parse(start)
            value.end = try AudioToolText.parse(end)
            guard let historicalYear = Int(AudioToolText.clean(year)) else {
                throw AudioToolError.invalid("Enter the historical year as a whole number")
            }
            value.year = historicalYear
            let embargoText = AudioToolText.clean(embargo)
            if embargoText.isEmpty {
                value.embargoYear = nil
            } else {
                guard let parsed = Int(embargoText) else {
                    throw AudioToolError.invalid("Enter the embargo year as a whole number")
                }
                value.embargoYear = parsed
            }
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the testimony"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
