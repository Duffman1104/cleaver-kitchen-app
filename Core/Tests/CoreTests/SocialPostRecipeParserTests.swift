import Foundation
import Testing
@testable import Core

@Suite("SocialPostRecipeParser")
struct SocialPostRecipeParserTests {
    private func parse(_ text: String) -> SocialPostParse {
        SocialPostRecipeParser.parse(text, fallbackTitle: "Fallback")
    }

    private func steps(_ p: SocialPostParse) -> [String] { p.steps.map(\.text) }
    private func ingredients(_ p: SocialPostParse) -> [String] { p.ingredients.map(\.text) }

    // MARK: - Invariant over the whole corpus

    @Test("No step in any corpus post contains post furniture or engagement text")
    func stepsAreClean() {
        let banned = [
            #"#\w"#, #"@\w"#, #"https?://"#, #"t\.co"#, #"pic\.(?:twitter|x)\.com"#, #"(?i)follow\s+(?:me|@|for)"#,
            #"(?i)\bRT\b"#, #"(?i)bookmark"#, #"(?i)\blike\s*&"#, #"(?i)save this"#, #"(?i)comment\b"#,
            #"^\s*\d{1,2}\s*[/.)]\s"#, #"^\s*[•\-–👉❤️🔸]"#, #"[0-9]\u{FE0F}?\u{20E3}"#, #"(?i)thread"#, #"(?i)\bviews\b"#,
        ]
        for (name, text) in XRecipePostCorpus.all {
            let p = parse(text)
            for step in p.steps {
                for pattern in banned {
                    #expect(step.text.range(of: pattern, options: .regularExpression) == nil, "\(name): step «\(step.text)» matches \(pattern)")
                }
            }
            for item in p.ingredients {
                for pattern in [#"#\w"#, #"@\w"#, #"https?://"#, #"(?i)follow\s+(?:me|@|for)"#] {
                    #expect(item.text.range(of: pattern, options: .regularExpression) == nil, "\(name): ingredient «\(item.text)» matches \(pattern)")
                }
            }
        }
    }

    // MARK: - Well-formed posts

    @Test("Headers + bullets + numbered method + hashtags")
    func classic() {
        let p = parse(XRecipePostCorpus.classic)
        #expect(p.reliability == .structured)
        #expect(p.title == "Garlic Butter Shrimp Pasta")
        #expect(ingredients(p) == ["8 oz linguine", "1 lb shrimp, peeled", "4 tbsp butter", "4 cloves garlic, minced", "Salt & pepper"])
        #expect(steps(p) == [
            "Boil the pasta for 9 minutes.",
            "Melt the butter and cook the garlic for 2 minutes.",
            "Add the shrimp and cook 3 minutes per side.",
            "Toss with the pasta and serve.",
        ])
        #expect(p.notes.isEmpty)
        #expect(p.warnings.isEmpty)
    }

    @Test("Emoji headers, keycap numbers; hype, outro, 'follow me' and 'RT' lines never reach steps or notes")
    func emojiHeadersAndBait() {
        let p = parse(XRecipePostCorpus.emojiHeadersAndBait)
        #expect(p.reliability == .structured)
        #expect(ingredients(p) == ["200g spaghetti", "3 cloves garlic", "4 tbsp olive oil", "1 tsp chili flakes"])
        #expect(steps(p) == [
            "Cook spaghetti in salted water until al dente",
            "Fry garlic in olive oil until golden",
            "Add chili and toss with the pasta",
        ])
        #expect(p.title == "Fallback", "a hype opener isn't a title")
        #expect(p.notes.isEmpty)
    }

    @Test("No headers: title from the first line, quantity lines are ingredients, imperative lines are steps")
    func noHeaders() {
        let p = parse(XRecipePostCorpus.noHeaders)
        #expect(p.title == "Weeknight chicken fajitas")
        #expect(ingredients(p).count == 5)
        #expect(ingredients(p).contains("Juice of 1 lime"))
        #expect(steps(p) == [
            "Cook the chicken in a hot skillet for 6 minutes.",
            "Add peppers and onion, cook 5 more minutes.",
            "Serve in warm tortillas.",
        ])
        #expect(!p.cleanedLines.contains { $0.lowercased().contains("save this") })
    }

    @Test("Two-column 'Name   qty' lines behind emoji bullets become quantity-first ingredients; prose stays out of steps")
    func twoColumn() {
        let p = parse(XRecipePostCorpus.twoColumn)
        #expect(p.title == "Golden Honey Herbal Elixir")
        #expect(ingredients(p) == ["1 Tsp Ginger", "1 Tsp Cinnamon", "1 Tsp Turmeric", "1 Tsp Black Pepper", "5 Tbsp Honey"])
        #expect(steps(p) == ["Mix all ingredients in a jar and stir well.", "Take 1 teaspoon each morning on an empty stomach."])
        #expect(p.notes.contains { $0.hasPrefix("Black pepper, not only offers") })
        #expect(!p.steps.contains { $0.text.contains("health benefits") })
        #expect(!p.warnings.isEmpty, "unsorted prose is flagged")
    }

    @Test("Thread: 'n/5' markers removed, header with 'you need', closing plug dropped")
    func thread() {
        let p = parse(XRecipePostCorpus.thread)
        #expect(p.reliability == .structured)
        #expect(p.title == "Garlic Butter Shrimp Pasta")
        #expect(ingredients(p) == ["8 oz linguine", "1 lb shrimp", "4 tbsp butter", "4 cloves garlic"])
        #expect(steps(p) == [
            "Boil the pasta for 9 minutes.",
            "Melt butter, cook the garlic 2 minutes, then add the shrimp.",
            "Toss everything together and serve with lemon.",
        ])
        #expect(p.notes.isEmpty)
    }

    @Test("Inline 'Ingredients: a, b, c' is split into ingredients; 'Step 1:' labels are removed")
    func inlineList() {
        let p = parse(XRecipePostCorpus.inlineList)
        #expect(ingredients(p) == ["1 cup flour", "1 egg", "1 cup milk", "2 tbsp sugar", "pinch of salt"])
        #expect(steps(p) == ["Whisk everything together.", "Pour the batter onto a hot pan.", "Flip when bubbles form."])
    }

    @Test("'RT @user:' prefix is removed but the retweeted recipe is kept")
    func retweet() {
        let p = parse(XRecipePostCorpus.retweet)
        #expect(p.title == "Easy Chili")
        #expect(ingredients(p).count == 4)
        #expect(steps(p) == ["Brown the beef. Add everything else. Simmer for 30 minutes."])
    }

    @Test("Bookmark / RT / like / comment / follow / link / hashtag lines are all dropped")
    func engagementBait() {
        let p = parse(XRecipePostCorpus.engagementBait)
        #expect(ingredients(p).count == 4)
        #expect(steps(p) == ["Toss the wings in the mix. Air fry at 400F for 25 minutes, flipping halfway."])
        #expect(p.notes.isEmpty)
        #expect(p.cleanedLines.count == 6)
    }

    @Test("'Follow the package directions' is a step; only 'follow me/us/for' is promo")
    func followThePackage() {
        let p = parse(XRecipePostCorpus.followThePackage)
        #expect(steps(p).first == "Follow the package directions to cook the macaroni.")
        #expect(ingredients(p) == ["1 box macaroni (8 oz)", "2 cups shredded cheddar", "1 cup milk"])
    }

    @Test("Leading fractions are quantities, not '1/2' thread markers")
    func fractions() {
        let p = parse(XRecipePostCorpus.fractions)
        #expect(ingredients(p) == ["1/2 cup flour", "1/4 tsp salt", "1/2 onion, grated", "3/4 cup milk", "1 1/2 tsp baking powder"])
        #expect(steps(p) == ["Mix everything. Fry in a hot pan until golden on both sides."])
    }

    @Test("Servings, prep and cook time are read, 'For the sauce:' labels become sections, tips go to notes")
    func sectionsAndMeta() {
        let p = parse(XRecipePostCorpus.sectionsAndMeta)
        #expect(p.servings == 4)
        #expect(p.prepMinutes == 15)
        #expect(p.cookMinutes == 30)
        #expect(p.ingredients.map(\.section) == ["Chicken", "Chicken", "Chicken", "Sauce", "Sauce", "Sauce"])
        #expect(steps(p).count == 4)
        #expect(p.notes == ["use thighs, they stay juicy."])
        #expect(!p.notes.contains { $0.contains("Serves") || $0.contains("Prep") })
    }

    @Test("Word numbers, 'a pinch of', and ranges")
    func rangesAndWords() {
        let p = parse(XRecipePostCorpus.rangesAndWords)
        #expect(ingredients(p) == ["2-3 tbsp honey", "2 tbsp soy sauce", "2 cloves garlic, minced", "1 pinch of chili flakes", "4 salmon fillets"])
        #expect(steps(p).count == 3)
    }

    @Test("X UI chrome (show more, timestamps, view counts, replying to, replies) never reaches the recipe")
    func uiChrome() {
        let p = parse(XRecipePostCorpus.uiChrome)
        #expect(steps(p) == ["Stir everything together in a jar.", "Refrigerate overnight."])
        #expect(ingredients(p).count == 3)
        #expect(p.notes.isEmpty)
        #expect(!p.cleanedLines.contains { $0.contains("amazing") || $0.contains("Views") })
    }

    @Test("Caps headers, 'What you'll need', dash bullets as steps")
    func capsHeaders() {
        let p = parse(XRecipePostCorpus.capsHeaders)
        #expect(p.title == "BANANA BREAD")
        #expect(ingredients(p).count == 6)
        #expect(steps(p).first == "Preheat oven to 350F")
        #expect(steps(p).count == 5)
    }

    @Test("Numbered ingredient list and numbered steps are told apart")
    func numberedIngredients() {
        let p = parse(XRecipePostCorpus.numberedIngredients)
        #expect(ingredients(p) == ["2 lbs tomatoes", "1 onion", "2 cups stock"])
        #expect(steps(p) == ["Roast the tomatoes and onion for 30 minutes.", "Blend with the stock.", "Simmer for 10 minutes and serve."])
    }

    @Test("Arrow bullets, unicode fractions, metric units, 'Recipe:' prefix, '(thread)' suffix, P.S. dropped")
    func arrowBullets() {
        let p = parse(XRecipePostCorpus.arrowBullets)
        #expect(p.title == "Creamy Tuscan Chicken")
        #expect(ingredients(p) == ["500g chicken breast", "½ cup sun-dried tomatoes", "200ml double cream", "2 handfuls of spinach", "Salt, pepper & garlic powder"])
        #expect(steps(p).count == 3)
        #expect(p.notes.isEmpty)
    }

    @Test("One long inline method after 'Instructions:' becomes a single step")
    func inlineMethod() {
        let p = parse(XRecipePostCorpus.inlineMethod)
        #expect(ingredients(p) == ["3 eggs", "1 tbsp butter", "2 tbsp milk", "salt"])
        #expect(steps(p).count == 1)
    }

    @Test("A credit line with an @mention goes to notes, not steps")
    func credits() {
        let p = parse(XRecipePostCorpus.credits)
        #expect(steps(p).count == 3)
        #expect(p.notes == ["Recipe via @nonna_kitchen, thanks for teaching me!"])
        #expect(ingredients(p).contains("chili flakes"))
    }

    @Test("A blank-less post: unquantified 'Salt to taste' is an ingredient, not a step")
    func tight() {
        let p = parse(XRecipePostCorpus.tight)
        #expect(ingredients(p).count == 6)
        #expect(ingredients(p).contains("Salt to taste"))
        #expect(steps(p) == ["Mix everything and let sit for 15 minutes."])
    }

    @Test("A temperature line is never an ingredient")
    func temperatureLines() {
        let p = parse(XRecipePostCorpus.temperatureLines)
        #expect(ingredients(p) == ["2 lbs potatoes", "3 tbsp olive oil", "1 tsp salt"])
        #expect(!p.steps.contains { $0.text.contains("425") })
        #expect(p.notes.contains("425F oven"))
    }

    @Test("Intro fluff goes to notes, the real recipe is structured; 'Game changer' hype is dropped")
    func introFluff() {
        let p = parse(XRecipePostCorpus.introFluff)
        #expect(p.reliability == .structured)
        #expect(ingredients(p).count == 3)
        #expect(steps(p).count == 2)
        #expect(!p.notes.contains { $0.contains("Game changer") })
        #expect(!p.steps.contains { $0.text.contains("Game changer") })
        #expect(p.notes.count == 1)
    }

    @Test("A step wrapped onto a lowercase continuation line is joined to its step")
    func wrappedSteps() {
        let p = parse(XRecipePostCorpus.wrappedSteps)
        #expect(steps(p) == ["Whisk the mustard and vinegar until smooth.", "Slowly drizzle in the oil while whisking."])
    }

    @Test("'Step 1' on its own line before each step")
    func numberOwnLine() {
        let p = parse(XRecipePostCorpus.numberOwnLine)
        #expect(steps(p) == ["Mix the dry ingredients", "Add wet ingredients and stir"])
        #expect(p.reliability == .partial)
    }

    // MARK: - Partial: parsed, but flagged

    @Test("Ingredients but no steps → partial with a clear warning, nothing invented")
    func ingredientsOnly() {
        let p = parse(XRecipePostCorpus.ingredientsOnly)
        #expect(p.reliability == .partial)
        #expect(ingredients(p).count == 4)
        #expect(p.steps.isEmpty)
        #expect(p.warnings.contains { $0.contains("no steps") })
    }

    @Test("Numbered steps but no ingredient list → partial")
    func stepsOnlyNumbered() {
        let p = parse(XRecipePostCorpus.stepsOnlyNumbered)
        #expect(p.reliability == .partial)
        #expect(p.title == "How to make perfect rice")
        #expect(steps(p).count == 4)
        #expect(p.ingredients.isEmpty)
        #expect(p.warnings.contains { $0.contains("no ingredient list") })
    }

    @Test("Prose thread of instruction paragraphs, no ingredients → partial, steps picked by verbs, warns")
    func proseThread() {
        let p = parse(XRecipePostCorpus.proseThread)
        #expect(p.reliability == .partial)
        #expect(p.title == "How I make crispy roast potatoes")
        #expect(steps(p).count == 4)
        #expect(p.warnings.contains { $0.contains("picked out by their cooking verbs") })
    }

    @Test("Quantities buried in instruction sentences stay in the steps; no ingredient list is invented")
    func quantitiesInProse() {
        let p = parse(XRecipePostCorpus.quantitiesInProse)
        #expect(p.reliability == .partial)
        #expect(p.ingredients.isEmpty)
        #expect(steps(p).count == 3)
        #expect(steps(p)[0].hasPrefix("Marinate 2 lb chicken thighs"))
    }

    @Test("Bare imperative lines under a 'title:' line")
    func bareImperatives() {
        let p = parse(XRecipePostCorpus.bareImperatives)
        #expect(p.title == "Garlic noodles")
        #expect(steps(p).count == 4)
        #expect(p.reliability == .partial)
    }

    @Test("Plain sentences under an explicit Method header: the imperative one is a step, the rest are kept as notes")
    func plainSentences() {
        let p = parse(XRecipePostCorpus.plainSentences)
        #expect(ingredients(p).count == 4)
        #expect(steps(p) == ["Cook it low and slow for about 40 minutes, stirring often."])
        #expect(p.notes.count == 2)
        #expect(!p.warnings.isEmpty)
    }

    // MARK: - Unusable: says so instead of guessing

    @Test("Pure first-person prose with advice but no ingredients or instructions is unusable")
    func proseOnly() {
        let p = parse(XRecipePostCorpus.proseOnly)
        #expect(p.reliability == .unusable)
        #expect(p.steps.isEmpty)
        #expect(p.ingredients.isEmpty)
    }

    @Test("A non-recipe post, a teaser, a plug and a numbered listicle are all unusable")
    func nonRecipes() {
        for (name, text) in [("notARecipe", XRecipePostCorpus.notARecipe), ("teaser", XRecipePostCorpus.teaser),
                             ("replyChatter", XRecipePostCorpus.replyChatter), ("listicle", XRecipePostCorpus.listicle)] {
            let p = parse(text)
            #expect(p.reliability == .unusable, "\(name)")
            #expect(p.steps.isEmpty, "\(name)")
            #expect(p.ingredients.isEmpty, "\(name)")
        }
    }

    @Test("A plug-only post leaves nothing to import (no notes-only fallback offered)")
    func plugOnly() {
        #expect(parse(XRecipePostCorpus.replyChatter).cleanedLines.isEmpty)
    }

    // MARK: - Line-level rules

    @Test("Thread markers vs fractions")
    func threadMarkers() {
        let p = parse("""
        Soup
        1/2 cup lentils
        1/4 tsp cumin
        1/2 onion
        3/4 cup water
        1/5 Simmer everything for 20 minutes.
        (2/5) Blend until smooth.
        3/ Serve hot.
        """)
        #expect(ingredients(p) == ["1/2 cup lentils", "1/4 tsp cumin", "1/2 onion", "3/4 cup water"])
        #expect(steps(p) == ["Simmer everything for 20 minutes.", "Blend until smooth.", "Serve hot."])
    }

    @Test("Hashtags and mentions: pure hashtag lines vanish, trailing hashtags are stripped, reply lines are dropped")
    func hashtagsAndMentions() {
        let p = parse("""
        Tuna melt #lunch
        2 cans tuna #protein
        2 tbsp mayo
        4 slices bread
        Mix tuna and mayo, spread on bread and grill #yum
        #tunamelt #easyrecipes #food
        @someone omg making this tonight
        """)
        #expect(p.title == "Tuna melt")
        #expect(ingredients(p) == ["2 cans tuna", "2 tbsp mayo", "4 slices bread"])
        #expect(steps(p) == ["Mix tuna and mayo, spread on bread and grill"])
        #expect(p.notes.isEmpty)
    }

    @Test("Zero-width and no-break spaces, CRLF line endings")
    func odd() {
        let text = "Pasta\r\nIngredients\r\n1\u{00A0}cup\u{00A0}rice\r\n2 cups water\r\nMethod\r\nBoil\u{200B} the water.\r\nAdd the rice and cook 12 minutes."
        let p = parse(text)
        #expect(ingredients(p) == ["1 cup rice", "2 cups water"])
        #expect(steps(p) == ["Boil the water.", "Add the rice and cook 12 minutes."])
    }

    @Test("Quantity-led lines that aren't ingredients: times, temperatures, counts in titles")
    func notIngredients() {
        let p = parse("""
        5 minute pasta
        Boil 200g pasta.
        350 degrees for the sauce
        2 hours later, serve
        """)
        #expect(p.title == "5 minute pasta")
        #expect(p.ingredients.isEmpty)
    }

    @Test("Everything comes back empty for blank input")
    func blank() {
        let p = parse("  \n\n ")
        #expect(p.reliability == .unusable)
        #expect(p.cleanedLines.isEmpty)
    }


    @Test("Dash-separated trailing quantities in a run: 'Chicken – 500 g'")
    func dashTrailingQuantities() {
        let p = parse("""
        Jollof rice
        ✅ Rice – 2 cups
        ✅ Tomato paste – 3 tbsp
        ✅ Chicken – 500 g
        Fry the paste for 10 minutes, then add the rice and stock.
        """)
        #expect(ingredients(p) == ["2 cups Rice", "3 tbsp Tomato paste", "500 g Chicken"])
        #expect(steps(p).count == 1)
    }

    @Test("A bullet-separated inline ingredient list")
    func bulletInlineList() {
        let p = parse("Sheet pan dinner\nIngredients: chicken thighs • baby potatoes • olive oil • rosemary\nMethod: Roast everything at 425F for 40 minutes.")
        #expect(ingredients(p) == ["chicken thighs", "baby potatoes", "olive oil", "rosemary"])
        #expect(steps(p) == ["Roast everything at 425F for 40 minutes."])
    }

    @Test("A very long post is parsed quickly")
    func longPost() {
        var lines = ["Mega recipe", "Ingredients"]
        for i in 0..<90 { lines.append("\(i + 1) cups of item number \(i)") }
        lines.append("Method")
        for i in 0..<90 { lines.append("\(i + 1). Stir pot number \(i) for 5 minutes") }
        let start = Date()
        let p = parse(lines.joined(separator: "\n"))
        #expect(p.ingredients.count == 90)
        #expect(p.steps.count == 90)
        #expect(Date().timeIntervalSince(start) < 5)
    }

    // MARK: - Drafts

    @Test("draft(from:) parses ingredient lines, extracts timers, and carries notes + review notices")
    func draftBuilding() {
        let p = parse(XRecipePostCorpus.twoColumn)
        let draft = SocialPostRecipeParser.draft(from: p, sourceURL: URL(string: "https://x.com/a/status/1"), sourceName: "X @a")
        #expect(draft.title == "Golden Honey Herbal Elixir")
        #expect(draft.sourceName == "X @a")
        #expect(draft.ingredients.count == 5)
        #expect(draft.ingredients[0].quantity == 1)
        #expect(draft.ingredients[0].unit == "tsp")
        #expect(draft.ingredients[0].item == "Ginger")
        #expect(draft.ingredients[4].quantity == 5)
        #expect(draft.ingredients[4].unit == "tbsp")
        #expect(draft.notes?.contains("Black pepper, not only") == true)
        #expect(draft.reviewNotices?.isEmpty == false)

        let timed = SocialPostRecipeParser.draft(from: parse(XRecipePostCorpus.classic))
        #expect(timed.steps[0].timers.first?.seconds == 9 * 60)
        #expect(timed.notes == nil)
        #expect(timed.reviewNotices == nil)
    }

    @Test("Ranges and 'of' are handled by the ingredient parser")
    func rangeIngredientParsing() {
        let range = IngredientParser().parse("2-3 tbsp honey")
        #expect(range.quantity == 2)
        #expect(range.unit == "tbsp")
        #expect(range.item == "honey")
        let words = IngredientParser().parse("2 cups of flour")
        #expect(words.item == "flour")
    }

    @Test("Notes-only fallback: the cleaned text without the title, no ingredients or steps invented")
    func notesOnly() {
        let p = parse("Spicy ramen thing 🍜\nHonestly just vibes and chili oil, you know the drill.\n#ramen")
        #expect(p.reliability == .unusable)
        let draft = SocialPostRecipeParser.notesOnlyDraft(from: p, sourceName: "X")
        #expect(draft.title == "Spicy ramen thing")
        #expect(draft.ingredients.isEmpty)
        #expect(draft.steps.isEmpty)
        #expect(draft.notes == "Honestly just vibes and chili oil, you know the drill.")
        #expect(draft.reviewNotices?.isEmpty == false)
    }

    @Test("A saved Recipe gets the draft's notes as its notes")
    func recipeNotes() {
        let draft = RecipeDraft(title: "T", notes: "Intro text")
        #expect(Recipe(draft: draft).personalNotes == "Intro text")
        #expect(Recipe(draft: RecipeDraft(title: "T")).personalNotes == nil)
    }

    // MARK: - The post used by the X-import UI tests

    private static let selectedPostText = """
    Weeknight Garlic Shrimp Pasta \u{1F364}\u{1F9F5} (1/4)

    Ingredients \u{1F447}
    \u{2022} 8 oz linguine
    \u{2022} 1 lb shrimp, peeled
    \u{2022} 4 tbsp butter
    \u{2022} 4 cloves garlic, minced
    \u{2022} Juice of 1 lemon

    2/4 Method \u{1F447}
    1. Boil the pasta for 9 minutes.
    2. Melt butter, cook garlic 2 minutes, add shrimp, toss with pasta.
    3. Finish with the lemon juice.

    4/4 Save this for later and follow @someone for more!
    #pasta #dinner
    """

    @Test("Selected post text with thread markers, headers, promo and hashtags imports cleanly")
    func selectedPostTextIsStructured() {
        let p = parse(Self.selectedPostText)
        #expect(p.reliability == .structured)
        #expect(p.title == "Weeknight Garlic Shrimp Pasta")
        #expect(ingredients(p) == ["8 oz linguine", "1 lb shrimp, peeled", "4 tbsp butter", "4 cloves garlic, minced", "Juice of 1 lemon"])
        #expect(steps(p) == ["Boil the pasta for 9 minutes.", "Melt butter, cook garlic 2 minutes, add shrimp, toss with pasta.", "Finish with the lemon juice."])
        #expect(!p.notes.joined().lowercased().contains("follow"))
    }

    @Test("A post whose line breaks were lost is refused, not guessed (what a launch argument cut at its first newline looks like)")
    func lostLineBreaksAreRefused() {
        let firstLineOnly = Self.selectedPostText.components(separatedBy: "\n").first ?? ""
        #expect(parse(firstLineOnly).reliability == .unusable)
        #expect(parse(Self.selectedPostText.replacingOccurrences(of: "\n", with: " ")).reliability == .unusable)
    }
}
