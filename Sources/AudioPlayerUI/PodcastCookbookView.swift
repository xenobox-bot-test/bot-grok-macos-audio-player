import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

public struct PodcastCookbookView: View {
    private enum Section: String, CaseIterable, Identifiable {
        case recipes = "Recipes"
        case meals = "Meal Plan and Shopping"
        case pantry = "Pantry"
        var id: String { rawValue }
    }

    @ObservedObject private var model: PlayerViewModel
    @ObservedObject private var cookbook: PodcastCookbookModel
    private let onClose: () -> Void
    @State private var section: Section = .recipes
    @State private var referenceTrack: UUID?
    @State private var referenceTime = "0:00"
    @State private var servings = 2
    @State private var mealDate = Date()
    @State private var rating = 5
    @State private var cookingNotes = ""
    @State private var consumePantry = true
    @State private var pantryName = ""
    @State private var pantryQuantity = "1"
    @State private var pantryUnit: PodcastRecipeUnit = .gram
    @State private var completingMeal: PodcastMealPlan?
    @State private var exportFormat: PodcastCookbookExportFormat = .markdown
    @State private var confirmsDelete = false
    @State private var confirmsRecovery = false
    @State private var pendingRestore: URL?
    @State private var confirmsRestore = false

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.cookbook = model.podcastCookbook
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Podcast Cookbook").font(.title2.bold())
                Spacer()
                Button("Undo") { _ = cookbook.undo() }
                    .disabled(cookbook.undoStack.isEmpty || cookbook.loadFailed || cookbook.draft != nil)
                Button("Done", action: onClose)
                    .keyboardShortcut(.cancelAction)
                    .disabled(cookbook.draft != nil)
            }
            if let error = cookbook.errorText {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundColor(.red)
                    Spacer()
                    if cookbook.loadFailed {
                        Button("Retry") { cookbook.reload() }
                        Button("Recover") { confirmsRecovery = true }
                    } else {
                        Button("Dismiss") { cookbook.dismissError() }
                    }
                }
            }
            HStack {
                Picker("Section", selection: $section) {
                    ForEach(Section.allCases) { value in
                        Text(value.rawValue).tag(value)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 440)
                Spacer()
                Button("Save Recipe from Current Moment") {
                    if cookbook.beginNew(trackID: model.currentTrack?.id, timeText: nil) {
                        section = .recipes
                    }
                }
                .disabled(model.currentTrack == nil)
            }
            .disabled(cookbook.draft != nil || cookbook.loadFailed)

            Divider()
            if let draft = cookbook.draft {
                ScrollView {
                    editor(draft)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
            } else {
                switch section {
                case .recipes:
                    recipes
                case .meals:
                    ScrollView { mealPlan.frame(maxWidth: .infinity, alignment: .leading).padding(8) }
                case .pantry:
                    ScrollView { pantry.frame(maxWidth: .infinity, alignment: .leading).padding(8) }
                }
            }
            Divider()
            HStack {
                Text("\(cookbook.saved.items.count) recipes, \(cookbook.saved.meals.count) planned meals")
                    .foregroundColor(.secondary)
                if let status = cookbook.statusText {
                    Text(status).foregroundColor(.secondary).lineLimit(1)
                }
                Spacer()
                Button("Restore Backup…") { chooseRestore() }
                Picker("Export", selection: $exportFormat) {
                    ForEach(PodcastCookbookExportFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
                .frame(width: 240)
                Button("Export…") { exportData() }
            }
            .disabled(cookbook.draft != nil || cookbook.loadFailed)
        }
        .padding(16)
        .frame(minWidth: 820, idealWidth: 980, minHeight: 580, idealHeight: 700)
        .onAppear {
            cookbook.open(player: model)
            if referenceTrack == nil {
                referenceTrack = model.currentTrack?.id ?? model.portableToolTracks.first?.id
            }
            servings = cookbook.selected?.servings ?? 2
            mealDate = cookbook.now
        }
        .onChange(of: cookbook.selectedID) { _ in
            servings = cookbook.selected?.servings ?? 2
            cookingNotes = ""
        }
        .interactiveDismissDisabled(cookbook.draft != nil)
        .confirmationDialog("Delete this recipe and its planned meals?", isPresented: $confirmsDelete) {
            Button("Delete Recipe", role: .destructive) {
                if let id = cookbook.selectedID {
                    _ = cookbook.change("Deleted recipe") { try $0.remove(id) }
                }
            }
        }
        .confirmationDialog("Recover the saved cookbook?", isPresented: $confirmsRecovery) {
            Button("Preserve Unreadable Data and Recover", role: .destructive) { _ = cookbook.recover() }
        } message: {
            Text("Unreadable data will be copied to a backup before starting an empty cookbook")
        }
        .confirmationDialog("Replace the cookbook with this backup?", isPresented: $confirmsRestore) {
            Button("Replace Cookbook", role: .destructive) {
                if let url = pendingRestore { _ = cookbook.restoreBackup(from: url) }
                pendingRestore = nil
            }
            Button("Cancel", role: .cancel) { pendingRestore = nil }
        }
        .sheet(item: $completingMeal) { meal in
            VStack(alignment: .leading, spacing: 12) {
                Text("Complete Planned Meal").font(.headline)
                Text(cookbook.saved.items.first(where: { $0.id == meal.recipeID })?.title ?? "Unavailable recipe")
                Text("\(meal.servings) servings")
                Picker("Rating", selection: $rating) {
                    ForEach(1...5, id: \.self) { value in Text(String(value)).tag(value) }
                }
                TextField("Cooking notes", text: $cookingNotes)
                Toggle("Subtract ingredients from pantry", isOn: $consumePantry)
                if let error = cookbook.errorText {
                    Text(error).foregroundColor(.red)
                }
                HStack {
                    Spacer()
                    Button("Cancel") { completingMeal = nil }
                    Button("Complete") {
                        let date = cookbook.now
                        let currentRating = rating
                        let notes = cookingNotes
                        let consume = consumePantry
                        if cookbook.change("Completed planned meal", { state in
                            try state.recordCooking(meal.recipeID, servings: meal.servings, rating: currentRating,
                                                    notes: notes, consumePantry: consume, mealID: meal.id, now: date)
                        }) {
                            completingMeal = nil
                            cookingNotes = ""
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
            .frame(width: 420)
        }
    }

    private var recipes: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Search recipes, ingredients or episodes", text: $cookbook.filter.query)
                    .textFieldStyle(.roundedBorder)
                Picker("Cuisine", selection: $cookbook.filter.cuisine) {
                    Text("All Cuisines").tag(String?.none)
                    ForEach(cookbook.saved.cuisines, id: \.self) { cuisine in
                        Text(cuisine).tag(Optional(cuisine))
                    }
                }
                .frame(width: 190)
                Picker("Sort", selection: $cookbook.filter.sort) {
                    ForEach(PodcastRecipeSort.allCases) { sort in Text(sort.title).tag(sort) }
                }
                .frame(width: 200)
            }
            HStack {
                Toggle("Favorites", isOn: $cookbook.filter.favoritesOnly)
                Toggle("Not Cooked Yet", isOn: $cookbook.filter.uncookedOnly)
                Toggle("Current Episode", isOn: Binding(
                    get: { cookbook.filter.currentEpisode != nil },
                    set: { cookbook.filter.currentEpisode = $0 ? model.currentTrack?.id : nil }
                ))
                .disabled(model.currentTrack == nil && cookbook.filter.currentEpisode == nil)
                Spacer()
                Button("Clear Filters") { cookbook.filter = PodcastRecipeFilter() }
            }
            .toggleStyle(.checkbox)
            HStack {
                referencePicker
                TextField("Time", text: $referenceTime).textFieldStyle(.roundedBorder).frame(width: 90)
                Button("New Recipe") {
                    _ = cookbook.beginNew(trackID: referenceTrack, timeText: referenceTime)
                }
                .disabled(referenceTrack == nil || cookbook.loadFailed)
            }
            HSplitView {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        if cookbook.visible.isEmpty {
                            Text(cookbook.saved.items.isEmpty ? "Save recipes you hear about in podcasts" : "No recipes match these filters")
                                .foregroundColor(.secondary).padding(8)
                        }
                        ForEach(cookbook.visible) { recipe in
                            Button {
                                cookbook.select(recipe.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        Text(recipe.title).font(.headline)
                                        Spacer()
                                        if recipe.favorite { Image(systemName: "star.fill").foregroundColor(.yellow) }
                                    }
                                    Text("\(recipe.minutes) min, \(recipe.servings) servings")
                                        .font(.caption).foregroundColor(.secondary)
                                    if let average = recipe.averageRating {
                                        Text("Rating " + PodcastCookbookText.number(average) + "/5")
                                            .font(.caption).foregroundColor(.secondary)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                                .background(cookbook.selectedID == recipe.id ? Color.accentColor.opacity(0.15) : Color.clear)
                                .cornerRadius(6)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(minWidth: 230, idealWidth: 270)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if let recipe = cookbook.selected {
                            detail(recipe)
                        } else {
                            Text("Choose an episode and create a recipe").foregroundColor(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                }
                .frame(minWidth: 420)
            }
        }
    }

    private func field<Value>(_ path: WritableKeyPath<PodcastRecipe, Value>, _ fallback: Value) -> Binding<Value> {
        Binding(
            get: { cookbook.draft?[keyPath: path] ?? fallback },
            set: { cookbook.draft?[keyPath: path] = $0 }
        )
    }

    private func editor(_ draft: PodcastRecipe) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Recipe title", text: field(\.title, ""))
            TextField("Cuisine", text: field(\.cuisine, ""))
            HStack {
                Stepper("Servings: \(draft.servings)", value: field(\.servings, 2), in: 1...100)
                Text("Total minutes")
                TextField("Minutes", value: field(\.minutes, 30), format: .number)
                    .frame(width: 100)
            }
            Toggle("Favorite", isOn: field(\.favorite, false))
            Text("Ingredients").font(.headline)
            Text("One ingredient per line: 200 g | flour, 1/2 cup | milk, or to taste | salt. Add | optional for optional ingredients.")
                .font(.caption).foregroundColor(.secondary)
            TextEditor(text: $cookbook.ingredientText)
                .frame(minHeight: 120).border(Color.secondary.opacity(0.3))
            Text("Steps, one per line").font(.headline)
            TextEditor(text: $cookbook.stepsText)
                .frame(minHeight: 120).border(Color.secondary.opacity(0.3))
            Text("Notes").font(.headline)
            TextEditor(text: field(\.notes, ""))
                .frame(minHeight: 70).border(Color.secondary.opacity(0.3))
            references(draft.sources, editing: true)
            HStack {
                referencePicker
                TextField("Time", text: $referenceTime).frame(width: 90)
                Button("Add Reference") {
                    _ = cookbook.addReference(trackID: referenceTrack, timeText: referenceTime)
                }
                Button("Add Current Moment") {
                    _ = cookbook.addReference(trackID: model.currentTrack?.id, timeText: nil)
                }
                .disabled(model.currentTrack == nil)
            }
            HStack {
                Spacer()
                Button("Cancel") { cookbook.cancelDraft() }
                Button("Save") {
                    if cookbook.saveDraft() {
                        servings = cookbook.selected?.servings ?? 2
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(cookbook.loadFailed)
            }
        }
        .textFieldStyle(.roundedBorder)
    }

    private func detail(_ recipe: PodcastRecipe) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(recipe.title).font(.title.bold()).textSelection(.enabled)
                Spacer()
                Button {
                    let date = cookbook.now
                    _ = cookbook.change("Updated favorite") { try $0.toggleFavorite(recipe.id, now: date) }
                } label: {
                    Image(systemName: recipe.favorite ? "star.fill" : "star")
                }
                .help(recipe.favorite ? "Remove from favorites" : "Add to favorites")
            }
            Text((recipe.cuisine.isEmpty ? "" : recipe.cuisine + ", ") + "\(recipe.minutes) minutes")
                .foregroundColor(.secondary)
            HStack {
                Button("Edit") { cookbook.beginEditing(recipe.id) }
                Button("Duplicate") { _ = cookbook.duplicate(recipe.id) }
                Button("Start Cooking") { _ = cookbook.startCooking(recipe.id) }
                    .disabled(recipe.steps.isEmpty)
                Button("Delete", role: .destructive) { confirmsDelete = true }
            }
            Stepper("Servings: \(servings)", value: $servings, in: 1...100)
            Text("Ingredients").font(.headline)
            if recipe.ingredients.isEmpty {
                Text("No ingredients saved").foregroundColor(.secondary)
            }
            ForEach((try? recipe.scaledIngredients(servings: servings)) ?? recipe.ingredients) { ingredient in
                Text(ingredient.description).textSelection(.enabled)
            }
            Divider()
            Text("Steps").font(.headline)
            if cookbook.cookingRecipeID == recipe.id && recipe.steps.indices.contains(cookbook.cookingStep) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Step \(cookbook.cookingStep + 1) of \(recipe.steps.count)").font(.subheadline)
                    ProgressView(value: Double(cookbook.cookingStep + 1), total: Double(recipe.steps.count))
                    Text(recipe.steps[cookbook.cookingStep]).font(.title3).textSelection(.enabled)
                    HStack {
                        Button("Previous") { cookbook.moveCookingStep(by: -1) }
                            .disabled(cookbook.cookingStep == 0)
                        Button("Next") { cookbook.moveCookingStep(by: 1) }
                            .disabled(cookbook.cookingStep >= recipe.steps.count - 1)
                        Spacer()
                        Button("Close Guided Cooking") { cookbook.endCooking() }
                    }
                }
                .padding(12)
                .background(Color.accentColor.opacity(0.1))
                .cornerRadius(8)
            } else {
                ForEach(Array(recipe.steps.enumerated()), id: \.offset) { entry in
                    Text("\(entry.offset + 1). " + entry.element).textSelection(.enabled)
                }
            }
            if !recipe.notes.isEmpty {
                Text(recipe.notes).textSelection(.enabled)
            }
            Divider()
            HStack {
                DatePicker("Meal date", selection: $mealDate, displayedComponents: [.date, .hourAndMinute])
                Button("Plan Meal") {
                    let date = mealDate
                    let count = servings
                    _ = cookbook.change("Added meal to plan") { _ = try $0.planMeal(recipe.id, date: date, servings: count) }
                }
                .disabled(recipe.ingredients.isEmpty)
            }
            Divider()
            Text("Cooking History").font(.headline)
            HStack {
                Picker("Rating", selection: $rating) {
                    ForEach(1...5, id: \.self) { value in Text(String(value)).tag(value) }
                }
                .frame(width: 150)
                TextField("What would you change next time?", text: $cookingNotes)
                    .textFieldStyle(.roundedBorder)
            }
            Toggle("Subtract ingredients from pantry", isOn: $consumePantry)
            Button("Record Cooking") {
                let date = cookbook.now
                let count = servings
                let currentRating = rating
                let notes = cookingNotes
                let consume = consumePantry
                if cookbook.change("Recorded cooking") { state in
                    try state.recordCooking(recipe.id, servings: count, rating: currentRating, notes: notes,
                                            consumePantry: consume, mealID: nil, now: date)
                } {
                    cookingNotes = ""
                    cookbook.endCooking()
                }
            }
            ForEach(recipe.cookingHistory.reversed()) { record in
                HStack(alignment: .top) {
                    VStack(alignment: .leading) {
                        Text(record.date.formatted(date: .abbreviated, time: .omitted) + ", \(record.rating)/5, \(record.servings) servings")
                        if !record.notes.isEmpty { Text(record.notes).foregroundColor(.secondary) }
                    }
                    Spacer()
                    Button("Remove") {
                        _ = cookbook.change("Removed cooking record") { try $0.removeCookingRecord(record.id, from: recipe.id) }
                    }
                }
            }
            Divider()
            references(recipe.sources, editing: false)
        }
        .disabled(cookbook.loadFailed)
    }

    private var mealPlan: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Planned Meals").font(.headline)
            if cookbook.saved.meals.isEmpty {
                Text("Plan a meal from a recipe to build your shopping list").foregroundColor(.secondary)
            }
            ForEach(cookbook.saved.meals) { meal in
                HStack {
                    VStack(alignment: .leading) {
                        Text(cookbook.saved.items.first(where: { $0.id == meal.recipeID })?.title ?? "Unavailable recipe")
                        Text(meal.date.formatted(date: .abbreviated, time: .shortened) + ", \(meal.servings) servings")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("Complete") {
                        rating = 5
                        cookingNotes = ""
                        completingMeal = meal
                    }
                    Button("Remove") {
                        _ = cookbook.change("Removed planned meal") { try $0.removeMeal(meal.id) }
                    }
                }
            }
            Divider()
            HStack {
                Text("Shopping List").font(.headline)
                Spacer()
                Button("Copy Shopping List") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(cookbook.saved.shoppingMarkdown, forType: .string)
                }
                .disabled(cookbook.saved.shoppingList.isEmpty)
                Button("Move Checked Items to Pantry") {
                    _ = cookbook.change("Moved purchased items to pantry") { try $0.storePurchasedItems() }
                }
                .disabled(!cookbook.saved.shoppingList.contains { cookbook.saved.isChecked($0) && $0.unit != .toTaste })
            }
            Text("Optional ingredients are left out of the shopping list. Pantry quantities are subtracted automatically.")
                .font(.caption).foregroundColor(.secondary)
            if cookbook.saved.shoppingList.isEmpty {
                Text("Nothing to buy").foregroundColor(.secondary)
            }
            ForEach(cookbook.saved.shoppingList) { item in
                Toggle(isOn: Binding(
                    get: { cookbook.saved.isChecked(item) },
                    set: { _ in _ = cookbook.change("Updated shopping list") { try $0.toggleShopping(item.id) } }
                )) {
                    VStack(alignment: .leading) {
                        Text(item.description)
                        Text(item.recipes.joined(separator: ", ")).font(.caption).foregroundColor(.secondary)
                    }
                }
                .toggleStyle(.checkbox)
            }
        }
        .disabled(cookbook.loadFailed)
    }

    private var pantry: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Pantry").font(.headline)
            HStack {
                TextField("Ingredient", text: $pantryName).textFieldStyle(.roundedBorder)
                TextField("Quantity", text: $pantryQuantity).textFieldStyle(.roundedBorder).frame(width: 100)
                Picker("Unit", selection: $pantryUnit) {
                    ForEach(PodcastRecipeUnit.allCases.filter { $0 != .toTaste }) { unit in
                        Text(unit.title).tag(unit)
                    }
                }
                .frame(width: 150)
                Button("Set Quantity") {
                    if cookbook.setPantry(quantityText: pantryQuantity, unit: pantryUnit, name: pantryName) {
                        pantryName = ""
                        pantryQuantity = "1"
                    }
                }
            }
            Text("Setting an existing ingredient replaces its quantity. Enter zero to remove it.")
                .font(.caption).foregroundColor(.secondary)
            if cookbook.saved.pantry.isEmpty {
                Text("Your pantry is empty").foregroundColor(.secondary)
            }
            ForEach(cookbook.saved.pantry) { entry in
                HStack {
                    Text(entry.ingredient.description)
                    Spacer()
                    Button("Edit") {
                        pantryName = entry.ingredient.name
                        pantryQuantity = PodcastCookbookText.number(entry.ingredient.quantity, precise: true)
                        pantryUnit = entry.ingredient.unit
                    }
                    Button("Remove") {
                        _ = cookbook.change("Removed pantry item") { try $0.removePantry(entry.id) }
                    }
                }
            }
        }
        .disabled(cookbook.loadFailed)
    }

    private var referencePicker: some View {
        Picker("Episode", selection: $referenceTrack) {
            Text("Choose an episode").tag(UUID?.none)
            ForEach(cookbook.tracks) { track in
                Text(track.title).tag(Optional(track.id))
            }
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
                        if !cookbook.isAvailable(source.trackID) {
                            Text("Episode unavailable").font(.caption).foregroundColor(.orange)
                        }
                    }
                    Spacer()
                    Button {
                        _ = cookbook.play(source)
                    } label: {
                        Image(systemName: "play.circle")
                    }
                    .help("Play this moment")
                    .disabled(!cookbook.isAvailable(source.trackID))
                    if editing {
                        Button {
                            _ = cookbook.removeReference(source.id)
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
        panel.nameFieldStringValue = "Podcast Cookbook." + exportFormat.fileExtension
        if let type = UTType(filenameExtension: exportFormat.fileExtension) {
            panel.allowedContentTypes = [type]
        }
        if panel.runModal() == .OK, let url = panel.url {
            _ = cookbook.export(to: url, format: exportFormat)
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
