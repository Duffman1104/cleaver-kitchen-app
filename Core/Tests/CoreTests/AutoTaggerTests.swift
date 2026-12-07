import Testing
@testable import Core

@Suite struct AutoTaggerTests {
    private func tags(
        _ title: String,
        ingredients: [String] = [],
        steps: [String] = [],
        prep: Int? = nil,
        cook: Int? = nil,
        total: Int? = nil,
        userTags: [String] = [],
        course: String? = nil,
        summary: String? = nil
    ) -> Set<AutoTag> {
        Set(AutoTagger.tags(for: AutoTagInput(
            title: title, summary: summary, ingredients: ingredients, steps: steps,
            prepMinutes: prep, cookMinutes: cook, totalMinutes: total, userTags: userTags, course: course
        )))
    }

    // MARK: Cuisine

    @Test func testCuisineNamedInTitle() {
        #expect(tags("Korean Beef Bowls").contains(.korean))
        #expect(tags("Easy Thai Basil Chicken").contains(.thai))
        #expect(tags("Pollo a la Mexicana").contains(.mexican))
    }

    @Test func testCuisineFromDishName() {
        #expect(tags("Chicken Enchiladas").contains(.mexican))
        #expect(tags("Spaghetti Carbonara").contains(.italian))
        #expect(tags("Pad Thai").contains(.thai))
        #expect(tags("Shrimp Pho").contains(.vietnamese))
        #expect(tags("Chicken Tikka Masala").contains(.indian))
        #expect(tags("Seafood Gumbo").contains(.cajun))
        #expect(tags("Falafel Wraps").contains(.middleEastern))
    }

    @Test func testNamedCuisineBeatsDishWords() {
        // "Korean tacos" is Korean, not Mexican.
        let result = tags("Korean BBQ Tacos")
        #expect(result.contains(.korean))
        #expect(!(result.contains(.mexican)))
    }

    @Test func testCuisineFromDistinctiveIngredient() {
        #expect(tags("Spicy Pork Noodles", ingredients: ["2 tbsp gochujang", "1 lb pork", "noodles"]).contains(.korean))
        #expect(tags("Weeknight Beans", ingredients: ["8 corn tortillas", "1 tsp cumin", "black beans"]).contains(.mexican))
    }

    @Test func testNoCuisineGuessFromCommonIngredients() {
        // Soy sauce and garlic don't make a dish Chinese.
        let result = tags("Roast Chicken", ingredients: ["1 chicken", "2 tbsp soy sauce", "garlic"])
        #expect(result.filter { $0.group == .cuisine }.isEmpty)
    }

    @Test func testWholeWordsOnly() {
        // "pho" in "phone", "ham" in "hamburger", "dal" in "sandal"…
        let result = tags("Hamburger Steak", ingredients: ["1 lb ground beef", "onion", "gravy"])
        #expect(!(result.contains(.pork)))
        #expect(result.contains(.beef))
        #expect(tags("Telephone Pie").filter { $0.group == .cuisine }.isEmpty)
    }

    @Test func testUserTagCuisineIsKept() {
        #expect(tags("Grandma's Sunday Gravy", userTags: ["Italian"]).contains(.italian))
        #expect(tags("Sopa", userTags: ["mexicana"]).contains(.mexican))
    }

    // MARK: Protein

    @Test func testMainProteinFromTitle() {
        #expect(tags("Lemon Garlic Chicken").contains(.chicken))
        #expect(tags("Garlic Butter Salmon").contains(.seafood))
        #expect(tags("Roast Turkey with Gravy", ingredients: ["1 turkey", "4 cups chicken stock", "butter"]).contains(.turkey))
    }

    @Test func testOnlyOneProtein() {
        let result = tags("Turkey Bacon Club", ingredients: ["turkey", "bacon", "bread"])
        #expect(result.filter { $0.group == .protein } == [.turkey])
    }

    @Test func testProteinFromEarliestIngredientIgnoringBroth() {
        let result = tags("Weeknight Chili", ingredients: ["2 cups beef broth", "1 lb ground pork", "1 can beans"])
        #expect(result.filter { $0.group == .protein } == [.pork])
    }

    @Test func testFishSauceIsNotSeafoodButIsNotVegetarian() {
        let result = tags("Green Papaya Salad", ingredients: ["1 green papaya", "2 tbsp fish sauce", "lime juice", "chili"])
        #expect(!(result.contains(.seafood)))
        #expect(!(result.contains(.vegetarian)))
    }

    // MARK: Diet

    @Test func testVegetarianWhenNoMeat() {
        let result = tags("Mushroom Risotto", ingredients: ["1 cup arborio rice", "8 oz mushrooms", "1/2 cup parmesan", "4 cups vegetable broth"])
        #expect(result.contains(.vegetarian))
        #expect(!(result.contains(.vegan))) // parmesan
        #expect(result.contains(.italian))
    }

    @Test func testVeganWhenNoAnimalProducts() {
        let result = tags("Chickpea Curry", ingredients: ["1 can chickpeas", "1 can coconut milk", "2 tbsp curry powder", "1 onion", "2 tbsp peanut butter"])
        #expect(result.contains(.vegan))
        #expect(result.contains(.vegetarian))
    }

    @Test func testEggplantIsNotEgg() {
        let result = tags("Roasted Eggplant", ingredients: ["2 eggplants", "olive oil", "salt", "garlic"])
        #expect(result.contains(.vegan))
    }

    @Test func testChickenStockBreaksVegetarian() {
        let result = tags("Rice Pilaf", ingredients: ["1 cup rice", "2 cups chicken stock", "1 onion"])
        #expect(!(result.contains(.vegetarian)))
        #expect(!(result.contains(.chicken)), Comment(rawValue: "stock isn't the main protein"))
    }

    @Test func testPlantBasedMeatIsVegetarian() {
        let result = tags("Vegan Chicken Nuggets", ingredients: ["1 lb vegan chicken", "breadcrumbs", "flour"])
        #expect(result.contains(.vegan))
        #expect(!(result.contains(.chicken)))
    }

    @Test func testNoVegetarianTagWithoutAnIngredientList() {
        #expect(!(tags("Garden Salad").contains(.vegetarian)))
    }

    @Test func testDessertsAndDrinksArentTaggedVegetarian() {
        let cookies = tags("Chocolate Chip Cookies", ingredients: ["flour", "butter", "sugar", "eggs", "chocolate chips"])
        #expect(!(cookies.contains(.vegetarian)))
        let smoothie = tags("Berry Smoothie", ingredients: ["berries", "banana", "oat milk"])
        #expect(smoothie.contains(.drink))
        #expect(!(smoothie.contains(.vegan)))
    }

    @Test func testSavoryPieIsNotADessert() {
        let result = tags("Chicken Pot Pie", ingredients: ["chicken", "pie crust", "peas", "carrots"])
        #expect(result.contains(.chicken))
        let shepherds = tags("Shepherd's Pie", ingredients: ["1 lb ground lamb", "potatoes", "peas"])
        #expect(shepherds.contains(.lamb))
    }

    @Test func testExplicitVegetarianTitle() {
        #expect(tags("Vegetarian Chili").contains(.vegetarian))
        #expect(tags("Lasagna", userTags: ["Meatless"]).contains(.vegetarian))
    }

    // MARK: Time

    @Test func testQuickFromTimes() {
        #expect(tags("Tacos", prep: 10, cook: 15).contains(.quick))
        #expect(!(tags("Tacos", prep: 10, cook: 25).contains(.quick)))
        #expect(tags("Salad", total: 20).contains(.quick))
        #expect(!(tags("Mystery Dish").contains(.quick)))
    }

    @Test func testQuickFromStatedMinutesInTitle() {
        #expect(tags("15-Minute Garlic Noodles").contains(.quick))
        #expect(tags("30 Minute Chicken Curry").contains(.quick))
        #expect(!(tags("45-Minute Pot Roast").contains(.quick)))
    }

    // MARK: Method

    @Test func testMethods() {
        #expect(tags("Crock-Pot Pulled Pork").contains(.slowCooker))
        #expect(tags("Beef Stew", steps: ["Add everything to the slow cooker and cook on low 8 hours."]).contains(.slowCooker))
        #expect(tags("Instant Pot Chili").contains(.pressureCooker))
        #expect(tags("Ribs", steps: ["Pressure cook on high for 25 minutes."]).contains(.pressureCooker))
        #expect(tags("Air Fryer Wings").contains(.airFryer))
        #expect(tags("Grilled Salmon").contains(.grill))
        #expect(tags("Burgers", steps: ["Preheat the grill to high."]).contains(.grill))
        #expect(tags("One-Pot Pasta").contains(.onePot))
        #expect(tags("Sheet Pan Chicken Fajitas").contains(.sheetPan))
    }

    @Test func testGrillLookalikes() {
        #expect(!(tags("Grilled Cheese").contains(.grill)))
        #expect(!(tags("Meatballs", ingredients: ["1 cup BBQ sauce", "1 lb beef"]).contains(.grill)))
    }

    // MARK: Meal / occasion

    @Test func testMealTypes() {
        #expect(tags("Fluffy Pancakes").contains(.breakfast))
        #expect(tags("Classic Margarita").contains(.drink))
        #expect(tags("No-Knead Sourdough").contains(.bread))
        #expect(!(tags("Bread Pudding").contains(.bread)))
        #expect(tags("Peanut Butter Energy Bites").contains(.snack))
    }

    @Test func testHoliday() {
        #expect(tags("Thanksgiving Stuffing").contains(.holiday))
        #expect(tags("Christmas Morning Casserole").contains(.holiday))
        #expect(tags("Ponche Navideño").contains(.holiday))
    }

    // MARK: Spanish / accents

    @Test func testSpanishTitles() {
        #expect(tags("Pollo asado con limón").contains(.chicken))
        #expect(tags("Camarones al ajillo").contains(.seafood))
    }

    @Test func testOutputIsStableOrder() {
        let input = AutoTagInput(title: "Quick Instant Pot Chicken Tikka Masala", prepMinutes: 10, cookMinutes: 15)
        #expect(AutoTagger.tags(for: input) == [.indian, .chicken, .quick, .pressureCooker])
    }

    @Test func testDecodeSkipsUnknownRawValues() {
        #expect(AutoTag.decode(["cuisine.italian", "future.tag", "time.quick"]) == [.italian, .quick])
        #expect(AutoTag.decode(nil) == [])
    }

    @Test func testRawValuesAreUniqueAndStable() {
        #expect(Set(AutoTag.allCases.map(\.rawValue)).count == AutoTag.allCases.count)
        #expect(AutoTag.pressureCooker.rawValue == "method.pressureCooker")
        #expect(Set(AutoTag.allCases.map { TagName.key($0.label) }).count == AutoTag.allCases.count)
    }
}
