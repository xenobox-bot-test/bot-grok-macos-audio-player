import Foundation
import XCTest
@testable import AudioPlayerCore

final class PodcastCookbookTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    private func source(_ trackID: UUID = UUID(), time: TimeInterval = 30) -> PodcastGlossarySource {
        PodcastGlossarySource(trackID: trackID, episodeTitle: "Food Hour", show: "Daily Kitchen", timestamp: time)
    }

    private func recipe(_ title: String = "Tomato Soup", source: PodcastGlossarySource? = nil) throws -> PodcastRecipe {
        PodcastRecipe(
            title: title, cuisine: "Italian", servings: 2, minutes: 25,
            ingredients: try PodcastCookbookText.parseIngredients("500 g | tomatoes\n1 cup | stock\nto taste | salt\n10 g | basil | optional"),
            steps: ["Chop tomatoes", "Simmer for 20 minutes"],
            sources: [source ?? self.source()], createdAt: date
        )
    }

    func testIngredientParsingAndScaling() throws {
        let parsed = try PodcastCookbookText.parseIngredients("1/2 cup | milk\n  \n2 tbsp | oil | optional\nto taste | pepper")
        XCTAssertEqual(parsed.count, 3)
        XCTAssertEqual(parsed[0].quantity, 0.5)
        XCTAssertEqual(parsed[0].baseQuantity, 120)
        XCTAssertTrue(parsed[1].optional)
        XCTAssertEqual(parsed[2].unit, .toTaste)
        let value = try recipe()
        let scaled = try value.scaledIngredients(servings: 6)
        XCTAssertEqual(scaled[0].quantity, 1_500)
        XCTAssertEqual(scaled[2].quantity, 0)
        XCTAssertThrowsError(try value.scaledIngredients(servings: 0))
        let reparsed = try PodcastCookbookText.parseIngredients(value.ingredients.map(\.editableLine).joined(separator: "\n"))
        XCTAssertEqual(reparsed.map(\.description), value.ingredients.map(\.description))
    }

    func testInvalidIngredientLines() {
        for text in ["flour", "0 g | flour", "-2 g | flour", "1/0 cup | milk", "2 unknown | flour", "nan g | flour", "2 g | ", "2 g | flour | extra"] {
            XCTAssertThrowsError(try PodcastCookbookText.parseIngredients(text), text)
        }
    }

    func testSaveDuplicateAndDeleteCascade() throws {
        var state = PodcastCookbookState()
        let first = try recipe("  Tomato Soup  ")
        try state.save(first, now: date)
        XCTAssertEqual(state.items[0].title, "Tomato Soup")
        XCTAssertThrowsError(try state.save(recipe("TOMATO SOUP"), now: date))
        let copy = try state.duplicate(first.id, now: date)
        let secondCopy = try state.duplicate(first.id, now: date)
        XCTAssertEqual(state.items.first(where: { $0.id == copy })?.title, "Tomato Soup Copy")
        XCTAssertEqual(state.items.first(where: { $0.id == secondCopy })?.title, "Tomato Soup Copy 2")
        _ = try state.planMeal(first.id, date: date, servings: 2)
        _ = try state.planMeal(copy, date: date, servings: 2)
        try state.remove(first.id)
        XCTAssertEqual(state.meals.map(\.recipeID), [copy])
        XCTAssertThrowsError(try state.remove(first.id))
        XCTAssertNoThrow(try state.validate())
    }

    func testShoppingCombinesUnitsAndSubtractsPantry() throws {
        var state = PodcastCookbookState()
        let first = try recipe()
        let second = PodcastRecipe(
            title: "Tomato Salad", servings: 1,
            ingredients: [
                PodcastRecipeIngredient(name: "Tomatoes", quantity: 0.25, unit: .kilogram),
                PodcastRecipeIngredient(name: "tomatoes", quantity: 2, unit: .piece)
            ],
            sources: [source()], createdAt: date
        )
        try state.save(first, now: date)
        try state.save(second, now: date)
        _ = try state.planMeal(first.id, date: date, servings: 4)
        _ = try state.planMeal(second.id, date: date, servings: 1)
        try state.setPantry(PodcastRecipeIngredient(name: "TOMATOES", quantity: 250, unit: .gram))
        let list = state.shoppingList
        let tomatoes = try XCTUnwrap(list.first { $0.id == "tomatoes|gram" })
        XCTAssertEqual(tomatoes.quantity, 1_000, accuracy: 0.001)
        XCTAssertEqual(tomatoes.description, "1 kg tomatoes")
        XCTAssertEqual(tomatoes.recipes, ["Tomato Soup", "Tomato Salad"])
        XCTAssertEqual(list.first { $0.id == "tomatoes|piece" }?.quantity, 2)
        XCTAssertFalse(list.contains { $0.name == "basil" })
        XCTAssertTrue(list.contains { $0.unit == .toTaste })
    }

    func testShoppingChecksResetAndPurchasesMoveToPantry() throws {
        var state = PodcastCookbookState()
        let value = try recipe()
        try state.save(value, now: date)
        _ = try state.planMeal(value.id, date: date, servings: 2)
        try state.toggleShopping("tomatoes|gram")
        try state.toggleShopping("stock|milliliter")
        _ = try state.planMeal(value.id, date: date, servings: 2)
        XCTAssertNil(state.checkedShopping["tomatoes|gram"])
        try state.toggleShopping("tomatoes|gram")
        try state.storePurchasedItems()
        XCTAssertEqual(state.pantry.count, 1)
        XCTAssertEqual(state.pantry[0].ingredient.baseQuantity, 1_000)
        XCTAssertFalse(state.shoppingList.contains { $0.id == "tomatoes|gram" })
        XCTAssertThrowsError(try state.storePurchasedItems())
        try state.removePantry(state.pantry[0].id)
        XCTAssertTrue(state.shoppingList.contains { $0.id == "tomatoes|gram" })
    }

    func testCookingConsumesPantryAndCompletesMeal() throws {
        var state = PodcastCookbookState()
        let value = try recipe()
        try state.save(value, now: date)
        let meal = try state.planMeal(value.id, date: date, servings: 4)
        try state.setPantry(PodcastRecipeIngredient(name: "tomatoes", quantity: 2, unit: .kilogram))
        try state.setPantry(PodcastRecipeIngredient(name: "stock", quantity: 100, unit: .milliliter))
        try state.recordCooking(value.id, servings: 4, rating: 4, notes: "  Add pepper  ", consumePantry: true, mealID: meal, now: date)
        XCTAssertTrue(state.meals.isEmpty)
        XCTAssertEqual(state.pantry.count, 1)
        XCTAssertEqual(state.pantry[0].ingredient.baseQuantity, 1_000)
        XCTAssertEqual(state.items[0].cookingHistory.first?.notes, "Add pepper")
        XCTAssertEqual(state.items[0].averageRating, 4)

        var edited = value
        edited.notes = "Updated"
        try state.save(edited, now: date)
        XCTAssertEqual(state.items[0].cookingHistory.count, 1)
        let record = try XCTUnwrap(state.items[0].cookingHistory.first)
        try state.removeCookingRecord(record.id, from: value.id)
        XCTAssertNil(state.items[0].averageRating)
    }

    func testFailedChangesLeaveStateUnchanged() throws {
        var state = PodcastCookbookState()
        let first = try recipe()
        let second = try recipe("Other Soup")
        try state.save(first, now: date)
        try state.save(second, now: date)
        let meal = try state.planMeal(first.id, date: date, servings: 2)
        let before = state
        XCTAssertThrowsError(try state.recordCooking(second.id, servings: 2, rating: 3, notes: "", consumePantry: true, mealID: meal, now: date))
        XCTAssertThrowsError(try state.recordCooking(first.id, servings: 2, rating: 6, notes: "", consumePantry: true, mealID: meal, now: date))
        XCTAssertThrowsError(try state.planMeal(first.id, date: date, servings: 101))
        XCTAssertThrowsError(try state.setPantry(PodcastRecipeIngredient(name: "salt", quantity: 0, unit: .toTaste)))
        XCTAssertEqual(state, before)
    }

    func testFilteringSortingAndExports() throws {
        var state = PodcastCookbookState()
        let episode = UUID()
        var first = try recipe("Tomato Soup", source: source(episode))
        first.favorite = true
        var second = try recipe("Apple Pie")
        second.cuisine = "American"
        second.minutes = 60
        second.ingredients = [PodcastRecipeIngredient(name: "apple", quantity: 3, unit: .piece)]
        try state.save(first, now: date)
        try state.save(second, now: date.addingTimeInterval(1))
        try state.recordCooking(first.id, servings: 2, rating: 5, notes: "", consumePantry: false, mealID: nil, now: date)

        var filter = PodcastRecipeFilter()
        XCTAssertEqual(state.filtered(filter).map(\.id), [second.id, first.id])
        filter.query = "italian tomatoes"
        XCTAssertEqual(state.filtered(filter).map(\.id), [first.id])
        filter = PodcastRecipeFilter()
        filter.uncookedOnly = true
        XCTAssertEqual(state.filtered(filter).map(\.id), [second.id])
        filter = PodcastRecipeFilter()
        filter.favoritesOnly = true
        filter.currentEpisode = episode
        filter.cuisine = "italian"
        XCTAssertEqual(state.filtered(filter).map(\.id), [first.id])
        filter = PodcastRecipeFilter()
        filter.sort = .title
        XCTAssertEqual(state.filtered(filter).map(\.id), [second.id, first.id])
        filter.sort = .quickest
        XCTAssertEqual(state.filtered(filter).first?.id, first.id)
        filter.sort = .rating
        XCTAssertEqual(state.filtered(filter).first?.id, first.id)

        let markdown = PodcastCookbookState.markdown([first])
        XCTAssertTrue(markdown.contains("## Tomato Soup"))
        XCTAssertTrue(markdown.contains("1. Chop tomatoes"))
        XCTAssertTrue(markdown.contains("Food Hour at 0:30"))
        _ = try state.planMeal(first.id, date: date, servings: 2)
        try state.toggleShopping("tomatoes|gram")
        XCTAssertTrue(state.shoppingMarkdown.contains("- [x] 500 g tomatoes"))
    }

    func testPersistenceAndInvalidReferences() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = StudyFileStore<PodcastCookbookState>(fileURL: directory.appendingPathComponent("cookbook.json"))
        var state = PodcastCookbookState()
        let value = try recipe()
        try state.save(value, now: date)
        _ = try state.planMeal(value.id, date: date, servings: 2)
        try store.save(state)
        XCTAssertEqual(try store.load(), state)
        var invalid = state
        invalid.items = []
        XCTAssertThrowsError(try store.save(invalid))
        XCTAssertEqual(try store.load(), state)
        invalid = state
        invalid.version = 2
        XCTAssertThrowsError(try invalid.validate())
        invalid = state
        invalid.items[0].sources = []
        XCTAssertThrowsError(try invalid.validate())
    }
}
