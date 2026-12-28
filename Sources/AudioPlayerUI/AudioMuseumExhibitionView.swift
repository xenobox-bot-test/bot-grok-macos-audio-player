import SwiftUI
import AudioPlayerCore

public typealias AudioMuseumModel = AudioProjectModel<AudioMuseumProject>

private struct MuseumExhibitDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let exhibit: MuseumExhibit
    let galleries: [MuseumGallery]
}

private struct MuseumGalleryDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let gallery: MuseumGallery
    let others: [MuseumGallery]
    let existing: Bool
}

struct AudioMuseumExhibitionView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: AudioMuseumModel
    let close: () -> Void

    @State private var exhibitDraft: MuseumExhibitDraft?
    @State private var galleryDraft: MuseumGalleryDraft?

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Audio Museum Exhibition",
            introduction: "Arrange recorded exhibit guides into galleries and plan a visit that fits the visitor's age, accessibility needs, and available time.",
            close: close,
            make: { try AudioMuseumProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                MuseumVisitorSettings(project: project, model: model)
                tour(project)
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
            }
            Divider()
            galleries(project)
            Divider()
            exhibits(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project, canExportText: !project.exhibits.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $exhibitDraft) { value in
            MuseumExhibitEditor(draft: value, model: model, close: { exhibitDraft = nil })
        }
        .sheet(item: $galleryDraft) { value in
            MuseumGalleryEditor(draft: value, model: model, close: { galleryDraft = nil })
        }
    }

    private func tour(_ project: AudioMuseumProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Planned Tour").font(.headline)
                Spacer()
                Button("Plan Tour") {
                    _ = model.edit(project.id) { try $0.planTour() }
                }
                .disabled(project.exhibits.isEmpty)
                Button("Clear Tour") {
                    _ = model.edit(project.id) { try $0.clearTour() }
                }
                .disabled(project.tour.isEmpty)
                Button("Reset Visits") {
                    _ = model.edit(project.id) { try $0.resetVisits() }
                }
                .disabled(project.visited.isEmpty)
            }
            Text("\(project.tour.count) exhibits, \(AudioToolText.format(project.tourDuration)) including viewing and walking, budget \(project.visitor.budgetMinutes) min")
                .foregroundColor(project.overBudget ? .orange : .secondary)
            if project.overBudget {
                Label("This tour is longer than the visitor's time budget", systemImage: "exclamationmark.triangle")
                    .foregroundColor(.orange)
            }
            ForEach(Array(project.tourExhibits.enumerated()), id: \.element.id) { index, exhibit in
                HStack {
                    Text("\(index + 1).").monospacedDigit()
                    Text(exhibit.title)
                    Text(project.gallery(exhibit.galleryID)?.name ?? "").foregroundColor(.secondary)
                    Spacer()
                    if project.visited.contains(exhibit.id) {
                        Label("Visited", systemImage: "checkmark.circle.fill").foregroundColor(.green)
                    }
                }
                .font(.caption)
            }
            Picker("Play", selection: Binding<MuseumPlaybackMode>(
                get: { project.mode },
                set: { mode in _ = model.edit(project.id) { try $0.setMode(mode) } }
            )) {
                ForEach(MuseumPlaybackMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            Text("The tour is listed by gallery. Audio plays in the order of the recording.")
                .font(.caption).foregroundColor(.secondary)
            if project.playbackSegments.isEmpty {
                Label("No audio is available in this playback mode", systemImage: "exclamationmark.circle")
                    .foregroundColor(.orange)
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private func galleries(_ project: AudioMuseumProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Galleries").font(.headline)
                Spacer()
                Button("Add Gallery") {
                    galleryDraft = MuseumGalleryDraft(projectID: project.id, gallery: MuseumGallery(),
                                                      others: project.galleries, existing: false)
                }
                .disabled(project.galleries.count >= 50)
            }
            if project.galleries.isEmpty {
                Text("Add a gallery before adding exhibits.").foregroundColor(.secondary)
            }
            ForEach(project.orderedGalleries) { gallery in
                HStack {
                    Text(gallery.name).bold()
                    Text("Floor \(gallery.floor)").foregroundColor(.secondary)
                    Text(gallery.stepFree ? "Step-free" : "Stairs only").foregroundColor(.secondary)
                    if !gallery.isOpen {
                        Text("Closed").foregroundColor(.orange)
                    }
                    Spacer()
                    Text("\(project.exhibits.filter { $0.galleryID == gallery.id }.count) exhibits")
                        .foregroundColor(.secondary)
                    Button(gallery.isOpen ? "Close" : "Open") {
                        var value = gallery
                        value.isOpen.toggle()
                        let saved = value
                        _ = model.edit(project.id) { try $0.saveGallery(saved) }
                    }
                    Button("Edit…") {
                        galleryDraft = MuseumGalleryDraft(
                            projectID: project.id, gallery: gallery,
                            others: project.galleries.filter { $0.id != gallery.id }, existing: true
                        )
                    }
                }
            }
        }
    }

    private func exhibits(_ project: AudioMuseumProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Exhibits").font(.headline)
                Spacer()
                Button("Add Exhibit") {
                    let start = project.position < project.audio.end - 0.1 ? project.position : project.audio.start
                    exhibitDraft = MuseumExhibitDraft(
                        projectID: project.id,
                        exhibit: MuseumExhibit(start: start, end: min(project.audio.end, start + 5),
                                               galleryID: project.galleries.first?.id),
                        galleries: project.galleries
                    )
                }
                .disabled(project.galleries.isEmpty || project.exhibits.count >= 300)
            }
            if project.exhibits.isEmpty {
                Text("No exhibits yet.").foregroundColor(.secondary)
            }
            ForEach(project.exhibits) { exhibit in
                row(exhibit, project: project)
            }
        }
    }

    private func row(_ exhibit: MuseumExhibit, project: AudioMuseumProject) -> some View {
        let reason = project.exclusionReason(exhibit)
        let included = project.tour.contains(exhibit.id)
        let visited = project.visited.contains(exhibit.id)
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(exhibit.title).font(.headline)
                if !exhibit.artist.isEmpty {
                    Text(exhibit.artist).foregroundColor(.secondary)
                }
                Spacer()
                Text("\(AudioToolText.format(exhibit.start)) to \(AudioToolText.format(exhibit.end))")
                    .font(.caption).monospacedDigit()
            }
            Text(details(exhibit, project: project)).font(.caption).foregroundColor(.secondary)
            if !exhibit.description.isEmpty {
                Text(exhibit.description).font(.callout)
            }
            if let reason {
                Label(reason, systemImage: "nosign").font(.caption).foregroundColor(.orange)
            }
            HStack {
                Button("Play") {
                    if model.edit(project.id, undo: false, { try $0.select(exhibit.id) }) {
                        _ = model.play(project.id)
                    }
                }
                .disabled(!project.playbackExhibits.contains(where: { $0.id == exhibit.id }))
                Button("Edit…") {
                    exhibitDraft = MuseumExhibitDraft(projectID: project.id, exhibit: exhibit,
                                                      galleries: project.galleries)
                }
                Button(included ? "Remove from Tour" : "Add to Tour") {
                    _ = model.edit(project.id) { try $0.setIncluded(!included, for: exhibit.id) }
                }
                .disabled(!included && reason != nil)
                Button(visited ? "Mark Not Visited" : "Mark Visited") {
                    _ = model.edit(project.id) { try $0.setVisited(!visited, for: exhibit.id) }
                }
                .disabled(!visited && reason != nil)
                Spacer()
                Button("Delete", role: .destructive) {
                    _ = model.edit(project.id) { try $0.remove(exhibit.id) }
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private func details(_ exhibit: MuseumExhibit, project: AudioMuseumProject) -> String {
        var parts = [
            project.gallery(exhibit.galleryID)?.name ?? "No gallery",
            "Priority \(exhibit.priority)",
            "\(exhibit.viewingSeconds) s viewing"
        ]
        if exhibit.minimumAge > 0 { parts.append("Ages \(exhibit.minimumAge)+") }
        if exhibit.loud { parts.append("Loud") }
        return parts.joined(separator: ", ")
    }
}

private struct MuseumVisitorSettings: View {
    let project: AudioMuseumProject
    @ObservedObject var model: AudioMuseumModel
    @State private var visitor: MuseumVisitor

    init(project: AudioMuseumProject, model: AudioMuseumModel) {
        self.project = project
        self.model = model
        _visitor = State(initialValue: project.visitor)
    }

    var body: some View {
        DisclosureGroup("Visitor Preferences") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Stepper("Age: \(visitor.age)", value: $visitor.age, in: 0...120)
                    Stepper("Time budget: \(visitor.budgetMinutes) min", value: $visitor.budgetMinutes, in: 1...480)
                }
                Stepper("Walking between galleries: \(visitor.walkingSeconds) s",
                        value: $visitor.walkingSeconds, in: 0...1800, step: 15)
                HStack {
                    Toggle("Step-free access only", isOn: $visitor.stepFreeOnly)
                    Toggle("Avoid loud exhibits", isOn: $visitor.avoidLoud)
                    Spacer()
                    Button("Save Preferences") {
                        let value = visitor
                        _ = model.edit(project.id) { try $0.setVisitor(value) }
                    }
                    .disabled(visitor == project.visitor)
                }
                Text("Saving preferences removes unsuitable exhibits from the planned tour.")
                    .font(.caption).foregroundColor(.secondary)
            }
            .padding(.top, 4)
        }
        .onChange(of: project.visitor) { visitor = $0 }
    }
}

private struct MuseumGalleryEditor: View {
    let draft: MuseumGalleryDraft
    @ObservedObject var model: AudioMuseumModel
    let close: () -> Void

    @State private var gallery: MuseumGallery
    @State private var destination: UUID?
    @State private var confirmDelete = false
    @State private var error: String?

    init(draft: MuseumGalleryDraft, model: AudioMuseumModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _gallery = State(initialValue: draft.gallery)
        _destination = State(initialValue: draft.others.first?.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Gallery").font(.title2).bold()
            TextField("Gallery name", text: $gallery.name).textFieldStyle(.roundedBorder)
            Stepper("Floor \(gallery.floor)", value: $gallery.floor, in: -3...20)
            Toggle("Step-free access", isOn: $gallery.stepFree)
            Toggle("Open to visitors", isOn: $gallery.isOpen)
            if draft.existing {
                Divider()
                if !draft.others.isEmpty {
                    Picker("Move exhibits to", selection: $destination) {
                        ForEach(draft.others) { other in
                            Text(other.name).tag(Optional(other.id))
                        }
                    }
                }
                Button("Delete Gallery…", role: .destructive) { confirmDelete = true }
            }
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    let value = gallery
                    if model.edit(draft.projectID, { try $0.saveGallery(value) }) {
                        close()
                    } else {
                        error = model.errorText ?? "Could not save the gallery"
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
        .confirmationDialog("Delete this gallery?", isPresented: $confirmDelete) {
            Button("Delete Gallery", role: .destructive) {
                let id = draft.gallery.id
                let target = destination
                if model.edit(draft.projectID, { try $0.removeGallery(id, movingTo: target) }) {
                    close()
                } else {
                    error = model.errorText ?? "Could not delete the gallery"
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}

private struct MuseumExhibitEditor: View {
    let draft: MuseumExhibitDraft
    @ObservedObject var model: AudioMuseumModel
    let close: () -> Void

    @State private var exhibit: MuseumExhibit
    @State private var start: String
    @State private var end: String
    @State private var viewing: String
    @State private var error: String?

    init(draft: MuseumExhibitDraft, model: AudioMuseumModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _exhibit = State(initialValue: draft.exhibit)
        _start = State(initialValue: String(draft.exhibit.start))
        _end = State(initialValue: String(draft.exhibit.end))
        _viewing = State(initialValue: String(draft.exhibit.viewingSeconds))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Museum Exhibit").font(.title2).bold()
            TextField("Exhibit title", text: $exhibit.title)
            TextField("Artist, optional", text: $exhibit.artist)
            HStack {
                TextField("Start", text: $start)
                Text("to")
                TextField("End", text: $end)
            }
            Picker("Gallery", selection: $exhibit.galleryID) {
                ForEach(draft.galleries) { gallery in
                    Text(gallery.name).tag(Optional(gallery.id))
                }
            }
            TextField("Viewing time in seconds", text: $viewing)
            Stepper("Priority \(exhibit.priority)", value: $exhibit.priority, in: 1...5)
            Stepper("Minimum age \(exhibit.minimumAge)", value: $exhibit.minimumAge, in: 0...18)
            Toggle("Loud exhibit", isOn: $exhibit.loud)
            Text("Description").font(.caption)
            TextEditor(text: $exhibit.description).frame(height: 80)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 560)
    }

    private func save() {
        do {
            var value = exhibit
            value.start = try AudioToolText.parse(start)
            value.end = try AudioToolText.parse(end)
            guard let seconds = Int(AudioToolText.clean(viewing)) else {
                throw AudioToolError.invalid("Enter the viewing time as a whole number of seconds")
            }
            value.viewingSeconds = seconds
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the exhibit"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
