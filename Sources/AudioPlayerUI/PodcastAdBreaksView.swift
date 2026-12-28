import SwiftUI
import AudioPlayerCore

public typealias PodcastAdBreaksModel = AudioProjectModel<PodcastAdBreaksProject>

private struct AdBreakDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let adBreak: PodcastAdBreak
}

private struct AdSpotDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let spot: PodcastAdSpot
}

struct PodcastAdBreaksView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastAdBreaksModel
    let close: () -> Void

    @State private var breakDraft: AdBreakDraft?
    @State private var spotDraft: AdSpotDraft?
    @State private var deletionDraft: AdBreakDraft?
    @State private var searchText = ""
    @State private var separationText = ""
    @State private var generatedCount = 2
    @State private var generatedLength = "5"

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Ad Breaks",
            introduction: "Plan ad breaks, assign advertisements by priority, keep competing advertisers apart, and lock finished breaks.",
            close: close,
            make: { try PodcastAdBreaksProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                Text("\(project.breaks.count) ad breaks, \(AudioToolText.format(project.totalAdvertisingDuration)) of advertising, \(project.unassignedSpots.count) unassigned advertisements")
                Picker("Show and play", selection: Binding<PodcastAdBreakFilter>(
                    get: { project.filter },
                    set: { value in _ = model.edit(project.id) { try $0.setFilter(value) } }
                )) {
                    ForEach(PodcastAdBreakFilter.allCases) { value in
                        Text(value.title).tag(value)
                    }
                }
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
                if project.playbackSegments.isEmpty {
                    Label("No ad breaks are available with this filter", systemImage: "exclamationmark.circle")
                        .foregroundColor(.orange)
                }
            }
            Divider()
            rules(project)
            Divider()
            breakList(project)
            Divider()
            inventory(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project,
                canExportText: !project.visibleBreaks.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $breakDraft) { value in
            AdBreakEditor(draft: value, model: model, close: { breakDraft = nil })
        }
        .sheet(item: $spotDraft) { value in
            AdSpotEditor(draft: value, model: model, close: { spotDraft = nil })
        }
        .confirmationDialog("Delete this ad break?", isPresented: Binding<Bool>(
            get: { deletionDraft != nil },
            set: { if !$0 { deletionDraft = nil } }
        ), presenting: deletionDraft) { value in
            Button("Delete Ad Break", role: .destructive) {
                _ = model.edit(value.projectID) { try $0.remove(value.adBreak.id) }
                deletionDraft = nil
            }
            Button("Cancel", role: .cancel) { deletionDraft = nil }
        } message: { _ in
            Text("Its advertisements will remain in the inventory as unassigned.")
        }
    }

    private func rules(_ project: PodcastAdBreaksProject) -> some View {
        DisclosureGroup("Placement Rules and Generated Breaks") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Minimum separation: \(AudioToolText.format(project.minimumSeparation))")
                    TextField("New separation", text: $separationText)
                        .textFieldStyle(.roundedBorder).frame(width: 130)
                    Button("Apply Separation") {
                        do {
                            let separation = try AudioToolText.parse(separationText)
                            if model.edit(project.id, { next in
                                let separate = next.separateCompetitors
                                try next.configure(minimumSeparation: separation, separateCompetitors: separate)
                            }) {
                                separationText = ""
                            }
                        } catch {
                            model.report(error)
                        }
                    }
                }
                Toggle("Keep advertisements from the same category in different breaks", isOn: Binding<Bool>(
                    get: { project.separateCompetitors },
                    set: { value in
                        _ = model.edit(project.id) { next in
                            let separation = next.minimumSeparation
                            try next.configure(minimumSeparation: separation, separateCompetitors: value)
                        }
                    }
                ))
                HStack {
                    Stepper("Generate \(generatedCount) breaks", value: $generatedCount, in: 1...20)
                    TextField("Length", text: $generatedLength)
                        .textFieldStyle(.roundedBorder).frame(width: 100)
                    Button("Generate") {
                        do {
                            let length = try AudioToolText.parse(generatedLength)
                            let count = generatedCount
                            _ = model.edit(project.id) { try $0.generateBreaks(count: count, length: length) }
                        } catch {
                            model.report(error)
                        }
                    }
                }
            }
            .padding(.top, 6)
        }
    }

    private func breakList(_ project: PodcastAdBreaksProject) -> some View {
        let query = AudioToolText.clean(searchText)
        let visible = project.visibleBreaks.filter { adBreak in
            query.isEmpty || adBreak.title.localizedCaseInsensitiveContains(query) ||
            project.assignedSpots(in: adBreak).contains {
                $0.title.localizedCaseInsensitiveContains(query) ||
                $0.advertiser.localizedCaseInsensitiveContains(query)
            }
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Ad Breaks").font(.headline)
                TextField("Search ad breaks", text: $searchText).textFieldStyle(.roundedBorder)
                Button("Auto-Fill by Priority") {
                    _ = model.edit(project.id) { try $0.autoFill() }
                }
                .disabled(project.unassignedSpots.isEmpty || !project.breaks.contains { !$0.locked })
                Button("Add Ad Break") {
                    let start = project.position <= project.audio.end - 0.1 ? project.position : project.audio.start
                    breakDraft = AdBreakDraft(
                        projectID: project.id,
                        adBreak: PodcastAdBreak(start: start, end: min(project.audio.end, start + 5))
                    )
                }
                .disabled(project.breaks.count >= 300)
            }
            if visible.isEmpty {
                Text("No ad breaks to show.").foregroundColor(.secondary)
            }
            ForEach(visible) { adBreak in
                row(adBreak, project: project)
            }
        }
    }

    private func row(_ adBreak: PodcastAdBreak, project: PodcastAdBreaksProject) -> some View {
        let assigned = project.assignedSpots(in: adBreak)
        let available = project.unassignedSpots.filter {
            project.placementProblem(spot: $0, in: adBreak) == nil
        }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(adBreak.title).font(.headline)
                if adBreak.locked {
                    Label("Locked", systemImage: "lock.fill").font(.caption)
                }
                Spacer()
                Text("\(AudioToolText.format(adBreak.start)) to \(AudioToolText.format(adBreak.end))")
                    .font(.caption).monospacedDigit()
            }
            Text("Used \(AudioToolText.format(project.usedDuration(in: adBreak))), remaining \(AudioToolText.format(project.remainingDuration(in: adBreak)))")
                .font(.caption).foregroundColor(.secondary)
            ForEach(assigned.indices, id: \.self) { offset in
                HStack {
                    Text("\(offset + 1). \(assigned[offset].title), \(assigned[offset].advertiser), \(AudioToolText.format(assigned[offset].duration))")
                        .font(.callout)
                    Spacer()
                    Button {
                        _ = model.edit(project.id) { try $0.moveSpot(assigned[offset].id, by: -1) }
                    } label: {
                        Image(systemName: "arrow.up")
                    }
                    .help("Move advertisement up")
                    .disabled(adBreak.locked || offset == 0)
                    Button {
                        _ = model.edit(project.id) { try $0.moveSpot(assigned[offset].id, by: 1) }
                    } label: {
                        Image(systemName: "arrow.down")
                    }
                    .help("Move advertisement down")
                    .disabled(adBreak.locked || offset == assigned.count - 1)
                    Button("Unassign") {
                        _ = model.edit(project.id) { try $0.unassign(assigned[offset].id) }
                    }
                    .disabled(adBreak.locked)
                }
            }
            HStack {
                Button("Play") {
                    if model.edit(project.id, undo: false, { try $0.select(adBreak.id) }) {
                        _ = model.play(project.id)
                    }
                }
                Button("Edit…") {
                    breakDraft = AdBreakDraft(projectID: project.id, adBreak: adBreak)
                }
                .disabled(adBreak.locked)
                Menu("Add Advertisement") {
                    ForEach(available) { spot in
                        Button("\(spot.title) (\(spot.advertiser))") {
                            _ = model.edit(project.id) { try $0.assign(spot.id, to: adBreak.id) }
                        }
                    }
                }
                .fixedSize()
                .disabled(adBreak.locked || available.isEmpty)
                Button(adBreak.locked ? "Unlock" : "Lock") {
                    let locked = !adBreak.locked
                    _ = model.edit(project.id) { try $0.setLocked(adBreak.id, locked: locked) }
                }
                .disabled(!adBreak.locked && adBreak.spotIDs.isEmpty)
                Spacer()
                Button("Delete", role: .destructive) {
                    deletionDraft = AdBreakDraft(projectID: project.id, adBreak: adBreak)
                }
                .disabled(adBreak.locked)
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private func inventory(_ project: PodcastAdBreaksProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Advertisement Inventory").font(.headline)
                Spacer()
                Button("New Advertisement") {
                    spotDraft = AdSpotDraft(projectID: project.id, spot: PodcastAdSpot())
                }
                .disabled(project.spots.count >= 300)
            }
            if project.spots.isEmpty {
                Text("Add advertisements to assign them to ad breaks.").foregroundColor(.secondary)
            }
            ForEach(project.spots) { spot in
                spotRow(spot, project: project)
            }
        }
    }

    private func spotRow(_ spot: PodcastAdSpot, project: PodcastAdBreaksProject) -> some View {
        let current = project.breaks.first { $0.spotIDs.contains(spot.id) }
        let locked = current?.locked ?? false
        let destinations = project.breaks.filter {
            !$0.locked && $0.id != current?.id && project.placementProblem(spot: spot, in: $0) == nil
        }
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(spot.title), \(spot.advertiser)")
                Text("\(spot.category), \(AudioToolText.format(spot.duration)), priority \(spot.priority), \(current?.title ?? "Unassigned")")
                    .font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            Menu("Move to Break") {
                ForEach(destinations) { destination in
                    Button(destination.title) {
                        _ = model.edit(project.id) { try $0.assign(spot.id, to: destination.id) }
                    }
                }
            }
            .fixedSize()
            .disabled(locked || destinations.isEmpty)
            Button("Edit…") {
                spotDraft = AdSpotDraft(projectID: project.id, spot: spot)
            }
            .disabled(locked)
            Button("Delete", role: .destructive) {
                _ = model.edit(project.id) { try $0.removeSpot(spot.id) }
            }
            .disabled(locked)
        }
    }
}

private struct AdBreakEditor: View {
    let draft: AdBreakDraft
    @ObservedObject var model: PodcastAdBreaksModel
    let close: () -> Void
    @State private var breakValue: PodcastAdBreak
    @State private var startText: String
    @State private var endText: String
    @State private var failureText: String?

    init(draft: AdBreakDraft, model: PodcastAdBreaksModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _breakValue = State(initialValue: draft.adBreak)
        _startText = State(initialValue: String(draft.adBreak.start))
        _endText = State(initialValue: String(draft.adBreak.end))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Ad Break").font(.title2).bold()
            TextField("Title", text: $breakValue.title)
            HStack {
                TextField("Start", text: $startText)
                Text("to")
                TextField("End", text: $endText)
            }
            if let failureText { Text(failureText).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    do {
                        var value = breakValue
                        value.start = try AudioToolText.parse(startText)
                        value.end = try AudioToolText.parse(endText)
                        let saved = value
                        if model.edit(draft.projectID, { try $0.save(saved) }) {
                            close()
                        } else {
                            failureText = model.errorText ?? "Could not save the ad break"
                        }
                    } catch {
                        failureText = error.localizedDescription
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 480)
    }
}

private struct AdSpotEditor: View {
    let draft: AdSpotDraft
    @ObservedObject var model: PodcastAdBreaksModel
    let close: () -> Void
    @State private var spotValue: PodcastAdSpot
    @State private var durationText: String
    @State private var failureText: String?

    init(draft: AdSpotDraft, model: PodcastAdBreaksModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _spotValue = State(initialValue: draft.spot)
        _durationText = State(initialValue: String(draft.spot.duration))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Advertisement").font(.title2).bold()
            TextField("Title", text: $spotValue.title)
            TextField("Advertiser", text: $spotValue.advertiser)
            TextField("Category", text: $spotValue.category)
            TextField("Duration", text: $durationText)
            Stepper("Priority: \(spotValue.priority) (5 is highest)", value: $spotValue.priority, in: 1...5)
            if let failureText { Text(failureText).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    do {
                        var value = spotValue
                        value.duration = try AudioToolText.parse(durationText)
                        let saved = value
                        if model.edit(draft.projectID, { try $0.saveSpot(saved) }) {
                            close()
                        } else {
                            failureText = model.errorText ?? "Could not save the advertisement"
                        }
                    } catch {
                        failureText = error.localizedDescription
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 480)
    }
}
