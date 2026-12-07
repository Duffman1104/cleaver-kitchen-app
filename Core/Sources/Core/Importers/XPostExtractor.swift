import Foundation

/// The readable content of an X post (or a same-author thread), before it's
/// cleaned up and handed to the text → recipe path.
public struct XPostContent: Equatable, Sendable {
    public var text: String
    public var authorName: String?
    public var handle: String?
    /// Text of a quoted post, when the post quotes another one.
    public var quotedText: String?
    /// `true` when the source only had the beginning of a long post (oEmbed
    /// cuts long posts off at ~280 characters with a "…").
    public var isTruncated: Bool
    /// Photo URLs attached to the post (tweet photos, video posters), in
    /// reading order — only from sources that expose them (fxtwitter, the
    /// live page). oEmbed carries none.
    public var imageURLs: [URL]
    /// `true` when the post has attached media (oEmbed shows a
    /// `pic.twitter.com` link) — so the app can say "this post has a photo"
    /// when it couldn't fetch it.
    public var hasMedia: Bool

    /// `true` when the post announces itself as the start of a thread
    /// ("🧵", "In this thread…", "1/", "(1/7)"). oEmbed returns exactly one
    /// post, never its replies, so for these the rest of the recipe is
    /// missing and only the in-app browser (which sees the whole thread) can
    /// get it.
    public var looksLikeThreadStart: Bool {
        if text.contains("🧵") { return true }
        let patterns = [
            #"(?i)\b(?:in\s+this|a|the\s+following|short|quick)\s+thread\b"#,
            #"(?i)\bthread\s*(?:👇|⬇️|:)"#,
            #"(?m)^\s*1/(?=\s)"#,          // "1/ Start with…" (not "1/2 cup")
            #"(?m)^\s*\(1\s*/\s*\d{1,2}\)"#,  // "(1/7) …"
            #"(?m)\(1\s*/\s*\d{1,2}\)\s*$"#,  // "… (1/7)"
        ]
        return patterns.contains { text.range(of: $0, options: .regularExpression) != nil }
    }

    public init(text: String, authorName: String? = nil, handle: String? = nil, quotedText: String? = nil, isTruncated: Bool = false, imageURLs: [URL] = [], hasMedia: Bool = false) {
        self.imageURLs = imageURLs
        self.hasMedia = hasMedia || !imageURLs.isEmpty
        self.text = text
        self.authorName = authorName
        self.handle = handle
        self.quotedText = quotedText
        self.isTruncated = isTruncated
    }
}

/// Turns what the three ways of reading a public X post return — X's oEmbed
/// JSON, an optional third-party mirror's JSON, and the payload that
/// `browserExtractionScript` pulls out of a live `WKWebView` — into
/// recipe-ready plain text for `TextImporter`, the same endpoint YouTube
/// descriptions and Instagram captions already feed (`SocialCaptionExtractor`).
///
/// Pure parsing, no networking (fetching lives in the App target).
public enum XPostExtractor {

    // MARK: - oEmbed (X's own, documented, keyless)

    /// Parses the JSON `publish.twitter.com/oembed` returns. Its `html` field
    /// is a `<blockquote class="twitter-tweet"><p>…post text…</p>&mdash; Name
    /// (@handle) <a>date</a></blockquote>`.
    public static func parseOEmbed(_ data: Data) -> XPostContent? {
        struct OEmbed: Decodable {
            var html: String?
            var author_name: String?
            var author_url: String?
        }
        guard let oembed = try? JSONDecoder().decode(OEmbed.self, from: data), let html = oembed.html else { return nil }
        guard var content = parseEmbedHTML(html) else { return nil }
        if content.authorName == nil { content.authorName = oembed.author_name }
        if content.handle == nil, let url = oembed.author_url.flatMap(URL.init(string:)) {
            content.handle = url.lastPathComponent.isEmpty ? nil : url.lastPathComponent
        }
        return content
    }

    /// The `<blockquote>` HTML on its own (oEmbed's `html` field, or an
    /// embed snippet someone pasted).
    public static func parseEmbedHTML(_ html: String) -> XPostContent? {
        guard let paragraph = firstMatch(pattern: #"(?is)<p\b[^>]*>(.*?)</p>"#, in: html) else { return nil }
        let text = htmlToText(paragraph)
        guard !text.isEmpty else { return nil }

        // "— Barbara Oneill (@BarbaraOneillAU) <a …>October 20, 2024</a>"
        var name: String?
        var handle: String?
        if let attribution = firstMatch(pattern: #"(?is)</p>\s*&mdash;\s*(.*?)\s*<a\b"#, in: html) {
            let plain = htmlToText(attribution)
            if let open = plain.range(of: #"\(@([A-Za-z0-9_]+)\)"#, options: .regularExpression) {
                handle = String(plain[open]).trimmingCharacters(in: CharacterSet(charactersIn: "(@)"))
                let before = plain[..<open.lowerBound].trimmingCharacters(in: .whitespaces)
                name = before.isEmpty ? nil : before
            }
        }

        // oEmbed cuts long posts at ~280 characters and ends them with "…"
        // (followed by a pic.twitter.com / t.co link when there was media).
        let withoutTrailingLinks = stripTrailingLinks(text)
        let truncated = withoutTrailingLinks.hasSuffix("…") && withoutTrailingLinks.count >= 150
        let hasMedia = text.range(of: #"(?i)\bpic\.(?:twitter|x)\.com/"#, options: .regularExpression) != nil
        return XPostContent(text: text, authorName: name, handle: handle, isTruncated: truncated, hasMedia: hasMedia)
    }

    // MARK: - Optional third-party mirror (api.fxtwitter.com)

    /// Parses `api.fxtwitter.com/<handle>/status/<id>`'s JSON — the only
    /// keyless source found that returns a long (note) post's full text. Not
    /// used unless the user opts in (see `ImportCoordinator`), since it's a
    /// non-X server.
    public static func parseFxTwitter(_ data: Data) -> XPostContent? {
        struct Response: Decodable {
            struct Author: Decodable { var screen_name: String?; var name: String? }
            struct Quote: Decodable { var text: String? }
            struct Media: Decodable {
                struct Item: Decodable { var url: String?; var thumbnail_url: String?; var type: String? }
                var photos: [Item]?
                var all: [Item]?
            }
            struct Tweet: Decodable { var text: String?; var author: Author?; var quote: Quote?; var media: Media? }
            var tweet: Tweet?
        }
        guard let response = try? JSONDecoder().decode(Response.self, from: data),
              let tweet = response.tweet,
              let text = tweet.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty
        else { return nil }
        // Photos first; for video / GIF posts the poster frame.
        var images: [URL] = []
        for item in tweet.media?.photos ?? [] {
            if let u = item.url.flatMap({ URL(string: $0) }) { images.append(u) }
        }
        if images.isEmpty {
            for item in tweet.media?.all ?? [] {
                if let u = (item.thumbnail_url ?? (item.type == "photo" ? item.url : nil)).flatMap({ URL(string: $0) }) { images.append(u) }
            }
        }
        return XPostContent(
            text: text,
            authorName: tweet.author?.name,
            handle: tweet.author?.screen_name,
            quotedText: tweet.quote?.text.flatMap { $0.isEmpty ? nil : $0 },
            imageURLs: images
        )
    }

    // MARK: - In-app browser (live DOM)

    /// Runs in `WebImportView`'s `WKWebView` (returns a JSON *string* via
    /// `evaluateJavaScript`). Collects every post `<article>` on the page in
    /// reading order, each with its author handle, status ID, own text and
    /// quoted text, plus an X Article's body if the page is one. Emoji are
    /// rendered by X as `<img alt="🍯">`, which `innerText` drops — so this
    /// walks nodes itself and keeps the `alt`.
    public static let browserExtractionScript: String = #"""
    (function () {
      var RESERVED = ['i', 'home', 'explore', 'search', 'settings', 'intent', 'share', 'messages', 'notifications', 'compose', 'login', 'signup', 'tos', 'privacy'];
      function nodeText(node) {
        var out = '';
        node.childNodes.forEach(function (c) {
          if (c.nodeType === 3) { out += c.nodeValue; }
          else if (c.nodeType === 1) {
            if (c.tagName === 'BR') { out += '\n'; }
            else if (c.tagName === 'IMG') { out += c.getAttribute('alt') || ''; }
            else if (c.tagName === 'P' || c.tagName === 'LI' || /^H[1-6]$/.test(c.tagName)) { out += nodeText(c) + '\n'; }
            else if (c.tagName === 'DIV' && c.getAttribute('data-block') === 'true') { out += nodeText(c) + '\n'; }
            else { out += nodeText(c); }
          }
        });
        return out;
      }
      // First link to a profile ("/handle", possibly absolute on m.x.com).
      function profileHandle(article) {
        var links = article.querySelectorAll('a[href]');
        for (var i = 0; i < links.length; i++) {
          var m = (links[i].getAttribute('href') || '').match(/^(?:https?:\/\/[a-z.]*(?:x|twitter)\.com)?\/([A-Za-z0-9_]{1,20})\/?$/);
          if (m && RESERVED.indexOf(m[1].toLowerCase()) < 0) { return m[1]; }
        }
        return '';
      }
      // First "/handle/status/<id>" link: prefer the timestamp's.
      function statusLink(article) {
        var time = article.querySelector('time');
        var candidates = [];
        if (time && time.closest('a')) { candidates.push(time.closest('a')); }
        article.querySelectorAll('a[href*="/status/"]').forEach(function (a) { candidates.push(a); });
        for (var i = 0; i < candidates.length; i++) {
          var m = (candidates[i].getAttribute('href') || '').match(/\/([A-Za-z0-9_]+)\/status\/(\d+)/);
          if (m) { return { handle: m[1], id: m[2] }; }
        }
        return { handle: '', id: '' };
      }
      function isInside(el, article, selector) {
        var q = el.closest(selector);
        return !!(q && q !== article && article.contains(q));
      }
      // Post text. X's classic layout marks it data-testid="tweetText"; the
      // newer logged-out layout drops every data-testid and just uses a
      // dir="auto" block, so fall back to that (outside links/buttons).
      function textBlocks(article) {
        var blocks = [].slice.call(article.querySelectorAll('[data-testid="tweetText"]'));
        if (!blocks.length) {
          blocks = [].slice.call(article.querySelectorAll('[dir="auto"]')).filter(function (el) {
            if (isInside(el, article, 'button, [role="button"], time, [data-testid="User-Name"]')) { return false; }
            if (el.querySelector('[dir="auto"]')) { return false; }
            return (el.innerText || '').trim().length > 0 && !/^@/.test((el.innerText || '').trim());
          });
        }
        return blocks;
      }
      // Tweet photos and video posters (never avatars or emoji). Images
      // inside a quoted-post card are reported separately.
      var MEDIA = /^https?:\/\/pbs\.twimg\.com\/(?:media\/|[a-z_]*_thumb\/|card_img\/)/;
      function mediaUrls(root, article) {
        var main = [], quoted = [];
        root.querySelectorAll('img, video').forEach(function (el) {
          var src = el.tagName === 'VIDEO' ? (el.getAttribute('poster') || '') : (el.currentSrc || el.getAttribute('src') || '');
          if (!MEDIA.test(src)) { return; }
          var link = el.closest('[role="link"]');
          var inQuote = !!(article && link && link.tagName !== 'A' && link !== article && article.contains(link));
          (inQuote ? quoted : main).push(src);
        });
        return { main: main, quoted: quoted };
      }
      var posts = [];
      document.querySelectorAll('article').forEach(function (article) {
        var link = statusLink(article);
        var handle = link.handle || profileHandle(article);
        var user = article.querySelector('[data-testid="User-Name"]');
        var lines = ((user ? user.innerText : article.innerText) || '').split('\n').map(function (l) { return l.trim(); }).filter(function (l) { return l && l.charAt(0) !== '@'; });
        var main = [], quoted = [];
        textBlocks(article).forEach(function (el) {
          if (isInside(el, article, '[role="link"], a')) { quoted.push(nodeText(el)); } else { main.push(nodeText(el)); }
        });
        var media = mediaUrls(article, article);
        posts.push({ id: link.id, handle: handle, name: lines[0] || '', text: main.join('\n'), quoted: quoted.join('\n'), media: media.main, quotedMedia: media.quoted });
      });
      var article = null;
      var body = document.querySelector('[data-testid="twitterArticleRichTextView"]');
      if (!body && /\/article\/\d+/.test(location.pathname)) { body = document.querySelector('main, [role="main"]'); }
      if (body) {
        var titleEl = document.querySelector('[data-testid="twitter-article-title"]');
        var pageRoot = document.querySelector('main, [role="main"]') || document.body;
        article = { title: titleEl ? (titleEl.innerText || '') : '', text: nodeText(body), media: mediaUrls(pageRoot, null).main };
      }
      return JSON.stringify({ url: location.href, posts: posts, article: article });
    })()
    """#

    /// Builds the post's readable content from `browserExtractionScript`'s
    /// JSON. Starting at the post the URL points at, it takes the *same
    /// author's* contiguous neighbours — the rest of their thread — and
    /// stops at the first reply from anyone else. An X Article's body, when
    /// the page has one, replaces the post text (the post itself is usually
    /// just a link to it).
    public static func parseBrowserPayload(_ json: String, focalStatusID: String?) -> XPostContent? {
        struct Payload: Decodable {
            struct Post: Decodable { var id: String?; var handle: String?; var name: String?; var text: String?; var quoted: String?; var media: [String]?; var quotedMedia: [String]? }
            struct Article: Decodable { var title: String?; var text: String?; var media: [String]? }
            var posts: [Post]?
            var article: Article?
        }
        guard let data = json.data(using: .utf8),
              let payload = try? JSONDecoder().decode(Payload.self, from: data)
        else { return nil }

        let posts = payload.posts ?? []
        let focalIndex = posts.firstIndex { post in
            guard let focalStatusID, !focalStatusID.isEmpty else { return false }
            return post.id == focalStatusID
        } ?? (posts.isEmpty ? nil : 0)

        let focal = focalIndex.map { posts[$0] }
        let handle = focal?.handle.flatMap { $0.isEmpty ? nil : $0 }
        let name = focal?.name.flatMap { $0.isEmpty ? nil : $0 }

        if let article = payload.article,
           let body = article.text?.trimmingCharacters(in: .whitespacesAndNewlines), !body.isEmpty {
            let title = article.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let text = title.isEmpty ? body : "\(title)\n\n\(body)"
            var images = Self.mediaURLs(article.media ?? [])
            if images.isEmpty { images = Self.mediaURLs(focal?.media ?? []) }
            return XPostContent(text: text, authorName: name, handle: handle, imageURLs: images)
        }

        guard let focalIndex, let focal else { return nil }

        func sameAuthor(_ other: Payload.Post) -> Bool {
            guard let a = focal.handle, let b = other.handle, !a.isEmpty else { return false }
            return a.caseInsensitiveCompare(b) == .orderedSame
        }

        var start = focalIndex
        while start > 0, sameAuthor(posts[start - 1]) { start -= 1 }
        var end = focalIndex
        while end + 1 < posts.count, sameAuthor(posts[end + 1]) { end += 1 }

        let thread = posts[start...end]
            .map { ($0.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let quoted = (focal.quoted ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        var text = thread.joined(separator: "\n\n")
        var quotedText: String?
        if !quoted.isEmpty {
            // A quote-post with just a short comment ("making this tonight")
            // is really about the quoted recipe — lead with that.
            if text.count < 60, quoted.count > text.count {
                text = text.isEmpty ? quoted : "\(quoted)\n\n\(text)"
            } else {
                quotedText = quoted
            }
        }
        guard !text.isEmpty else { return nil }
        // Photos from the thread in reading order; a quoted post's photo only
        // when the thread has none of its own.
        var images = Self.mediaURLs(posts[start...end].flatMap { $0.media ?? [] })
        if images.isEmpty { images = Self.mediaURLs(focal.quotedMedia ?? []) }
        return XPostContent(text: text, authorName: name, handle: handle, quotedText: quotedText, imageURLs: images)
    }

    /// Valid, de-duplicated tweet-media URLs (avatars, emoji and anything not
    /// from `pbs.twimg.com` are dropped).
    static func mediaURLs(_ raw: [String]) -> [URL] {
        var out: [URL] = []
        for string in raw {
            guard let url = RecipeImageCandidates.normalized(string), url.host?.lowercased() == "pbs.twimg.com" else { continue }
            if !out.contains(url) { out.append(url) }
        }
        return out
    }

    // MARK: - Recipe parsing (what the app uses)

    /// The post's own text, then any quoted post's, as one raw string.
    public static func postText(from content: XPostContent) -> String {
        guard let quoted = content.quotedText, !quoted.isEmpty else { return content.text }
        return content.text + "\n\n" + quoted
    }

    /// Reads a post (or same-author thread) as a recipe with
    /// `SocialPostRecipeParser`: ingredients and steps only from lines that
    /// look like them, everything else in notes — see that type for the rules.
    public static func parseRecipe(from content: XPostContent) -> SocialPostParse {
        SocialPostRecipeParser.parse(postText(from: content), fallbackTitle: content.handle.flatMap { $0.isEmpty ? nil : "Recipe from @\($0)" })
    }

    /// Same, for text the user pasted or shared themselves.
    public static func parseRecipe(fromPastedText text: String) -> SocialPostParse {
        SocialPostRecipeParser.parse(text, fallbackTitle: nil)
    }

    // MARK: - Recipe-ready text (legacy cleanup, kept for `SocialCaptionExtractor`)

    /// Cleans the post(s) up for `HeuristicTextRecipeExtractor` /
    /// `TextImporter`, which expect a title line first and one ingredient or
    /// step per line, and returns the attribution for `Recipe.sourceName`.
    public static func recipeText(from content: XPostContent) -> SocialCaptionResult {
        var parts = [cleanPostText(content.text)]
        if let quoted = content.quotedText {
            let cleanedQuote = cleanPostText(quoted)
            if !cleanedQuote.isEmpty { parts.append(cleanedQuote) }
        }
        let text = withTitleIfNeeded(parts.filter { !$0.isEmpty }.joined(separator: "\n"), handle: content.handle)
        let sourceName = content.handle.flatMap { $0.isEmpty ? nil : "X @\($0)" } ?? "X"
        return SocialCaptionResult(text: text, sourceName: sourceName)
    }

    /// Same clean-up for text the user pasted or shared themselves (copied
    /// out of the X app, a screenshot's text, a note…) — the always-works
    /// fallback when a post can't be fetched. Bullets, "1/" thread markers,
    /// emoji, hashtag lines and a trailing post link are dropped.
    public static func recipeText(fromPastedText text: String) -> String {
        withTitleIfNeeded(cleanPostText(text), handle: nil)
    }

    /// The heuristic extractor treats line 1 as the title. Text that opens
    /// straight into "2 cups flour" would lose its first ingredient, and a
    /// prose opener ("Tomatoes are one of my favourite ingredients, and…")
    /// makes a poor title — in both cases, put a placeholder title first and
    /// keep the opener as content.
    private static func withTitleIfNeeded(_ text: String, handle: String?) -> String {
        guard let firstLine = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: true).first,
              looksLikeQuantity(String(firstLine)) || firstLine.count > maxTitleLength
        else { return text }
        let title = handle.map { "Recipe from @\($0)" } ?? "Recipe"
        return "\(title)\n\(text)"
    }

    /// Line-by-line cleanup of social-post formatting: t.co / pic links,
    /// thread markers ("1/", "(2/7)", 🧵), hashtag-only lines, emoji and
    /// bullet prefixes, "1." / "Step 1:" / "1️⃣" step numbering, alignment
    /// padding, and trailing emoji. Quantities (`1/2 cup`, `350°`, `½`) are
    /// left alone.
    public static func cleanPostText(_ raw: String) -> String {
        var lines: [String] = []
        // Posts pad columns with no-break / en / em spaces ("Ginger␣␣␣␣1 Tsp"),
        // and sprinkle zero-width characters around emoji.
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "[\u{00A0}\u{2002}-\u{200A}\u{202F}\u{205F}\u{3000}]", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "[\u{200B}\u{2060}\u{FEFF}]", with: "", options: .regularExpression)
        for rawLine in normalized.components(separatedBy: "\n") {
            var line = rawLine

            line = line.replacingOccurrences(of: #"(?i)https?://(?:t\.co|(?:www\.|mobile\.)?(?:x|twitter)\.com)/\S+"#, with: "", options: .regularExpression)
            line = line.replacingOccurrences(of: #"(?i)\b(?:https?://)?pic\.(?:twitter|x)\.com/\S+"#, with: "", options: .regularExpression)
            line = line.replacingOccurrences(of: "🧵", with: "")
            line = line.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }

            // Hashtag / mention-only lines carry no recipe content.
            if line.range(of: #"^(?:[#@][\p{L}\p{N}_]+\s*)+$"#, options: .regularExpression) != nil { continue }

            // Thread markers: "1/ Preheat…" (not "1/2 cup"), "(1/7)".
            line = line.replacingOccurrences(of: #"^\(?\d{1,2}\s*/\s*\d{1,2}\)\s*"#, with: "", options: .regularExpression)
            line = line.replacingOccurrences(of: #"^\d{1,2}/(?=\s)\s*"#, with: "", options: .regularExpression)
            line = line.replacingOccurrences(of: #"\s*\(\d{1,2}\s*/\s*\d{1,2}\)$"#, with: "", options: .regularExpression)

            // Keycap digits ("1️⃣ Mix") and leading bullets / emoji.
            line = line.replacingOccurrences(of: "^[0-9]\u{FE0F}?\u{20E3}\\s*", with: "", options: .regularExpression)
            line = strippingLeadingSymbols(line)

            // "1. Mix", "2) Bake", "Step 3: Serve" → the step text.
            line = line.replacingOccurrences(of: #"(?i)^(?:step\s*)?\d{1,2}\s*[.):\-–]\s+(?=\p{L})"#, with: "", options: .regularExpression)

            line = strippingTrailingSymbols(line)
            line = line.replacingOccurrences(of: #"[ \t]{2,}"#, with: " ", options: .regularExpression)
            line = line.trimmingCharacters(in: .whitespaces)
            if !line.isEmpty { lines.append(line) }
        }
        return reorderingTrailingQuantities(lines).joined(separator: "\n")
    }

    /// "Ginger    1 Tsp" → "1 Tsp Ginger". Posts often write ingredients as a
    /// two-column list with the quantity last, which the ingredient parser
    /// (quantity first) would otherwise read as prose. Only applied to runs
    /// of two or more consecutive such lines, so a one-off sentence ending
    /// in a measure ("Add 1 cup") is left alone.
    private static func reorderingTrailingQuantities(_ lines: [String]) -> [String] {
        let pattern = #"^([\p{L}][\p{L}'’\- ]{0,40}?)\s+((?:\d+(?:[./]\d+)?(?:\s*[-–]\s*\d+(?:[./]\d+)?)?|[¼½¾⅓⅔⅛])\s*(?:tsp|tbsp|teaspoons?|tablespoons?|cups?|ml|l|litres?|liters?|g|kg|grams?|oz|ounces?|lbs?|pounds?|cloves?|pinch(?:es)?|dash(?:es)?))\.?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return lines }

        func parts(_ line: String) -> (name: String, quantity: String)? {
            let range = NSRange(line.startIndex..., in: line)
            guard let match = regex.firstMatch(in: line, range: range), match.numberOfRanges == 3,
                  let name = Range(match.range(at: 1), in: line), let quantity = Range(match.range(at: 2), in: line)
            else { return nil }
            return (String(line[name]), String(line[quantity]))
        }

        var result = lines
        var index = 0
        while index < lines.count {
            var end = index
            while end < lines.count, parts(lines[end]) != nil { end += 1 }
            if end - index >= 2 {
                for i in index..<end {
                    if let p = parts(lines[i]) { result[i] = "\(p.quantity) \(p.name)" }
                }
            }
            index = max(end, index + 1)
        }
        return result
    }

    // MARK: - Helpers

    /// Longer than this on line 1 reads as a sentence, not a recipe title.
    private static let maxTitleLength = 80

    private static let keptLeading: Set<Character> = ["(", "[", "\"", "“", "'", "‘"]
    private static let keptTrailing: Set<Character> = [".", ")", "]", "!", "?", "\"", "”", "'", "’", "%", "°", "/"]

    private static func isContent(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isAlphabetic || scalar.properties.numericType != nil
    }

    private static func strippingLeadingSymbols(_ line: String) -> String {
        var scalars = Substring(line).unicodeScalars
        while let first = scalars.first, !isContent(first), !keptLeading.contains(Character(first)) {
            scalars.removeFirst()
        }
        return String(scalars).trimmingCharacters(in: .whitespaces)
    }

    private static func strippingTrailingSymbols(_ line: String) -> String {
        var scalars = Substring(line).unicodeScalars
        while let last = scalars.last, !isContent(last), !keptTrailing.contains(Character(last)) {
            scalars.removeLast()
        }
        return String(scalars).trimmingCharacters(in: .whitespaces)
    }

    private static func looksLikeQuantity(_ line: String) -> Bool {
        line.range(of: #"^(\d|[¼½¾⅓⅔⅕⅖⅗⅘⅙⅚⅛⅜⅝⅞])"#, options: .regularExpression) != nil
    }

    private static func stripTrailingLinks(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?:\s*(?:https?://\S+|pic\.(?:twitter|x)\.com/\S+))+\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `<br>` → newline, other tags dropped, entities decoded.
    private static func htmlToText(_ html: String) -> String {
        var text = html.replacingOccurrences(of: #"(?i)<br\s*/?>"#, with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        return SocialCaptionExtractor.unescapeHTMLEntities(text).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func firstMatch(pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range), match.numberOfRanges > 1,
              let group = Range(match.range(at: 1), in: text)
        else { return nil }
        return String(text[group])
    }
}
