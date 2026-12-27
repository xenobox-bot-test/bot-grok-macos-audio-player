import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

private enum PodcastAtlasTab: String, CaseIterable, Identifiable {
    case places = "Places"
    case map = "World Chart"
    case transcripts = "Transcripts"

    var id: String { rawValue }
}

private func podcastAtlasColor(_ status: PodcastAtlasVisitStatus) -> Color {
    switch status {
    case .mentioned: return .blue
    case .wishlist: return .orange
    case .visited: return .green
    }
}

public struct PodcastPlaceAtlasView: View {
    @ObservedObject private var model: PlayerViewModel
    @ObservedObject private var atlas: PodcastPlaceAtlasModel
    private let onClose: () -> Void

    @State private var tab: PodcastAtlasTab = .places
    @State private var captureTrack: UUID?
    @State private var confirmsRecovery = false
    @State private var selectedChartPlace: UUID?
    @State private var chosenSuggestions: Set<UUID> = []
    @State private var importStatus: PodcastAtlasVisitStatus = .mentioned
    @State private var transcriptSearch = ""

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.atlas = model.podcastPlaceAtlas
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let error = atlas.errorText {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundColor(.red)
                    Spacer()
                    if atlas.loadFailed {
                        Button("Retry") { atlas.reload() }
                        Button("Recover") { confirmsRecovery = true }
                    } else {
                        Button("Dismiss") { atlas.dismissError() }
                    }
                }
            }
            Divider()
            if let draft = atlas.draft {
                ScrollView {
                    PodcastPlaceAtlasEditor(atlas: atlas, initial: draft)
                        .id(draft.id)
                        .padding(8)
                }
            } else {
                HStack(alignment: .top, spacing: 0) {
                    sidebar.frame(width: 235)
                    Divider()
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            Picker("View", selection: $tab) {
                                ForEach(PodcastAtlasTab.allCases) { item in
                                    Text(item.rawValue).tag(item)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            switch tab {
                            case .places: placesContent
                            case .map: chartContent
                            case .transcripts: transcriptContent
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                    }
                }
            }
            if let status = atlas.statusText {
                Text(status).font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(18)
        .frame(minWidth: 940, idealWidth: 1080, minHeight: 640, idealHeight: 740)
        .onAppear {
            atlas.open(player: model)
            if captureTrack == nil {
                captureTrack = model.currentTrack?.id ?? atlas.tracks.first?.id
            }
        }
        .interactiveDismissDisabled(atlas.draft != nil)
        .confirmationDialog("Recover the saved place atlas?", isPresented: $confirmsRecovery) {
            Button("Recover", role: .destructive) { _ = atlas.recover() }
        } message: {
            Text("Unreadable atlas data will be kept in a backup file.")
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Label("Podcast Place Atlas", systemImage: "globe.asia.australia").font(.title2.bold())
                Text("Collect places mentioned across episodes and keep track of where you want to go")
                    .font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            if model.currentTrack != nil {
                Button {
                    _ = model.togglePlayPause()
                } label: {
                    Label(model.isPlaying ? "Pause Audio" : "Play Audio", systemImage: model.isPlaying ? "pause.fill" : "play.fill")
                }
            }
            Button("Undo") { _ = atlas.undo() }
                .disabled(atlas.undoStack.isEmpty || !atlas.canEdit)
            Button("Done", action: onClose)
                .keyboardShortcut(.cancelAction)
                .disabled(atlas.draft != nil)
        }
    }

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Save a Place").font(.headline)
                Button {
                    _ = atlas.beginCurrent()
                } label: {
                    Label("Save at Current Moment", systemImage: "mappin.and.ellipse")
                }
                .disabled(model.currentTrack == nil || !atlas.canEdit)
                .accessibilityIdentifier("podcastAtlasSaveCurrent")

                Picker("Episode", selection: $captureTrack) {
                    Text("Choose an episode").tag(UUID?.none)
                    ForEach(atlas.tracks) { track in
                        Text(track.title).tag(Optional(track.id))
                    }
                }
                Button("Add Place from Episode") {
                    _ = atlas.beginNew(trackID: captureTrack)
                }
                .disabled(captureTrack == nil || !atlas.canEdit)

                Divider()
                Text("Filters").font(.headline)
                TextField("Search places and notes", text: $atlas.filter.search)
                    .accessibilityIdentifier("podcastAtlasSearch")

                Picker("Region", selection: $atlas.filter.region) {
                    Text("All regions").tag(String?.none)
                    ForEach(atlas.saved.regions, id: \.self) { region in
                        Text(region).tag(Optional(region))
                    }
                }
                Picker("Country", selection: $atlas.filter.country) {
                    Text("All countries").tag(String?.none)
                    ForEach(atlas.saved.countries, id: \.self) { country in
                        Text(country).tag(Optional(country))
                    }
                }
                Picker("Category", selection: $atlas.filter.category) {
                    Text("All categories").tag(PodcastAtlasCategory?.none)
                    ForEach(PodcastAtlasCategory.allCases) { category in
                        Text(category.title).tag(Optional(category))
                    }
                }
                Picker("Visit status", selection: $atlas.filter.status) {
                    Text("All statuses").tag(PodcastAtlasVisitStatus?.none)
                    ForEach(PodcastAtlasVisitStatus.allCases) { status in
                        Text(status.title).tag(Optional(status))
                    }
                }
                Picker("Mentioned in", selection: $atlas.filter.episodeID) {
                    Text("All episodes").tag(UUID?.none)
                    ForEach(atlas.saved.episodes) { episode in
                        Text(episode.title).tag(Optional(episode.id))
                    }
                }
                Button("Clear Filters") { atlas.filter = PodcastAtlasFilter() }
                    .disabled(atlas.filter == PodcastAtlasFilter())

                Divider()
                Text("Your Atlas").font(.headline)
                Text("\(atlas.saved.places.count) places in \(atlas.saved.countries.count) countries")
                ForEach(PodcastAtlasVisitStatus.allCases) { status in
                    Label {
                        Text("\(status.title): \(atlas.saved.places.filter { $0.status == status }.count)")
                    } icon: {
                        Image(systemName: status.systemImage).foregroundColor(podcastAtlasColor(status))
                    }
                }

                Divider()
                Menu("Export") {
                    Button("All Places as Markdown") { export("md", filteredOnly: false) }
                    Button("All Places as CSV") { export("csv", filteredOnly: false) }
                    Divider()
                    Button("Filtered Places as Markdown") { export("md", filteredOnly: true) }
                    Button("Filtered Places as CSV") { export("csv", filteredOnly: true) }
                }
                .disabled(atlas.saved.places.isEmpty || atlas.loadFailed)
            }
            .padding(.trailing, 14)
        }
    }

    @ViewBuilder
    private var placesContent: some View {
        let groups = atlas.saved.groups(atlas.filter)
        if atlas.saved.places.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("No places saved yet").font(.title3.bold())
                Text("Save a place while listening, or find places mentioned in your episode transcripts.")
                    .foregroundColor(.secondary)
                Button("Find Places in Transcripts") {
                    tab = .transcripts
                    scan(nil)
                }
                .disabled(!atlas.canEdit)
            }
        } else if groups.isEmpty {
            Text("No places match these filters").foregroundColor(.secondary)
        } else {
            HStack {
                Text("\(atlas.visiblePlaces.count) places").font(.headline)
                Spacer()
                Button {
                    _ = atlas.playNextMention()
                } label: {
                    Label("Play Next Place Mention", systemImage: "play.circle")
                }
            }
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 10) {
                    Text(group.title).font(.title3.bold())
                    ForEach(group.places) { place in
                        PodcastPlaceAtlasCard(atlas: atlas, place: place)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var chartContent: some View {
        let mapped = atlas.visiblePlaces.filter { $0.coordinate != nil }
        let unmapped = atlas.visiblePlaces.filter { $0.coordinate == nil }
        Text("Places by latitude and longitude").font(.title3.bold())
        Text("Select a point to see the place and listen to the episode where it was mentioned.")
            .font(.caption).foregroundColor(.secondary)
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.accentColor.opacity(0.07))
                Path { path in
                    for step in 1..<12 {
                        let x = geometry.size.width * CGFloat(step) / 12
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x, y: geometry.size.height))
                    }
                    for step in 1..<6 {
                        let y = geometry.size.height * CGFloat(step) / 6
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: geometry.size.width, y: y))
                    }
                }
                .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
                ForEach(mapped) { place in
                    if let coordinate = place.coordinate {
                        Button {
                            selectedChartPlace = place.id
                        } label: {
                            VStack(spacing: 1) {
                                Image(systemName: place.status == .visited ? "checkmark.circle.fill" : "mappin.circle.fill")
                                    .font(.system(size: selectedChartPlace == place.id ? 22 : 16))
                                    .foregroundColor(podcastAtlasColor(place.status))
                                if mapped.count <= 20 || selectedChartPlace == place.id {
                                    Text(place.name).font(.system(size: 9)).lineLimit(1)
                                        .padding(.horizontal, 2)
                                        .background(Color(nsColor: .windowBackgroundColor).opacity(0.8))
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .help("\(place.name), \(coordinate.text)")
                        .accessibilityLabel(place.name)
                        .position(
                            x: 12 + (geometry.size.width - 24) * CGFloat((coordinate.longitude + 180) / 360),
                            y: 12 + (geometry.size.height - 24) * CGFloat((90 - coordinate.latitude) / 180)
                        )
                    }
                }
            }
        }
        .frame(height: 380)
        HStack(spacing: 16) {
            ForEach(PodcastAtlasVisitStatus.allCases) { status in
                Label {
                    Text(status.title)
                } icon: {
                    Circle().fill(podcastAtlasColor(status)).frame(width: 8, height: 8)
                }
            }
        }
        .font(.caption)
        if let selected = mapped.first(where: { $0.id == selectedChartPlace }) {
            PodcastPlaceAtlasCard(atlas: atlas, place: selected)
        }
        if !unmapped.isEmpty {
            Divider()
            Text("Places without coordinates").font(.headline)
            ForEach(unmapped) { place in
                HStack {
                    Label(place.name, systemImage: place.category.systemImage)
                    Spacer()
                    Button("Add Coordinates") { _ = atlas.edit(place.id) }
                        .disabled(!atlas.canEdit)
                }
            }
        }
    }

    private func scan(_ trackID: UUID?) {
        _ = atlas.scanTranscripts(trackID: trackID)
        chosenSuggestions = Set(atlas.suggestions.map { $0.id })
    }

    @ViewBuilder
    private var transcriptContent: some View {
        Text("Find places in transcripts").font(.title3.bold())
        Text("Recognizes major cities and landmarks, places you have already saved, and phrases such as “visited Silver Lake Museum”. Review suggestions before adding them.")
            .font(.caption).foregroundColor(.secondary)
        HStack {
            Button("Scan Selected Episode") { scan(captureTrack) }
                .disabled(captureTrack == nil || !atlas.canEdit)
            Button("Scan All Episodes") { scan(nil) }
                .disabled(atlas.tracks.isEmpty || !atlas.canEdit)
        }
        if !atlas.suggestions.isEmpty {
            HStack {
                Picker("Save new places as", selection: $importStatus) {
                    ForEach(PodcastAtlasVisitStatus.allCases) { status in
                        Text(status.title).tag(status)
                    }
                }
                .frame(maxWidth: 300)
                Spacer()
                Button("Select All") { chosenSuggestions = Set(atlas.suggestions.map { $0.id }) }
                Button("Select None") { chosenSuggestions = [] }
                Button("Add Selected") {
                    let valid = chosenSuggestions.intersection(Set(atlas.suggestions.map { $0.id }))
                    if atlas.importSuggestions(valid, status: importStatus) {
                        chosenSuggestions = []
                    }
                }
                .disabled(!atlas.canEdit || chosenSuggestions.intersection(Set(atlas.suggestions.map { $0.id })).isEmpty)
            }
            ForEach(atlas.suggestions) { suggestion in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Toggle(isOn: Binding(
                            get: { chosenSuggestions.contains(suggestion.id) },
                            set: { selected in
                                if selected { chosenSuggestions.insert(suggestion.id) }
                                else { chosenSuggestions.remove(suggestion.id) }
                            }
                        )) {
                            Label(suggestion.place.name, systemImage: suggestion.place.category.systemImage)
                                .fontWeight(.medium)
                        }
                        if suggestion.targetID != nil {
                            Text("Adds to saved place").font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Button("Review") { _ = atlas.reviewSuggestion(suggestion.id) }
                        Button("Dismiss") {
                            atlas.dismissSuggestion(suggestion.id)
                            chosenSuggestions.remove(suggestion.id)
                        }
                    }
                    if !suggestion.place.location.isEmpty {
                        Text(suggestion.place.location).font(.caption).foregroundColor(.secondary)
                    }
                    if let mention = suggestion.place.mentions.first {
                        Text(mention.excerpt)
                        Button {
                            _ = atlas.play(mention)
                        } label: {
                            Label("\(mention.source.episodeTitle) at \(PodcastGlossaryText.timestamp(mention.source.timestamp))", systemImage: "play.fill")
                        }
                        .buttonStyle(.link)
                        .disabled(!atlas.isAvailable(mention.source))
                    }
                }
                .padding(10)
                .background(Color.secondary.opacity(0.07))
                .cornerRadius(8)
            }
        }

        Divider()
        Text("Browse the selected episode's transcript").font(.headline)
        TextField("Search transcript", text: $transcriptSearch)
        if let captureTrack {
            let cues = atlas.transcriptCues(for: captureTrack).filter {
                let query = PodcastGlossaryText.clean(transcriptSearch)
                return query.isEmpty || $0.text.localizedCaseInsensitiveContains(query)
            }
            if cues.isEmpty {
                Text("No transcript lines available").foregroundColor(.secondary)
            } else {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(cues) { cue in
                        HStack(alignment: .top) {
                            Text(PodcastGlossaryText.timestamp(cue.startTime))
                                .font(.caption.monospacedDigit()).foregroundColor(.secondary)
                                .frame(width: 58, alignment: .leading)
                            Text(cue.text).frame(maxWidth: .infinity, alignment: .leading)
                            Button("Save Place") {
                                _ = atlas.beginNew(trackID: captureTrack, timestamp: cue.startTime, excerpt: cue.text)
                            }
                            .disabled(!atlas.canEdit)
                        }
                    }
                }
            }
        } else {
            Text("Choose an episode to browse its transcript").foregroundColor(.secondary)
        }
    }

    private func export(_ ext: String, filteredOnly: Bool) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: ext) ?? .plainText]
        panel.nameFieldStringValue = "Podcast Place Atlas.\(ext)"
        if panel.runModal() == .OK, let url = panel.url {
            _ = atlas.export(to: url, filteredOnly: filteredOnly)
        }
    }
}
