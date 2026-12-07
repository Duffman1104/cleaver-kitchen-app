import XCTest
@testable import Core

/// Synthetic Vision output: text plus top-left normalized boxes, laid out
/// like the real cookbook photos (two- and three-column, slightly skewed).
private struct Page {
    var lines: [OCRLine] = []
    /// `skew` shifts x by skew*y so columns lean like a photo taken at an angle.
    var skew = 0.0
    mutating func add(_ text: String, x: Double, w: Double, y: Double, h: Double = 0.014) {
        let dx = skew * y
        lines.append(OCRLine(text: text, minX: x + dx, maxX: x + w + dx, minY: y, maxY: y + h))
    }
    /// Column of lines at a fixed pitch.
    mutating func column(_ texts: [String], x: Double, w: Double, y: Double, pitch: Double = 0.022) {
        for (i, t) in texts.enumerated() { add(t, x: x, w: w, y: y + Double(i) * pitch) }
    }
    /// Vision's default order: sorted by row.
    var interleavedText: String { lines.sorted { $0.minY < $1.minY }.map(\.text).joined(separator: "\n") }
}

private func potatoPage() -> Page {
    var p = Page()
    p.skew = 0.01
    p.add("Crop", x: 0.75, w: 0.1, y: 0.03)
    for (i, t) in [",", "h", "v", "s", "o.", "re", "a-", "e,", "ng", "ng", "t's", "th", "ol-"].enumerated() {
        p.add(t, x: 0.0, w: 0.03, y: 0.66 + Double(i) * 0.02)
    }
    p.add("8 medium Yukon gold potatoes,", x: 0.08, w: 0.37, y: 0.283)
    p.add("peeled if desired", x: 0.08, w: 0.22, y: 0.298)
    p.add("4 garlic cloves, smashed", x: 0.08, w: 0.3, y: 0.32)
    p.add("1 teaspoon kosher salt", x: 0.08, w: 0.27, y: 0.342)
    p.add("Freshly ground pepper", x: 0.08, w: 0.27, y: 0.364)
    p.add("¾ cup whole milk or heavy cream", x: 0.08, w: 0.39, y: 0.39)
    p.add("½ cup grated Parmesan cheese", x: 0.53, w: 0.34, y: 0.29)
    p.add("2 tablespoons mascarpone cheese", x: 0.53, w: 0.36, y: 0.311)
    p.add("6 tablespoons salted butter", x: 0.53, w: 0.31, y: 0.335)
    p.add("1 tablespoon chopped fresh sage", x: 0.53, w: 0.35, y: 0.356)
    p.add("leaves", x: 0.53, w: 0.07, y: 0.37)
    let steps = [
        "1. In the pressure cooker pot, combine the potatoes, garlic, salt, and a",
        "pinch of pepper, and cover with 3 to 4 cups of water to submerge the",
        "potatoes.",
        "2. Lock the lid in place and cook on high pressure for 10 minutes. Quick",
        "or natural release, then open when the pressure subsides. Drain the",
        "potatoes and add them back to the pressure cooker pot. Add the milk",
        "and mash, using a potato masher or a hand mixer, until smooth and",
        "creamy. Stir in the Parmesan and mascarpone until combined.",
        "3. Meanwhile, in a small skillet, melt the butter over medium heat until",
        "just browned, whisking the browned bits off the bottom of the pan,",
        "about 3 minutes. Stir in the sage and cook until fragrant, about",
        "30 seconds. Pour the browned butter into the warm mashed potatoes",
        "and stir to combine. Taste and add more salt and pepper as needed.",
    ]
    p.column(steps, x: 0.09, w: 0.78, y: 0.425, pitch: 0.016)
    p.add("12", x: 0.45, w: 0.03, y: 0.92)
    return p
}

private func curryPage() -> Page {
    var p = Page()
    p.skew = -0.012
    p.column(["SAUCY", "COCONUT", "AND", "CHICKPEA", "CURRY"], x: 0.15, w: 0.2, y: 0.05, pitch: 0.034)
    p.add("............", x: 0.2, w: 0.08, y: 0.225)
    p.add("SERVES: 4", x: 0.2, w: 0.09, y: 0.236)
    p.add("............", x: 0.2, w: 0.08, y: 0.25)
    p.add("PREP TIME: 15 minutes", x: 0.15, w: 0.16, y: 0.273)
    p.add("COOK TIME: about 20 minutes", x: 0.13, w: 0.2, y: 0.288)
    p.add("TOTAL TIME: 35 minutes", x: 0.14, w: 0.17, y: 0.303)
    let head = [
        "Extra-saucy curries are something", "everyone should know how to make. Not",
        "only are they healthy, they're also quick", "and easy to put together and mostly use",
        "stuff you probably have in your pantry. I", "want you to think of this recipe as more",
        "of a curry base of chickpeas, spices,", "curry paste, and coconut milk. I encour-",
        "age you to get creative and add your", "favorite vegetables. During the fall and",
        "winter months, broccoli is my go-to. In", "the spring, I might use a mix of aspara-",
        "gus and green peas. And in the summer,", "fresh zucchini and sweet corn are both",
        "unexpected and delicious in this curry.", "There's a ton of room to play with in this",
        "ecipe, so have fun and adapt it to your", "vn personal taste.",
    ]
    p.column(head, x: 0.02, w: 0.35, y: 0.345, pitch: 0.023)
    let mid: [(String, Double)] = [
        ("8 ounces vermicelli noodles", 0.04), ("4 tablespoons extra-virgin olive oil", 0.064),
        ("2 (14-ounce) cans chickpeas,", 0.083), ("drained and rinsed", 0.097),
        ("1 tablespoon yellow curry powder", 0.118), ("1 medium sweet onion, diced", 0.138),
        ("Kosher salt and freshly", 0.16), ("ground pepper", 0.174),
        ("2 garlic cloves, minced or grated", 0.195), ("1 (1-inch) piece of fresh ginger,", 0.216),
        ("peeled and grated", 0.23), ("¼ cup Thai red curry paste", 0.254),
    ]
    for (t, y) in mid { p.add(t, x: 0.45, w: 0.24, y: y) }
    let right: [(String, Double)] = [
        ("2 (14-ounce) cans full-fat", 0.04), ("unsweetened coconut milk", 0.056),
        ("2 teaspoons honey", 0.075), ("1 medium head of broccoli,", 0.097), ("broken into florets", 0.11),
        ("Zest and juice of 1 lime", 0.13), ("¼ cup fresh cilantro,", 0.152), ("roughly chopped", 0.166),
        ("¼ cup fresh basil leaves,", 0.188), ("roughly chopped", 0.202), ("2 ounces crumbled goat cheese", 0.225),
        ("1 jalapeño pepper, seeded and", 0.247), ("sliced, for serving", 0.262), ("2 green onions, sliced, for serving", 0.288),
    ]
    for (t, y) in right { p.add(t, x: 0.73, w: 0.25, y: y) }
    let steps = [
        "1. Cook the noodles according to the package directions. Drain and", "set aside.",
        "2. Heat a large saucepan over medium-high heat. Add 2 tablespoons of",
        "the olive oil, the chickpeas, curry powder, onion, and a pinch each of",
        "salt and pepper. Cook, stirring often, until the chickpeas are crisp,",
        "about 5 minutes. Add the remaining 2 tablespoons of olive oil and",
        "the garlic and ginger. Cook until fragrant, about 3 minutes more. Stir",
        "in the curry paste and cook until fragrant, about 1 minute more.",
        "3. Add the coconut milk, honey, broccoli, and 1 cup of water and stir to",
        "combine. Bring the curry to a boil and cook until the sauce thickens",
        "slightly, about 10 minutes. Remove the pan from the heat and stir in",
        "the lime zest, lime juice, cilantro, and basil.",
        "4. Divide the noodles among four bowls. Ladle the curry over the top",
        "the noodles, sprinkle with goat cheese and top with the jalapeño",
        "green onions.",
        "5. Store any leftovers refrigerated in an airtight container for up to",
        "3 days.",
    ]
    p.column(steps, x: 0.43, w: 0.56, y: 0.32, pitch: 0.024)
    p.add(".......", x: 0.42, w: 0.05, y: 0.73)
    p.column([
        "If you are reheating leftovers for lunch or dinner the following day, it migh",
        "necessary to add a little water to thin the curry, as it tends to thicken slig",
        "once it hits the fridge.",
    ], x: 0.42, w: 0.57, y: 0.75, pitch: 0.016)
    return p
}

final class PhotoRecipeTextTests: XCTestCase {
    func testPotatoTwoColumnFromBoxes() {
        let d = PhotoRecipeText.draft(fromLines: potatoPage().lines)
        XCTAssertEqual(d.ingredients.count, 9, d.ingredients.map(\.originalText).joined(separator: " | "))
        XCTAssertEqual(d.steps.count, 3, d.steps.map(\.text).joined(separator: " | "))
        XCTAssertEqual(d.ingredients.map(\.originalText), [
            "8 medium Yukon gold potatoes, peeled if desired", "4 garlic cloves, smashed", "1 teaspoon kosher salt",
            "Freshly ground pepper", "3/4 cup whole milk or heavy cream", "1/2 cup grated Parmesan cheese",
            "2 tablespoons mascarpone cheese", "6 tablespoons salted butter", "1 tablespoon chopped fresh sage leaves",
        ])
        XCTAssertTrue(d.steps[0].text.hasPrefix("In the pressure cooker pot"))
        XCTAssertTrue(d.steps[2].text.hasSuffix("as needed."))
        XCTAssertFalse(d.steps.contains { $0.text.contains("Crop") || $0.text == "12" })
    }

    func testPotatoInterleavedTextStillCounts() {
        let d = PhotoRecipeText.draft(fromText: potatoPage().interleavedText)
        XCTAssertEqual(d.ingredients.count, 9)
        XCTAssertEqual(d.steps.count, 3)
    }

    func testCurryThreeColumnFromBoxes() {
        let d = PhotoRecipeText.draft(fromLines: curryPage().lines)
        XCTAssertEqual(d.title, "Saucy Coconut and Chickpea Curry")
        XCTAssertEqual(d.servings, 4)
        XCTAssertEqual(d.prepMinutes, 15)
        XCTAssertEqual(d.cookMinutes, 20)
        XCTAssertEqual(d.totalMinutes, 35)
        XCTAssertEqual(d.ingredients.count, 18, d.ingredients.map(\.originalText).joined(separator: " | "))
        XCTAssertEqual(d.steps.count, 5, d.steps.map(\.text).joined(separator: " | "))
        let raws = d.ingredients.map(\.originalText)
        XCTAssertEqual(raws.first, "8 ounces vermicelli noodles")
        XCTAssertTrue(raws.contains("2 (14-ounce) cans chickpeas, drained and rinsed"))
        XCTAssertTrue(raws.contains("1 (1-inch) piece of fresh ginger, peeled and grated"))
        XCTAssertTrue(raws.contains("Kosher salt and freshly ground pepper"))
        XCTAssertTrue(raws.contains("2 (14-ounce) cans full-fat unsweetened coconut milk"))
        XCTAssertTrue(raws.contains("1 jalapeño pepper, seeded and sliced, for serving"))
        XCTAssertEqual(raws.last, "2 green onions, sliced, for serving")
        XCTAssertEqual(d.steps[4].text, "Store any leftovers refrigerated in an airtight container for up to 3 days.")
        XCTAssertTrue(d.summary?.hasPrefix("Extra-saucy curries") ?? false)
        XCTAssertTrue(d.summary?.contains("I encourage you") ?? false)
        XCTAssertTrue(d.notes?.contains("If you are reheating leftovers") ?? false)
        XCTAssertFalse(d.notes?.contains("Extra-saucy curries") ?? false)
        XCTAssertFalse(d.steps.contains { $0.text.contains("reheating") })
        let chickpeas = d.ingredients.first { $0.originalText.hasPrefix("2 (14-ounce) cans chickpeas") }
        XCTAssertEqual(chickpeas?.quantity, 2)
    }

    func testCurryTipSplitByGapWhenRuleIsMissing() {
        var p = curryPage()
        p.lines.removeAll { $0.text == "......." }
        let d = PhotoRecipeText.draft(fromLines: p.lines)
        XCTAssertEqual(d.steps.count, 5)
        XCTAssertTrue(d.steps[4].text.hasSuffix("3 days."))
        XCTAssertTrue(d.notes?.hasPrefix("If you are reheating leftovers") ?? false)
    }

    func testSingleColumnNoHeaders() {
        var p = Page()
        p.column([
            "Simple Pancakes", "1 cup flour", "2 tablespoons sugar", "1 egg", "1 cup milk", "Pinch of salt",
            "1. Whisk the dry ingredients together in a large bowl.", "2. Add the egg and milk and stir",
            "until just combined.", "3. Cook on a hot griddle until golden.", "7",
        ], x: 0.1, w: 0.7, y: 0.1)
        let d = PhotoRecipeText.draft(fromLines: p.lines)
        XCTAssertEqual(d.title, "Simple Pancakes")
        XCTAssertEqual(d.ingredients.count, 5)
        XCTAssertEqual(d.steps.map(\.text), [
            "Whisk the dry ingredients together in a large bowl.", "Add the egg and milk and stir until just combined.",
            "Cook on a hot griddle until golden.",
        ])
    }

    func testHeaderBasedUnnumbered() {
        let text = """
        Garlic Bread
        Serves 6
        Ingredients
        1 baguette
        ½ cup butter, softened
        3 garlic cloves, minced
        Flaky salt
        Method
        Heat the oven to 400°F.
        Mix the butter and garlic and spread over the bread.
        Bake for 10 minutes until crisp.
        """
        let d = PhotoRecipeText.draft(fromText: text)
        XCTAssertEqual(d.title, "Garlic Bread")
        XCTAssertEqual(d.servings, 6)
        XCTAssertEqual(d.ingredients.map(\.originalText), ["1 baguette", "1/2 cup butter, softened", "3 garlic cloves, minced", "Flaky salt"])
        XCTAssertEqual(d.steps.count, 3)
    }

    func testNormalizeFractionsAndNoise() {
        XCTAssertEqual(PhotoRecipeText.normalizeFractions("1½ cups"), "1 1/2 cups")
        XCTAssertEqual(PhotoRecipeText.normalizeFractions("¾ cup"), "3/4 cup")
        XCTAssertTrue(PhotoRecipeText.isNoise("Crop"))
        XCTAssertTrue(PhotoRecipeText.isNoise("124"))
        XCTAssertFalse(PhotoRecipeText.isNumberedStep("1.5 cups stock"))
        XCTAssertEqual(PhotoRecipeText.meta("COOK TIME: about 1 hour 10 minutes")?.cook, 70)
    }
}
