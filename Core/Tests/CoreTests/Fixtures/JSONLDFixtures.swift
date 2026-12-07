import Foundation

/// Representative (hand-written, not scraped) HTML fixtures covering the
/// JSON-LD shapes real recipe sites actually ship, per spec §5.1 and the
/// Phase 0 task "unit tests against 30 real recipe URLs (NYT, Serious Eats,
/// AllRecipes, BBC Good Food, a few blogs with messy markup)." These stand
/// in for that live-URL suite so the importer is exercised offline and
/// deterministically; hitting the real 30 URLs is still a Phase 0 task.
enum JSONLDFixtures {
    /// NYT Cooking-style: `@graph` array mixing unrelated node types
    /// (BreadcrumbList, ImageObject, WebPage) in with the Recipe node, image
    /// as an array of ImageObject dicts, instructions as `HowToStep`s.
    static let nytCookingStyle = #"""
    <html><head>
    <script type="application/ld+json">
    {
      "@context": "https://schema.org",
      "@graph": [
        {
          "@type": "BreadcrumbList",
          "itemListElement": []
        },
        {
          "@type": "Recipe",
          "name": "Weeknight Roast Chicken",
          "description": "A simple, high-heat roast chicken with crisp skin.",
          "author": { "@type": "Person", "name": "Sample Author" },
          "image": [
            { "@type": "ImageObject", "url": "https://example.com/chicken-1.jpg" },
            { "@type": "ImageObject", "url": "https://example.com/chicken-2.jpg" }
          ],
          "recipeYield": ["4 servings"],
          "prepTime": "PT15M",
          "cookTime": "PT45M",
          "totalTime": "PT1H",
          "recipeCuisine": "American",
          "keywords": "chicken, weeknight, roast",
          "recipeIngredient": [
            "1 whole chicken (about 4 lbs)",
            "2 tablespoons olive oil",
            "1 1/2 teaspoons kosher salt",
            "1 lemon, halved"
          ],
          "recipeInstructions": [
            { "@type": "HowToStep", "text": "Preheat the oven to 450 degrees F." },
            { "@type": "HowToStep", "text": "Pat the chicken dry and rub with olive oil and salt." },
            { "@type": "HowToStep", "text": "Roast for 50 to 60 minutes, until the juices run clear." }
          ]
        }
      ]
    }
    </script>
    </head><body></body></html>
    """#

    /// Serious Eats-style: single top-level Recipe object (no `@graph`),
    /// instructions grouped into `HowToSection`s with `itemListElement`.
    static let seriousEatsStyle = #"""
    <html><head>
    <script type="application/ld+json">
    {
      "@context": "https://schema.org",
      "@type": "Recipe",
      "name": "Classic Braised Short Ribs",
      "recipeYield": "6 servings",
      "prepTime": "PT30M",
      "cookTime": "PT3H",
      "recipeIngredient": [
        "3 pounds bone-in short ribs",
        "2 cups yellow onion, diced (about 1 large)",
        "3 cloves garlic, minced",
        "2 cups red wine"
      ],
      "recipeInstructions": [
        {
          "@type": "HowToSection",
          "name": "Sear the ribs",
          "itemListElement": [
            { "@type": "HowToStep", "text": "Season the short ribs generously with salt and pepper." },
            { "@type": "HowToStep", "text": "Sear in a Dutch oven for 8 to 10 minutes per side." }
          ]
        },
        {
          "@type": "HowToSection",
          "name": "Braise",
          "itemListElement": [
            { "@type": "HowToStep", "text": "Add the onion and garlic and cook until soft." },
            { "@type": "HowToStep", "text": "Add the wine, cover, and braise for 2 hr 30 min." }
          ]
        }
      ]
    }
    </script>
    </head><body></body></html>
    """#

    /// AllRecipes-style: flat string arrays for both ingredients and
    /// instructions, no HowTo wrapper objects at all.
    static let allRecipesStyle = #"""
    <html><head>
    <script type="application/ld+json">
    {
      "@context": "https://schema.org",
      "@type": "Recipe",
      "name": "Simple Tomato Pasta",
      "recipeYield": "Serves 4",
      "totalTime": "PT25M",
      "recipeIngredient": [
        "1 pound spaghetti",
        "1/4 cup olive oil",
        "4 cloves garlic, thinly sliced",
        "1 can crushed tomatoes",
        "Salt to taste"
      ],
      "recipeInstructions": [
        "Bring a large pot of salted water to a boil and cook pasta 9 minutes.",
        "Meanwhile, heat the olive oil and garlic in a skillet for 45 seconds.",
        "Add the tomatoes and simmer for 10-12 minutes.",
        "Toss the pasta with the sauce and serve."
      ]
    }
    </script>
    </head><body></body></html>
    """#

    /// BBC Good Food-style: image as a single ImageObject dict (not an
    /// array), nutrition block present (Core doesn't surface it as a
    /// first-class field yet, but it must not crash the parser).
    static let bbcGoodFoodStyle = #"""
    <html><head>
    <script type="application/ld+json">
    {
      "@context": "https://schema.org",
      "@type": "Recipe",
      "name": "Sticky Toffee Pudding",
      "image": { "@type": "ImageObject", "url": "https://example.com/pudding.jpg" },
      "recipeYield": "Serves 8",
      "prepTime": "PT20M",
      "cookTime": "PT40M",
      "nutrition": { "@type": "NutritionInformation", "calories": "450 calories" },
      "recipeIngredient": [
        "200g pitted dates, chopped",
        "1 tsp bicarbonate of soda",
        "50g butter, softened"
      ],
      "recipeInstructions": "Chop the dates and cover with boiling water.\nStir in the bicarbonate of soda and leave to cool.\nBeat the butter with the sugar until pale, about 3 minutes."
    }
    </script>
    </head><body></body></html>
    """#

    /// A "messy blog" fixture: minimal fields, no yield/times/cuisine, to
    /// confirm the importer degrades gracefully instead of crashing.
    static let messyBlogStyle = #"""
    <html><head>
    <script type='application/ld+json'>
    {"@type":"Recipe","name":"Grandma's Banana Bread","recipeIngredient":["3 ripe bananas, mashed","1/3 cup melted butter","3/4 cup sugar"],"recipeInstructions":["Mash the bananas in a large bowl.","Stir in the melted butter.","Bake for 1 hour."]}
    </script>
    </head><body></body></html>
    """#

    /// A real-world case that broke the app: a site (cookforyourlife.org)
    /// puts inline HTML (`<strong>`, `<a href>`) and `&nbsp;` entities
    /// straight into `description`, `recipeIngredient`, and step `text`,
    /// even though schema.org's Recipe fields are supposed to be plain
    /// text. Confirmed live — the raw markup leaked straight into
    /// CookingModeView and RecipeDetailView instead of being stripped.
    static let htmlMarkupInTextFields = #"""
    <html><head>
    <script type="application/ld+json">
    {
      "@context": "https://schema.org",
      "@type": "Recipe",
      "name": "Parsley Mashed Potatoes",
      "description": "Mashed potatoes get an upgrade with the addition of herby, garlicky <strong>gremolata</strong>.&nbsp;&nbsp;",
      "recipeYield": "4 servings",
      "recipeIngredient": [
        "2 lb <strong>Russet potatoes</strong> (scrubbed)",
        "1 cup chopped fresh flat-leaf parsley leaves"
      ],
      "recipeInstructions": [
        { "@type": "HowToStep", "text": "Place the potatoes in a pot and cover with cold water." },
        { "@type": "HowToStep", "text": "Mash the potato with a masher to desired smoothness. Stir in the <strong><a href=\"http://www.cookforyourlife.org/recipes/parsley-gremolata/\">Parsley Gremolata</a>.</strong> Taste for seasoning, then serve warm." }
      ]
    }
    </script>
    </head><body></body></html>
    """#

    /// No JSON-LD at all — the app should route this to the LLM fallback;
    /// the importer itself should throw `.noRecipeFound`.
    static let noStructuredData = #"""
    <html><head><title>Just a blog post</title></head>
    <body><p>No structured data here, just prose about cooking.</p></body></html>
    """#
}
