import Foundation

/// Hand-written HTML fixtures shaped like what YouTube and Instagram
/// actually serve server-side (trimmed to just the parts `SocialCaptionExtractor`
/// reads) — not scraped copies of a real page, but structurally faithful to
/// the embedded `ytInitialPlayerResponse` JSON blob and `og:description` meta
/// tag those sites are built around.
enum SocialCaptionFixtures {
    static let youtubeWatchPage = #"""
    <html><head><title>Weeknight Fried Rice - YouTube</title></head>
    <body>
    <script>var ytInitialPlayerResponse = {"responseContext":{"foo":"bar"},"videoDetails":{"videoId":"abc123","title":"Weeknight Fried Rice","lengthSeconds":"300","channelId":"UC123","isOwnerViewing":false,"shortDescription":"INGREDIENTS:\n2 cups cooked rice\n2 eggs\n1 tbsp soy sauce\n\nMETHOD:\n1. Heat oil in a wok.\n2. Scramble eggs & set aside.\n3. Stir fry rice for 5 minutes.","isCrawlable":true,"thumbnail":{"thumbnails":[]}}};</script>
    </body></html>
    """#

    static let instagramPostPage = #"""
    <html><head>
    <meta property="og:title" content="Chef Jamie on Instagram" />
    <meta property="og:description" content="1,204 Likes, 56 Comments - Chef Jamie (@chefjamie) on Instagram: &quot;Crispy Smashed Potatoes 🥔

    Ingredients:
    - 1.5 lbs baby potatoes
    - 3 tbsp olive oil
    - Salt &amp; pepper

    Method:
    1. Boil potatoes until fork tender.
    2. Smash and roast at 450F for 20 minutes.&quot;" />
    </head><body></body></html>
    """#
}
