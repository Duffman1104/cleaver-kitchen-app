import Foundation

/// Realistic X recipe-post texts (hand-written to mirror what people actually
/// post: emoji headers, hashtags, engagement bait, threads, two-column lists…)
/// used to pin down `SocialPostRecipeParser`.
enum XRecipePostCorpus {
    /// Headers + bullets + numbered method + hashtags.
    static let classic = """
    Garlic Butter Shrimp Pasta 🍤

    Ingredients:
    • 8 oz linguine
    • 1 lb shrimp, peeled
    • 4 tbsp butter
    • 4 cloves garlic, minced
    • Salt & pepper

    Method:
    1. Boil the pasta for 9 minutes.
    2. Melt the butter and cook the garlic for 2 minutes.
    3. Add the shrimp and cook 3 minutes per side.
    4. Toss with the pasta and serve.

    #pasta #recipe #dinner
    """

    /// Hype opener, emoji headers, keycap numbers, outro, engagement bait.
    static let emojiHeadersAndBait = """
    This is the BEST pasta you'll ever make 🔥🔥

    🛒 Ingredients
    🍝 200g spaghetti
    🧄 3 cloves garlic
    🫒 4 tbsp olive oil
    🌶 1 tsp chili flakes

    👩‍🍳 Method
    1️⃣ Cook spaghetti in salted water until al dente
    2️⃣ Fry garlic in olive oil until golden
    3️⃣ Add chili and toss with the pasta

    Enjoy! 😋

    Follow me @chefbob for more recipes!
    Like & RT if you'll try this
    #pasta #foodie
    """

    /// No headers: title, quantity lines, imperative lines, a save-this outro.
    static let noHeaders = """
    Weeknight chicken fajitas 🌮

    2 chicken breasts, sliced
    1 bell pepper
    1 onion
    2 tbsp fajita seasoning
    Juice of 1 lime

    Cook the chicken in a hot skillet for 6 minutes.
    Add peppers and onion, cook 5 more minutes.
    Serve in warm tortillas.

    Save this for later! 🔖
    """

    /// The shape of the Golden Honey Herbal Elixir post: two-column
    /// "Name   qty" lines behind emoji bullets, then prose.
    static let twoColumn = """
    Golden Honey Herbal Elixir  🍯✨

    ❤️Ginger            1 Tsp
    ❤️Cinnamon     1 Tsp
    ❤️Turmeric        1 Tsp
    ❤️Black Pepper 1 Tsp
    ❤️Honey              5 Tbsp
    Black pepper, not only offers so many incredible health benefits, and also enhances the absorption of turmeric.

    This herbal elixir is a daily ritual.
    Mix all ingredients in a jar and stir well.
    Take 1 teaspoon each morning on an empty stomach.
    """

    /// A thread joined from several posts, with "n/5" markers and a closing plug.
    static let thread = """
    Garlic Butter Shrimp Pasta 🍤🧵

    1/5 Ingredients you need 👇
    8 oz linguine
    1 lb shrimp
    4 tbsp butter
    4 cloves garlic

    2/5 Boil the pasta for 9 minutes.

    3/5 Melt butter, cook the garlic 2 minutes, then add the shrimp.

    4/5 Toss everything together and serve with lemon.

    5/5 If you liked this thread, follow me and RT the first post! 🙏
    """

    /// Inline "Ingredients: a, b, c" and "Step 1:" labels.
    static let inlineList = """
    Easy pancakes 🥞
    Ingredients: 1 cup flour, 1 egg, 1 cup milk, 2 tbsp sugar, pinch of salt
    Step 1: Whisk everything together.
    Step 2: Pour the batter onto a hot pan.
    Step 3: Flip when bubbles form.
    """

    /// A retweet prefix on the first line plus a one-line method.
    static let retweet = """
    RT @chefmara: Easy Chili 🌶
    1 lb ground beef
    1 can kidney beans
    1 can diced tomatoes
    1 tbsp chili powder
    Brown the beef. Add everything else. Simmer for 30 minutes.
    """

    /// Engagement bait everywhere, one real step inside.
    static let engagementBait = """
    Crispy Air Fryer Wings 🍗
    2 lbs chicken wings
    1 tbsp baking powder
    1 tsp salt
    1 tsp garlic powder
    Toss the wings in the mix. Air fry at 400F for 25 minutes, flipping halfway.
    🔖 Bookmark this
    🔁 RT to share
    ❤️ Like if you'd try these
    💬 Comment "WINGS" and I'll DM you the sauce recipe
    Follow @wingguy for more
    https://t.co/AbCdEf123
    #airfryer #wings
    """

    /// "Follow the package directions" is a real step, not "follow me".
    static let followThePackage = """
    Quick Mac & Cheese
    1 box macaroni (8 oz)
    2 cups shredded cheddar
    1 cup milk
    Follow the package directions to cook the macaroni.
    Drain, return to the pot, add the milk and cheese, and stir until melted.
    """

    /// Fractions at the start of lines must stay ingredients, not "1/2" thread markers.
    static let fractions = """
    Pantry pancakes

    Ingredients
    1/2 cup flour
    1/4 tsp salt
    1/2 onion, grated
    3/4 cup milk
    1 1/2 tsp baking powder

    Directions
    Mix everything. Fry in a hot pan until golden on both sides.
    """

    /// Servings and times line, sub-section labels.
    static let sectionsAndMeta = """
    Chicken Tikka Masala

    Serves 4 • Prep 15 min • Cook 30 min

    Ingredients
    For the chicken:
    1 lb chicken thighs
    1/2 cup yogurt
    1 tbsp garam masala
    For the sauce:
    1 can crushed tomatoes
    1 cup cream
    1 onion, diced

    Method
    Marinate the chicken in yogurt and garam masala for 1 hour.
    Grill the chicken until charred.
    Simmer onion, tomatoes and cream for 15 minutes.
    Stir in the chicken and serve with rice.

    Tip: use thighs, they stay juicy.
    """

    /// Ingredients with ranges and word numbers.
    static let rangesAndWords = """
    Honey Soy Salmon
    2-3 tbsp honey
    2 tbsp soy sauce
    two cloves garlic, minced
    a pinch of chili flakes
    4 salmon fillets
    Whisk the honey, soy and garlic.
    Brush over the salmon.
    Bake at 400F for 12-15 minutes.
    """

    /// X's UI chrome that leaks into the logged-out DOM, plus a reply.
    static let uiChrome = """
    Overnight oats 🥣
    1/2 cup oats
    1/2 cup milk
    1 tbsp chia seeds
    Stir everything together in a jar.
    Refrigerate overnight.
    Show more
    Translate post
    10:45 AM · Oct 4, 2026
    1.2K Views
    Replying to @chefmara
    @someone this looks amazing!!
    """

    /// Ingredients only, no method.
    static let ingredientsOnly = """
    Spicy margarita 🍹

    Ingredients:
    2 oz tequila
    1 oz lime juice
    1/2 oz agave
    3 slices jalapeño

    Save this for the weekend 🔖
    """

    /// All-caps headers, "what you'll need", bullets in the steps.
    static let capsHeaders = """
    BANANA BREAD 🍌

    WHAT YOU'LL NEED
    3 ripe bananas
    1/3 cup melted butter
    3/4 cup sugar
    1 egg
    1 tsp vanilla
    1 1/2 cups flour

    DIRECTIONS
    - Preheat oven to 350F
    - Mash bananas and mix in butter
    - Stir in sugar, egg and vanilla
    - Fold in flour and pour into a loaf pan
    - Bake for 60 minutes
    """

    /// Steps only, as "1)" numbering with no ingredient list.
    static let stepsOnlyNumbered = """
    How to make perfect rice:
    1) Rinse the rice until the water runs clear
    2) Add 1.5 cups water per cup of rice
    3) Bring to a boil, then cover and cook on low for 15 minutes
    4) Rest for 10 minutes, then fluff with a fork
    """

    /// Ingredients as a numbered list, steps under a header.
    static let numberedIngredients = """
    Tomato soup
    Ingredients
    1. 2 lbs tomatoes
    2. 1 onion
    3. 2 cups stock
    Steps
    1. Roast the tomatoes and onion for 30 minutes.
    2. Blend with the stock.
    3. Simmer for 10 minutes and serve.
    """

    // MARK: - Shapes that can't be read reliably

    /// Pure prose, first person, no ingredients, no instructions.
    static let proseOnly = """
    I've been making sourdough for 3 years and here's what I learned. Hydration matters more than anything else. Start with 75% and go up. Be patient with your starter. It will reward you.

    Also never use cold water. Trust the process. 🍞
    """

    /// Not about food at all.
    static let notARecipe = "just setting up my twttr"

    /// A question / teaser with a thread emoji and nothing else.
    static let teaser = """
    Best pizza in NYC? Thread 🧵👇

    #pizza #nyc
    """

    /// Praise and a plug.
    static let replyChatter = """
    Thanks so much for all the love on this recipe!! 🙏
    My cookbook is out now, link in bio
    Follow me for more
    """

    // MARK: - Shapes that are read with a warning

    /// A prose thread of numbered instruction paragraphs, no ingredient list.
    static let proseThread = """
    How I make crispy roast potatoes 🥔🧵

    1/ Parboil your potatoes for 10 minutes in salted water, then drain and shake them in the colander to rough up the edges.

    2/ Heat oil in a roasting tray until smoking hot. Add the potatoes carefully.

    3/ Roast at 220C for 45 minutes, turning once.

    4/ Season with flaky salt and serve immediately. That's it!
    """

    /// Quantities buried in instruction sentences, no list.
    static let quantitiesInProse = """
    Lemon Garlic Chicken 🍋

    Marinate 2 lb chicken thighs in 3 tbsp olive oil, 4 cloves minced garlic, and the juice of 2 lemons for 30 minutes.
    Bake at 400F for 25 minutes.
    Serve with rice.
    """

    /// Bare imperative lines, no headers, no numbers, no quantities.
    static let bareImperatives = """
    Garlic noodles:
    Boil the noodles
    Sauté garlic in butter
    Toss with soy sauce and parmesan
    Top with scallions
    """

    /// Intro text before the title-less list; sub-hype lines.
    static let introFluff = """
    OK so you guys asked for this recipe and I finally wrote it down!! 😍
    Game changer for busy weeknights

    Ingredients
    1 lb ground turkey
    1 packet taco seasoning
    8 tortillas

    Directions
    Brown the turkey, then stir in the seasoning and 1/2 cup water.
    Simmer for 5 minutes and spoon into tortillas.
    """

    /// Wrapped step lines.
    static let wrappedSteps = """
    Simple vinaigrette
    Ingredients
    3 tbsp olive oil
    1 tbsp vinegar
    1 tsp mustard
    Method
    1. Whisk the mustard and vinegar
    until smooth.
    2. Slowly drizzle in the oil while whisking.
    """


    // MARK: - Second batch

    /// Arrow bullets on steps, metric quantities, unicode fractions, a P.S.
    static let arrowBullets = """
    Recipe: Creamy Tuscan Chicken (thread)

    Here's how I make it 👇

    – 500g chicken breast
    – ½ cup sun-dried tomatoes
    – 200ml double cream
    – 2 handfuls of spinach
    – Salt, pepper & garlic powder

    👉 Season the chicken and sear 5 minutes each side
    👉 Add tomatoes and cream, simmer 8 minutes
    👉 Stir in spinach until wilted

    P.S. this reheats really well!
    """

    /// One long inline method after a header.
    static let inlineMethod = """
    Fluffy scrambled eggs
    Ingredients: 3 eggs, 1 tbsp butter, 2 tbsp milk, salt
    Instructions: Whisk the eggs with milk and salt. Melt butter over low heat, pour in eggs and stir slowly until just set.
    """

    /// A numbered listicle that isn't a recipe.
    static let listicle = """
    5 foods to eat every day:
    1. Oats
    2. Eggs
    3. Spinach
    4. Greek yogurt
    5. Berries

    Follow for more health tips 💪
    """

    /// A recipe post whose "steps" are plain sentences under a Method header.
    static let plainSentences = """
    Grandma's rice pudding

    Ingredients 👇
    1 cup rice
    4 cups milk
    1/2 cup sugar
    1 cinnamon stick

    Method 👇
    The rice goes in the milk with the cinnamon and sugar.
    Cook it low and slow for about 40 minutes, stirring often.
    It should be thick and creamy at the end.
    """

    /// Mentions in the middle of the post and a credit line.
    static let credits = """
    Spaghetti Aglio e Olio

    Ingredients
    200g spaghetti
    4 cloves garlic, sliced
    1/3 cup olive oil
    chili flakes
    parsley

    Directions
    Boil the spaghetti until al dente, reserving a cup of pasta water.
    Gently cook the garlic in the oil until just golden.
    Toss the pasta in the pan with a splash of pasta water.

    Recipe via @nonna_kitchen, thanks for teaching me!
    """

    /// "Step 1️⃣" with the number on its own line.
    static let numberOwnLine = """
    Step 1
    Mix the dry ingredients
    Step 2
    Add wet ingredients and stir
    """

    /// A titled recipe whose first quantity line is the 2nd line with no blank.
    static let tight = """
    Pico de gallo 🍅
    4 tomatoes, diced
    1/2 red onion, minced
    1 jalapeño, minced
    1/4 cup cilantro
    Juice of 1 lime
    Salt to taste
    Mix everything and let sit for 15 minutes.
    """

    /// A recipe describing temperature at line start.
    static let temperatureLines = """
    Roast potatoes
    2 lbs potatoes
    3 tbsp olive oil
    1 tsp salt
    425F oven
    Toss the potatoes with oil and salt.
    Roast for 35 minutes, flipping once.
    """

    static let all: [(name: String, text: String)] = [
        ("classic", classic), ("emojiHeadersAndBait", emojiHeadersAndBait), ("noHeaders", noHeaders),
        ("twoColumn", twoColumn), ("thread", thread), ("inlineList", inlineList), ("retweet", retweet),
        ("engagementBait", engagementBait), ("followThePackage", followThePackage), ("fractions", fractions),
        ("sectionsAndMeta", sectionsAndMeta), ("rangesAndWords", rangesAndWords), ("uiChrome", uiChrome),
        ("ingredientsOnly", ingredientsOnly), ("capsHeaders", capsHeaders), ("stepsOnlyNumbered", stepsOnlyNumbered),
        ("numberedIngredients", numberedIngredients), ("proseOnly", proseOnly), ("notARecipe", notARecipe),
        ("teaser", teaser), ("replyChatter", replyChatter), ("proseThread", proseThread),
        ("quantitiesInProse", quantitiesInProse), ("bareImperatives", bareImperatives), ("introFluff", introFluff),
        ("wrappedSteps", wrappedSteps),
        ("arrowBullets", arrowBullets), ("inlineMethod", inlineMethod), ("listicle", listicle), ("plainSentences", plainSentences),
        ("credits", credits), ("numberOwnLine", numberOwnLine), ("tight", tight), ("temperatureLines", temperatureLines),
    ]
}
