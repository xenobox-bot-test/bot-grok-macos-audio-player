import SwiftUI
import AudioPlayerCore


private struct PodcastPlaceAtlasCard: View {
    @ObservedObject var atlas: PodcastPlaceAtlasModel
    let place: PodcastAtlasPlace
    @State private var note = ""
    @State private var confirmsDelete = false
    @State private var mergeTarget: PodcastAtlasPlace?

    private var mentions: [PodcastAtlasMention] {
        guard let episode = atlas.filter.episodeID else { return place.mentions }
        return place.mentions.filter { $0.source.trackID == episode } +
            place.mentions.filter { $0.source.trackID != episode }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top) {
                Image(systemName: place.category.systemImage)
                    .font(.title3).foregroundColor(podcastAtlasCardColor(place.status))
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 3) {
                    Text(place.name).font(.headline)
                    Text([place.category.title, place.location].filter { !$0.isEmpty }.joined(separator: ", "))
                        .font(.caption).foregroundColor(.secondary)
                    if !place.aliases.isEmpty {
                        Text("Also called " + place.aliases.joined(separator: ", "))
                            .font(.caption).foregroundColor(.secondary)
                    }
                    if let coordinate = place.coordinate {
                        Text(coordinate.text).font(.caption.monospacedDigit()).foregroundColor(.secondary)
                    }
                }
                Spacer()
                Label(place.status.title, systemImage: place.status.systemImage)
                    .foregroundColor(podcastAtlasCardColor(place.status))
            }
            if let visited = place.visitedAt {
                Text("Visited on \(PodcastAtlasState.dateText(visited))")
                    .font(.caption).foregroundColor(.secondary)
            }
            if !place.notes.isEmpty {
                Text(place.notes).textSelection(.enabled)
            }
            ForEach(mentions) { mention in
                HStack(alignment: .top) {
                    Button {
                        _ = atlas.play(mention)
                    } label: {
                        Label("\(mention.source.episodeTitle) at \(PodcastGlossaryText.timestamp(mention.source.timestamp))", systemImage: "play.circle")
                    }
                    .buttonStyle(.link)
                    .disabled(!atlas.isAvailable(mention.source))
                    if !mention.excerpt.isEmpty {
                        Text(mention.excerpt).font(.caption).foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Spacer()
                    }
                    if place.mentions.count > 1 {
                        Button {
                            _ = atlas.removeMention(mention.id, from: place.id)
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.plain)
                        .help("Remove this episode mention")
                        .accessibilityLabel("Remove this episode mention")
                        .disabled(!atlas.canEdit)
                    }
                }
            }
            let nearby = atlas.saved.nearby(place.id)
            if !nearby.isEmpty, let coordinate = place.coordinate {
                Text("Nearby: " + nearby.prefix(4).map { other in
                    let distance = other.coordinate.map { coordinate.distance(to: $0) } ?? 0
                    return "\(other.name) (\(String(format: "%.1f", distance)) km)"
                }.joined(separator: ", "))
                .font(.caption).foregroundColor(.secondary)
            }
            HStack {
                TextField("Add a visit note", text: $note)
                Menu("Update Status") {
                    ForEach(PodcastAtlasVisitStatus.allCases) { status in
                        Button(status.title) {
                            if atlas.setStatus(status, for: place.id, note: note) {
                                note = ""
                            }
                        }
                    }
                }
                .frame(width: 130)
            }
            .disabled(!atlas.canEdit)
            HStack {
                Button("Edit") { _ = atlas.edit(place.id) }
                Button("Add Current Moment") { _ = atlas.addCurrentMention(to: place.id) }
                    .disabled(atlas.currentTrack == nil)
                Menu("Merge Into") {
                    ForEach(atlas.saved.sorted.filter { $0.id != place.id }) { other in
                        Button(other.location.isEmpty ? other.name : "\(other.name) (\(other.location))") {
                            mergeTarget = other
                        }
                    }
                }
                .frame(width: 120)
                .disabled(atlas.saved.places.count < 2)
                Spacer()
                Button("Delete", role: .destructive) { confirmsDelete = true }
            }
            .disabled(!atlas.canEdit)
        }
        .padding(12)
        .background(Color.secondary.opacity(0.07))
        .cornerRadius(8)
        .confirmationDialog("Delete this place and its episode mentions?", isPresented: $confirmsDelete) {
            Button("Delete Place", role: .destructive) { _ = atlas.delete(place.id) }
        }
        .confirmationDialog(
            "Merge these places?",
            isPresented: Binding(get: { mergeTarget != nil }, set: { if !$0 { mergeTarget = nil } }),
            presenting: mergeTarget
        ) { target in
            Button("Merge into \(target.name)") { _ = atlas.merge(place.id, into: target.id) }
        } message: { target in
            Text("All episode mentions and notes from \(place.name) will be added to \(target.name).")
        }
    }
}

private struct PodcastPlaceAtlasEditor: View {
    @ObservedObject var atlas: PodcastPlaceAtlasModel
    @State private var place: PodcastAtlasPlace
    @State private var aliases: String
    @State private var latitude: String
    @State private var longitude: String
    @State private var trackID: UUID?
    @State private var timeText: String
    @State private var excerpt: String
    @State private var originalSource: PodcastGlossarySource?
    @State private var combineExisting = false

    init(atlas: PodcastPlaceAtlasModel, initial: PodcastAtlasPlace) {
        self.atlas = atlas
        let mention = initial.mentions.first { $0.id == atlas.draftMentionID } ?? initial.mentions.first
        _place = State(initialValue: initial)
        _aliases = State(initialValue: initial.aliases.joined(separator: ", "))
        _latitude = State(initialValue: initial.coordinate.map { String($0.latitude) } ?? "")
        _longitude = State(initialValue: initial.coordinate.map { String($0.longitude) } ?? "")
        _trackID = State(initialValue: mention?.source.trackID)
        _timeText = State(initialValue: mention.map { String($0.source.timestamp) } ?? "0")
        _excerpt = State(initialValue: mention?.excerpt ?? "")
        _originalSource = State(initialValue: mention?.source)
    }

    private var isNew: Bool {
        !atlas.saved.places.contains { $0.id == place.id }
    }

    private var existingMatch: PodcastAtlasPlace? {
        guard isNew, let index = atlas.saved.matchingIndex(for: place) else { return nil }
        return atlas.saved.places[index]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(isNew ? "Save a Place" : "Edit Place").font(.title3.bold())
            TextField("Place name", text: $place.name)
                .accessibilityIdentifier("podcastAtlasPlaceName")
            TextField("Other names, separated by commas", text: $aliases)
            HStack {
                TextField("Region", text: $place.region)
                TextField("Country", text: $place.country)
            }
            HStack {
                Picker("Category", selection: $place.category) {
                    ForEach(PodcastAtlasCategory.allCases) { category in
                        Text(category.title).tag(category)
                    }
                }
                Picker("Visit status", selection: $place.status) {
                    ForEach(PodcastAtlasVisitStatus.allCases) { status in
                        Text(status.title).tag(status)
                    }
                }
            }
            HStack {
                TextField("Latitude (optional)", text: $latitude)
                TextField("Longitude (optional)", text: $longitude)
                Button("Fill Known Location") {
                    let detected = PodcastAtlasExtractor.knownLocation(named: place.name)
                    if let detected {
                        if PodcastGlossaryText.clean(place.region).isEmpty { place.region = detected.region }
                        if PodcastGlossaryText.clean(place.country).isEmpty { place.country = detected.country }
                        if let coordinate = detected.coordinate {
                            latitude = String(coordinate.latitude)
                            longitude = String(coordinate.longitude)
                        }
                    }
                }
                .disabled(PodcastAtlasExtractor.knownLocation(named: place.name) == nil)
            }
            Divider()
            Text("Episode mention").font(.headline)
            HStack {
                Picker("Episode", selection: $trackID) {
                    if let originalSource, !atlas.tracks.contains(where: { $0.id == originalSource.trackID }) {
                        Text(originalSource.episodeTitle + " (unavailable)").tag(Optional(originalSource.trackID))
                    }
                    ForEach(atlas.tracks) { track in
                        Text(track.title).tag(Optional(track.id))
                    }
                }
                TextField("Time in seconds", text: $timeText)
                    .frame(width: 130)
                    .help("Enter seconds or a time such as 1:30")
                Button("Use Current Moment") {
                    if let source = atlas.currentSource() {
                        trackID = source.trackID
                        timeText = String(source.timestamp)
                    }
                }
                .disabled(atlas.currentTrack == nil)
            }
            Text("Transcript excerpt").font(.caption).foregroundColor(.secondary)
            TextEditor(text: $excerpt)
                .frame(height: 65)
                .border(Color.secondary.opacity(0.25))
            Text("Personal notes").font(.caption).foregroundColor(.secondary)
            TextEditor(text: $place.notes)
                .frame(height: 100)
                .border(Color.secondary.opacity(0.25))
            if let existingMatch {
                Toggle("Add this mention to the saved place \(existingMatch.name)", isOn: $combineExisting)
            }
            HStack {
                Spacer()
                Button("Cancel") { atlas.cancelDraft() }
                Button("Save Place") {
                    let input = PodcastAtlasDraftInput(
                        place: place,
                        aliases: aliases,
                        latitude: latitude,
                        longitude: longitude,
                        trackID: trackID,
                        timeText: timeText,
                        excerpt: excerpt
                    )
                    _ = atlas.saveDraft(input, combineExisting: combineExisting && existingMatch != nil)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(PodcastGlossaryText.clean(place.name).isEmpty || atlas.loadFailed)
            }
        }
        .textFieldStyle(.roundedBorder)
    }
}

private func podcastAtlasCardColor(_ status: PodcastAtlasVisitStatus) -> Color {
    switch status {
    case .mentioned: return .blue
    case .wishlist: return .orange
    case .visited: return .green
    }
}
