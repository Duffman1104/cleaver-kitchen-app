import Foundation

/// A visible line of a web page, with just enough layout context for
/// `HTMLRecipeExtractor` to find the recipe without a real DOM.
struct HTMLLine: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case heading(level: Int)
        case listItem(listID: Int, ordered: Bool)
        case text
    }

    enum MicrodataRole: Equatable, Sendable {
        case ingredient
        case instruction
    }

    var text: String
    var kind: Kind
    /// Inside nav/header/footer/aside, or an element whose class/id says
    /// menu, sidebar, comments, share, related posts, author bio, cookie banner…
    var isJunk: Bool
    /// Inside a recognised recipe card (WPRM, Tasty, Mediavine Create,
    /// schema.org/Recipe microdata scope…).
    var inRecipeCard: Bool
    /// The whole line was bold (`<strong>`/`<b>`): blogs use that as a heading.
    var isBold: Bool
    var microdata: MicrodataRole?

    var isHeading: Bool {
        if case .heading = kind { return true }
        return false
    }

    var headingLevel: Int? {
        if case .heading(let level) = kind { return level }
        return nil
    }

    var listID: Int? {
        if case .listItem(let id, _) = kind { return id }
        return nil
    }

    var isListItem: Bool { listID != nil }
}

/// Turns HTML into `HTMLLine`s with a tolerant tag scanner (no DOM, no
/// WebKit — Core runs anywhere). Script/style/svg/forms' controls are
/// skipped; every block element, `<br>` and list item starts a new line.
enum HTMLLineReader {
    struct Page: Sendable {
        var lines: [HTMLLine]
        var documentTitle: String?
        var ogTitle: String?
        var ogDescription: String?
    }

    private struct Element {
        let name: String
        let isJunk: Bool
        let isCard: Bool
        let microdata: HTMLLine.MicrodataRole?
        let listID: Int?
        let ordered: Bool
    }

    private static let tagPattern = try! NSRegularExpression(
        pattern: #"<!--.*?-->|<!\[CDATA\[.*?\]\]>|<!DOCTYPE[^>]*>|<(/?)([a-zA-Z][a-zA-Z0-9-]*)((?:[^>"']|"[^"]*"|'[^']*')*)>"#,
        options: [.dotMatchesLineSeparators, .caseInsensitive]
    )
    private static let attributePattern = try! NSRegularExpression(
        pattern: #"([a-zA-Z_:][-a-zA-Z0-9_:.]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))"#
    )

    private static let skippedElements: Set<String> = [
        "script", "style", "noscript", "svg", "template", "iframe", "object", "select", "textarea",
        "button", "head", "canvas", "video", "audio", "math",
    ]
    private static let voidElements: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source",
        "track", "wbr", "image",
    ]
    private static let blockElements: Set<String> = [
        "p", "div", "li", "ul", "ol", "dl", "dt", "dd", "h1", "h2", "h3", "h4", "h5", "h6", "tr", "td", "th",
        "table", "tbody", "thead", "tfoot", "section", "article", "header", "footer", "nav", "aside", "main",
        "blockquote", "figure", "figcaption", "pre", "form", "fieldset", "legend", "label", "address",
        "details", "summary", "caption", "hr", "br", "center", "body", "html",
    ]
    private static let junkElements: Set<String> = ["nav", "header", "footer", "aside", "form", "dialog", "menu"]
    /// Never junked by class: wrappers whose classes describe the whole page
    /// ("has-sidebar", "header-fixed") rather than the element.
    private static let neverJunkByClass: Set<String> = ["html", "body", "main", "article"]

    /// Class/id words (split on space, '-' and '_') that mark page chrome.
    private static let junkClassWords: Set<String> = [
        "nav", "navbar", "navigation", "menu", "menus", "submenu", "breadcrumb", "breadcrumbs", "header", "masthead",
        "footer", "colophon", "sidebar", "widget", "widgets", "widgetarea", "aside", "comment", "comments", "respond",
        "reply", "share", "shares", "sharing", "sharedaddy", "addtoany", "social", "socials", "related",
        "relatedposts", "yarpp", "crp", "author", "authorbox", "bio", "byline", "cookie", "cookies", "consent",
        "gdpr", "newsletter", "subscribe", "subscription", "signup", "optin", "popup", "modal", "ad", "ads",
        "adsense", "advert", "advertisement", "adthrive", "promo", "banner", "skip", "pagination", "pager",
        "toc", "navbox", "catlinks", "editsection", "noprint", "printfooter", "mw-jump", "search", "searchform",
        "copyright", "credits", "disclaimer", "rating", "ratings", "reviews", "postmeta", "meta", "tags",
        "categories", "archive", "archives", "recent", "caption", "jump", "print", "pin", "pinit",
        "footnotes", "references", "reflist", "hatnote", "infobox", "sitesub", "contentsub", "languages",
        "interlanguage", "feed", "follow", "profile",
    ]
    /// Class words that only count as junk when they are the whole token
    /// part, never as a prefix like "has-" / "no-" ("has-sidebar").
    private static let ignoredClassPrefixes: [String] = ["has-", "no-", "with-", "is-", "show-", "hide-", "page-template", "layout-", "theme-"]

    private static let cardClassMarkers: [String] = [
        "wprm-recipe", "tasty-recipes", "mv-create", "recipe-card", "recipecard", "easyrecipe", "zlrecipe",
        "cooked-recipe", "wpzoom-recipe", "recipe-container", "recipe-block", "wp-block-recipe", "recipe-wrap",
        "simple-recipe-pro", "srp-recipe", "yumprint", "recipe-content",
    ]

    static func read(_ html: String) -> Page {
        var page = Page(lines: [])
        page.documentTitle = firstMatch(#"<title[^>]*>(.*?)</title>"#, in: html).map(clean)
        page.ogTitle = metaContent(property: "og:title", in: html)
        page.ogDescription = metaContent(property: "og:description", in: html)

        let ns = html as NSString
        var stack: [Element] = []
        var buffer = ""
        var boldChars = 0
        var totalChars = 0
        var skipping: (name: String, depth: Int)?
        var nextListID = 0
        var cursor = 0

        func currentKind() -> HTMLLine.Kind {
            for element in stack.reversed() {
                if element.name.count == 2, element.name.hasPrefix("h"), let level = Int(element.name.dropFirst()) {
                    return .heading(level: level)
                }
                if element.name == "li" || element.name == "dt" || element.name == "dd" {
                    let list = stack.last { $0.listID != nil }
                    return .listItem(listID: list?.listID ?? -1, ordered: list?.ordered ?? false)
                }
            }
            return .text
        }

        // Text is routed by the junk state of the element it was written in, not
        // the state at flush time: an inline junk element (an "[edit]" link, a
        // `td.tr-caption`) can close before the enclosing block flushes.
        var junkBuffer = ""

        func flush() {
            let text = clean(buffer)
            let junkText = clean(junkBuffer)
            let line = !text.isEmpty ? text : junkText
            if !line.isEmpty {
                page.lines.append(HTMLLine(
                    text: line,
                    kind: currentKind(),
                    isJunk: text.isEmpty,
                    inRecipeCard: stack.contains { $0.isCard },
                    isBold: totalChars > 0 && Double(boldChars) / Double(totalChars) >= 0.9,
                    microdata: stack.last { $0.microdata != nil }?.microdata
                ))
            }
            buffer = ""
            junkBuffer = ""
            boldChars = 0
            totalChars = 0
        }

        func appendText(_ raw: String) {
            guard !raw.isEmpty else { return }
            if stack.contains(where: { $0.isJunk }) {
                junkBuffer += raw
                return
            }
            buffer += raw
            let visible = raw.filter { !$0.isWhitespace }.count
            totalChars += visible
            if stack.contains(where: { ["strong", "b"].contains($0.name) }) { boldChars += visible }
        }

        for match in tagPattern.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            if skipping == nil, match.range.location > cursor {
                appendText(ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor)))
            }
            cursor = match.range.location + match.range.length
            guard match.range(at: 2).location != NSNotFound else { continue } // comment / doctype
            let isClosing = match.range(at: 1).length > 0
            let name = ns.substring(with: match.range(at: 2)).lowercased()
            let attributes = match.range(at: 3).location != NSNotFound ? ns.substring(with: match.range(at: 3)) : ""

            if var skip = skipping {
                if name == skip.name {
                    skip.depth += isClosing ? -1 : (attributes.hasSuffix("/") ? 0 : 1)
                    skipping = skip.depth <= 0 ? nil : skip
                }
                continue
            }
            if !isClosing, skippedElements.contains(name) {
                if !attributes.hasSuffix("/") { skipping = (name, 1) }
                continue
            }
            if blockElements.contains(name) { flush() }
            if voidElements.contains(name) { continue }

            if isClosing {
                if let index = stack.lastIndex(where: { $0.name == name }) {
                    stack.removeSubrange(index...)
                }
                continue
            }
            let attrs = parseAttributes(attributes)
            let classAndID = ((attrs["class"] ?? "") + " " + (attrs["id"] ?? "")).lowercased()
            let role = (attrs["role"] ?? "").lowercased()
            var junk = junkElements.contains(name)
                || ["navigation", "banner", "contentinfo", "complementary", "search", "dialog"].contains(role)
                || (attrs["aria-hidden"] == "true")
            let itemprop = (attrs["itemprop"] ?? "").lowercased()
            if !junk, !neverJunkByClass.contains(name), itemprop != "articlebody", itemprop != "text" {
                junk = isJunkClass(classAndID)
            }
            let itemtype = (attrs["itemtype"] ?? "").lowercased()
            let card = cardClassMarkers.contains { classAndID.contains($0) } || itemtype.hasSuffix("schema.org/recipe")
            var microdata: HTMLLine.MicrodataRole?
            switch (attrs["itemprop"] ?? "").lowercased() {
            case "recipeingredient", "ingredients": microdata = .ingredient
            case "recipeinstructions", "instructions": microdata = .instruction
            default: microdata = nil
            }
            var listID: Int?
            if name == "ul" || name == "ol" || name == "dl" {
                nextListID += 1
                listID = nextListID
            }
            stack.append(Element(name: name, isJunk: junk, isCard: card, microdata: microdata, listID: listID, ordered: name == "ol"))
        }
        if skipping == nil, cursor < ns.length {
            appendText(ns.substring(from: cursor))
        }
        flush()
        return page
    }

    /// Whole class tokens that mark the main content even when a sibling token
    /// looks like chrome (Blogger wraps every post in `widget Blog`).
    private static let contentClassTokens: Set<String> = [
        "blog", "blog-posts", "hentry", "post-body", "post-content", "entry-content", "entry", "article-content",
        "article-body", "main-content", "site-main", "content-area", "recipe", "mw-parser-output", "mw-body-content",
    ]

    static func isJunkClass(_ classAndID: String) -> Bool {
        let tokens = classAndID.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }).map(String.init)
        if tokens.contains(where: { contentClassTokens.contains($0) }) { return false }
        for token in classAndID.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }) {
            let token = String(token)
            if ignoredClassPrefixes.contains(where: { token.hasPrefix($0) }) { continue }
            if junkClassWords.contains(token) { return true }
            let parts = token.split(whereSeparator: { $0 == "-" || $0 == "_" }).map(String.init)
            if parts.contains(where: { junkClassWords.contains($0) }) { return true }
        }
        return false
    }

    private static func parseAttributes(_ raw: String) -> [String: String] {
        var result: [String: String] = [:]
        let ns = raw as NSString
        for match in attributePattern.matches(in: raw, range: NSRange(location: 0, length: ns.length)) {
            let key = ns.substring(with: match.range(at: 1)).lowercased()
            for group in 2...4 where match.range(at: group).location != NSNotFound {
                result[key] = ns.substring(with: match.range(at: group))
                break
            }
        }
        return result
    }

    private static func firstMatch(_ pattern: String, in html: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html)
        else { return nil }
        return String(html[range])
    }

    private static func metaContent(property: String, in html: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: property)
        let value = firstMatch(#"<meta[^>]+(?:property|name)\s*=\s*["']"# + escaped + #"["'][^>]*content\s*=\s*["']([^"']*)["']"#, in: html)
            ?? firstMatch(#"<meta[^>]+content\s*=\s*["']([^"']*)["'][^>]*(?:property|name)\s*=\s*["']"# + escaped + #"["']"#, in: html)
        return value.map(clean).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Decode entities, drop leftover tags, collapse whitespace.
    static func clean(_ raw: String) -> String {
        var text = raw.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        text = decodeEntities(text)
        return text
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\u{200B}", with: "")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let namedEntities: [String: String] = [
        "nbsp": " ", "amp": "&", "quot": "\"", "apos": "'", "lt": "<", "gt": ">", "rsquo": "’", "lsquo": "‘",
        "rdquo": "”", "ldquo": "“", "ndash": "–", "mdash": "—", "hellip": "…", "frac12": "½", "frac14": "¼",
        "frac34": "¾", "frac13": "⅓", "frac23": "⅔", "deg": "°", "times": "×", "eacute": "é", "egrave": "è",
        "ntilde": "ñ", "uuml": "ü", "ouml": "ö", "auml": "ä", "ccedil": "ç", "copy": "©", "reg": "®",
        "trade": "™", "bull": "•", "middot": "·", "prime": "′", "Prime": "″", "laquo": "«", "raquo": "»",
    ]
    private static let entityPattern = try! NSRegularExpression(pattern: #"&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z][a-zA-Z0-9]*);"#)

    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        let ns = text as NSString
        var result = ""
        var cursor = 0
        for match in entityPattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            result += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            let body = ns.substring(with: match.range(at: 1))
            var replacement: String?
            if body.hasPrefix("#x") || body.hasPrefix("#X") {
                replacement = UInt32(body.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init).map { String(Character($0)) }
            } else if body.hasPrefix("#") {
                replacement = UInt32(body.dropFirst()).flatMap(Unicode.Scalar.init).map { String(Character($0)) }
            } else {
                replacement = namedEntities[body]
            }
            result += replacement ?? ns.substring(with: match.range)
            cursor = match.range.location + match.range.length
        }
        result += ns.substring(from: cursor)
        return result
    }
}
