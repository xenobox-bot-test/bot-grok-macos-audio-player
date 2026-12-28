import SwiftUI
import AudioPlayerCore

public typealias ProductWishlistModel = AudioProjectModel<ProductWishlistProject>

private struct ProductWishlistDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let item: ProductWishlistItem
}

struct ProductWishlistView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: ProductWishlistModel
    let close: () -> Void

    @State private var draft: ProductWishlistDraft?
    @State private var search = ""
    @State private var statusFilter: ProductWishlistStatus?
    @State private var targetOnly = false
    @State private var replaceOnImport = false

    var body: some View {
        ListenerToolShell(
            player: player,
            model: model,
            title: "Product Wishlist",
            introduction: "Save products mentioned in an episode, track their prices, and plan purchases within your budget.",
            close: close,
            make: { try ProductWishlistProject(name: $0, track: $1) }
        ) { project in
            playback(project)
            Divider()
            ProductBudgetPanel(model: model, project: project)
            Divider()
            productList(project)
            Divider()
            transfer(project)
        }
        .sheet(item: $draft) { value in
            ProductWishlistEditor(draft: value, model: model, close: { draft = nil })
        }
    }

    @ViewBuilder
    private func playback(_ project: ProductWishlistProject) -> some View {
        HStack {
            Text(project.audio.sourceTitle).font(.headline)
            Spacer()
            Text("\(project.items.filter { $0.status == .purchased }.count) of \(project.items.count) products purchased")
                .foregroundColor(.secondary)
        }
        Picker("Playback", selection: Binding<ProductPlaybackMode>(
            get: { model.project(project.id)?.mode ?? .fullEpisode },
            set: { mode in _ = model.edit(project.id) { try $0.setMode(mode) } }
        )) {
            ForEach(ProductPlaybackMode.allCases) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .pickerStyle(.segmented)

        AudioProjectTransport(model: model, project: project)
        ListenerEpisodeControls(
            player: player, model: model, project: project,
            duration: project.audio.end, position: project.position,
            replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
        )
        HStack {
            Toggle("Pause at product mentions", isOn: Binding<Bool>(
                get: { model.project(project.id)?.pauseAtMentions ?? true },
                set: { value in
                    _ = model.edit(project.id) {
                        let length = $0.contextLength
                        try $0.configure(contextLength: length, pauseAtMentions: value)
                    }
                }
            ))
            Spacer()
            Stepper("Context: \(Int(project.contextLength)) seconds", value: Binding<Int>(
                get: { Int(model.project(project.id)?.contextLength ?? 10) },
                set: { value in
                    _ = model.edit(project.id) {
                        let pause = $0.pauseAtMentions
                        try $0.configure(contextLength: Double(value), pauseAtMentions: pause)
                    }
                }
            ), in: 1...120, step: 1)
        }
    }

    @ViewBuilder
    private func productList(_ project: ProductWishlistProject) -> some View {
        HStack {
            Text("Products").font(.headline)
            Spacer()
            Button("Add Product at Current Position") {
                model.check()
                let current = model.project(project.id) ?? project
                let time = min(current.position, max(current.audio.start, current.audio.end - 0.01))
                let currency = current.budgets.first?.currency ?? current.items.last?.currency ?? "USD"
                draft = ProductWishlistDraft(
                    projectID: project.id,
                    item: ProductWishlistItem(title: "", time: time, unitPrice: 0, currency: currency)
                )
            }
        }
        HStack {
            TextField("Search products", text: $search).textFieldStyle(.roundedBorder)
            Picker("Status", selection: $statusFilter) {
                Text("All").tag(ProductWishlistStatus?.none)
                ForEach(ProductWishlistStatus.allCases) { status in
                    Text(status.title).tag(Optional(status))
                }
            }
            .frame(width: 180)
            Toggle("At target price", isOn: $targetOnly)
        }
        let visible = project.filtered(search: search, status: statusFilter, targetOnly: targetOnly)
        if visible.isEmpty {
            Text(project.items.isEmpty ? "No products yet. Add a product or import a wishlist." : "No products match these filters.")
                .foregroundColor(.secondary)
        }
        ForEach(visible) { item in
            ProductWishlistRow(
                model: model, project: project, item: item,
                edit: { draft = ProductWishlistDraft(projectID: project.id, item: item) }
            )
        }
    }

    private func transfer(_ project: ProductWishlistProject) -> some View {
        GroupBox("Import and Export") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Toggle("Replace existing products when importing", isOn: $replaceOnImport)
                    Spacer()
                    Button("Import…") { importFile(project) }
                }
                HStack {
                    Spacer()
                    Button("Export JSON…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "json") {
                            _ = model.export(project.id, to: url) { try $0.documentData() }
                        }
                    }
                    Button("Export Text…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "txt") {
                            _ = model.export(project.id, to: url) { $0.textData() }
                        }
                    }
                    .disabled(project.items.isEmpty)
                    Button("Export CSV…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "csv") {
                            _ = model.export(project.id, to: url) { $0.csvData() }
                        }
                    }
                    .disabled(project.items.isEmpty)
                }
                Text("Text format: time | price | currency | quantity | discount | status | product. Status is considering, wanted, purchased, or dismissed. JSON also saves budgets and price history.")
                    .font(.caption).foregroundColor(.secondary)
            }
            .padding(4)
        }
    }

    private func importFile(_ project: ProductWishlistProject) {
        guard let url = audioProjectOpenPanel(extensions: ["json", "txt"]) else { return }
        do {
            let data = try readAudioToolImport(url)
            let replacing = replaceOnImport
            let isText = url.pathExtension.lowercased() == "txt"
            if model.edit(project.id, {
                if isText {
                    try $0.importText(data, replacing: replacing)
                } else {
                    try $0.importDocument(data, replacing: replacing)
                }
            }) {
                model.setStatus("Imported products")
            }
        } catch {
            model.report(AudioToolError.invalid("Could not import products: \(error.localizedDescription)"))
        }
    }
}

private struct ProductBudgetPanel: View {
    @ObservedObject var model: ProductWishlistModel
    let project: ProductWishlistProject
    @State private var currency = "USD"
    @State private var amount = ""

    var body: some View {
        GroupBox("Budgets") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(project.summaries) { summary in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(summary.currency).bold()
                            Text("Purchased \(ProductMoney.format(summary.purchased, currency: summary.currency))")
                            Text("Wanted \(ProductMoney.format(summary.wanted, currency: summary.currency))")
                            Spacer()
                            if let budget = summary.budget {
                                Text("Budget \(ProductMoney.format(budget, currency: summary.currency))")
                                Button("Remove Budget") {
                                    _ = model.edit(project.id) { try $0.setBudget(nil, currency: summary.currency) }
                                }
                            } else {
                                Text("No budget").foregroundColor(.secondary)
                            }
                        }
                        if let remaining = summary.remaining {
                            Text("Planned purchases: \(summary.plannedIDs.count), \(ProductMoney.format(summary.planned, currency: summary.currency)). Deferred: \(summary.deferredIDs.count). Remaining: \(ProductMoney.format(remaining, currency: summary.currency)).")
                                .font(.caption)
                                .foregroundColor(remaining < 0 ? .red : .secondary)
                        }
                    }
                }
                HStack {
                    TextField("Currency", text: $currency)
                        .textFieldStyle(.roundedBorder).frame(width: 90)
                    TextField("Budget", text: $amount)
                        .textFieldStyle(.roundedBorder).frame(width: 120)
                    Button("Set Budget") {
                        do {
                            let cents = try ProductMoney.parse(amount)
                            let code = try ProductMoney.currency(currency)
                            if model.edit(project.id, { try $0.setBudget(cents, currency: code) }) {
                                amount = ""
                            }
                        } catch {
                            model.report(error)
                        }
                    }
                    Spacer()
                }
                Text("Each currency is tracked separately. The plan includes wanted products by priority, skipping products that do not fit in the remaining budget.")
                    .font(.caption).foregroundColor(.secondary)
            }
            .padding(4)
        }
    }
}

private struct ProductWishlistRow: View {
    @ObservedObject var model: ProductWishlistModel
    let project: ProductWishlistProject
    let item: ProductWishlistItem
    let edit: () -> Void
    @State private var newPrice = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(item.title).bold()
                Text(AudioToolText.format(item.time)).monospacedDigit().foregroundColor(.secondary)
                if !item.category.isEmpty {
                    Text(item.category).font(.caption).foregroundColor(.secondary)
                }
                if item.priority == .high {
                    Label("High priority", systemImage: "flag.fill").font(.caption).foregroundColor(.orange)
                }
                Spacer()
                Picker("Status", selection: Binding<ProductWishlistStatus>(
                    get: { model.project(project.id)?.items.first(where: { $0.id == item.id })?.status ?? item.status },
                    set: { value in _ = model.edit(project.id) { try $0.setStatus(item.id, status: value) } }
                )) {
                    ForEach(ProductWishlistStatus.allCases) { status in
                        Text(status.title).tag(status)
                    }
                }
                .labelsHidden()
                .frame(width: 140)
            }
            HStack {
                Text("\(item.quantity) × \(ProductMoney.format(item.effectiveUnitPrice, currency: item.currency)) = \(ProductMoney.format(item.total, currency: item.currency))")
                    .monospacedDigit()
                if item.discount > 0 {
                    Text("\(item.discount)% off").foregroundColor(.secondary)
                }
                if let target = item.targetPrice {
                    Text(item.reachedTarget
                         ? "Target price reached"
                         : "Target \(ProductMoney.format(target, currency: item.currency))")
                        .foregroundColor(item.reachedTarget ? .green : .secondary)
                }
            }
            if !item.note.isEmpty {
                Text(item.note).textSelection(.enabled)
            }
            HStack {
                Button("Play Mention") {
                    if model.edit(project.id, undo: false, { try $0.selectItem(item.id) }) {
                        _ = model.play(project.id)
                    }
                }
                .disabled(item.status == .dismissed)
                Button("Continue Episode from Here") {
                    if model.edit(project.id, undo: false, { try $0.continueEpisode(from: item.id) }) {
                        _ = model.play(project.id)
                    }
                }
                Spacer()
                Button("Edit", action: edit)
                Button("Delete", role: .destructive) {
                    _ = model.edit(project.id) { try $0.remove(item.id) }
                }
            }
            DisclosureGroup("Price History (\(item.priceHistory.count))") {
                VStack(alignment: .leading, spacing: 4) {
                    if let lowest = item.lowestRecordedPrice {
                        Text("Lowest recorded price: \(ProductMoney.format(lowest, currency: item.currency))")
                            .font(.caption)
                    }
                    ForEach(Array(item.priceHistory.reversed())) { record in
                        HStack {
                            Text(record.date, style: .date)
                            Spacer()
                            Text(ProductMoney.format(record.cents, currency: item.currency)).monospacedDigit()
                        }
                        .font(.caption)
                    }
                    HStack {
                        TextField("New unit price", text: $newPrice)
                            .textFieldStyle(.roundedBorder).frame(width: 140)
                        Button("Record Price") {
                            do {
                                let cents = try ProductMoney.parse(newPrice)
                                if model.edit(project.id, { try $0.recordPrice(item.id, cents: cents) }) {
                                    newPrice = ""
                                }
                            } catch {
                                model.report(error)
                            }
                        }
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(8)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(6)
    }
}

private struct ProductWishlistEditor: View {
    let draft: ProductWishlistDraft
    @ObservedObject var model: ProductWishlistModel
    let close: () -> Void

    @State private var title: String
    @State private var category: String
    @State private var time: String
    @State private var price: String
    @State private var currency: String
    @State private var quantity: Int
    @State private var discount: Int
    @State private var target: String
    @State private var status: ProductWishlistStatus
    @State private var priority: ProductWishlistPriority
    @State private var note: String
    @State private var error: String?

    init(draft: ProductWishlistDraft, model: ProductWishlistModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        let item = draft.item
        _title = State(initialValue: item.title)
        _category = State(initialValue: item.category)
        _time = State(initialValue: audioToolTimeField(item.time))
        _price = State(initialValue: ProductMoney.plain(item.unitPrice))
        _currency = State(initialValue: item.currency)
        _quantity = State(initialValue: item.quantity)
        _discount = State(initialValue: item.discount)
        _target = State(initialValue: item.targetPrice.map { ProductMoney.plain($0) } ?? "")
        _status = State(initialValue: item.status)
        _priority = State(initialValue: item.priority)
        _note = State(initialValue: item.note)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Product").font(.headline)
            HStack {
                TextField("Product name", text: $title).textFieldStyle(.roundedBorder)
                TextField("Category", text: $category).textFieldStyle(.roundedBorder).frame(width: 160)
            }
            HStack {
                Text("Mentioned at")
                TextField("Time", text: $time).textFieldStyle(.roundedBorder).frame(width: 120)
                Spacer()
                TextField("Currency", text: $currency).textFieldStyle(.roundedBorder).frame(width: 90)
            }
            HStack {
                Text("Unit price")
                TextField("Price", text: $price).textFieldStyle(.roundedBorder)
                Text("Target price")
                TextField("Optional", text: $target).textFieldStyle(.roundedBorder)
            }
            HStack {
                Stepper("Quantity: \(quantity)", value: $quantity, in: 1...99)
                Stepper("Discount: \(discount)%", value: $discount, in: 0...100)
            }
            HStack {
                Picker("Status", selection: $status) {
                    ForEach(ProductWishlistStatus.allCases) { value in
                        Text(value.title).tag(value)
                    }
                }
                Picker("Priority", selection: $priority) {
                    ForEach(ProductWishlistPriority.allCases) { value in
                        Text(value.title).tag(value)
                    }
                }
            }
            Text("Note")
            TextEditor(text: $note)
                .frame(height: 80)
                .border(Color.secondary.opacity(0.3))
            if let error {
                Text(error).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560)
    }

    private func save() {
        do {
            var item = draft.item
            item.title = try AudioToolText.name(title, label: "product name", limit: 120)
            item.category = category
            item.time = try audioToolEditedTime(time, original: draft.item.time)
            item.unitPrice = try ProductMoney.parse(price)
            item.currency = try ProductMoney.currency(currency)
            item.quantity = quantity
            item.discount = discount
            item.targetPrice = AudioToolText.clean(target).isEmpty ? nil : try ProductMoney.parse(target)
            item.status = status
            item.priority = priority
            item.note = note
            let value = item
            if model.edit(draft.projectID, { try $0.save(value) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the product"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
