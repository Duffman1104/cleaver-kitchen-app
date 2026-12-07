import Foundation
import Testing
@testable import Core

@Suite("XPostExtractor")
struct XPostExtractorTests {
    // MARK: - oEmbed

    @Test("Parses a short oEmbed response (real capture) into text, author, and handle")
    func oEmbedShort() throws {
        let content = try #require(XPostExtractor.parseOEmbed(Data(XPostFixtures.oEmbedShort.utf8)))
        #expect(content.text == "just setting up my twttr")
        #expect(content.handle == "jack")
        #expect(content.authorName == "jack")
        #expect(!content.isTruncated)
    }

    @Test("Parses a long recipe post, turns <br> into newlines, and flags oEmbed's truncation")
    func oEmbedLong() throws {
        let content = try #require(XPostExtractor.parseOEmbed(Data(XPostFixtures.oEmbedLongTruncated.utf8)))
        #expect(content.handle == "BarbaraOneillAU")
        #expect(content.authorName == "Barbara Oneill")
        #expect(content.text.hasPrefix("Golden Honey Herbal Elixir"))
        #expect(content.text.contains("🍯"))
        #expect(content.text.contains("\nBlack pepper, not only"))
        #expect(content.text.contains("This herbal…"))
        #expect(!content.text.contains("<"))
        #expect(content.isTruncated)
    }

    @Test("A short post that happens to end in an ellipsis isn't flagged as truncated")
    func shortEllipsis() throws {
        let html = #"<blockquote class="twitter-tweet"><p lang="en">Dinner is going to be…</p>&mdash; A B (@ab) <a href="https://x.com/ab/status/1">May 1, 2025</a></blockquote>"#
        let content = try #require(XPostExtractor.parseEmbedHTML(html))
        #expect(!content.isTruncated)
        #expect(content.handle == "ab")
    }

    @Test("Decodes HTML entities in post text")
    func entities() throws {
        let html = #"<blockquote><p>Salt &amp; pepper, &quot;to taste&quot; &#39;ish&#39;</p>&mdash; A (@a) <a href="x">d</a></blockquote>"#
        let content = try #require(XPostExtractor.parseEmbedHTML(html))
        #expect(content.text == "Salt & pepper, \"to taste\" 'ish'")
    }

    @Test("Rejects garbage and error bodies")
    func oEmbedGarbage() {
        #expect(XPostExtractor.parseOEmbed(Data("<html>X / ?</html>".utf8)) == nil)
        #expect(XPostExtractor.parseOEmbed(Data(#"{"errors":[{"message":"Not found"}]}"#.utf8)) == nil)
        #expect(XPostExtractor.parseOEmbed(Data(#"{"html":"<blockquote></blockquote>"}"#.utf8)) == nil)
    }

    @Test("SocialCaptionExtractor dispatches X hosts to the embed parser")
    func dispatch() throws {
        let html = #"<blockquote class="twitter-tweet"><p>Pancakes<br>1 cup flour</p>&mdash; Chef (@chef) <a href="x">d</a></blockquote>"#
        let result = try #require(SocialCaptionExtractor.extract(fromHTML: html, host: "x.com"))
        #expect(result.sourceName == "X @chef")
        #expect(result.text.hasPrefix("Pancakes"))
        #expect(SocialCaptionExtractor.extract(fromHTML: "<html></html>", host: "twitter.com") == nil)
    }

    @Test("Detects posts that announce a thread, but not ordinary quantities")
    func threadStart() {
        for text in ["Pasta night 🧵", "In this thread I'll show you how to make it.", "A thread on bread:", "1/ Start with flour", "Pasta (1/7)", "How to make ragu thread 👇"] {
            #expect(XPostContent(text: text).looksLikeThreadStart, "\(text)")
        }
        for text in ["1/2 cup flour\n1/4 tsp salt", "Mix well. Threading the needle is hard.", "Dinner is served", "Ginger 1 Tsp"] {
            #expect(!XPostContent(text: text).looksLikeThreadStart, "\(text)")
        }
    }

    // MARK: - fxtwitter (optional)

    @Test("Parses fxtwitter's JSON")
    func fx() throws {
        let content = try #require(XPostExtractor.parseFxTwitter(Data(XPostFixtures.fxTwitterRecipe.utf8)))
        #expect(content.handle == "chefmara")
        #expect(content.authorName == "Chef Mara")
        #expect(content.text.hasPrefix("Garlic Butter Shrimp Pasta"))
        #expect(!content.isTruncated)
        #expect(XPostExtractor.parseFxTwitter(Data(#"{"code":404,"message":"NOT_FOUND","tweet":null}"#.utf8)) == nil)
    }

    // MARK: - Browser payload

    @Test("Takes the focal post plus the same author's thread, and stops at someone else's reply")
    func thread() throws {
        let content = try #require(XPostExtractor.parseBrowserPayload(XPostFixtures.browserThread, focalStatusID: "1001"))
        #expect(content.handle == "chefmara")
        #expect(content.text.contains("Weeknight Garlic Shrimp Pasta"))
        #expect(content.text.contains("2/ Boil the pasta"))
        #expect(content.text.contains("3/ Toss everything"))
        #expect(!content.text.contains("looks amazing"))
    }

    @Test("Opened on the middle of a thread, includes the earlier posts by the same author too")
    func threadFromMiddle() throws {
        let content = try #require(XPostExtractor.parseBrowserPayload(XPostFixtures.browserThread, focalStatusID: "1002"))
        #expect(content.text.hasPrefix("Weeknight Garlic Shrimp Pasta"))
        #expect(content.text.contains("3/ Toss everything"))
    }

    @Test("A short comment on a quoted recipe leads with the quoted recipe")
    func quoted() throws {
        let content = try #require(XPostExtractor.parseBrowserPayload(XPostFixtures.browserQuotePost, focalStatusID: "9"))
        #expect(content.text.hasPrefix("Easy Chili"))
        #expect(content.text.contains("making this tonight"))
    }

    @Test("A long post that quotes something keeps the quote separate (appended after cleaning)")
    func quotedAppended() throws {
        let json = #"{"posts":[{"id":"1","handle":"a","name":"A","text":"Here is my long recipe write-up with plenty of words so it is longer than the quote.","quoted":"short"}]}"#
        let content = try #require(XPostExtractor.parseBrowserPayload(json, focalStatusID: "1"))
        #expect(content.quotedText == "short")
        let result = XPostExtractor.recipeText(from: content)
        #expect(result.text.hasSuffix("short"))
    }

    @Test("An X Article's body replaces the post text")
    func article() throws {
        let content = try #require(XPostExtractor.parseBrowserPayload(XPostFixtures.browserArticle, focalStatusID: "2000"))
        #expect(content.text.hasPrefix("Sourdough for Beginners\n\nIngredients"))
        #expect(!content.text.contains("t.co"))
        #expect(content.handle == "chefmara")
    }

    @Test("Falls back to the first post when the URL's ID isn't on the page, and nil when there's nothing")
    func fallbacks() throws {
        #expect(XPostExtractor.parseBrowserPayload(XPostFixtures.browserThread, focalStatusID: "nope")?.handle == "chefmara")
        #expect(XPostExtractor.parseBrowserPayload(#"{"posts":[],"article":null}"#, focalStatusID: "1") == nil)
        #expect(XPostExtractor.parseBrowserPayload("not json", focalStatusID: "1") == nil)
        #expect(XPostExtractor.parseBrowserPayload(#"{"posts":[{"id":"1","handle":"a","text":"  ","quoted":""}]}"#, focalStatusID: "1") == nil)
    }

    @Test("The extraction script is a self-contained expression returning JSON")
    func script() {
        let script = XPostExtractor.browserExtractionScript
        #expect(script.contains("querySelectorAll('article')"))
        #expect(script.contains("data-testid=\"tweetText\""))
        #expect(script.contains("dir=\"auto\""))
        #expect(script.contains("getAttribute('alt')"))
        #expect(script.contains("JSON.stringify"))
        #expect(script.hasPrefix("(function"))
        #expect(script.hasSuffix(")()"))
    }

    // MARK: - Cleaning

    @Test("Cleans thread markers, links, hashtags, bullets, numbering, and padding but leaves quantities alone")
    func cleaning() {
        let raw = """
        Garlic Pasta 🍝🧵
        #pasta #dinner
        1/ Ingredients 👇
        • 1/2 cup olive oil
        ✅ 2 cloves garlic
        -   8 oz  linguine
        1️⃣ Boil the pasta
        2. Add garlic
        Step 3: Serve at 350°
        (4/5) Enjoy! https://t.co/abc123 pic.twitter.com/xyz
        """
        let cleaned = XPostExtractor.cleanPostText(raw)
        #expect(cleaned.components(separatedBy: "\n") == [
            "Garlic Pasta",
            "Ingredients",
            "1/2 cup olive oil",
            "2 cloves garlic",
            "8 oz linguine",
            "Boil the pasta",
            "Add garlic",
            "Serve at 350°",
            "Enjoy!",
        ])
    }

    @Test("Flips two-column 'Ginger 1 Tsp' lists to quantity-first, but only in runs")
    func trailingQuantities() {
        let cleaned = XPostExtractor.cleanPostText("Elixir\n❤️Ginger\u{00A0}\u{00A0}\u{00A0}1 Tsp\n❤️Black Pepper 1 Tsp\n❤️Honey 5 Tbsp\nStir well. Add 1 cup")
        #expect(cleaned == "Elixir\n1 Tsp Ginger\n1 Tsp Black Pepper\n5 Tbsp Honey\nStir well. Add 1 cup")
        // A single line is not enough evidence.
        #expect(XPostExtractor.cleanPostText("Add 1 cup\nMix well") == "Add 1 cup\nMix well")
    }

    @Test("Keeps unicode fractions and parenthesised leading text")
    func cleaningKeeps() {
        #expect(XPostExtractor.cleanPostText("½ cup sugar") == "½ cup sugar")
        #expect(XPostExtractor.cleanPostText("(optional) pinch of salt") == "(optional) pinch of salt")
        #expect(XPostExtractor.cleanPostText("Add 5% more water") == "Add 5% more water")
    }

    @Test("recipeText attributes to the handle and adds a title when the post opens with a quantity")
    func recipeText() {
        let titled = XPostExtractor.recipeText(from: XPostContent(text: "Pancakes\n1 cup flour", handle: "chef"))
        #expect(titled.sourceName == "X @chef")
        #expect(titled.text == "Pancakes\n1 cup flour")

        let untitled = XPostExtractor.recipeText(from: XPostContent(text: "2 cups rice\n1 egg\nFry it.", handle: "chef"))
        #expect(untitled.text.hasPrefix("Recipe from @chef\n2 cups rice"))

        #expect(XPostExtractor.recipeText(from: XPostContent(text: "Hi")).sourceName == "X")

        // A prose opener is too long to be a title: it's kept, under a placeholder title.
        let prose = "Tomatoes are one of my favourite ingredients, and confit tomato pasta is one of the best meals you can make."
        let wrapped = XPostExtractor.recipeText(from: XPostContent(text: prose + "\nPeel the garlic.", handle: "chef"))
        #expect(wrapped.text == "Recipe from @chef\n\(prose)\nPeel the garlic.")
    }

    @Test("Pasted post text gets the same clean-up, drops the post link, and keeps its title")
    func pastedText() {
        let pasted = "Garlic Butter Shrimp Pasta 🍤\n1/ Ingredients 👇\n• 8 oz linguine\n• 1 lb shrimp\n2/ Boil the pasta for 9 minutes.\nhttps://x.com/chefmara/status/42?s=20"
        #expect(XPostExtractor.recipeText(fromPastedText: pasted) ==
            "Garlic Butter Shrimp Pasta\nIngredients\n8 oz linguine\n1 lb shrimp\nBoil the pasta for 9 minutes.")
        #expect(XPostExtractor.recipeText(fromPastedText: "2 cups rice\n1 egg") == "Recipe\n2 cups rice\n1 egg")
    }

    @Test("A real oEmbed capture cleans down to a titled line list")
    func realCapture() throws {
        let content = try #require(XPostExtractor.parseOEmbed(Data(XPostFixtures.oEmbedLongTruncated.utf8)))
        let result = XPostExtractor.recipeText(from: content)
        #expect(result.sourceName == "X @BarbaraOneillAU")
        let lines = result.text.components(separatedBy: "\n")
        #expect(lines.first == "Golden Honey Herbal Elixir")
        #expect(lines.contains("1 Tsp Ginger"))
        #expect(lines.contains("5 Tbsp Honey"))
        #expect(!result.text.contains("pic.twitter.com"))
    }
}
