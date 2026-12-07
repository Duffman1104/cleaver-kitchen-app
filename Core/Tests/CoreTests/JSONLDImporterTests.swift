import Foundation
import Testing
@testable import Core

@Suite("JSONLDImporter")
struct JSONLDImporterTests {
    let importer = JSONLDImporter()

    @Test("NYT Cooking style: @graph, array image, HowToStep instructions")
    func nytCookingStyle() throws {
        let url = URL(string: "https://cooking.nytimes.com/recipes/123-weeknight-roast-chicken")!
        let drafts = try importer.importHTML(JSONLDFixtures.nytCookingStyle, sourceURL: url)

        #expect(drafts.count == 1)
        let draft = drafts[0]
        #expect(draft.title == "Weeknight Roast Chicken")
        #expect(draft.servings == 4)
        #expect(draft.prepMinutes == 15)
        #expect(draft.cookMinutes == 45)
        #expect(draft.totalMinutes == 60)
        #expect(draft.cuisine == "American")
        #expect(draft.tags == ["chicken", "weeknight", "roast"])
        #expect(draft.heroImageURL == URL(string: "https://example.com/chicken-1.jpg"))
        #expect(draft.sourceName == "cooking.nytimes.com")
        #expect(draft.sourceURL == url)

        #expect(draft.ingredients.count == 4)
        let salt = draft.ingredients[2]
        #expect(salt.quantity == 1.5)
        #expect(salt.unit == "tsp")
        #expect(salt.item == "kosher salt")

        #expect(draft.steps.count == 3)
        #expect(draft.steps[2].text.contains("50 to 60 minutes"))
        #expect(draft.steps[2].timers.count == 1)
        #expect(draft.steps[2].timers[0].seconds == 50 * 60)
        #expect(draft.steps[2].timers[0].rangeMaxSeconds == 60 * 60)
    }

    @Test("Serious Eats style: no @graph wrapper, HowToSection grouping")
    func seriousEatsStyle() throws {
        let drafts = try importer.importHTML(JSONLDFixtures.seriousEatsStyle, sourceURL: nil)

        #expect(drafts.count == 1)
        let draft = drafts[0]
        #expect(draft.title == "Classic Braised Short Ribs")
        #expect(draft.servings == 6)
        #expect(draft.prepMinutes == 30)
        #expect(draft.cookMinutes == 180)

        // Spec example line, verbatim, embedded in a different site's markup.
        let onion = draft.ingredients[1]
        #expect(onion.quantity == 2)
        #expect(onion.unit == "cup")
        #expect(onion.item == "yellow onion")
        #expect(onion.prep == "diced")
        #expect(onion.note == "about 1 large")

        #expect(draft.steps.count == 4)
        #expect(draft.steps[0].section == "Sear the ribs")
        #expect(draft.steps[1].section == "Sear the ribs")
        #expect(draft.steps[2].section == "Braise")
        #expect(draft.steps[3].section == "Braise")

        #expect(draft.steps[1].timers.count == 1)
        #expect(draft.steps[1].timers[0].rangeMaxSeconds == 10 * 60)

        // "2 hr 30 min" composite duration, not two separate timers.
        #expect(draft.steps[3].timers.count == 1)
        #expect(draft.steps[3].timers[0].seconds == (2 * 3600) + (30 * 60))
    }

    @Test("AllRecipes style: flat string arrays throughout")
    func allRecipesStyle() throws {
        let drafts = try importer.importHTML(JSONLDFixtures.allRecipesStyle, sourceURL: nil)

        #expect(drafts.count == 1)
        let draft = drafts[0]
        #expect(draft.servings == 4)
        #expect(draft.totalMinutes == 25)
        #expect(draft.ingredients.count == 5)

        let saltLine = draft.ingredients.last!
        #expect(saltLine.item == "Salt to taste")
        #expect(saltLine.quantity == nil)
        #expect(!saltLine.needsFallback)

        #expect(draft.steps.count == 4)
        #expect(draft.steps[0].timers[0].seconds == 9 * 60)
        #expect(draft.steps[1].timers[0].seconds == 45)
        #expect(draft.steps[2].timers[0].seconds == 10 * 60)
        #expect(draft.steps[2].timers[0].rangeMaxSeconds == 12 * 60)
        #expect(draft.steps[3].timers.isEmpty)
    }

    @Test("BBC Good Food style: single ImageObject, newline-joined instructions, nutrition present")
    func bbcGoodFoodStyle() throws {
        let drafts = try importer.importHTML(JSONLDFixtures.bbcGoodFoodStyle, sourceURL: nil)

        #expect(drafts.count == 1)
        let draft = drafts[0]
        #expect(draft.servings == 8)
        #expect(draft.prepMinutes == 20)
        #expect(draft.cookMinutes == 40)
        #expect(draft.heroImageURL == URL(string: "https://example.com/pudding.jpg"))

        // Newline-delimited single-string instructions split into 3 steps.
        #expect(draft.steps.count == 3)
        #expect(draft.steps[2].timers.count == 1)
        #expect(draft.steps[2].timers[0].seconds == 3 * 60)
    }

    @Test("messy blog markup with only the bare minimum fields doesn't crash")
    func messyBlogStyle() throws {
        let drafts = try importer.importHTML(JSONLDFixtures.messyBlogStyle, sourceURL: nil)

        #expect(drafts.count == 1)
        let draft = drafts[0]
        #expect(draft.title == "Grandma's Banana Bread")
        #expect(draft.servings == nil)
        #expect(draft.prepMinutes == nil)
        #expect(draft.ingredients.count == 3)
        #expect(draft.steps.count == 3)
        #expect(draft.steps[2].timers[0].seconds == 3600)
    }

    @Test("HTML markup and entities embedded in text fields are stripped, not shown raw")
    func htmlMarkupInTextFieldsIsStripped() throws {
        let drafts = try importer.importHTML(JSONLDFixtures.htmlMarkupInTextFields, sourceURL: nil)

        #expect(drafts.count == 1)
        let draft = drafts[0]

        #expect(draft.title == "Parsley Mashed Potatoes")

        // <strong> stripped but its text kept; &nbsp;&nbsp; decoded and the
        // resulting trailing whitespace trimmed rather than left dangling.
        #expect(draft.summary == "Mashed potatoes get an upgrade with the addition of herby, garlicky gremolata.")

        #expect(draft.ingredients[0].item == "Russet potatoes")

        #expect(draft.steps.count == 2)
        let step = draft.steps[1]
        #expect(step.text == "Mash the potato with a masher to desired smoothness. Stir in the Parsley Gremolata. Taste for seasoning, then serve warm.")
        #expect(!step.text.contains("<"))
        #expect(!step.text.contains("strong"))
        #expect(!step.text.contains("href"))
    }

    @Test("page with no JSON-LD throws noRecipeFound so the caller can fall back to the LLM extractor")
    func noStructuredDataThrows() {
        #expect(throws: ImportError.noRecipeFound) {
            try importer.importHTML(JSONLDFixtures.noStructuredData, sourceURL: nil)
        }
    }

    @Test("importedRaw retains the original JSON-LD node for re-parsing")
    func importedRawRoundTrips() throws {
        let drafts = try importer.importHTML(JSONLDFixtures.seriousEatsStyle, sourceURL: nil)
        let raw = try #require(drafts[0].importedRaw)
        let json = try JSONSerialization.jsonObject(with: raw) as? [String: Any]
        #expect(json?["name"] as? String == "Classic Braised Short Ribs")
    }
}
