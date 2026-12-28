import SwiftUI
import AudioPlayerCore

public typealias PodcastSponsorshipModel = AudioProjectModel<PodcastSponsorshipProject>

private struct SponsorshipDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let read: SponsorshipRead
    let currency: String
}

private struct SponsorshipDeletion: Identifiable {
    let id = UUID()
    let projectID: UUID
    let read: SponsorshipRead
    let payment: SponsorshipPayment?
}

struct PodcastSponsorshipView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastSponsorshipModel
    let close: () -> Void

    @State private var draft: SponsorshipDraft?
    @State private var paymentDraft: SponsorshipDraft?
    @State private var deletion: SponsorshipDeletion?
    @State private var search = ""

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Sponsorship Ledger",
            introduction: "Track sponsor reads, required talking points, disclosures, promo codes, payments, and conversions. Review sponsor audio or listen to the episode without sponsors.",
            close: close,
            make: { try PodcastSponsorshipProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                SponsorshipSummaryView(project: project, model: model)
                Picker("Show and play", selection: Binding<SponsorshipMode>(
                    get: { project.mode },
                    set: { mode in _ = model.edit(project.id) { try $0.configure(mode: mode) } }
                )) {
                    ForEach(SponsorshipMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                if project.mode == .withoutSponsors {
                    Text("Playback skips every sponsor read that has not been cancelled.")
                        .font(.caption).foregroundColor(.secondary)
                }
                if project.playbackSegments.isEmpty {
                    Label("No audio is available with this sponsorship filter", systemImage: "exclamationmark.circle")
                        .foregroundColor(.orange)
                }
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
            }
            Divider()
            list(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project, canExportText: !project.visibleReads.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $draft) { value in
            SponsorshipEditor(draft: value, model: model, close: { draft = nil })
        }
        .sheet(item: $paymentDraft) { value in
            SponsorshipPaymentEditor(draft: value, model: model, close: { paymentDraft = nil })
        }
        .confirmationDialog(
            deletion?.payment == nil ? "Delete this sponsor read?" : "Delete this payment?",
            isPresented: Binding<Bool>(
                get: { deletion != nil },
                set: { if !$0 { deletion = nil } }
            ),
            presenting: deletion
        ) { value in
            Button(value.payment == nil ? "Delete Sponsor Read" : "Delete Payment", role: .destructive) {
                _ = model.edit(value.projectID) {
                    if let payment = value.payment {
                        try $0.removePayment(value.read.id, paymentID: payment.id)
                    } else {
                        try $0.remove(value.read.id)
                    }
                }
                deletion = nil
            }
            Button("Cancel", role: .cancel) { deletion = nil }
        }
    }

    private func list(_ project: PodcastSponsorshipProject) -> some View {
        let query = AudioToolText.clean(search)
        let visible = project.visibleReads.filter {
            query.isEmpty || $0.sponsor.localizedCaseInsensitiveContains(query) ||
            $0.category.localizedCaseInsensitiveContains(query) ||
            $0.promoCode.localizedCaseInsensitiveContains(query) ||
            $0.notes.localizedCaseInsensitiveContains(query)
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Sponsor Reads").font(.headline)
                TextField("Search sponsors or promo codes", text: $search)
                    .textFieldStyle(.roundedBorder)
                Button("Add Sponsor Read") {
                    let start = project.position < project.audio.end - 0.1 ? project.position : project.audio.start
                    draft = SponsorshipDraft(
                        projectID: project.id,
                        read: SponsorshipRead(start: start, end: min(project.audio.end, start + 5)),
                        currency: project.currency
                    )
                }
                .disabled(project.reads.count >= 300)
            }
            if visible.isEmpty {
                Text("No sponsor reads to show.").foregroundColor(.secondary)
            }
            ForEach(visible) { read in
                SponsorshipRow(
                    project: project, read: read, model: model,
                    edit: {
                        draft = SponsorshipDraft(projectID: project.id, read: read, currency: project.currency)
                    },
                    pay: {
                        paymentDraft = SponsorshipDraft(projectID: project.id, read: read, currency: project.currency)
                    },
                    delete: { payment in
                        deletion = SponsorshipDeletion(projectID: project.id, read: read, payment: payment)
                    }
                )
            }
        }
    }
}

private struct SponsorshipSummaryView: View {
    let project: PodcastSponsorshipProject
    @ObservedObject var model: PodcastSponsorshipModel
    @State private var settings = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Contracted \(project.money(project.contracted))")
                Text("Paid \(project.money(project.paid))")
                Text("Outstanding \(project.money(project.outstanding))")
                Spacer()
                Button("Ledger Settings…") { settings = true }
            }
            .font(.callout)
            Text("Sponsored audio: \(AudioToolText.format(project.sponsoredDuration)), \(String(format: "%.1f", project.sponsoredShare))% of the episode. Limit \(project.maximumShare)%. Conversions: \(project.conversions)")
                .font(.caption)
                .foregroundColor(project.exceedsShare ? .orange : .secondary)
            if !project.summaries.isEmpty {
                DisclosureGroup("Totals by Sponsor") {
                    ForEach(project.summaries) { summary in
                        HStack {
                            Text(summary.sponsor)
                            Spacer()
                            Text("\(summary.reads) reads, \(project.money(summary.paid)) paid, \(project.money(summary.outstanding)) outstanding, \(summary.conversions) conversions")
                                .foregroundColor(.secondary)
                        }
                        .font(.caption)
                    }
                }
            }
        }
        .sheet(isPresented: $settings) {
            SponsorshipSettingsEditor(project: project, model: model, close: { settings = false })
        }
    }
}

private struct SponsorshipSettingsEditor: View {
    let project: PodcastSponsorshipProject
    @ObservedObject var model: PodcastSponsorshipModel
    let close: () -> Void
    @State private var currency: String
    @State private var share: Int
    @State private var error: String?

    init(project: PodcastSponsorshipProject, model: PodcastSponsorshipModel, close: @escaping () -> Void) {
        self.project = project
        self.model = model
        self.close = close
        _currency = State(initialValue: project.currency)
        _share = State(initialValue: project.maximumShare)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Ledger Settings").font(.title2).bold()
            Picker("Currency", selection: $currency) {
                ForEach(PodcastSponsorshipProject.currencies, id: \.self) { value in
                    Text(value).tag(value)
                }
            }
            .disabled(!project.reads.isEmpty)
            if !project.reads.isEmpty {
                Text("The currency is fixed while the ledger contains sponsor reads.")
                    .font(.caption).foregroundColor(.secondary)
            }
            Stepper("Maximum sponsored share: \(share)%", value: $share, in: 1...100)
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    let savedCurrency = currency
                    let savedShare = share
                    if model.edit(project.id, {
                        try $0.configureLedger(currency: savedCurrency, maximumShare: savedShare)
                    }) {
                        close()
                    } else {
                        error = model.errorText ?? "Could not save the ledger settings"
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}

private struct SponsorshipRow: View {
    let project: PodcastSponsorshipProject
    let read: SponsorshipRead
    @ObservedObject var model: PodcastSponsorshipModel
    let edit: () -> Void
    let pay: () -> Void
    let delete: (SponsorshipPayment?) -> Void

    @State private var conversions = ""
    @State private var error: String?

    private var conflicts: [SponsorshipRead] { project.exclusivityConflicts(for: read) }
    private var reviewable: Bool { read.status == .draft || read.status == .approved }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(read.sponsor).font(.headline)
                Text(read.status.title).font(.caption).foregroundColor(.accentColor)
                Spacer()
                Text("\(AudioToolText.format(read.start)) to \(AudioToolText.format(read.end))")
                    .font(.caption).monospacedDigit()
            }
            Text(details).font(.caption).foregroundColor(.secondary)
            Text("Fee \(project.money(read.fee)), paid \(project.money(read.paid)), outstanding \(project.money(read.outstanding))")
                .font(.callout)
            if !conflicts.isEmpty {
                Text("Other sponsors in \(read.category): " +
                     Array(Set(conflicts.map { $0.sponsor })).sorted().joined(separator: ", "))
                    .font(.caption).foregroundColor(.orange)
            }
            Toggle("Sponsorship is disclosed", isOn: Binding<Bool>(
                get: { read.disclosed },
                set: { value in
                    _ = model.edit(project.id) { try $0.setDisclosed(read.id, value) }
                }
            ))
            .disabled(!reviewable)
            ForEach(read.talkingPoints) { point in
                Toggle(point.text, isOn: Binding<Bool>(
                    get: { point.covered },
                    set: { value in
                        _ = model.edit(project.id) {
                            try $0.setTalkingPoint(read.id, pointID: point.id, covered: value)
                        }
                    }
                ))
                .disabled(!reviewable)
            }
            if !read.notes.isEmpty {
                Text(read.notes).font(.callout)
            }
            if read.status == .delivered {
                delivered(read)
            }
            if let error { Text(error).foregroundColor(.red).font(.caption) }
            HStack {
                Button(project.mode == .withoutSponsors ? "Play After This Read" : "Play") {
                    if model.edit(project.id, undo: false, { try $0.select(read.id) }) {
                        _ = model.play(project.id)
                    }
                }
                .disabled(project.playbackStart(for: read.id) == nil)
                Button("Edit…") { edit() }
                switch read.status {
                case .draft:
                    Button("Approve") {
                        _ = model.edit(project.id) { try $0.approve(read.id) }
                    }
                    .disabled(!read.issues.isEmpty)
                case .approved:
                    Button("Mark Delivered") {
                        _ = model.edit(project.id) { try $0.deliver(read.id) }
                    }
                case .delivered, .cancelled:
                    Button("Reopen") {
                        _ = model.edit(project.id) { try $0.reopen(read.id) }
                    }
                    .disabled(!read.payments.isEmpty)
                }
                if read.status != .cancelled {
                    Button("Cancel Read") {
                        _ = model.edit(project.id) { try $0.cancel(read.id) }
                    }
                    .disabled(!read.payments.isEmpty)
                }
                Spacer()
                Button("Delete", role: .destructive) { delete(nil) }
                    .disabled(!read.payments.isEmpty)
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
        .onAppear { conversions = String(read.conversions) }
        .onChange(of: read.conversions) { value in conversions = String(value) }
    }

    private var details: String {
        var parts = [read.placement.title]
        if !read.category.isEmpty { parts.append(read.category) }
        if !read.promoCode.isEmpty { parts.append("Promo code \(read.promoCode)") }
        return parts.joined(separator: ", ")
    }

    private func delivered(_ read: SponsorshipRead) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(read.payments) { payment in
                HStack {
                    Text("\(project.money(payment.amount)), \(payment.reference)")
                    Text(payment.date, style: .date).foregroundColor(.secondary)
                    Spacer()
                    Button("Remove Payment", role: .destructive) { delete(payment) }
                }
                .font(.caption)
            }
            HStack {
                Button("Record Payment…") { pay() }
                    .disabled(read.outstanding == 0)
                TextField("Conversions", text: $conversions)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)
                Button("Save Conversions") {
                    guard let count = Int(AudioToolText.clean(conversions)),
                          (0...10_000_000).contains(count) else {
                        error = "Enter conversions as a whole number between 0 and 10,000,000"
                        return
                    }
                    if model.edit(project.id, { try $0.setConversions(read.id, count: count) }) {
                        error = nil
                    } else {
                        error = model.errorText ?? "Could not save conversions"
                    }
                }
            }
        }
    }
}

private struct SponsorshipEditor: View {
    let draft: SponsorshipDraft
    @ObservedObject var model: PodcastSponsorshipModel
    let close: () -> Void

    @State private var editedRead: SponsorshipRead
    @State private var start: String
    @State private var end: String
    @State private var fee: String
    @State private var points: String
    @State private var error: String?

    init(draft: SponsorshipDraft, model: PodcastSponsorshipModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _editedRead = State(initialValue: draft.read)
        _start = State(initialValue: String(draft.read.start))
        _end = State(initialValue: String(draft.read.end))
        _fee = State(initialValue: SponsorshipMoney.format(draft.read.fee))
        _points = State(initialValue: draft.read.talkingPoints.map { $0.text }.joined(separator: "\n"))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sponsor Read").font(.title2).bold()
            TextField("Sponsor", text: $editedRead.sponsor)
            HStack {
                TextField("Start", text: $start)
                Text("to")
                TextField("End", text: $end)
            }
            Picker("Placement", selection: $editedRead.placement) {
                ForEach(SponsorshipPlacement.allCases) { placement in
                    Text(placement.title).tag(placement)
                }
            }
            HStack {
                TextField("Product category", text: $editedRead.category)
                TextField("Promo code", text: $editedRead.promoCode)
            }
            TextField("Fee in \(draft.currency)", text: $fee)
            Text("Talking points, one per line").font(.caption)
            TextEditor(text: $points).frame(height: 100)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
            Text("Notes").font(.caption)
            TextEditor(text: $editedRead.notes).frame(height: 70)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
            Text("Changing the sponsor, timing, terms, or talking points returns this editedRead to draft.")
                .font(.caption).foregroundColor(.secondary)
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
            var value = editedRead
            value.start = try AudioToolText.parse(start)
            value.end = try AudioToolText.parse(end)
            value.fee = try SponsorshipMoney.parse(fee)
            var remaining = editedRead.talkingPoints
            value.talkingPoints = points.components(separatedBy: .newlines)
                .map { AudioToolText.clean($0) }
                .filter { !$0.isEmpty }
                .map { text in
                    if let index = remaining.firstIndex(where: { $0.text == text }) {
                        return remaining.remove(at: index)
                    }
                    return SponsorshipTalkingPoint(text: text)
                }
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the sponsor editedRead"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct SponsorshipPaymentEditor: View {
    let draft: SponsorshipDraft
    @ObservedObject var model: PodcastSponsorshipModel
    let close: () -> Void

    @State private var amount: String
    @State private var reference = ""
    @State private var date = Date()
    @State private var error: String?

    init(draft: SponsorshipDraft, model: PodcastSponsorshipModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _amount = State(initialValue: SponsorshipMoney.format(draft.read.outstanding))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Payment from \(draft.read.sponsor)").font(.title2).bold()
            Text("Outstanding: \(draft.currency) \(SponsorshipMoney.format(draft.read.outstanding))")
                .foregroundColor(.secondary)
            TextField("Amount in \(draft.currency)", text: $amount)
                .textFieldStyle(.roundedBorder)
            TextField("Payment reference", text: $reference)
                .textFieldStyle(.roundedBorder)
            DatePicker("Payment date", selection: $date, displayedComponents: .date)
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save Payment") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private func save() {
        do {
            let value = try SponsorshipMoney.parse(amount)
            let savedReference = reference
            let savedDate = date
            if model.edit(draft.projectID, {
                try $0.recordPayment(draft.read.id, amount: value, reference: savedReference, date: savedDate)
            }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the payment"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
