import SwiftUI
import AudioPlayerCore

struct BookmarkTourFollowUpView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var tours: BookmarkTourModel
    @State var source: BookmarkTour
    let onCreated: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var options = BookmarkTourFollowUpOptions()
    @State private var name = ""
    @State private var error: String?
    @State private var previewedStops: [BookmarkTourStop]?

    private var current: BookmarkTour? { tours.saved.tour(source.id) }
    private var availabilityChanged: Bool {
        guard let previewedStops else { return false }
        let latest = tours.stops(for: current ?? source, player: player)
        return previewedStops.map { $0.id } != latest.map { $0.id }
            || previewedStops.map { $0.isAvailable } != latest.map { $0.isAvailable }
            || previewedStops.map { $0.entry } != latest.map { $0.entry }
    }

    private var plan: BookmarkTourFollowUpPlan {
        BookmarkTourFollowUpPlan(
            stops: tours.stops(for: current ?? source, player: player),
            options: options
        )
    }

    var body: some View {
        let preview = plan
        let changed = current != nil && (current != source || availabilityChanged)
        VStack(alignment: .leading, spacing: 12) {
            Text("Follow-up Tour").font(.title2)
            Text("Choose which stops from \(source.name) to listen to next. The original tour and its progress will stay as they are.")
                .foregroundColor(.secondary)
            TextField("Follow-up tour name", text: $name)
                .textFieldStyle(.roundedBorder)
            HStack(spacing: 16) {
                Toggle("Not reviewed", isOn: $options.includePending)
                Toggle("Skipped", isOn: $options.includeSkipped)
                Toggle("Marked to listen again", isOn: $options.includeListenAgain)
            }
            .toggleStyle(.checkbox)
            HStack {
                Picker("Order", selection: $options.order) {
                    ForEach(BookmarkTourFollowUpOrder.allCases) { order in
                        Text(order.title).tag(order)
                    }
                }
                .frame(maxWidth: 300)
                Spacer()
                Toggle("Keep previous tour notes", isOn: $options.copyNotes)
                    .toggleStyle(.checkbox)
            }
            if current == nil {
                Text("The original bookmark tour no longer exists").foregroundColor(.red)
            } else if changed {
                HStack {
                    Text("The original tour or its bookmarks changed. Refresh the preview before continuing.")
                        .foregroundColor(.orange)
                    Spacer()
                    Button("Refresh Preview") { refresh() }
                }
            }
            HStack {
                Text("\(preview.selected.count) of \(preview.candidates.count) available stops selected")
                    .font(.caption)
                Spacer()
                Button("Select All") {
                    options.excluded.subtract(preview.candidates.map { $0.id })
                }
                .disabled(preview.candidates.isEmpty)
                Button("Select None") {
                    options.excluded.formUnion(preview.candidates.map { $0.id })
                }
                .disabled(preview.selected.isEmpty)
            }
            List {
                if preview.candidates.isEmpty && preview.unavailable.isEmpty {
                    Text("No stops match these choices. Mark reviewed stops as Listen again to include them.")
                        .foregroundColor(.secondary)
                }
                ForEach(preview.candidates) { stop in
                    Toggle(isOn: Binding(
                        get: { !options.excluded.contains(stop.id) },
                        set: { included in
                            if included {
                                options.excluded.remove(stop.id)
                            } else {
                                options.excluded.insert(stop.id)
                            }
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(stop.title)
                                Spacer()
                                Text(stop.item.listenAgain == true
                                     ? "\(stop.item.status.title), listen again"
                                     : stop.item.status.title)
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            if let entry = stop.entry {
                                Text("\(player.allBookmarksTrackText(entry)), \(AllBookmarksLog.clock(entry.bookmark.time))")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            if options.copyNotes && !stop.item.reflection.isEmpty {
                                Text(stop.item.reflection).font(.caption).lineLimit(2)
                            }
                        }
                    }
                    .toggleStyle(.checkbox)
                }
                if !preview.unavailable.isEmpty {
                    Section("Unavailable stops that will be left out") {
                        ForEach(preview.unavailable) { stop in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(stop.title)
                                Text(stop.problem ?? "This bookmark is unavailable")
                                    .font(.caption).foregroundColor(.red)
                            }
                        }
                    }
                }
            }
            if let error {
                HStack {
                    Text(error).foregroundColor(.red)
                    Spacer()
                    if current != nil {
                        Button("Refresh Preview") { refresh() }
                    }
                }
            }
            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Create Follow-up") { create(play: false) }
                    .disabled(!canCreate(preview))
                Button("Create and Play") { create(play: true) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canCreate(preview))
            }
        }
        .padding(20)
        .frame(minWidth: 620, minHeight: 480)
        .onAppear {
            if name.isEmpty {
                name = tours.saved.suggestedFollowUpName(for: source)
            }
            if previewedStops == nil {
                previewedStops = tours.stops(for: source, player: player)
            }
        }
    }

    private func canCreate(_ preview: BookmarkTourFollowUpPlan) -> Bool {
        let cleaned = BookmarkTour.clean(name)
        return !tours.loadFailed && current == source && !availabilityChanged && !preview.selected.isEmpty
            && !cleaned.isEmpty && cleaned.count <= 80
    }

    private func refresh() {
        if let current {
            source = current
            previewedStops = tours.stops(for: current, player: player)
            options.excluded.formIntersection(Set(current.items.map { $0.id }))
            error = nil
            tours.errorText = nil
        }
    }

    private func create(play: Bool) {
        let ids = plan.selected.map { $0.id }
        if tours.createFollowUp(
            from: source,
            name: name,
            options: options,
            expectedIDs: ids,
            playImmediately: play,
            player: player
        ) != nil {
            onCreated()
            dismiss()
        } else {
            error = tours.errorText ?? "Could not create the follow-up tour"
        }
    }
}
