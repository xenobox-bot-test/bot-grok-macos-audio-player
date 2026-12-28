import SwiftUI
import AudioPlayerCore

public typealias FieldRecordingModel = AudioProjectModel<FieldRecordingProject>

private struct FieldObservationDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let observation: FieldObservation
}

struct FieldRecordingJournalView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: FieldRecordingModel
    let close: () -> Void

    @State private var draft: FieldObservationDraft?
    @State private var identificationDraft: FieldObservationDraft?
    @State private var oldSpecies = ""
    @State private var newSpecies = ""

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Field Recording Journal",
            introduction: "Catalog sounds in nature recordings with habitat and weather, collect species identifications from listeners, and review confirmed and unidentified observations.",
            close: close,
            make: { try FieldRecordingProject(name: $0, track: $1) }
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
            }
            Divider()
            summarySection(project)
            Divider()
            observationsSection(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project, canExportText: !project.observations.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
            Text("CSV exports hide sensitive locations. JSON exports are complete backups and include those locations.")
                .font(.caption).foregroundColor(.secondary)
        }
        .sheet(item: $draft) { value in
            FieldObservationEditor(draft: value, model: model, close: { draft = nil })
        }
        .sheet(item: $identificationDraft) { value in
            FieldIdentificationEditor(draft: value, model: model, close: { identificationDraft = nil })
        }
    }

    private func controls(_ project: FieldRecordingProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Show and play", selection: Binding<FieldRecordingMode>(
                get: { project.mode },
                set: { mode in
                    _ = model.edit(project.id) {
                        try $0.configure(mode: mode, habitat: $0.habitatFilter, minimumVotes: $0.minimumVotes)
                    }
                }
            )) {
                ForEach(FieldRecordingMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            HStack {
                Picker("Habitat", selection: Binding<FieldRecordingHabitat?>(
                    get: { project.habitatFilter },
                    set: { habitat in
                        _ = model.edit(project.id) {
                            try $0.configure(mode: $0.mode, habitat: habitat, minimumVotes: $0.minimumVotes)
                        }
                    }
                )) {
                    Text("All Habitats").tag(FieldRecordingHabitat?.none)
                    ForEach(FieldRecordingHabitat.allCases) { habitat in
                        Text(habitat.title).tag(Optional(habitat))
                    }
                }
                Stepper("Votes for consensus: \(project.minimumVotes)", value: Binding<Int>(
                    get: { project.minimumVotes },
                    set: { votes in
                        _ = model.edit(project.id) {
                            try $0.configure(mode: $0.mode, habitat: $0.habitatFilter, minimumVotes: votes)
                        }
                    }
                ), in: 1...10)
            }
            HStack {
                Text("\(project.confirmedCount) of \(project.observations.count) observations confirmed. Only identifications with confidence 3 or higher count.")
                    .font(.caption).foregroundColor(.secondary)
                Spacer()
                Button("Start Over") { _ = model.edit(project.id) { $0.restart() } }
            }
            if project.playbackSegments.isEmpty {
                Label("No audio matches these filters", systemImage: "exclamationmark.circle")
                    .foregroundColor(.orange)
            }
        }
    }

    private func summarySection(_ project: FieldRecordingProject) -> some View {
        DisclosureGroup("Confirmed Species") {
            VStack(alignment: .leading, spacing: 6) {
                if project.summary.isEmpty {
                    Text("No confirmed species for this habitat filter.").foregroundColor(.secondary)
                }
                ForEach(project.summary) { item in
                    HStack {
                        Text(item.species).bold()
                        Spacer()
                        Text("\(item.observations) observations, \(item.animals) animals counted, \(AudioToolText.format(item.duration))")
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
                HStack {
                    TextField("Existing species name", text: $oldSpecies).textFieldStyle(.roundedBorder)
                    TextField("New species name", text: $newSpecies).textFieldStyle(.roundedBorder)
                    Button("Rename Species") {
                        let old = oldSpecies
                        let replacement = newSpecies
                        if model.edit(project.id, { try $0.renameSpecies(old, to: replacement) }) {
                            oldSpecies = ""
                            newSpecies = ""
                        }
                    }
                    .disabled(AudioToolText.clean(oldSpecies).isEmpty || AudioToolText.clean(newSpecies).isEmpty)
                }
            }
            .padding(.top, 4)
        }
    }

    private func observationsSection(_ project: FieldRecordingProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Observations").font(.headline)
                Spacer()
                Button("Add Observation") {
                    let start = project.position < project.audio.end - 0.1 ? project.position : project.audio.start
                    draft = FieldObservationDraft(
                        projectID: project.id,
                        observation: FieldObservation(
                            start: start, end: min(project.audio.end, start + 5),
                            habitat: project.habitatFilter ?? .forest
                        )
                    )
                }
                .disabled(project.observations.count >= 200)
            }
            if project.visibleObservations.isEmpty {
                Text("No observations to show.").foregroundColor(.secondary)
            }
            ForEach(project.visibleObservations) { observation in
                row(observation, project: project)
            }
        }
    }

    private func row(_ observation: FieldObservation, project: FieldRecordingProject) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                if let species = project.species(for: observation) {
                    Label(species, systemImage: "checkmark.circle.fill")
                        .font(.headline).foregroundColor(.green)
                } else {
                    Text("Unidentified").font(.headline).foregroundColor(.orange)
                }
                Spacer()
                Text("\(AudioToolText.format(observation.start)) to \(AudioToolText.format(observation.end))")
                    .font(.caption).monospacedDigit()
            }
            Text(observation.description).textSelection(.enabled)
            Text(details(observation)).font(.caption).foregroundColor(.secondary)
            ForEach(observation.identifications) { identification in
                HStack {
                    Text("\(identification.listener): \(identification.species)")
                    Text("Confidence \(identification.confidence)/5").foregroundColor(.secondary)
                    Spacer()
                    Button("Remove") {
                        _ = model.edit(project.id) {
                            try $0.removeIdentification(identification.id, from: observation.id)
                        }
                    }
                }
                .font(.caption)
            }
            HStack {
                Button("Play") {
                    if model.edit(project.id, undo: false, { try $0.select(observation.id) }) {
                        _ = model.play(project.id)
                    }
                }
                Button("Edit…") {
                    draft = FieldObservationDraft(projectID: project.id, observation: observation)
                }
                Button("Identify…") {
                    identificationDraft = FieldObservationDraft(projectID: project.id, observation: observation)
                }
                Button("Split Here") {
                    _ = model.edit(project.id) { value in
                        let time = value.position
                        try value.split(observation.id, at: time)
                    }
                }
                .disabled(project.position <= observation.start || project.position >= observation.end ||
                          project.observations.count >= 200)
                let candidates = project.mergeCandidates(for: observation)
                Menu("Merge") {
                    ForEach(candidates) { candidate in
                        Button("\(AudioToolText.format(candidate.start)) to \(AudioToolText.format(candidate.end)): \(candidate.description)") {
                            _ = model.edit(project.id) {
                                try $0.merge(observation.id, with: candidate.id)
                            }
                        }
                    }
                }
                .fixedSize()
                .disabled(candidates.isEmpty)
                Spacer()
                Button("Delete", role: .destructive) {
                    _ = model.edit(project.id) { try $0.remove(observation.id) }
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private func details(_ observation: FieldObservation) -> String {
        var parts = [
            observation.habitat.title,
            observation.weather.title,
            "Count: \(observation.count)"
        ]
        if let temperature = observation.temperature {
            parts.append("\(temperature) °C")
        }
        if !observation.location.isEmpty {
            parts.append(observation.location + (observation.sensitiveLocation ? " (sensitive)" : ""))
        }
        return parts.joined(separator: ", ")
    }
}

private struct FieldObservationEditor: View {
    let draft: FieldObservationDraft
    @ObservedObject var model: FieldRecordingModel
    let close: () -> Void

    @State private var observation: FieldObservation
    @State private var start: String
    @State private var end: String
    @State private var count: String
    @State private var temperature: String
    @State private var error: String?

    init(draft: FieldObservationDraft, model: FieldRecordingModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _observation = State(initialValue: draft.observation)
        _start = State(initialValue: String(draft.observation.start))
        _end = State(initialValue: String(draft.observation.end))
        _count = State(initialValue: String(draft.observation.count))
        _temperature = State(initialValue: draft.observation.temperature.map { String($0) } ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Field Observation").font(.title2).bold()
            Text("Sound description")
            TextEditor(text: $observation.description).frame(minHeight: 80)
                .border(Color.secondary.opacity(0.3))
            HStack {
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                Text("to")
                TextField("End", text: $end).textFieldStyle(.roundedBorder)
            }
            HStack {
                Picker("Habitat", selection: $observation.habitat) {
                    ForEach(FieldRecordingHabitat.allCases) { habitat in
                        Text(habitat.title).tag(habitat)
                    }
                }
                Picker("Weather", selection: $observation.weather) {
                    ForEach(FieldRecordingWeather.allCases) { weather in
                        Text(weather.title).tag(weather)
                    }
                }
            }
            Group {
                HStack {
                    TextField("Number of animals", text: $count).textFieldStyle(.roundedBorder)
                    TextField("Temperature in °C, optional", text: $temperature).textFieldStyle(.roundedBorder)
                }
                TextField("Location", text: $observation.location).textFieldStyle(.roundedBorder)
                Toggle("Sensitive location, hide in CSV exports", isOn: $observation.sensitiveLocation)
                Text("Changing the description, time range, or habitat clears existing identifications.")
                    .font(.caption).foregroundColor(.secondary)
            }
            if let error { Text(error).foregroundColor(.red) }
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
            var value = observation
            value.start = try AudioToolText.parse(start)
            value.end = try AudioToolText.parse(end)
            guard let animals = Int(AudioToolText.clean(count)) else {
                throw AudioToolError.invalid("Enter the number of animals as a whole number")
            }
            value.count = animals
            let degrees = AudioToolText.clean(temperature)
            if degrees.isEmpty {
                value.temperature = nil
            } else {
                guard let parsed = Int(degrees) else {
                    throw AudioToolError.invalid("Enter the temperature as a whole number of degrees Celsius")
                }
                value.temperature = parsed
            }
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the observation"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct FieldIdentificationEditor: View {
    let draft: FieldObservationDraft
    @ObservedObject var model: FieldRecordingModel
    let close: () -> Void

    @State private var listener = ""
    @State private var species = ""
    @State private var confidence = 3
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Identify Sound").font(.title2).bold()
            Text(draft.observation.description).foregroundColor(.secondary)
            TextField("Listener", text: $listener).textFieldStyle(.roundedBorder)
            TextField("Species", text: $species).textFieldStyle(.roundedBorder)
            Stepper("Confidence: \(confidence)/5", value: $confidence, in: 1...5)
            Text("Submitting another identification for the same listener replaces their previous one.")
                .font(.caption).foregroundColor(.secondary)
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    let name = listener
                    let identified = species
                    let rating = confidence
                    if model.edit(draft.projectID, {
                        try $0.identify(draft.observation.id, listener: name,
                                        species: identified, confidence: rating)
                    }) {
                        close()
                    } else {
                        error = model.errorText ?? "Could not save the identification"
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}
