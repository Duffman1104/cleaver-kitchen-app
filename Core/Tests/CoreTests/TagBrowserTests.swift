import Testing
@testable import Core

@Suite struct TagBrowserTests {
    private let label: (AutoTag) -> String = { $0.label }

    private var library: [TaggedRecipe<Int>] {
        [
            TaggedRecipe(id: 1, userTags: ["Weeknight", "Italian"], autoTags: [.italian, .quick]),
            TaggedRecipe(id: 2, userTags: ["weeknight"], autoTags: [.mexican, .chicken, .quick]),
            TaggedRecipe(id: 3, userTags: [], autoTags: [.italian, .vegetarian]),
            TaggedRecipe(id: 4, userTags: ["Grandma"], autoTags: []),
        ]
    }

    @Test func testNameKeyFoldsCaseAccentsAndSpaces() {
        #expect(TagName.key("  Rápida   Cena ") == "rapida cena")
        #expect(TagName.key("ITALIAN") == TagName.key("italian"))
    }

    @Test func testMatchAll() {
        #expect(TagBrowser.matches(keys: ["a", "b", "c"], selected: ["a", "b"]))
        #expect(!(TagBrowser.matches(keys: ["a"], selected: ["a", "b"])))
        #expect(TagBrowser.matches(keys: [], selected: []))
    }

    @Test func testEntriesMergeUserAndAutoByName() {
        let entries = TagBrowser.entries(for: library, selected: [], label: label)
        let italian = entries.first { $0.key == "italian" }!
        #expect(italian.count == 2, Comment(rawValue: "user Italian + auto Italian are one chip"))
        #expect(!(italian.isAuto), Comment(rawValue: "someone typed it, so it's drawn as a user tag"))
        #expect(italian.name == "Italian")
        let weeknight = entries.first { $0.key == "weeknight" }!
        #expect(weeknight.count == 2, Comment(rawValue: "case variants merge"))
        let quick = entries.first { $0.key == "quick" }!
        #expect(quick.isAuto)
        #expect(quick.autoTag == .quick)
    }

    @Test func testFacetedCountsAndHidingDeadEnds() {
        let entries = TagBrowser.entries(for: library, selected: ["quick"], label: label)
        #expect(entries.first?.key == "quick", Comment(rawValue: "selected first"))
        #expect(entries.first { $0.key == "quick" }?.count == 2)
        #expect(entries.first { $0.key == "italian" }?.count == 1)
        #expect(entries.first { $0.key == "italian" }?.totalCount == 2)
        #expect(entries.first { $0.key == "grandma" } == nil, Comment(rawValue: "would leave zero recipes, so not offered"))
        let all = TagBrowser.entries(for: library, selected: ["quick"], label: label, includeEmpty: true)
        #expect(all.first { $0.key == "grandma" }?.count == 0)
    }

    @Test func testStaleSelectionIsStillListed() {
        let entries = TagBrowser.entries(for: library, selected: ["gone"], label: label)
        #expect(entries.first?.key == "gone")
        #expect(entries.first?.count == 0)
    }

    @Test func testBarEntriesLimit() {
        let entries = TagBrowser.entries(for: library, selected: ["grandma"], label: label)
        let bar = TagBrowser.barEntries(entries, limit: 0)
        #expect(bar.visible.map(\.key) == ["grandma"])
        #expect(!(bar.hasMore), Comment(rawValue: "nothing else matches Grandma"))
        let open = TagBrowser.barEntries(TagBrowser.entries(for: library, selected: [], label: label), limit: 2)
        #expect(open.visible.count == 2)
        #expect(open.hasMore)
    }

    @Test func testSearchMatchesTitleAndTags() {
        #expect(TagBrowser.searchMatches(query: "quick chicken", title: "Lemon Chicken", tagNames: ["Quick"]))
        #expect(TagBrowser.searchMatches(query: "limon", title: "Pollo al limón", tagNames: []))
        #expect(!(TagBrowser.searchMatches(query: "vegan", title: "Lemon Chicken", tagNames: ["Quick"])))
        #expect(TagBrowser.searchMatches(query: "  ", title: "x", tagNames: []))
    }

    @Test func testSuggestionsPreferPrefix() {
        let entries = TagBrowser.entries(for: library, selected: [], label: label)
        let hits = TagBrowser.suggestions(for: "it", in: entries)
        #expect(hits.first?.key == "italian")
        #expect(TagBrowser.suggestions(for: "", in: entries).isEmpty)
        let none = TagBrowser.suggestions(for: "italian", in: TagBrowser.entries(for: library, selected: ["italian"], label: label))
        #expect(none.isEmpty, Comment(rawValue: "already selected"))
    }
}

@Suite struct TagEditingTests {
    @Test func testCleanName() {
        #expect(TagEditing.cleanName("  #Date   Night ") == "Date Night")
        #expect(TagEditing.cleanName("   ") == nil)
        #expect(TagEditing.cleanName("a, b") == nil)
        #expect(TagEditing.cleanName(String(repeating: "x", count: 41)) == nil)
    }

    @Test func testAddDedupesCaseInsensitively() {
        #expect(TagEditing.adding("italian", to: ["Italian"]) == ["Italian"])
        #expect(TagEditing.adding("Quick", to: ["Italian"]) == ["Italian", "Quick"])
        #expect(TagEditing.adding("", to: ["Italian"]) == ["Italian"])
    }

    @Test func testRemoveIgnoresCase() {
        #expect(TagEditing.removing("ITALIAN", from: ["Italian", "Quick"]) == ["Quick"])
    }

    @Test func testRenameKeepsPositionAndMerges() {
        #expect(TagEditing.renaming("weeknight", to: "Weeknight Dinner", in: ["A", "Weeknight", "B"]) == ["A", "Weeknight Dinner", "B"])
        #expect(TagEditing.renaming("Weeknite", to: "weeknight", in: ["Weeknight", "Weeknite"]) == ["weeknight"])
        #expect(TagEditing.renaming("missing", to: "x", in: ["A"]) == ["A"])
        #expect(TagEditing.renaming("A", to: "  ", in: ["A"]) == ["A"])
        #expect(TagEditing.renaming("italian", to: "Italian", in: ["italian"]) == ["Italian"], Comment(rawValue: "re-casing works"))
    }

    @Test func testDisplayedAutoTagsHideOnesTheUserSaid() {
        let shown = TagEditing.displayedAutoTags([.italian, .quick, .vegetarian], userTags: ["Italian", "Meatless"], label: { $0.label })
        #expect(shown == [.quick])
    }

    @Test func testVisibleAutoTagsRespectHidden() {
        #expect(TagEditing.visibleAutoTags(computed: [.italian, .quick], hidden: ["time.quick"]) == [.italian])
        #expect(TagEditing.visibleAutoTags(computed: [.italian], hidden: nil) == [.italian])
    }
}
