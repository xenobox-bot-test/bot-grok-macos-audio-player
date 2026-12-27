import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

public struct PodcastTravelPlannerView: View {
    private enum TravelSection: String, CaseIterable, Identifiable {
        case places = "Places"
        case trips = "Trips"
        var id: String { rawValue }
    }

    private struct VisitTarget: Identifiable {
        let id = UUID()
        let placeID: UUID
        let stopID: UUID?
    }

    @ObservedObject private var model: PlayerViewModel
    @ObservedObject private var travel: PodcastTravelPlannerModel
    @Environment(\.openURL) private var openURL
    private let onClose: () -> Void
    @State private var section: TravelSection = .places
    @State private var referenceTrack: UUID?
    @State private var referenceTime = "0:00"
    @State private var mergeTarget: UUID?
    @State private var tripPlace: UUID?
    @State private var travelMinutes = 15
    @State private var shiftDays = 1
    @State private var visitTarget: VisitTarget?
    @State private var rating = 5
    @State private var review = ""
    @State private var exportFormat: PodcastTravelPlannerExportFormat = .markdown
    @State private var confirmsDelete = false
    @State private var confirmsDeleteTrip = false
    @State private var confirmsRecovery = false
    @State private var pendingRestore: URL?
    @State private var confirmsRestore = false

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.travel = model.podcastTravelPlanner
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Podcast Travel Planner").font(.title2.bold())
                Spacer()
                Button("Undo") { _ = travel.undo() }
                    .disabled(travel.undoStack.isEmpty || travel.loadFailed || travel.isEditing)
                Button("Done", action: onClose)
                    .keyboardShortcut(.cancelAction)
                    .disabled(travel.isEditing)
            }
            if let error = travel.errorText {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundColor(.red)
                    Spacer()
                    if travel.loadFailed {
                        Button("Retry") { travel.reload() }
                        Button("Recover") { confirmsRecovery = true }
                    } else {
                        Button("Dismiss") { travel.dismissError() }
                    }
                }
            }
            HStack {
                Picker("Section", selection: $section) {
                    ForEach(TravelSection.allCases) { value in Text(value.rawValue).tag(value) }
                }
                .pickerStyle(.segmented)
                .frame(width: 260)
                Spacer()
                Button("Save Place from Current Moment") {
                    if travel.beginNew(trackID: model.currentTrack?.id, timeText: nil) {
                        section = .places
                    }
                }
                .disabled(model.currentTrack == nil)
                Button("New Trip") {
                    travel.beginTrip()
                    section = .trips
                }
            }
            .disabled(travel.isEditing || travel.loadFailed)
            Divider()
            if travel.draft != nil || travel.tripDraft != nil || travel.stopDraft != nil {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if let draft = travel.draft {
                            placeEditor(draft)
                        } else if let trip = travel.tripDraft {
                            tripEditor(trip)
                        } else if let stop = travel.stopDraft {
                            stopEditor(stop)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                }
            } else if section == .places {
                places
            } else {
                trips
            }
            Divider()
            HStack {
                Text("\(travel.saved.items.count) places, \(travel.saved.trips.count) trips")
                    .foregroundColor(.secondary)
                if let status = travel.statusText {
                    Text(status).foregroundColor(.secondary).lineLimit(2)
                }
                Spacer()
                Button("Restore Backup…") { chooseRestore() }
                Picker("Export", selection: $exportFormat) {
                    ForEach(PodcastTravelPlannerExportFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
                .frame(width: 230)
                Button("Export…") { exportData() }
            }
            .disabled(travel.isEditing || travel.loadFailed)
        }
        .padding(16)
        .frame(minWidth: 820, idealWidth: 980, minHeight: 580, idealHeight: 700)
        .onAppear {
            travel.open(player: model)
            if referenceTrack == nil {
                referenceTrack = model.currentTrack?.id ?? model.portableToolTracks.first?.id
            }
        }
        .interactiveDismissDisabled(travel.isEditing)
        .confirmationDialog("Delete this place and its itinerary stops?", isPresented: $confirmsDelete) {
            Button("Delete Place", role: .destructive) {
                if let id = travel.selectedID {
                    _ = travel.change("Deleted place") { try $0.remove(id) }
                }
            }
        }
        .confirmationDialog("Delete this trip and its itinerary?", isPresented: $confirmsDeleteTrip) {
            Button("Delete Trip", role: .destructive) {
                if let id = travel.selectedTripID {
                    _ = travel.change("Deleted trip") { try $0.removeTrip(id) }
                }
            }
        }
        .confirmationDialog("Recover the saved travel planner?", isPresented: $confirmsRecovery) {
            Button("Preserve Unreadable Data and Recover", role: .destructive) { _ = travel.recover() }
        } message: {
            Text("Unreadable data will be copied to a backup before starting an empty travel planner")
        }
        .confirmationDialog("Replace the travel planner with this backup?", isPresented: $confirmsRestore) {
            Button("Replace Travel Planner", role: .destructive) {
                if let url = pendingRestore { _ = travel.restoreBackup(from: url) }
                pendingRestore = nil
            }
            Button("Cancel", role: .cancel) { pendingRestore = nil }
        }
        .sheet(item: $visitTarget) { target in
            VStack(alignment: .leading, spacing: 12) {
                Text("Record Visit").font(.headline)
                Text(travel.saved.items.first(where: { $0.id == target.placeID })?.title ?? "Unavailable place")
                Picker("Rating", selection: $rating) {
                    ForEach(1...5, id: \.self) { value in Text(String(value)).tag(value) }
                }
                TextEditor(text: $review).frame(height: 100).border(Color.secondary.opacity(0.3))
                if let error = travel.errorText { Text(error).foregroundColor(.red) }
                HStack {
                    Spacer()
                    Button("Cancel") { visitTarget = nil }
                    Button("Save Visit") {
                        let date = travel.now
                        let currentRating = rating
                        let text = review
                        if travel.change("Recorded visit", { state in
                            try state.recordVisit(target.placeID, rating: currentRating, review: text, stopID: target.stopID, now: date)
                        }) {
                            visitTarget = nil
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
            .frame(width: 420)
        }
    }

    private var places: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Search places, cities, notes or episodes", text: $travel.filter.query)
                    .textFieldStyle(.roundedBorder)
                Picker("City", selection: $travel.filter.city) {
                    Text("All Cities").tag(String?.none)
                    ForEach(travel.saved.cities, id: \.self) { city in Text(city).tag(Optional(city)) }
                }
                .frame(width: 180)
                Picker("Category", selection: $travel.filter.category) {
                    Text("All Categories").tag(PodcastPlaceCategory?.none)
                    ForEach(PodcastPlaceCategory.allCases) { category in
                        Text(category.title).tag(Optional(category))
                    }
                }
                .frame(width: 210)
            }
            HStack {
                Toggle("Not Visited", isOn: $travel.filter.unvisitedOnly)
                Toggle("Current Episode", isOn: Binding(
                    get: { travel.filter.currentEpisode != nil },
                    set: { travel.filter.currentEpisode = $0 ? model.currentTrack?.id : nil }
                ))
                .disabled(model.currentTrack == nil && travel.filter.currentEpisode == nil)
                Spacer()
                Button("Clear Filters") { travel.filter = PodcastTravelFilter() }
            }
            .toggleStyle(.checkbox)
            HStack {
                referencePicker
                TextField("Time", text: $referenceTime).textFieldStyle(.roundedBorder).frame(width: 90)
                Button("New Place") {
                    _ = travel.beginNew(trackID: referenceTrack, timeText: referenceTime)
                }
                .disabled(referenceTrack == nil || travel.loadFailed)
            }
            HSplitView {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        if travel.visible.isEmpty {
                            Text(travel.saved.items.isEmpty ? "Save places you hear about in podcasts" : "No places match these filters")
                                .foregroundColor(.secondary).padding(8)
                        }
                        ForEach(travel.visible) { place in
                            Button {
                                travel.select(place.id)
                                mergeTarget = nil
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(place.title).font(.headline)
                                    Text(place.city + ", " + place.category.title)
                                        .font(.caption).foregroundColor(.secondary)
                                    if !place.visits.isEmpty {
                                        Label("Visited \(place.visits.count) times", systemImage: "checkmark.circle")
                                            .font(.caption).foregroundColor(.secondary)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                                .background(travel.selectedID == place.id ? Color.accentColor.opacity(0.15) : Color.clear)
                                .cornerRadius(6)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(minWidth: 230, idealWidth: 270)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if let place = travel.selected {
                            placeDetail(place)
                        } else {
                            Text("Choose an episode and save a place").foregroundColor(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                }
                .frame(minWidth: 420)
            }
        }
    }

    private func field<Value>(_ path: WritableKeyPath<PodcastTravelPlace, Value>, _ fallback: Value) -> Binding<Value> {
        Binding(get: { travel.draft?[keyPath: path] ?? fallback }, set: { travel.draft?[keyPath: path] = $0 })
    }

    private func tripField<Value>(_ path: WritableKeyPath<PodcastTravelTrip, Value>, _ fallback: Value) -> Binding<Value> {
        Binding(get: { travel.tripDraft?[keyPath: path] ?? fallback }, set: { travel.tripDraft?[keyPath: path] = $0 })
    }

    private func stopField<Value>(_ path: WritableKeyPath<PodcastTravelStop, Value>, _ fallback: Value) -> Binding<Value> {
        Binding(get: { travel.stopDraft?[keyPath: path] ?? fallback }, set: { travel.stopDraft?[keyPath: path] = $0 })
    }

    private func placeEditor(_ draft: PodcastTravelPlace) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Place name", text: field(\.title, ""))
            HStack {
                TextField("City", text: field(\.city, ""))
                TextField("Country", text: field(\.country, ""))
            }
            TextField("Address", text: field(\.address, ""))
            Picker("Category", selection: field(\.category, PodcastPlaceCategory.landmark)) {
                ForEach(PodcastPlaceCategory.allCases) { category in Text(category.title).tag(category) }
            }
            TextField("Website", text: field(\.website, ""))
            HStack {
                TextField("Estimated cost", text: $travel.costText)
                TextField("Currency", text: field(\.currency, "USD")).frame(width: 100)
                Stepper("Duration: \(draft.suggestedMinutes) min", value: field(\.suggestedMinutes, 60), in: 5...1_440, step: 5)
            }
            Text("Notes").font(.headline)
            TextEditor(text: field(\.notes, "")).frame(minHeight: 100).border(Color.secondary.opacity(0.3))
            references(draft.sources, editing: true)
            HStack {
                referencePicker
                TextField("Time", text: $referenceTime).frame(width: 90)
                Button("Add Reference") {
                    _ = travel.addReference(trackID: referenceTrack, timeText: referenceTime)
                }
                Button("Add Current Moment") {
                    _ = travel.addReference(trackID: model.currentTrack?.id, timeText: nil)
                }
                .disabled(model.currentTrack == nil)
            }
            editorButtons { _ = travel.saveDraft() }
        }
        .textFieldStyle(.roundedBorder)
    }

    private func placeDetail(_ place: PodcastTravelPlace) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(place.title).font(.title.bold()).textSelection(.enabled)
            Text(place.category.title + ", " + place.location).foregroundColor(.secondary)
            Text("Suggested visit: \(place.suggestedMinutes) min, estimated cost: " + PodcastTravelText.money(place.estimatedCost, currency: place.currency))
            if !place.notes.isEmpty { Text(place.notes).textSelection(.enabled) }
            HStack {
                Button("Edit") { travel.beginEditing(place.id) }
                if let url = place.mapURL {
                    Button("Open in Maps") { openURL(url) }
                }
                if let url = place.websiteURL {
                    Link("Website", destination: url)
                }
                Button("Delete", role: .destructive) { confirmsDelete = true }
            }
            Divider()
            HStack {
                tripPicker
                Button("Add to Trip") {
                    _ = travel.beginStop(placeID: place.id, tripID: travel.selectedTripID)
                }
                .disabled(travel.selectedTrip == nil)
            }
            Divider()
            HStack {
                Text("Visits").font(.headline)
                if let average = place.averageRating {
                    Text(String(format: "%.1f/5", average)).foregroundColor(.secondary)
                }
                Spacer()
                Button("Record Visit") { beginVisit(place.id, stopID: nil) }
            }
            ForEach(place.visits.reversed()) { visit in
                HStack(alignment: .top) {
                    VStack(alignment: .leading) {
                        Text(visit.date.formatted(date: .abbreviated, time: .omitted) + ", \(visit.rating)/5")
                        if !visit.review.isEmpty { Text(visit.review).foregroundColor(.secondary) }
                    }
                    Spacer()
                    Button("Remove") {
                        _ = travel.change("Removed visit") { try $0.removeVisit(visit.id, from: place.id) }
                    }
                }
            }
            Divider()
            references(place.sources, editing: false)
            if travel.saved.items.count > 1 {
                Divider()
                HStack {
                    Picker("Merge this place into", selection: $mergeTarget) {
                        Text("Choose a place").tag(UUID?.none)
                        ForEach(travel.saved.items.filter { $0.id != place.id }) { other in
                            Text(other.title + ", " + other.city).tag(Optional(other.id))
                        }
                    }
                    Button("Merge") {
                        if let target = mergeTarget, travel.merge(place.id, into: target) {
                            mergeTarget = nil
                        }
                    }
                    .disabled(mergeTarget == nil)
                }
            }
        }
        .disabled(travel.loadFailed)
    }

    private var tripPicker: some View {
        Picker("Trip", selection: $travel.selectedTripID) {
            Text("Choose a trip").tag(UUID?.none)
            ForEach(travel.saved.trips) { trip in
                Text(trip.title).tag(Optional(trip.id))
            }
        }
    }

    private var trips: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let trip = travel.selectedTrip {
                    tripPicker
                    Text(trip.title).font(.title.bold())
                    Text(trip.start.formatted(date: .abbreviated, time: .shortened) + " to " + trip.end.formatted(date: .abbreviated, time: .shortened))
                        .foregroundColor(.secondary)
                    if !trip.notes.isEmpty { Text(trip.notes).textSelection(.enabled) }
                    if let summary = try? travel.saved.summary(trip.id) {
                        HStack(spacing: 20) {
                            Text("\(summary.completedCount) of \(summary.stopCount) stops completed")
                            Text("\(summary.totalMinutes) minutes planned")
                            Text("Cost: " + PodcastTravelText.money(summary.totalCost, currency: trip.currency))
                        }
                        Text((summary.remainingBudget < 0 ? "Over budget by " : "Remaining budget: ") +
                             PodcastTravelText.money(abs(summary.remainingBudget), currency: trip.currency))
                            .foregroundColor(summary.remainingBudget < 0 ? .red : .secondary)
                    }
                    HStack {
                        Button("Edit Trip") { travel.beginTrip(trip.id) }
                        Button("Delete Trip", role: .destructive) { confirmsDeleteTrip = true }
                        Spacer()
                        Stepper("Move by \(shiftDays) days", value: $shiftDays, in: -365...365)
                            .frame(width: 230)
                        Button("Move Trip") {
                            let days = shiftDays
                            _ = travel.change("Moved trip") { try $0.shiftTrip(trip.id, days: days) }
                        }
                        .disabled(shiftDays == 0)
                    }
                    Divider()
                    HStack {
                        Picker("Place", selection: $tripPlace) {
                            Text("Choose a place").tag(UUID?.none)
                            ForEach(travel.saved.items) { place in
                                Text(place.title + ", " + place.city).tag(Optional(place.id))
                            }
                        }
                        Button("Add Stop") {
                            if let placeID = tripPlace {
                                _ = travel.beginStop(placeID: placeID, tripID: trip.id)
                            }
                        }
                        .disabled(tripPlace == nil)
                    }
                    let entries = travel.saved.itinerary(trip.id)
                    if entries.isEmpty {
                        Text("Add saved places to build this itinerary").foregroundColor(.secondary)
                    }
                    ForEach(entries) { stop in
                        stopRow(stop, trip: trip)
                    }
                } else {
                    Text("Create a trip to organize places into an itinerary").foregroundColor(.secondary)
                    Button("Create Trip") { travel.beginTrip() }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
        }
        .disabled(travel.loadFailed)
    }

    private func stopRow(_ stop: PodcastTravelStop, trip: PodcastTravelTrip) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: stop.completed ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(stop.completed ? .green : .secondary)
                Text(travel.saved.items.first(where: { $0.id == stop.placeID })?.title ?? "Unavailable place")
                    .font(.headline)
                Spacer()
                Text(PodcastTravelText.money(stop.cost, currency: trip.currency))
            }
            Text(stop.start.formatted(date: .abbreviated, time: .shortened) + " to " + stop.end.formatted(date: .omitted, time: .shortened))
                .foregroundColor(.secondary)
            if !stop.reservation.isEmpty {
                Text("Reservation: " + stop.reservation).textSelection(.enabled)
            }
            HStack {
                Button("Edit") { travel.editStop(stop.id) }
                Button("Show Place") {
                    travel.select(stop.placeID)
                    section = .places
                }
                if !stop.completed {
                    Button("Record Visit") { beginVisit(stop.placeID, stopID: stop.id) }
                }
                Spacer()
                Button("Remove", role: .destructive) {
                    _ = travel.change("Removed itinerary stop") { try $0.removeStop(stop.id) }
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(8)
    }

    private func tripEditor(_ trip: PodcastTravelTrip) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Trip title", text: tripField(\.title, ""))
            DatePicker("Starts", selection: tripField(\.start, trip.start), displayedComponents: [.date, .hourAndMinute])
            DatePicker("Ends", selection: tripField(\.end, trip.end), displayedComponents: [.date, .hourAndMinute])
            HStack {
                TextField("Budget", text: $travel.budgetText)
                TextField("Currency", text: tripField(\.currency, "USD")).frame(width: 100)
            }
            Text("Notes").font(.headline)
            TextEditor(text: tripField(\.notes, "")).frame(minHeight: 100).border(Color.secondary.opacity(0.3))
            editorButtons { _ = travel.saveTripDraft() }
        }
        .textFieldStyle(.roundedBorder)
    }

    private func stopEditor(_ stop: PodcastTravelStop) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(travel.saved.items.first(where: { $0.id == stop.placeID })?.title ?? "Unavailable place")
                .font(.title2.bold())
            Text(travel.saved.trips.first(where: { $0.id == stop.tripID })?.title ?? "Unavailable trip")
                .foregroundColor(.secondary)
            DatePicker("Starts", selection: stopField(\.start, stop.start), displayedComponents: [.date, .hourAndMinute])
            Stepper("Duration: \(stop.minutes) min", value: stopField(\.minutes, 60), in: 5...1_440, step: 5)
            HStack {
                Stepper("Travel time between stops: \(travelMinutes) min", value: $travelMinutes, in: 0...240, step: 5)
                Button("Find Free Time") { _ = travel.findFreeTime(travelMinutes: travelMinutes) }
            }
            TextField("Cost in " + (travel.saved.trips.first(where: { $0.id == stop.tripID })?.currency ?? ""), text: $travel.stopCostText)
            TextField("Reservation details", text: stopField(\.reservation, ""))
            editorButtons { _ = travel.saveStopDraft() }
        }
        .textFieldStyle(.roundedBorder)
    }

    private func editorButtons(_ save: @escaping () -> Void) -> some View {
        HStack {
            Spacer()
            Button("Cancel") { travel.cancelDraft() }
            Button("Save", action: save)
                .keyboardShortcut(.defaultAction)
                .disabled(travel.loadFailed)
        }
    }

    private func beginVisit(_ placeID: UUID, stopID: UUID?) {
        rating = 5
        review = ""
        travel.dismissError()
        visitTarget = VisitTarget(placeID: placeID, stopID: stopID)
    }

    private var referencePicker: some View {
        Picker("Episode", selection: $referenceTrack) {
            Text("Choose an episode").tag(UUID?.none)
            ForEach(travel.tracks) { track in Text(track.title).tag(Optional(track.id)) }
        }
    }

    private func references(_ sources: [PodcastGlossarySource], editing: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Heard In").font(.headline)
            ForEach(sources) { source in
                HStack {
                    VStack(alignment: .leading) {
                        Text(source.episodeTitle)
                        Text(source.show + ", " + PodcastGlossaryText.timestamp(source.timestamp))
                            .font(.caption).foregroundColor(.secondary)
                        if !travel.isAvailable(source.trackID) {
                            Text("Episode unavailable").font(.caption).foregroundColor(.orange)
                        }
                    }
                    Spacer()
                    Button {
                        _ = travel.play(source)
                    } label: {
                        Image(systemName: "play.circle")
                    }
                    .help("Play this moment")
                    .disabled(!travel.isAvailable(source.trackID))
                    if editing {
                        Button {
                            _ = travel.removeReference(source.id)
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .help("Remove reference")
                        .disabled(sources.count <= 1)
                    }
                }
            }
        }
    }

    private func exportData() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Podcast Travel Planner." + exportFormat.fileExtension
        if let type = UTType(filenameExtension: exportFormat.fileExtension) {
            panel.allowedContentTypes = [type]
        }
        if panel.runModal() == .OK, let url = panel.url {
            _ = travel.export(to: url, format: exportFormat)
        }
    }

    private func chooseRestore() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            pendingRestore = url
            confirmsRestore = true
        }
    }
}
