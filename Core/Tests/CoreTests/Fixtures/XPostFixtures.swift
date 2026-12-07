import Foundation

/// X post fixtures. The two oEmbed bodies are verbatim responses from
/// `publish.x.com/oembed` (captured 2026-10-04 for public posts); the
/// browser payloads are hand-written in the shape
/// `XPostExtractor.browserExtractionScript` returns.
enum XPostFixtures {
    /// A long recipe post — oEmbed cut it off at ~280 characters ("This herbal…").
    static let oEmbedLongTruncated = #"""
{"url":"https:\/\/x.com\/BarbaraOneillAU\/status\/1847973920655151167","author_name":"Barbara Oneill","author_url":"https:\/\/x.com\/BarbaraOneillAU","html":"\u003Cblockquote class=\"twitter-tweet\"\u003E\u003Cp lang=\"en\" dir=\"ltr\"\u003EGolden Honey Herbal Elixir  \uD83C\uDF6F✨\u003Cbr\u003E\u003Cbr\u003E❤️Ginger            1 Tsp\u003Cbr\u003E❤️Cinnamon     1 Tsp\u003Cbr\u003E❤️Turmeric        1 Tsp\u003Cbr\u003E❤️Black Pepper 1 Tsp\u003Cbr\u003E❤️Honey              5 Tbsp\u003Cbr\u003EBlack pepper, not only offers so many incredible health benefits, and also enhances the absorption of turmeric.\u003Cbr\u003E\u003Cbr\u003EThis herbal… \u003Ca href=\"https:\/\/t.co\/Gl68wSce00\"\u003Epic.twitter.com\/Gl68wSce00\u003C\/a\u003E\u003C\/p\u003E&mdash; Barbara Oneill (@BarbaraOneillAU) \u003Ca href=\"https:\/\/x.com\/BarbaraOneillAU\/status\/1847973920655151167?ref_src=twsrc%5Etfw\"\u003EOctober 20, 2024\u003C\/a\u003E\u003C\/blockquote\u003E\n\n","width":550,"height":null,"type":"rich","cache_age":"3153600000","provider_name":"X","provider_url":"https:\/\/x.com","version":"1.0"}
"""#

    /// A short post — returned in full.
    static let oEmbedShort = #"""
{"url":"https:\/\/x.com\/jack\/status\/20","author_name":"jack","author_url":"https:\/\/x.com\/jack","html":"\u003Cblockquote class=\"twitter-tweet\"\u003E\u003Cp lang=\"en\" dir=\"ltr\"\u003Ejust setting up my twttr\u003C\/p\u003E&mdash; jack (@jack) \u003Ca href=\"https:\/\/x.com\/jack\/status\/20?ref_src=twsrc%5Etfw\"\u003EMarch 21, 2006\u003C\/a\u003E\u003C\/blockquote\u003E\n\n","width":550,"height":null,"type":"rich","cache_age":"3153600000","provider_name":"X","provider_url":"https:\/\/x.com","version":"1.0"}
"""#

    static let fxTwitterRecipe = #"""
    {"code":200,"message":"OK","tweet":{"url":"https://x.com/chefmara/status/111","id":"111","text":"Garlic Butter Shrimp Pasta 🍤\n\n1/ Ingredients 👇\n• 8 oz linguine\n• 1 lb shrimp\n• 4 tbsp butter\n\n2/ Boil the pasta for 9 minutes.\nSauté the garlic.","author":{"screen_name":"chefmara","name":"Chef Mara"},"quote":null}}
    """#

    /// A three-post thread by @chefmara, with a reply from someone else in
    /// the middle of nothing (after the thread) and a quote-tweet block.
    static let browserThread = #"""
    {"url":"https://x.com/chefmara/status/1001","posts":[
      {"id":"1001","handle":"chefmara","name":"Chef Mara","text":"Weeknight Garlic Shrimp Pasta 🍤🧵\n\nIngredients:\n8 oz linguine\n1 lb shrimp\n4 tbsp butter","quoted":""},
      {"id":"1002","handle":"chefmara","name":"Chef Mara","text":"2/ Boil the pasta for 9 minutes.\nMelt butter and cook garlic 2 minutes.","quoted":""},
      {"id":"1003","handle":"chefmara","name":"Chef Mara","text":"3/ Toss everything together and serve with lemon.","quoted":""},
      {"id":"1004","handle":"hungryfan","name":"Fan","text":"This looks amazing!!","quoted":""}
    ],"article":null}
    """#

    static let browserQuotePost = #"""
    {"url":"https://x.com/me/status/9","posts":[
      {"id":"9","handle":"me","name":"Me","text":"making this tonight","quoted":"Easy Chili\n1 lb beef\n1 can beans\nSimmer 30 minutes."}
    ],"article":null}
    """#

    static let browserArticle = #"""
    {"url":"https://x.com/chefmara/status/2000","posts":[
      {"id":"2000","handle":"chefmara","name":"Chef Mara","text":"New article: my sourdough guide https://t.co/abc","quoted":""}
    ],"article":{"title":"Sourdough for Beginners","text":"Ingredients\n500 g flour\n350 g water\n\nMethod\nMix and rest 30 minutes."}}
    """#
}
