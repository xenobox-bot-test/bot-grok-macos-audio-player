import Foundation

public enum PodcastCookbookError: Error, Equatable, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        }
    }
}

public enum PodcastRecipeUnit: String, Codable, CaseIterable, Sendable, Identifiable {
    case gram
    case kilogram
    case milliliter
    case liter
    case teaspoon
    case tablespoon
    case cup
    case piece
    case pinch
    case toTaste

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .gram: return "g"
        case .kilogram: return "kg"
        case .milliliter: return "ml"
        case .liter: return "l"
        case .teaspoon: return "tsp"
        case .tablespoon: return "tbsp"
        case .cup: return "cup"
        case .piece: return "piece"
        case .pinch: return "pinch"
        case .toTaste: return "to taste"
        }
    }

    public var base: (unit: PodcastRecipeUnit, factor: Double) {
        switch self {
        case .gram: return (.gram, 1)
        case .kilogram: return (.gram, 1_000)
        case .milliliter: return (.milliliter, 1)
        case .liter: return (.milliliter, 1_000)
        case .teaspoon: return (.milliliter, 5)
        case .tablespoon: return (.milliliter, 15)
        case .cup: return (.milliliter, 240)
        case .piece: return (.piece, 1)
        case .pinch: return (.pinch, 1)
        case .toTaste: return (.toTaste, 0)
        }
    }

    public static func parse(_ text: String) -> PodcastRecipeUnit? {
        let value = PodcastGlossaryText.key(text)
        switch value {
        case "g", "gram", "grams": return .gram
        case "kg", "kilogram", "kilograms": return .kilogram
        case "ml", "milliliter", "milliliters": return .milliliter
        case "l", "liter", "liters": return .liter
        case "tsp", "teaspoon", "teaspoons": return .teaspoon
        case "tbsp", "tablespoon", "tablespoons": return .tablespoon
        case "cup", "cups": return .cup
        case "piece", "pieces", "pc": return .piece
        case "pinch", "pinches": return .pinch
        case "to taste": return .toTaste
        default: return nil
        }
    }
}

public struct PodcastRecipeIngredient: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var name: String
    public var quantity: Double
    public var unit: PodcastRecipeUnit
    public var optional: Bool

    public init(id: UUID = UUID(), name: String, quantity: Double, unit: PodcastRecipeUnit, optional: Bool = false) {
        self.id = id
        self.name = name
        self.quantity = quantity
        self.unit = unit
        self.optional = optional
    }

    public var shoppingKey: String {
        PodcastGlossaryText.key(name) + "|" + unit.base.unit.rawValue
    }

    public var baseQuantity: Double {
        unit == .toTaste ? 0 : quantity * unit.base.factor
    }

    public func validate() throws {
        guard !PodcastGlossaryText.clean(name).isEmpty, name.count <= 200,
              !name.contains("|"), !name.contains("\n"), !name.contains("\r") else {
            throw PodcastCookbookError.invalid("Enter an ingredient name without separators")
        }
        guard quantity.isFinite else {
            throw PodcastCookbookError.invalid("Enter a valid ingredient quantity")
        }
        if unit == .toTaste {
            guard quantity == 0 else {
                throw PodcastCookbookError.invalid("Ingredients used to taste must have a quantity of zero")
            }
        } else {
            guard quantity > 0, quantity <= 100_000 else {
                throw PodcastCookbookError.invalid("Ingredient quantities must be greater than zero and at most 100000")
            }
        }
    }

    public func scaled(by factor: Double) -> PodcastRecipeIngredient {
        var value = self
        value.quantity = quantity * factor
        return value
    }

    public var description: String {
        let amount: String
        if unit == .toTaste {
            amount = name + ", to taste"
        } else {
            amount = PodcastCookbookText.number(quantity) + " " + unit.title + " " + name
        }
        return optional ? amount + " (optional)" : amount
    }

    public var editableLine: String {
        let line = unit == .toTaste ? "to taste | " + name : PodcastCookbookText.number(quantity, precise: true) + " " + unit.title + " | " + name
        return optional ? line + " | optional" : line
    }
}

public enum PodcastCookbookText {
    public static func number(_ value: Double, precise: Bool = false) -> String {
        guard value.isFinite else { return "0" }
        if precise { return String(value).hasSuffix(".0") ? String(String(value).dropLast(2)) : String(value) }
        if value > 0 && value < 0.01 { return "<0.01" }
        var result = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
        while result.hasSuffix("0") { result.removeLast() }
        if result.hasSuffix(".") { result.removeLast() }
        return result
    }

    public static func lines(_ text: String) -> [String] {
        text.components(separatedBy: .newlines).map(PodcastGlossaryText.clean).filter { !$0.isEmpty }
    }

    public static func quantity(_ text: String) throws -> Double {
        let value = PodcastGlossaryText.clean(text)
        let parts = value.split(separator: "/", omittingEmptySubsequences: false)
        let result: Double?
        if parts.count == 2, let numerator = Double(PodcastGlossaryText.clean(String(parts[0]))),
           let denominator = Double(PodcastGlossaryText.clean(String(parts[1]))), denominator != 0 {
            result = numerator / denominator
        } else if parts.count == 1 {
            result = Double(value)
        } else {
            result = nil
        }
        guard let result, result.isFinite else {
            throw PodcastCookbookError.invalid("Enter a valid quantity such as 2, 0.5 or 1/2")
        }
        return result
    }

    public static func parseIngredients(_ text: String) throws -> [PodcastRecipeIngredient] {
        var result: [PodcastRecipeIngredient] = []
        for (index, line) in lines(text).enumerated() {
            let parts = line.components(separatedBy: "|").map(PodcastGlossaryText.clean)
            guard parts.count == 2 || (parts.count == 3 && PodcastGlossaryText.key(parts[2]) == "optional") else {
                throw PodcastCookbookError.invalid("Ingredient line \(index + 1) must look like 200 g | flour")
            }
            let ingredient: PodcastRecipeIngredient
            if PodcastGlossaryText.key(parts[0]) == "to taste" {
                ingredient = PodcastRecipeIngredient(name: parts[1], quantity: 0, unit: .toTaste, optional: parts.count == 3)
            } else {
                let tokens = parts[0].split(whereSeparator: { $0.isWhitespace }).map(String.init)
                guard tokens.count >= 2, let unit = PodcastRecipeUnit.parse(tokens.dropFirst().joined(separator: " ")) else {
                    throw PodcastCookbookError.invalid("Enter a supported unit on ingredient line \(index + 1)")
                }
                ingredient = PodcastRecipeIngredient(name: parts[1], quantity: try quantity(tokens[0]), unit: unit, optional: parts.count == 3)
            }
            try ingredient.validate()
            result.append(ingredient)
        }
        return result
    }
}

public struct PodcastCookingRecord: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var date: Date
    public var servings: Int
    public var rating: Int
    public var notes: String

    public init(id: UUID = UUID(), date: Date, servings: Int, rating: Int, notes: String) {
        self.id = id
        self.date = date
        self.servings = servings
        self.rating = rating
        self.notes = notes
    }
}

public struct PodcastRecipe: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var title: String
    public var cuisine: String
    public var servings: Int
    public var minutes: Int
    public var ingredients: [PodcastRecipeIngredient]
    public var steps: [String]
    public var notes: String
    public var favorite: Bool
    public var sources: [PodcastGlossarySource]
    public var cookingHistory: [PodcastCookingRecord]
    public let createdAt: Date
    public var updatedAt: Date

    public init(id: UUID = UUID(), title: String = "", cuisine: String = "", servings: Int = 2, minutes: Int = 30,
                ingredients: [PodcastRecipeIngredient] = [], steps: [String] = [], notes: String = "",
                favorite: Bool = false, sources: [PodcastGlossarySource] = [], createdAt: Date = Date()) {
        self.id = id
        self.title = title
        self.cuisine = cuisine
        self.servings = servings
        self.minutes = minutes
        self.ingredients = ingredients
        self.steps = steps
        self.notes = notes
        self.favorite = favorite
        self.sources = sources
        self.cookingHistory = []
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }

    public var averageRating: Double? {
        guard !cookingHistory.isEmpty else { return nil }
        return Double(cookingHistory.reduce(0) { $0 + $1.rating }) / Double(cookingHistory.count)
    }

    public func normalized() -> PodcastRecipe {
        var value = self
        value.title = PodcastGlossaryText.clean(title)
        value.cuisine = PodcastGlossaryText.clean(cuisine)
        value.notes = PodcastGlossaryText.clean(notes)
        value.steps = steps.map(PodcastGlossaryText.clean).filter { !$0.isEmpty }
        for index in value.ingredients.indices {
            value.ingredients[index].name = PodcastGlossaryText.clean(value.ingredients[index].name)
        }
        return value
    }

    public func validate() throws {
        guard !PodcastGlossaryText.clean(title).isEmpty, title.count <= 300,
              cuisine.count <= 100, notes.count <= 5_000 else {
            throw PodcastCookbookError.invalid("Enter a recipe title and keep all fields within their limits")
        }
        guard (1...100).contains(servings), (0...10_080).contains(minutes) else {
            throw PodcastCookbookError.invalid("Use 1 to 100 servings and a preparation time of up to one week")
        }
        guard ingredients.count <= 100, steps.count <= 100,
              steps.allSatisfy({ !PodcastGlossaryText.clean($0).isEmpty && $0.count <= 2_000 }),
              Set(ingredients.map(\.id)).count == ingredients.count else {
            throw PodcastCookbookError.invalid("The recipe has too many or invalid ingredients or steps")
        }
        for ingredient in ingredients { try ingredient.validate() }
        guard !sources.isEmpty, sources.count <= 100, Set(sources.map(\.id)).count == sources.count else {
            throw PodcastCookbookError.invalid("Keep between 1 and 100 unique episode references")
        }
        for source in sources { try source.validate() }
        guard cookingHistory.count <= 1_000,
              Set(cookingHistory.map(\.id)).count == cookingHistory.count else {
            throw PodcastCookbookError.invalid("The cooking history is invalid or too long")
        }
        for record in cookingHistory {
            guard (1...100).contains(record.servings), (1...5).contains(record.rating),
                  record.notes.count <= 2_000, record.date.timeIntervalSinceReferenceDate.isFinite else {
                throw PodcastCookbookError.invalid("A cooking record is invalid")
            }
        }
        guard createdAt.timeIntervalSinceReferenceDate.isFinite, updatedAt.timeIntervalSinceReferenceDate.isFinite else {
            throw PodcastCookbookError.invalid("The recipe has an invalid date")
        }
    }

    public func scaledIngredients(servings target: Int) throws -> [PodcastRecipeIngredient] {
        guard (1...100).contains(target), (1...100).contains(servings) else {
            throw PodcastCookbookError.invalid("Choose between 1 and 100 servings")
        }
        return ingredients.map { $0.scaled(by: Double(target) / Double(servings)) }
    }
}

public struct PodcastMealPlan: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var recipeID: UUID
    public var date: Date
    public var servings: Int

    public init(id: UUID = UUID(), recipeID: UUID, date: Date, servings: Int) {
        self.id = id
        self.recipeID = recipeID
        self.date = date
        self.servings = servings
    }
}

public struct PodcastPantryItem: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var ingredient: PodcastRecipeIngredient

    public init(id: UUID = UUID(), ingredient: PodcastRecipeIngredient) {
        self.id = id
        self.ingredient = ingredient
    }
}

public struct PodcastShoppingItem: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var quantity: Double
    public var unit: PodcastRecipeUnit
    public var recipes: [String]

    public init(id: String, name: String, quantity: Double, unit: PodcastRecipeUnit, recipes: [String]) {
        self.id = id
        self.name = name
        self.quantity = quantity
        self.unit = unit
        self.recipes = recipes
    }

    public var description: String {
        if unit == .toTaste { return name + ", to taste" }
        if unit == .gram && quantity >= 1_000 {
            return PodcastCookbookText.number(quantity / 1_000) + " kg " + name
        }
        if unit == .milliliter && quantity >= 1_000 {
            return PodcastCookbookText.number(quantity / 1_000) + " l " + name
        }
        return PodcastCookbookText.number(quantity) + " " + unit.title + " " + name
    }
}

public enum PodcastRecipeSort: String, CaseIterable, Sendable, Identifiable {
    case recent
    case title
    case quickest
    case rating

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .recent: return "Recently Updated"
        case .title: return "Title"
        case .quickest: return "Quickest"
        case .rating: return "Highest Rated"
        }
    }
}

public struct PodcastRecipeFilter: Equatable, Sendable {
    public var query = ""
    public var cuisine: String?
    public var favoritesOnly = false
    public var uncookedOnly = false
    public var currentEpisode: UUID?
    public var sort: PodcastRecipeSort = .recent

    public init() {}
}

public struct PodcastCookbookState: StudyPersistedState {
    public var version: Int
    public var items: [PodcastRecipe]
    public var meals: [PodcastMealPlan]
    public var pantry: [PodcastPantryItem]
    public var checkedShopping: [String: Double]

    public init() {
        version = 1
        items = []
        meals = []
        pantry = []
        checkedShopping = [:]
    }

    public var cuisines: [String] {
        PodcastGlossaryText.unique(items.map(\.cuisine)).sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
    }

    public func validate() throws {
        guard version == 1 else {
            throw PodcastCookbookError.invalid("This cookbook file version is not supported")
        }
        guard items.count <= 5_000, Set(items.map(\.id)).count == items.count else {
            throw PodcastCookbookError.invalid("The cookbook contains duplicate recipes or too many recipes")
        }
        for item in items { try item.validate() }
        let ids = Set(items.map(\.id))
        guard meals.count <= 2_000, Set(meals.map(\.id)).count == meals.count,
              meals.allSatisfy({ ids.contains($0.recipeID) && (1...100).contains($0.servings) && $0.date.timeIntervalSinceReferenceDate.isFinite }) else {
            throw PodcastCookbookError.invalid("The meal plan contains an invalid meal")
        }
        guard pantry.count <= 1_000, Set(pantry.map(\.id)).count == pantry.count,
              Set(pantry.map { $0.ingredient.shoppingKey }).count == pantry.count else {
            throw PodcastCookbookError.invalid("The pantry contains duplicate or too many ingredients")
        }
        for entry in pantry {
            try entry.ingredient.validate()
            guard entry.ingredient.unit != .toTaste else {
                throw PodcastCookbookError.invalid("Pantry ingredients need a measured quantity")
            }
        }
        guard checkedShopping.count <= 10_000,
              checkedShopping.allSatisfy({ !$0.key.isEmpty && $0.value.isFinite && $0.value >= 0 }) else {
            throw PodcastCookbookError.invalid("The shopping checklist is invalid")
        }
    }

    private func index(_ id: UUID) throws -> Int {
        guard let index = items.firstIndex(where: { $0.id == id }) else {
            throw PodcastCookbookError.invalid("This recipe no longer exists")
        }
        return index
    }

    private mutating func commit(_ next: PodcastCookbookState) throws {
        var value = next
        let shopping = value.shoppingList
        var valid: [String: Double] = [:]
        for item in shopping {
            if let checked = value.checkedShopping[item.id], abs(checked - item.quantity) < 0.000_001 {
                valid[item.id] = checked
            }
        }
        value.checkedShopping = valid
        try value.validate()
        self = value
    }

    public mutating func save(_ recipe: PodcastRecipe, now: Date) throws {
        var value = recipe.normalized()
        value.updatedAt = now
        try value.validate()
        if items.contains(where: { $0.id != value.id && PodcastGlossaryText.key($0.title) == PodcastGlossaryText.key(value.title) }) {
            throw PodcastCookbookError.invalid("A recipe with this title already exists")
        }
        var next = self
        if let index = next.items.firstIndex(where: { $0.id == value.id }) {
            value.cookingHistory = next.items[index].cookingHistory
            next.items[index] = value
        } else {
            next.items.append(value)
        }
        try commit(next)
    }

    public mutating func remove(_ id: UUID) throws {
        let position = try index(id)
        var next = self
        next.items.remove(at: position)
        next.meals.removeAll { $0.recipeID == id }
        try commit(next)
    }

    public mutating func toggleFavorite(_ id: UUID, now: Date) throws {
        let position = try index(id)
        var next = self
        next.items[position].favorite.toggle()
        next.items[position].updatedAt = now
        try commit(next)
    }

    @discardableResult
    public mutating func duplicate(_ id: UUID, now: Date) throws -> UUID {
        let original = items[try index(id)]
        var copy = PodcastRecipe(
            title: String(original.title.prefix(270)) + " Copy",
            cuisine: original.cuisine, servings: original.servings, minutes: original.minutes,
            ingredients: original.ingredients, steps: original.steps, notes: original.notes,
            sources: original.sources, createdAt: now
        )
        let base = copy.title
        var suffix = 2
        while items.contains(where: { PodcastGlossaryText.key($0.title) == PodcastGlossaryText.key(copy.title) }) {
            copy.title = base + " " + String(suffix)
            suffix += 1
        }
        try save(copy, now: now)
        return copy.id
    }

    @discardableResult
    public mutating func planMeal(_ recipeID: UUID, date: Date, servings: Int) throws -> UUID {
        let recipe = items[try index(recipeID)]
        guard !recipe.ingredients.isEmpty else {
            throw PodcastCookbookError.invalid("Add ingredients before planning this recipe")
        }
        let meal = PodcastMealPlan(recipeID: recipeID, date: date, servings: servings)
        var next = self
        next.meals.append(meal)
        next.meals.sort { $0.date < $1.date }
        try commit(next)
        return meal.id
    }

    public mutating func removeMeal(_ id: UUID) throws {
        guard meals.contains(where: { $0.id == id }) else {
            throw PodcastCookbookError.invalid("This planned meal no longer exists")
        }
        var next = self
        next.meals.removeAll { $0.id == id }
        try commit(next)
    }

    public mutating func setPantry(_ ingredient: PodcastRecipeIngredient) throws {
        var value = ingredient
        value.name = PodcastGlossaryText.clean(value.name)
        value.optional = false
        guard value.unit != .toTaste else {
            throw PodcastCookbookError.invalid("Pantry ingredients need a measured quantity")
        }
        guard value.quantity.isFinite, value.quantity >= 0 else {
            throw PodcastCookbookError.invalid("Enter a valid pantry quantity")
        }
        var next = self
        if value.quantity == 0 {
            guard !value.name.isEmpty else {
                throw PodcastCookbookError.invalid("Enter an ingredient name")
            }
            next.pantry.removeAll { $0.ingredient.shoppingKey == value.shoppingKey }
        } else {
            try value.validate()
            if let index = next.pantry.firstIndex(where: { $0.ingredient.shoppingKey == value.shoppingKey }) {
                next.pantry[index].ingredient = value
            } else {
                next.pantry.append(PodcastPantryItem(ingredient: value))
            }
        }
        try commit(next)
    }

    public mutating func removePantry(_ id: UUID) throws {
        guard pantry.contains(where: { $0.id == id }) else {
            throw PodcastCookbookError.invalid("This pantry item no longer exists")
        }
        var next = self
        next.pantry.removeAll { $0.id == id }
        try commit(next)
    }

    public var shoppingList: [PodcastShoppingItem] {
        var required: [String: PodcastShoppingItem] = [:]
        let recipes = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for meal in meals {
            guard let recipe = recipes[meal.recipeID], recipe.servings > 0 else { continue }
            let factor = Double(meal.servings) / Double(recipe.servings)
            for ingredient in recipe.ingredients where !ingredient.optional {
                let key = ingredient.shoppingKey
                let amount = ingredient.baseQuantity * factor
                if var existing = required[key] {
                    existing.quantity += amount
                    if !existing.recipes.contains(recipe.title) { existing.recipes.append(recipe.title) }
                    required[key] = existing
                } else {
                    required[key] = PodcastShoppingItem(id: key, name: ingredient.name, quantity: amount, unit: ingredient.unit.base.unit, recipes: [recipe.title])
                }
            }
        }
        for entry in pantry {
            let key = entry.ingredient.shoppingKey
            if var item = required[key] {
                item.quantity -= entry.ingredient.baseQuantity
                required[key] = item
            }
        }
        return required.values.filter { $0.unit == .toTaste || $0.quantity > 0.000_001 }.sorted {
            let order = $0.name.localizedCaseInsensitiveCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    public func isChecked(_ item: PodcastShoppingItem) -> Bool {
        guard let value = checkedShopping[item.id] else { return false }
        return abs(value - item.quantity) < 0.000_001
    }

    public mutating func toggleShopping(_ id: String) throws {
        guard let item = shoppingList.first(where: { $0.id == id }) else {
            throw PodcastCookbookError.invalid("This shopping item is no longer needed")
        }
        var next = self
        if isChecked(item) {
            next.checkedShopping.removeValue(forKey: id)
        } else {
            next.checkedShopping[id] = item.quantity
        }
        try commit(next)
    }

    public mutating func storePurchasedItems() throws {
        let purchased = shoppingList.filter { isChecked($0) && $0.unit != .toTaste }
        guard !purchased.isEmpty else {
            throw PodcastCookbookError.invalid("Check off at least one measured shopping item")
        }
        var next = self
        for item in purchased {
            let index = next.pantry.firstIndex(where: { $0.ingredient.shoppingKey == item.id })
            let current = index.map { next.pantry[$0].ingredient }
            let total = (current?.baseQuantity ?? 0) + item.quantity
            var unit = item.unit
            var quantity = total
            if total > 100_000 && item.unit == .gram {
                unit = .kilogram
                quantity = total / 1_000
            } else if total > 100_000 && item.unit == .milliliter {
                unit = .liter
                quantity = total / 1_000
            }
            let ingredient = PodcastRecipeIngredient(id: current?.id ?? UUID(), name: current?.name ?? item.name, quantity: quantity, unit: unit)
            if let index {
                next.pantry[index].ingredient = ingredient
            } else {
                next.pantry.append(PodcastPantryItem(ingredient: ingredient))
            }
        }
        try commit(next)
    }

    public mutating func recordCooking(_ recipeID: UUID, servings: Int, rating: Int, notes: String,
                                       consumePantry: Bool, mealID: UUID?, now: Date) throws {
        let position = try index(recipeID)
        guard (1...5).contains(rating) else {
            throw PodcastCookbookError.invalid("Choose a rating from 1 to 5")
        }
        let recipe = items[position]
        let scaled = try recipe.scaledIngredients(servings: servings)
        var next = self
        if let mealID {
            guard let meal = meals.first(where: { $0.id == mealID }), meal.recipeID == recipeID else {
                throw PodcastCookbookError.invalid("The planned meal does not match this recipe")
            }
            next.meals.removeAll { $0.id == mealID }
        }
        if consumePantry {
            var consumed: [String: Double] = [:]
            for ingredient in scaled where ingredient.unit != .toTaste {
                consumed[ingredient.shoppingKey, default: 0] += ingredient.baseQuantity
            }
            for index in next.pantry.indices {
                let current = next.pantry[index].ingredient
                if let amount = consumed[current.shoppingKey] {
                    let remaining = max(0, current.baseQuantity - amount)
                    next.pantry[index].ingredient = PodcastRecipeIngredient(
                        id: current.id, name: current.name, quantity: remaining / current.unit.base.factor, unit: current.unit
                    )
                }
            }
            next.pantry.removeAll { $0.ingredient.quantity <= 0.000_001 }
        }
        next.items[position].cookingHistory.append(
            PodcastCookingRecord(date: now, servings: servings, rating: rating, notes: PodcastGlossaryText.clean(notes))
        )
        next.items[position].updatedAt = now
        try commit(next)
    }

    public mutating func removeCookingRecord(_ recordID: UUID, from recipeID: UUID) throws {
        let position = try index(recipeID)
        guard items[position].cookingHistory.contains(where: { $0.id == recordID }) else {
            throw PodcastCookbookError.invalid("This cooking record no longer exists")
        }
        var next = self
        next.items[position].cookingHistory.removeAll { $0.id == recordID }
        try commit(next)
    }

    public func filtered(_ filter: PodcastRecipeFilter) -> [PodcastRecipe] {
        let terms = PodcastGlossaryText.key(filter.query).split(whereSeparator: { $0.isWhitespace }).map(String.init)
        return items.filter { recipe in
            if filter.favoritesOnly && !recipe.favorite { return false }
            if filter.uncookedOnly && !recipe.cookingHistory.isEmpty { return false }
            if let cuisine = filter.cuisine, PodcastGlossaryText.key(cuisine) != PodcastGlossaryText.key(recipe.cuisine) { return false }
            if let episode = filter.currentEpisode, !recipe.sources.contains(where: { $0.trackID == episode }) { return false }
            let text = PodcastGlossaryText.key(
                ([recipe.title, recipe.cuisine, recipe.notes] + recipe.ingredients.map(\.name) + recipe.steps + recipe.sources.flatMap { [$0.episodeTitle, $0.show] }).joined(separator: " ")
            )
            return terms.allSatisfy { text.contains($0) }
        }.sorted { a, b in
            switch filter.sort {
            case .recent:
                if a.updatedAt != b.updatedAt { return a.updatedAt > b.updatedAt }
            case .title:
                let order = a.title.localizedCaseInsensitiveCompare(b.title)
                if order != .orderedSame { return order == .orderedAscending }
            case .quickest:
                if a.minutes != b.minutes { return a.minutes < b.minutes }
            case .rating:
                if (a.averageRating ?? 0) != (b.averageRating ?? 0) { return (a.averageRating ?? 0) > (b.averageRating ?? 0) }
            }
            return a.id.uuidString < b.id.uuidString
        }
    }

    public static func markdown(_ recipes: [PodcastRecipe]) -> String {
        var lines = ["# Podcast Cookbook", ""]
        for recipe in recipes {
            lines.append("## " + PodcastGlossaryText.markdown(recipe.title.components(separatedBy: .newlines).joined(separator: " ")))
            lines.append("")
            lines.append("Servings: \(recipe.servings), time: \(recipe.minutes) minutes")
            if !recipe.cuisine.isEmpty { lines.append("Cuisine: " + PodcastGlossaryText.markdown(recipe.cuisine)) }
            lines.append("")
            lines.append("### Ingredients")
            lines.append("")
            for ingredient in recipe.ingredients { lines.append("- " + PodcastGlossaryText.markdown(ingredient.description)) }
            lines.append("")
            lines.append("### Steps")
            lines.append("")
            for (index, step) in recipe.steps.enumerated() {
                lines.append("\(index + 1). " + PodcastGlossaryText.markdown(step))
            }
            lines.append("")
            if !recipe.notes.isEmpty {
                lines.append(PodcastGlossaryText.markdown(recipe.notes))
                lines.append("")
            }
            for record in recipe.cookingHistory {
                lines.append("- Cooked: \(record.rating)/5, \(record.servings) servings. " + PodcastGlossaryText.markdown(record.notes))
            }
            for source in recipe.sources {
                lines.append("- Heard in " + PodcastGlossaryText.markdown(source.episodeTitle) + " at " + PodcastGlossaryText.timestamp(source.timestamp))
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    public var shoppingMarkdown: String {
        var lines = ["# Podcast Cookbook Shopping List", ""]
        for item in shoppingList {
            lines.append((isChecked(item) ? "- [x] " : "- [ ] ") + PodcastGlossaryText.markdown(item.description))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
