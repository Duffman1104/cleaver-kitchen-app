import Foundation
import Testing
@testable import Core

@Suite("Custom meal plan entries")
struct CustomMealPlanTests {
    @Test("Blank titles are rejected")
    func blankTitleRejected() {
        #expect(CustomMealPlan.makeItem(title: "") == nil)
        #expect(CustomMealPlan.makeItem(title: "   \n\t") == nil)
        #expect(!CustomMealPlan.isValidTitle(" "))
    }

    @Test("Titles and notes are trimmed")
    func trimsFields() {
        let item = CustomMealPlan.makeItem(title: "  Pizza  ", note: "  Order at 6  ", course: .main)
        #expect(item?.customTitle == "Pizza")
        #expect(item?.note == "Order at 6")
        #expect(item?.isCustom == true)
        #expect(item?.recipeID == nil)
        #expect(item?.course == .main)
    }

    @Test("A blank note is stored as nil")
    func blankNoteNil() {
        let item = CustomMealPlan.makeItem(title: "Leftovers", note: "   ")
        #expect(item?.note == nil)
    }

    @Test("Quick suggestions cover the requested cases")
    func suggestions() {
        let titles = CustomMealPlan.suggestionTitles
        #expect(titles.contains("Pizza"))
        #expect(titles.contains("Taco Tuesday"))
        #expect(titles.contains("Eat out"))
        #expect(titles.contains("Leftovers"))
        #expect(titles.count >= 4)
        #expect(Set(titles).count == titles.count)
    }

    @Test("Display title prefers a live recipe, then the custom title")
    func displayTitle() {
        let custom = CustomMealPlan.makeItem(title: "Pizza")!
        #expect(CustomMealPlan.displayTitle(for: custom, recipeTitle: nil) == "Pizza")
        #expect(CustomMealPlan.displayTitle(for: custom, recipeTitle: "Homemade Pizza") == "Homemade Pizza")

        let linked = MealPlanItem(recipeID: UUID(), course: .main, customTitle: "Pizza")
        #expect(CustomMealPlan.displayTitle(for: linked, recipeTitle: "Sheet-Pan Pizza") == "Sheet-Pan Pizza")
        #expect(CustomMealPlan.displayTitle(for: linked, recipeTitle: nil) == "Pizza")

        let removed = MealPlanItem(recipeID: UUID(), course: .main)
        #expect(CustomMealPlan.displayTitle(for: removed, recipeTitle: nil) == nil)
    }

    @Test("Display title can resolve from an id map, skipping missing recipes")
    func displayTitleFromMap() {
        let recipeID = UUID()
        let titles = [recipeID: "Roast Chicken"]
        let planned = MealPlanItem(recipeID: recipeID, course: .main)
        let missing = MealPlanItem(recipeID: UUID(), course: .side)
        let custom = CustomMealPlan.makeItem(title: "Taco Tuesday", course: .main)!
        #expect(CustomMealPlan.displayTitle(for: planned, recipeTitles: titles) == "Roast Chicken")
        #expect(CustomMealPlan.displayTitle(for: missing, recipeTitles: titles) == nil)
        #expect(CustomMealPlan.displayTitle(for: custom, recipeTitles: titles) == "Taco Tuesday")
    }

    @Test("Duplicates match recipe+course or custom title+course, ignoring case")
    func duplicates() {
        let r1 = UUID()
        let existing = [
            MealPlanItem(recipeID: r1, course: .main),
            CustomMealPlan.makeItem(title: "Pizza", course: .main)!,
        ]
        #expect(CustomMealPlan.isDuplicate(MealPlanItem(recipeID: r1, course: .main), of: existing))
        #expect(!CustomMealPlan.isDuplicate(MealPlanItem(recipeID: r1, course: .side), of: existing))
        #expect(CustomMealPlan.isDuplicate(CustomMealPlan.makeItem(title: " pizza ", course: .main)!, of: existing))
        #expect(!CustomMealPlan.isDuplicate(CustomMealPlan.makeItem(title: "Pizza", course: .other)!, of: existing))
        #expect(!CustomMealPlan.isDuplicate(CustomMealPlan.makeItem(title: "Taco Tuesday", course: .main)!, of: existing))
    }

    @Test("Linking a recipe keeps the custom title and can be undone")
    func linkAndUnlink() {
        let recipeID = UUID()
        let custom = CustomMealPlan.makeItem(title: "Pizza", note: "Thin crust", course: .main)!
        let linked = CustomMealPlan.linking(custom, to: recipeID)
        #expect(linked.recipeID == recipeID)
        #expect(linked.isCustom == false)
        #expect(linked.customTitle == "Pizza")
        #expect(linked.note == "Thin crust")
        #expect(linked.id == custom.id)
        let undone = CustomMealPlan.unlinking(linked)
        #expect(undone.isCustom)
        #expect(undone.customTitle == "Pizza")
        #expect(undone.note == "Thin crust")
    }

    @Test("Shopping skips custom entries and unknown recipe ids")
    func shoppableIDs() {
        let r1 = UUID(), r2 = UUID(), gone = UUID()
        let items = [
            MealPlanItem(recipeID: r1, course: .main),
            CustomMealPlan.makeItem(title: "Eat out", course: .main)!,
            MealPlanItem(recipeID: r2, course: .side),
            MealPlanItem(recipeID: r1, course: .other),
            MealPlanItem(recipeID: gone, course: .dessert),
        ]
        #expect(CustomMealPlan.shoppableRecipeIDs(in: items) == [r1, r2, gone])
        #expect(CustomMealPlan.shoppableRecipeIDs(in: items, knownIDs: [r1, r2]) == [r1, r2])
        #expect(CustomMealPlan.shoppableRecipeIDs(in: [CustomMealPlan.makeItem(title: "Leftovers")!]).isEmpty)
    }

    @Test("Legacy encoded items (required recipeID, no new keys) still decode")
    func legacyDecoding() throws {
        let id = UUID(), recipeID = UUID()
        let legacy = Data("""
        {"id":"\(id.uuidString)","recipeID":"\(recipeID.uuidString)","course":"main"}
        """.utf8)
        let item = try JSONDecoder().decode(MealPlanItem.self, from: legacy)
        #expect(item.id == id)
        #expect(item.recipeID == recipeID)
        #expect(item.course == .main)
        #expect(item.customTitle == nil)
        #expect(item.note == nil)
        #expect(!item.isCustom)
    }

    @Test("A custom item round-trips and leaves recipeID absent")
    func customRoundTrip() throws {
        let item = CustomMealPlan.makeItem(title: "Taco Tuesday", note: "Crunchy shells", course: .main)!
        let data = try JSONEncoder().encode(item)
        let decoded = try JSONDecoder().decode(MealPlanItem.self, from: data)
        #expect(decoded == item)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        #expect(object?["recipeID"] == nil)
        #expect(object?["customTitle"] as? String == "Taco Tuesday")
        #expect(object?["note"] as? String == "Crunchy shells")
    }

    @Test("Copying an item keeps fields and assigns a new id")
    func copying() {
        let original = CustomMealPlan.makeItem(title: "Pizza", note: "Pickup", course: .other)!
        let copy = original.copying()
        #expect(copy.id != original.id)
        #expect(copy.customTitle == original.customTitle)
        #expect(copy.note == original.note)
        #expect(copy.course == original.course)
        #expect(copy.recipeID == original.recipeID)
    }

    @Test("Merging iCloud day copies keeps custom entries and does not collide on nil recipeID")
    func mergeCustomItems() {
        let r1 = UUID()
        let pizza = CustomMealPlan.makeItem(title: "Pizza", course: .main)!
        let tacos = CustomMealPlan.makeItem(title: "Taco Tuesday", course: .main)!
        let pizzaAgain = CustomMealPlan.makeItem(title: "pizza", course: .main)!
        let lists: [[MealPlanItem]] = [
            [MealPlanItem(recipeID: r1, course: .side), pizza],
            [pizzaAgain, tacos, MealPlanItem(recipeID: r1, course: .side)],
        ]
        let merged = CustomMealPlan.mergedItems(lists)
        #expect(merged.count == 3)
        #expect(merged[0].recipeID == r1)
        #expect(merged[1].customTitle == "Pizza")
        #expect(merged[2].customTitle == "Taco Tuesday")
    }
}
