import Testing
@testable import Core

@Suite("RecipeGrouping")
struct RecipeGroupingTests {
    @Test("sort key is lowercased")
    func lowercased() {
        #expect(RecipeGrouping.sortKey(for: "Apple Fritters") == "apple fritters")
    }

    @Test("leading articles (and then modifiers) are ignored", arguments: [
        ("The Best Chili", "chili"),
        ("A Simple Roast Chicken", "roast chicken"),
        ("An Egg Sandwich", "egg sandwich"),
        ("the best chili", "chili"),
        ("THE BEST CHILI", "chili"),
        ("The Lemon Tart", "lemon tart"),
    ])
    func articles(title: String, key: String) {
        #expect(RecipeGrouping.sortKey(for: title) == key)
    }

    @Test("words that merely start with an article are not stripped")
    func notArticles() {
        #expect(RecipeGrouping.sortKey(for: "Apple Pie") == "apple pie")
        #expect(RecipeGrouping.sortKey(for: "Another Pie") == "another pie")
        #expect(RecipeGrouping.sortKey(for: "Theo's Tacos") == "theo's tacos")
        #expect(RecipeGrouping.sortKey(for: "Anchovy Toast") == "anchovy toast")
    }

    @Test("a title that is only an article keeps it")
    func onlyArticle() {
        #expect(RecipeGrouping.sortKey(for: "The") == "the")
        #expect(RecipeGrouping.sortKey(for: "A") == "a")
        #expect(RecipeGrouping.sectionLetter(for: "A") == "A")
        #expect(RecipeGrouping.sortKey(for: "The  ") == "the")
    }

    @Test("leading whitespace, quotes and emoji are skipped")
    func leadingNoise() {
        #expect(RecipeGrouping.sortKey(for: "  Pico de Gallo") == "pico de gallo")
        #expect(RecipeGrouping.sectionLetter(for: "\u{201C}Grandma's\u{201D} Cookies") == "G")
        #expect(RecipeGrouping.sectionLetter(for: "🍕 Pizza Night") == "P")
        #expect(RecipeGrouping.sectionLetter(for: "The \"Best\" Chili") == "C")
    }

    @Test("diacritics fold into the base letter")
    func diacritics() {
        #expect(RecipeGrouping.sectionLetter(for: "Éclairs") == "E")
        #expect(RecipeGrouping.sectionLetter(for: "Ñoquis") == "N")
        #expect(RecipeGrouping.sectionLetter(for: "Crème Brûlée") == "C")
    }

    @Test("digits, symbols and non-Latin scripts go under #")
    func hashBucket() {
        #expect(RecipeGrouping.sectionLetter(for: "7-Layer Dip") == "#")
        #expect(RecipeGrouping.sectionLetter(for: "100 Layer Lasagna") == "#")
        #expect(RecipeGrouping.sectionLetter(for: "寿司") == "#")
        #expect(RecipeGrouping.sectionLetter(for: "") == "#")
        #expect(RecipeGrouping.sectionLetter(for: "🍕") == "#")
    }

    @Test("Apple Fritters and Applesauce share section A")
    func appleSection() {
        #expect(RecipeGrouping.sectionLetter(for: "Apple Fritters") == "A")
        #expect(RecipeGrouping.sectionLetter(for: "Applesauce") == "A")
        #expect(RecipeGrouping.sectionLetter(for: "apple crisp") == "A")
    }

    @Test("sections are A–Z then #, sorted inside, empty letters omitted")
    func sections() {
        let titles = [
            "Zucchini Fritters", "Applesauce", "7-Layer Dip", "Apple Fritters",
            "The Best Chili", "banana bread", "Pico de Gallo", "An Artichoke Dip",
        ]
        let result = RecipeGrouping.sections(of: titles, title: { $0 })

        #expect(result.map(\.letter) == ["A", "B", "C", "P", "Z", "#"])
        #expect(result[0].items == ["Apple Fritters", "Applesauce", "An Artichoke Dip"])
        #expect(result[1].items == ["banana bread"])
        #expect(result[2].items == ["The Best Chili"])
        #expect(result[3].items == ["Pico de Gallo"])
        #expect(result[4].items == ["Zucchini Fritters"])
        #expect(result[5].items == ["7-Layer Dip"])
        #expect(result.map(\.count) == [3, 1, 1, 1, 1, 1])
    }

    @Test("ordering is case-insensitive")
    func caseInsensitiveOrder() {
        let result = RecipeGrouping.sections(of: ["banana", "Apple", "cherry", "Avocado"], title: { $0 })
        #expect(result.flatMap(\.items) == ["Apple", "Avocado", "banana", "cherry"])
    }

    @Test("numbers inside titles sort naturally")
    func naturalNumbers() {
        let result = RecipeGrouping.sections(of: ["Batch 10", "Batch 2", "Batch 1"], title: { $0 })
        #expect(result.flatMap(\.items) == ["Batch 1", "Batch 2", "Batch 10"])
    }

    @Test("identical titles keep their original order")
    func stable() {
        struct Item: Equatable { let title: String; let tag: Int }
        let items = [Item(title: "Chili", tag: 1), Item(title: "Chili", tag: 2), Item(title: "Chili", tag: 3)]
        let result = RecipeGrouping.sections(of: items, title: \.title)
        #expect(result.first?.items.map(\.tag) == [1, 2, 3])
    }

    @Test("empty input gives no sections")
    func empty() {
        #expect(RecipeGrouping.sections(of: [String](), title: { $0 }).isEmpty)
    }
}
