import SwiftUI
import AudioPlayerCore

public typealias PodcastStudioEquipmentModel = AudioProjectModel<PodcastStudioEquipmentProject>

private struct StudioReservationDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let reservation: StudioEquipmentReservation
}

private struct StudioEquipmentDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let equipment: StudioEquipmentItem
}

struct PodcastStudioEquipmentView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastStudioEquipmentModel
    let close: () -> Void

    @State private var reservationDraft: StudioReservationDraft?
    @State private var equipmentDraft: StudioEquipmentDraft?
    @State private var returnDraft: StudioReservationDraft?
    @State private var maintenanceDraft: StudioEquipmentDraft?
    @State private var deletionDraft: StudioReservationDraft?
    @State private var searchText = ""

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Studio Equipment",
            introduction: "Keep a studio inventory, reserve equipment for parts of an episode, and track checkouts, returns, and maintenance.",
            close: close,
            make: { try PodcastStudioEquipmentProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                Text("\(project.equipment.count) equipment types, \(project.reservations.filter { $0.status == .checkedOut }.reduce(0) { $0 + $1.quantity }) units checked out, \(project.equipment.filter { $0.maintenance }.count) under maintenance")
                Picker("Show and play", selection: Binding<StudioEquipmentFilter>(
                    get: { project.filter },
                    set: { value in _ = model.edit(project.id) { try $0.setFilter(value) } }
                )) {
                    ForEach(StudioEquipmentFilter.allCases) { value in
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
                    Label("No equipment reservations can be played with this filter", systemImage: "exclamationmark.circle")
                        .foregroundColor(.orange)
                }
            }
            Divider()
            inventory(project)
            Divider()
            reservationList(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project,
                canExportText: !project.visibleReservations.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $reservationDraft) { value in
            StudioReservationEditor(draft: value, model: model, close: { reservationDraft = nil })
        }
        .sheet(item: $equipmentDraft) { value in
            StudioEquipmentEditor(draft: value, model: model, close: { equipmentDraft = nil })
        }
        .sheet(item: $returnDraft) { value in
            StudioEquipmentNoteEditor(
                heading: "Return Equipment", detail: value.reservation.title,
                prompt: "Return condition or notes", close: { returnDraft = nil }
            ) { note in
                if model.edit(value.projectID, { try $0.returnEquipment(value.reservation.id, note: note) }) {
                    return nil
                }
                return model.errorText ?? "Could not return the equipment"
            }
        }
        .sheet(item: $maintenanceDraft) { value in
            StudioEquipmentNoteEditor(
                heading: "Send to Maintenance",
                detail: "Reserved bookings for \(value.equipment.name) will return to requested.",
                prompt: "Maintenance reason", close: { maintenanceDraft = nil }
            ) { note in
                if model.edit(value.projectID, { try $0.setMaintenance(value.equipment.id, enabled: true, reason: note) }) {
                    return nil
                }
                return model.errorText ?? "Could not update maintenance"
            }
        }
        .confirmationDialog("Delete this equipment reservation?", isPresented: Binding<Bool>(
            get: { deletionDraft != nil },
            set: { if !$0 { deletionDraft = nil } }
        ), presenting: deletionDraft) { value in
            Button("Delete Reservation", role: .destructive) {
                _ = model.edit(value.projectID) { try $0.remove(value.reservation.id) }
                deletionDraft = nil
            }
            Button("Cancel", role: .cancel) { deletionDraft = nil }
        }
    }

    private func inventory(_ project: PodcastStudioEquipmentProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Studio Inventory").font(.headline)
                Spacer()
                Button("Add Equipment") {
                    equipmentDraft = StudioEquipmentDraft(projectID: project.id,
                                                          equipment: StudioEquipmentItem(name: ""))
                }
                .disabled(project.equipment.count >= 100)
            }
            if project.equipment.isEmpty {
                Text("Add equipment before assigning it to reservations.").foregroundColor(.secondary)
            }
            ForEach(project.equipment) { equipment in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(equipment.name) (\(equipment.quantity))")
                        Text(equipment.maintenance ? "Maintenance: \(equipment.maintenanceNote)" : equipment.kind.title)
                            .font(.caption)
                            .foregroundColor(equipment.maintenance ? .orange : .secondary)
                    }
                    Spacer()
                    Button("Edit…") {
                        equipmentDraft = StudioEquipmentDraft(projectID: project.id, equipment: equipment)
                    }
                    if equipment.maintenance {
                        Button("Finish Maintenance") {
                            _ = model.edit(project.id) { try $0.setMaintenance(equipment.id, enabled: false) }
                        }
                    } else {
                        Button("Maintenance…") {
                            maintenanceDraft = StudioEquipmentDraft(projectID: project.id, equipment: equipment)
                        }
                    }
                    Button("Delete", role: .destructive) {
                        _ = model.edit(project.id) { try $0.removeEquipment(equipment.id) }
                    }
                    .disabled(project.reservations.contains { $0.equipmentID == equipment.id })
                }
            }
        }
    }

    private func reservationList(_ project: PodcastStudioEquipmentProject) -> some View {
        let query = AudioToolText.clean(searchText)
        let visible = project.visibleReservations.filter {
            query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) ||
            $0.borrower.localizedCaseInsensitiveContains(query) ||
            (project.item($0.equipmentID)?.name.localizedCaseInsensitiveContains(query) ?? false)
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Equipment Reservations").font(.headline)
                TextField("Search reservations", text: $searchText).textFieldStyle(.roundedBorder)
                Button("Add Reservation") {
                    let start = project.position <= project.audio.end - 0.1 ? project.position : project.audio.start
                    reservationDraft = StudioReservationDraft(
                        projectID: project.id,
                        reservation: StudioEquipmentReservation(
                            equipmentID: project.equipment.first?.id,
                            start: start, end: min(project.audio.end, start + 5)
                        )
                    )
                }
                .disabled(project.reservations.count >= 300)
            }
            if visible.isEmpty {
                Text("No equipment reservations to show.").foregroundColor(.secondary)
            }
            ForEach(visible) { reservation in
                row(reservation, project: project)
            }
        }
    }

    private func row(_ reservation: StudioEquipmentReservation,
                     project: PodcastStudioEquipmentProject) -> some View {
        let alternatives = project.alternatives(for: reservation)
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(reservation.title).font(.headline)
                Spacer()
                Text("\(AudioToolText.format(reservation.start)) to \(AudioToolText.format(reservation.end))")
                    .font(.caption).monospacedDigit()
            }
            Text("\(reservation.borrower), \(project.item(reservation.equipmentID)?.name ?? "Unassigned"), quantity \(reservation.quantity), \(reservation.status.title)")
                .font(.caption).foregroundColor(.secondary)
            if reservation.status == .requested, let equipmentID = reservation.equipmentID {
                Text("Available during this range: \(project.availableQuantity(for: reservation, equipmentID: equipmentID))")
                    .font(.caption)
            }
            if !reservation.returnNote.isEmpty {
                Text("Return note: \(reservation.returnNote)").font(.callout)
            }
            HStack {
                Button("Play") {
                    if model.edit(project.id, undo: false, { try $0.select(reservation.id) }) {
                        _ = model.play(project.id)
                    }
                }
                .disabled(reservation.status == .cancelled)
                if reservation.status == .requested || reservation.status == .reserved {
                    Button("Edit…") {
                        reservationDraft = StudioReservationDraft(projectID: project.id, reservation: reservation)
                    }
                    if reservation.status == .requested {
                        Button("Confirm") {
                            _ = model.edit(project.id) { try $0.confirm(reservation.id) }
                        }
                    } else {
                        Button("Check Out") {
                            _ = model.edit(project.id) { try $0.checkOut(reservation.id) }
                        }
                    }
                    Menu("Use Alternative") {
                        ForEach(alternatives) { equipment in
                            Button(equipment.name) {
                                _ = model.edit(project.id) { try $0.reassign(reservation.id, to: equipment.id) }
                            }
                        }
                    }
                    .fixedSize()
                    .disabled(alternatives.isEmpty)
                    Button("Cancel Reservation") {
                        _ = model.edit(project.id) { try $0.cancel(reservation.id) }
                    }
                }
                if reservation.status == .checkedOut {
                    Button("Return…") {
                        returnDraft = StudioReservationDraft(projectID: project.id, reservation: reservation)
                    }
                }
                if reservation.status == .cancelled {
                    Button("Reopen") {
                        _ = model.edit(project.id) { try $0.reopen(reservation.id) }
                    }
                }
                Spacer()
                Button("Delete", role: .destructive) {
                    deletionDraft = StudioReservationDraft(projectID: project.id, reservation: reservation)
                }
                .disabled(reservation.status == .checkedOut)
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }
}

private struct StudioReservationEditor: View {
    let draft: StudioReservationDraft
    @ObservedObject var model: PodcastStudioEquipmentModel
    let close: () -> Void
    @State private var reservationValue: StudioEquipmentReservation
    @State private var startText: String
    @State private var endText: String
    @State private var failureText: String?

    init(draft: StudioReservationDraft, model: PodcastStudioEquipmentModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _reservationValue = State(initialValue: draft.reservation)
        _startText = State(initialValue: String(draft.reservation.start))
        _endText = State(initialValue: String(draft.reservation.end))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Equipment Reservation").font(.title2).bold()
            TextField("Title", text: $reservationValue.title)
            TextField("Borrower", text: $reservationValue.borrower)
            Picker("Equipment", selection: $reservationValue.equipmentID) {
                Text("Unassigned").tag(UUID?.none)
                ForEach(model.project(draft.projectID)?.equipment ?? []) { equipment in
                    Text(equipment.name).tag(Optional(equipment.id))
                }
            }
            Stepper("Quantity: \(reservationValue.quantity)", value: $reservationValue.quantity, in: 1...100)
            HStack {
                TextField("Start", text: $startText)
                Text("to")
                TextField("End", text: $endText)
            }
            if reservationValue.status == .reserved {
                Text("Saving changes returns this reservation to requested.")
                    .font(.caption).foregroundColor(.secondary)
            }
            if let failureText { Text(failureText).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { saveReservation() }.keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 560)
    }

    private func saveReservation() {
        do {
            var value = reservationValue
            value.start = try AudioToolText.parse(startText)
            value.end = try AudioToolText.parse(endText)
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                failureText = model.errorText ?? "Could not save the reservation"
            }
        } catch {
            failureText = error.localizedDescription
        }
    }
}

private struct StudioEquipmentEditor: View {
    let draft: StudioEquipmentDraft
    @ObservedObject var model: PodcastStudioEquipmentModel
    let close: () -> Void
    @State private var equipmentValue: StudioEquipmentItem
    @State private var failureText: String?

    init(draft: StudioEquipmentDraft, model: PodcastStudioEquipmentModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _equipmentValue = State(initialValue: draft.equipment)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Studio Equipment").font(.title2).bold()
            TextField("Equipment name", text: $equipmentValue.name).textFieldStyle(.roundedBorder)
            Picker("Type", selection: $equipmentValue.kind) {
                ForEach(StudioEquipmentKind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            Stepper("Quantity: \(equipmentValue.quantity)", value: $equipmentValue.quantity, in: 1...100)
            if let failureText { Text(failureText).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    let saved = equipmentValue
                    if model.edit(draft.projectID, { try $0.saveEquipment(saved) }) {
                        close()
                    } else {
                        failureText = model.errorText ?? "Could not save the equipment"
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}

private struct StudioEquipmentNoteEditor: View {
    let heading: String
    let detail: String
    let prompt: String
    let close: () -> Void
    let submit: (String) -> String?
    @State private var noteText = ""
    @State private var failureText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(heading).font(.title2).bold()
            Text(detail)
            TextField(prompt, text: $noteText).textFieldStyle(.roundedBorder)
            if let failureText { Text(failureText).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    if let failure = submit(noteText) {
                        failureText = failure
                    } else {
                        close()
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}
