import Foundation
import Testing
@testable import Core

/// X payload → text → recipe, the way the app does it.
@Suite("X post → recipe")
struct XPostRecipeEndToEndTests {
    @Test("The captured Barbara Oneill oEmbed post is flagged as truncated (the app refuses to guess), and its visible part parses cleanly")
    func truncatedCaptureParsesSafely() throws {
        let content = try #require(XPostExtractor.parseOEmbed(Data(XPostFixtures.oEmbedLongTruncated.utf8)))
        #expect(content.isTruncated)
        let parse = XPostExtractor.parseRecipe(from: content)
        #expect(parse.title == "Golden Honey Herbal Elixir")
        #expect(parse.ingredients.map(\.text) == ["1 Tsp Ginger", "1 Tsp Cinnamon", "1 Tsp Turmeric", "1 Tsp Black Pepper", "5 Tbsp Honey"])
        #expect(parse.steps.isEmpty, "the prose sentence is not a step")
        #expect(parse.reliability == .partial)
    }

    @Test("A browser thread: replies from other people and 'looks amazing' chatter never get in")
    func browserThread() throws {
        let content = try #require(XPostExtractor.parseBrowserPayload(XPostFixtures.browserThread, focalStatusID: "1001"))
        let parse = XPostExtractor.parseRecipe(from: content)
        #expect(parse.reliability == .structured)
        #expect(parse.title == "Weeknight Garlic Shrimp Pasta")
        #expect(parse.ingredients.map(\.text) == ["8 oz linguine", "1 lb shrimp", "4 tbsp butter"])
        #expect(parse.steps.map(\.text) == [
            "Boil the pasta for 9 minutes.",
            "Melt butter and cook garlic 2 minutes.",
            "Toss everything together and serve with lemon.",
        ])
        #expect(parse.notes.isEmpty)
    }

    @Test("Quote-post with a short comment leads with the quoted recipe")
    func quoted() throws {
        let content = try #require(XPostExtractor.parseBrowserPayload(XPostFixtures.browserQuotePost, focalStatusID: "9"))
        let parse = XPostExtractor.parseRecipe(from: content)
        #expect(parse.title == "Easy Chili")
        #expect(parse.ingredients.map(\.text) == ["1 lb beef", "1 can beans"])
        #expect(parse.steps.map(\.text) == ["Simmer 30 minutes."])
        #expect(parse.notes.contains { $0.contains("making this tonight") })
    }

    @Test("An X Article body with plain 'Ingredients' / 'Method' headings")
    func article() throws {
        let content = try #require(XPostExtractor.parseBrowserPayload(XPostFixtures.browserArticle, focalStatusID: "2000"))
        let parse = XPostExtractor.parseRecipe(from: content)
        #expect(parse.title == "Sourdough for Beginners")
        #expect(parse.ingredients.map(\.text) == ["500 g flour", "350 g water"])
        #expect(parse.steps.map(\.text) == ["Mix and rest 30 minutes."])
    }

    @Test("fxtwitter's long post: headings with '1/' thread markers")
    func fxTwitter() throws {
        let content = try #require(XPostExtractor.parseFxTwitter(Data(XPostFixtures.fxTwitterRecipe.utf8)))
        let parse = XPostExtractor.parseRecipe(from: content)
        #expect(parse.title == "Garlic Butter Shrimp Pasta")
        #expect(parse.ingredients.map(\.text) == ["8 oz linguine", "1 lb shrimp", "4 tbsp butter"])
        #expect(parse.steps.map(\.text) == ["Boil the pasta for 9 minutes.", "Sauté the garlic."])
    }

    @Test("A prose-only post produces no steps; the handle makes the fallback title")
    func proseFallbackTitle() {
        let content = XPostContent(text: XRecipePostCorpus.proseOnly, handle: "baker")
        let parse = XPostExtractor.parseRecipe(from: content)
        #expect(parse.reliability == .unusable)
        #expect(parse.title == "Recipe from @baker")
    }

    @Test("Pasted text goes through the same parser")
    func pasted() {
        let parse = XPostExtractor.parseRecipe(fromPastedText: XRecipePostCorpus.classic + "\nhttps://x.com/chef/status/123")
        #expect(parse.reliability == .structured)
        #expect(parse.steps.count == 4)
    }
}
