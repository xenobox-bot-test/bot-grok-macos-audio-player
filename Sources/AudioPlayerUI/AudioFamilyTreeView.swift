import SwiftUI
import AudioPlayerCore

public typealias AudioFamilyTreeModel = AudioProjectModel<AudioFamilyTreeProject>

private struct FamilyTreeDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let person: FamilyTreePerson
    let others: [FamilyTreePerson]
}

struct AudioFamilyTreeView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: AudioFamilyTreeModel
    let close: () -> Void

    @State private var draft: FamilyTreeDraft?
    @State private var pendingDelete: FamilyTreePerson?

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Audio Family Tree",
            introduction: "Connect the people mentioned in an episode into a family tree, explore ancestors and descendants, and protect recordings about living relatives.",
            close: close,
            make: { try AudioFamilyTreeProject(name: $0, track: $1) }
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
            people(project)
            Divider()
            FamilyTreeConnections(project: project, model: model)
            Divider()
            Text("JSON exports are full backups and include details about living people. CSV exports follow the current privacy setting.")
                .font(.caption).foregroundColor(.secondary)
            ListenerDocumentTransfer(
                model: model, project: project, canExportText: !project.visiblePeople.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $draft) { value in
            FamilyTreeEditor(draft: value, model: model, close: { draft = nil })
        }
        .confirmationDialog("Delete this person and remove their family connections?", isPresented: Binding<Bool>(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        ), presenting: pendingDelete) { person in
            Button("Delete Person", role: .destructive) {
                if let project = model.state.selected {
                    _ = model.edit(project.id) { try $0.remove(person.id) }
                }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        }
    }

    private func controls(_ project: AudioFamilyTreeProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Show and play", selection: Binding<FamilyTreeMode>(
                get: { project.mode },
                set: { mode in
                    _ = model.edit(project.id) {
                        let focus = $0.focusID ?? $0.people.first?.id
                        try $0.configure(mode: mode, focusID: focus, generation: $0.generationFilter)
                    }
                }
            )) {
                ForEach(FamilyTreeMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .disabled(project.people.isEmpty)

            HStack {
                Picker("Focus", selection: Binding<UUID?>(
                    get: { project.focusID },
                    set: { focus in
                        _ = model.edit(project.id) {
                            try $0.configure(mode: $0.mode, focusID: focus, generation: $0.generationFilter)
                        }
                    }
                )) {
                    if project.focusID == nil {
                        Text("None").tag(UUID?.none)
                    }
                    ForEach(Array(project.people.enumerated()), id: \.element.id) { index, person in
                        Text(label(person, index: index, project: project)).tag(Optional(person.id))
                    }
                }
                if project.mode == .generation {
                    Picker("Generation", selection: Binding<Int>(
                        get: { project.generationFilter },
                        set: { generation in
                            _ = model.edit(project.id) {
                                try $0.configure(mode: $0.mode, focusID: $0.focusID, generation: generation)
                            }
                        }
                    )) {
                        ForEach(1...max(project.generationCount, project.generationFilter), id: \.self) { generation in
                            Text("Generation \(generation)").tag(generation)
                        }
                    }
                }
            }
            Toggle("Protect living people and people without a recorded death year", isOn: Binding<Bool>(
                get: { project.protectLiving },
                set: { value in _ = model.edit(project.id) { try $0.setProtectLiving(value) } }
            ))
            Text("\(project.people.count) people across \(project.people.isEmpty ? 0 : project.generationCount) generations")
                .font(.caption).foregroundColor(.secondary)
            if project.playbackSegments.isEmpty {
                Label("No family recordings are available with these filters", systemImage: "exclamationmark.circle")
                    .foregroundColor(.orange)
            }
        }
    }

    private func label(_ person: FamilyTreePerson, index: Int, project: AudioFamilyTreeProject) -> String {
        project.isProtected(person) ? "Living person \(index + 1)" : person.name
    }

    private func people(_ project: AudioFamilyTreeProject) -> some View {
        let generations = project.generations
        let visible = project.visiblePeople
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Family Members").font(.headline)
                Spacer()
                Button("Add Person") {
                    let start = project.position < project.audio.end - 0.1 ? project.position : project.audio.start
                    draft = FamilyTreeDraft(
                        projectID: project.id,
                        person: FamilyTreePerson(start: start, end: min(project.audio.end, start + 5)),
                        others: project.people
                    )
                }
                .disabled(project.people.count >= 300)
            }
            if visible.isEmpty {
                Text("No family members to show.").foregroundColor(.secondary)
            }
            ForEach(1...max(1, project.generationCount), id: \.self) { generation in
                let members = visible.filter { (generations[$0.id] ?? 1) == generation }
                if !members.isEmpty {
                    Text("Generation \(generation)").font(.subheadline).bold()
                    ForEach(members) { person in
                        row(person, project: project)
                    }
                }
            }
        }
    }

    private func row(_ person: FamilyTreePerson, project: AudioFamilyTreeProject) -> some View {
        let hidden = project.isProtected(person)
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                if hidden {
                    Image(systemName: "lock.fill").foregroundColor(.secondary)
                }
                Text(project.displayName(person)).font(.headline)
                if project.focusID == person.id {
                    Text("Focus").font(.caption).foregroundColor(.accentColor)
                }
                Spacer()
                Text("\(AudioToolText.format(person.start)) to \(AudioToolText.format(person.end))")
                    .font(.caption).monospacedDigit()
            }
            if !hidden {
                Text(person.birthplace.isEmpty ? person.lifespan : "\(person.lifespan), \(person.birthplace)")
                    .font(.caption).foregroundColor(.secondary)
                relation("Parents", person.parentIDs.compactMap { project.person($0) }, project: project)
                relation("Partners", person.partnerIDs.compactMap { project.person($0) }, project: project)
                relation("Children", project.children(of: person.id), project: project)
                relation("Siblings", project.siblings(of: person.id), project: project)
                if !person.notes.isEmpty {
                    Text(person.notes).font(.callout)
                }
            }
            HStack {
                Button("Play") {
                    if model.edit(project.id, undo: false, { try $0.select(person.id) }) {
                        _ = model.play(project.id)
                    }
                }
                .disabled(hidden)
                Button("Edit…") {
                    draft = FamilyTreeDraft(projectID: project.id, person: person,
                                            others: project.people.filter { $0.id != person.id })
                }
                Button("Add Child") {
                    let start = person.end < project.audio.end - 0.1 ? person.end : project.audio.start
                    draft = FamilyTreeDraft(
                        projectID: project.id,
                        person: FamilyTreePerson(start: start, end: min(project.audio.end, start + 5),
                                                 parentIDs: [person.id]),
                        others: project.people
                    )
                }
                .disabled(project.people.count >= 300)
                Button("Focus") {
                    _ = model.edit(project.id) {
                        try $0.configure(mode: $0.mode, focusID: person.id, generation: $0.generationFilter)
                    }
                }
                .disabled(project.focusID == person.id)
                Spacer()
                Button("Delete", role: .destructive) { pendingDelete = person }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    @ViewBuilder
    private func relation(_ title: String, _ people: [FamilyTreePerson],
                          project: AudioFamilyTreeProject) -> some View {
        if !people.isEmpty {
            Text("\(title): " + people.map { project.displayName($0) }.joined(separator: ", "))
                .font(.caption)
        }
    }
}

private struct FamilyTreeConnections: View {
    let project: AudioFamilyTreeProject
    @ObservedObject var model: AudioFamilyTreeModel

    @State private var first: UUID?
    @State private var second: UUID?
    @State private var confirmMerge = false

    var body: some View {
        DisclosureGroup("Connections and Duplicate Records") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    picker("First person", selection: $first)
                    picker("Second person", selection: $second)
                }
                if let first, let second {
                    connection(first, second)
                    Button("Merge Second into First…") { confirmMerge = true }
                        .disabled(first == second || project.person(first) == nil || project.person(second) == nil)
                } else {
                    Text("Choose two people to find how they are connected.")
                        .foregroundColor(.secondary)
                }
            }
            .padding(.top, 4)
        }
        .confirmationDialog("Merge these two records? The first person's name and audio will be kept.",
                            isPresented: $confirmMerge) {
            Button("Merge Records") {
                if let first, let second {
                    if model.edit(project.id, { try $0.merge(second, into: first) }) {
                        self.second = nil
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func picker(_ title: String, selection: Binding<UUID?>) -> some View {
        Picker(title, selection: selection) {
            Text("Choose…").tag(UUID?.none)
            ForEach(Array(project.people.enumerated()), id: \.element.id) { index, person in
                Text(project.isProtected(person) ? "Living person \(index + 1)" : person.name)
                    .tag(Optional(person.id))
            }
        }
    }

    @ViewBuilder
    private func connection(_ first: UUID, _ second: UUID) -> some View {
        switch result(first, second) {
        case .success(let path):
            Text(path.map { project.displayName($0) }.joined(separator: " → "))
        case .failure(let error):
            Text(error.localizedDescription).foregroundColor(.orange)
        }
    }

    private func result(_ first: UUID, _ second: UUID) -> Result<[FamilyTreePerson], Error> {
        do {
            return .success(try project.connection(from: first, to: second))
        } catch {
            return .failure(error)
        }
    }
}

private struct FamilyTreeEditor: View {
    let draft: FamilyTreeDraft
    @ObservedObject var model: AudioFamilyTreeModel
    let close: () -> Void

    @State private var person: FamilyTreePerson
    @State private var start: String
    @State private var end: String
    @State private var birth: String
    @State private var death: String
    @State private var error: String?

    init(draft: FamilyTreeDraft, model: AudioFamilyTreeModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _person = State(initialValue: draft.person)
        _start = State(initialValue: String(draft.person.start))
        _end = State(initialValue: String(draft.person.end))
        _birth = State(initialValue: draft.person.birthYear.map { String($0) } ?? "")
        _death = State(initialValue: draft.person.deathYear.map { String($0) } ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Family Member").font(.title2).bold()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    TextField("Name", text: $person.name)
                    HStack {
                        TextField("Start", text: $start)
                        Text("to")
                        TextField("End", text: $end)
                    }
                    HStack {
                        TextField("Birth year, optional", text: $birth)
                        TextField("Death year, optional", text: $death)
                    }
                    TextField("Birthplace, optional", text: $person.birthplace)
                    parentPicker(0)
                    parentPicker(1)
                    if !draft.others.isEmpty {
                        Text("Partners").font(.headline)
                        ForEach(draft.others) { other in
                            Toggle(other.name, isOn: Binding<Bool>(
                                get: { person.partnerIDs.contains(other.id) },
                                set: { enabled in
                                    person.partnerIDs.removeAll { $0 == other.id }
                                    if enabled { person.partnerIDs.append(other.id) }
                                }
                            ))
                        }
                    }
                    Text("Notes").font(.caption)
                    TextEditor(text: $person.notes).frame(height: 80)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
                }
                .textFieldStyle(.roundedBorder)
            }
            .frame(maxHeight: 520)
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

    private func parentPicker(_ slot: Int) -> some View {
        Picker(slot == 0 ? "First parent" : "Second parent", selection: Binding<UUID?>(
            get: { slot < person.parentIDs.count ? person.parentIDs[slot] : nil },
            set: { value in
                var parents = person.parentIDs
                if slot < parents.count {
                    if let value {
                        parents[slot] = value
                    } else {
                        parents.remove(at: slot)
                    }
                } else if let value {
                    parents.append(value)
                }
                person.parentIDs = parents
            }
        )) {
            Text("Unknown").tag(UUID?.none)
            ForEach(draft.others) { other in
                Text(other.name).tag(Optional(other.id))
            }
        }
    }

    private func year(_ text: String, label: String) throws -> Int? {
        let value = AudioToolText.clean(text)
        if value.isEmpty { return nil }
        guard let parsed = Int(value) else {
            throw AudioToolError.invalid("Enter the \(label) as a whole number or leave it empty")
        }
        return parsed
    }

    private func save() {
        do {
            var value = person
            value.start = try AudioToolText.parse(start)
            value.end = try AudioToolText.parse(end)
            value.birthYear = try year(birth, label: "birth year")
            value.deathYear = try year(death, label: "death year")
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the family member"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
