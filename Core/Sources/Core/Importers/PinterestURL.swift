import Foundation

/// A Pinterest link the user pasted or shared: a single Pin, a board, or a
/// `pin.it` short link. Recognition only — no networking.
///
/// Cleaver does **not** use the Pinterest API (see the build-15 ENG notes):
/// competitor recipe apps (ReciMe, Peel) import via the share sheet and follow
/// the outbound recipe URL behind a Pin. Scraping Pinterest without API
/// access is barred by Pinterest's Terms and Developer Guidelines; OAuth
/// "read my boards" is blocked for this product by the API storage rule and
/// by Pinterest's listed acceptable use cases (ads / merchant / creator
/// tools, not a personal recipe box).
public struct PinterestURL: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// `/pin/<id>/` or `/<user>/pin/<id>/`.
        case pin
        /// `/<user>/<board>/` (and board section URLs) — we can't list pins
        /// without the API, so import asks the user for a pin instead.
        case board
        /// `pin.it/<slug>` — resolve the redirect first.
        case shortLink
    }

    public var kind: Kind
    public var pinID: String?
    public var originalURL: URL

    private static let pinHosts: Set<String> = [
        "pinterest.com", "www.pinterest.com",
        "pinterest.ca", "www.pinterest.ca",
        "pinterest.co.uk", "www.pinterest.co.uk",
        "pinterest.com.au", "www.pinterest.com.au",
        "pinterest.de", "www.pinterest.de",
        "pinterest.fr", "www.pinterest.fr",
        "pinterest.jp", "www.pinterest.jp",
        "pin.it", "www.pin.it",
    ]

    public static func isPinterestHost(_ host: String) -> Bool {
        let h = host.lowercased()
        if pinHosts.contains(h) { return true }
        // Catch regional TLDs we didn't list (`pinterest.es`, …).
        return h == "pin.it" || h.hasSuffix(".pin.it")
            || h == "pinterest.com" || h.hasSuffix(".pinterest.com")
            || (h.hasPrefix("pinterest.") && h.split(separator: ".").count == 2)
            || (h.hasPrefix("www.pinterest.") && h.split(separator: ".").count == 3)
    }

    public static func isShortLinkHost(_ host: String) -> Bool {
        let h = host.lowercased()
        return h == "pin.it" || h == "www.pin.it"
    }

    public init?(url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host
        else { return nil }
        guard Self.isPinterestHost(host) else { return nil }

        let parts = url.path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)

        if Self.isShortLinkHost(host) {
            guard let slug = parts.first, !slug.isEmpty else { return nil }
            self.init(kind: .shortLink, pinID: nil, originalURL: url)
            return
        }

        // /pin/<id>[/…]
        if parts.count >= 2, parts[0].lowercased() == "pin", Self.isPinID(parts[1]) {
            self.init(kind: .pin, pinID: parts[1], originalURL: url)
            return
        }
        // /<user>/pin/<id>[/…]
        if parts.count >= 3, parts[1].lowercased() == "pin", Self.isPinID(parts[2]) {
            self.init(kind: .pin, pinID: parts[2], originalURL: url)
            return
        }
        // /pin/<anything else> — still a pin closeup path Pinterest serves
        if parts.first?.lowercased() == "pin", parts.count >= 2 {
            self.init(kind: .pin, pinID: parts[1], originalURL: url)
            return
        }
        // Board-ish paths: /user/board, /user/board/section/…
        // Exclude bare profiles (/user) and site chrome (/ideas, /today, …).
        let reserved: Set<String> = [
            "ideas", "today", "search", "categories", "business", "shop",
            "settings", "login", "signup", "about", "blog", "newsroom",
        ]
        if parts.count >= 2, !reserved.contains(parts[0].lowercased()), parts[0].lowercased() != "pin" {
            self.init(kind: .board, pinID: nil, originalURL: url)
            return
        }
        return nil
    }

    /// First Pinterest pin/board/short link found in free text (share-sheet
    /// "check out this pin https://pin.it/…").
    public static func firstURL(in text: String) -> URL? {
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        let range = NSRange(text.startIndex..., in: text)
        let matches = detector?.matches(in: text, options: [], range: range) ?? []
        for match in matches {
            guard let range = Range(match.range, in: text) else { continue }
            var raw = String(text[range])
            while raw.last?.isPunctuation == true { raw.removeLast() }
            guard let url = URL(string: raw), PinterestURL(url: url) != nil else { continue }
            return url
        }
        return nil
    }

    private static func isPinID(_ s: String) -> Bool {
        // Classic numeric ids, plus newer alphanumeric closeup ids.
        !s.isEmpty && s.range(of: #"^[A-Za-z0-9_-]{6,}$"#, options: .regularExpression) != nil
    }

    private init(kind: Kind, pinID: String?, originalURL: URL) {
        self.kind = kind
        self.pinID = pinID
        self.originalURL = originalURL
    }
}

/// Pulls a Pin's outbound recipe URL, title, description and images out of
/// the HTML of a pin closeup the **user asked Cleaver to open** (paste /
/// share). This is the same "fetch the page at this URL" path Cleaver uses
/// for any recipe site — not a crawl of Pinterest, and not the Pinterest API.
public enum PinterestPinExtractor {
    public struct Content: Equatable, Sendable {
        public var title: String?
        public var description: String?
        public var destinationURL: URL?
        public var imageURLs: [URL]
    }

    public static func extract(fromHTML html: String, pageURL: URL) -> Content {
        let destination = firstExternalLink(in: html) ?? externalOGURL(in: html)
        let title = meta(html, property: "og:title")
            ?? meta(html, name: "twitter:title")
            ?? jsonString(html, key: "grid_title")
            ?? jsonString(html, key: "title")
        let description = meta(html, property: "og:description")
            ?? meta(html, name: "description")
            ?? jsonString(html, key: "closeup_unified_description")
            ?? jsonString(html, key: "description")
        var images = RecipeImageCandidates.candidates(fromHTML: html, pageURL: pageURL)
        // Prefer pinimg CDN URLs that look like the full-size closeup.
        let pinImages = imageURLs(in: html).filter { isPinImageHost($0) }
        if !pinImages.isEmpty {
            images = pinImages + images.filter { !pinImages.contains($0) }
        }
        return Content(title: clean(title), description: clean(description),
                       destinationURL: destination, imageURLs: Array(images.prefix(8)))
    }

    /// Best plain-text body to feed the recipe parser when there's no
    /// destination site: title + description.
    public static func recipeText(from content: Content) -> String {
        var lines: [String] = []
        if let title = content.title, !title.isEmpty { lines.append(title) }
        if let description = content.description, !description.isEmpty {
            if description.caseInsensitiveCompare(content.title ?? "") != .orderedSame {
                lines.append(description)
            }
        }
        return lines.joined(separator: "\n\n")
    }

    // MARK: - Internals

    private static func firstExternalLink(in html: String) -> URL? {
        // Pinterest embeds the outbound URL as JSON `"link":"https://…"`.
        let patterns = [
            #""link"\s*:\s*"(https:\\?/\\?/[^"]+)""#,
            #""closeup_unified_destination_url"\s*:\s*"(https:\\?/\\?/[^"]+)""#,
            #""destination_url"\s*:\s*"(https:\\?/\\?/[^"]+)""#,
            #"data-test-id="pin-closeup-link"[^>]*href="(https?://[^"]+)""#,
            #"href="(https?://[^"]+)"[^>]*data-test-id="pin-closeup-link""#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let full = NSRange(html.startIndex..., in: html)
            for match in regex.matches(in: html, range: full) {
                guard match.numberOfRanges > 1, let r = Range(match.range(at: 1), in: html) else { continue }
                let raw = String(html[r])
                    .replacingOccurrences(of: "\\u002F", with: "/")
                    .replacingOccurrences(of: "\\/", with: "/")
                    .replacingOccurrences(of: "\\u0026", with: "&")
                guard let url = URL(string: raw), let host = url.host,
                      !PinterestURL.isPinterestHost(host),
                      !isPinImageHost(url),
                      let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https"
                else { continue }
                return url
            }
        }
        return nil
    }

    private static func externalOGURL(in html: String) -> URL? {
        guard let raw = meta(html, property: "og:url"), let url = URL(string: raw),
              let host = url.host, !PinterestURL.isPinterestHost(host)
        else { return nil }
        return url
    }

    private static func meta(_ html: String, property: String) -> String? {
        meta(html, attribute: "property", value: property)
    }
    private static func meta(_ html: String, name: String) -> String? {
        meta(html, attribute: "name", value: name)
    }
    private static func meta(_ html: String, attribute: String, value: String) -> String? {
        let patterns = [
            #"<meta[^>]*\#(attribute)=["']\#(NSRegularExpression.escapedPattern(for: value))["'][^>]*content=["']([^"']+)["']"#,
            #"<meta[^>]*content=["']([^"']+)["'][^>]*\#(attribute)=["']\#(NSRegularExpression.escapedPattern(for: value))["']"#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
                  match.numberOfRanges > 1, let r = Range(match.range(at: 1), in: html)
            else { continue }
            return String(html[r]).replacingOccurrences(of: "&amp;", with: "&")
                .replacingOccurrences(of: "&#39;", with: "'")
                .replacingOccurrences(of: "&quot;", with: "\"")
        }
        return nil
    }

    private static func jsonString(_ html: String, key: String) -> String? {
        let pattern = #""\#(NSRegularExpression.escapedPattern(for: key))"\s*:\s*"((?:\\.|[^"\\])*)""#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              match.numberOfRanges > 1, let r = Range(match.range(at: 1), in: html)
        else { return nil }
        return decodeJSONString(String(html[r]))
    }

    private static func decodeJSONString(_ s: String) -> String {
        s.replacingOccurrences(of: "\\n", with: "\n")
            .replacingOccurrences(of: "\\/", with: "/")
            .replacingOccurrences(of: "\\\"", with: "\"")
            .replacingOccurrences(of: "\\u0026", with: "&")
            .replacingOccurrences(of: "\\u003c", with: "<")
            .replacingOccurrences(of: "\\u003e", with: ">")
    }

    private static func imageURLs(in html: String) -> [URL] {
        let pattern = #"https:\\?/\\?/i\.pinimg\.com\\?/[^"'\s<>]+"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let full = NSRange(html.startIndex..., in: html)
        var seen = Set<String>()
        var out: [URL] = []
        for match in regex.matches(in: html, range: full) {
            guard let r = Range(match.range, in: html) else { continue }
            let raw = String(html[r]).replacingOccurrences(of: "\\/", with: "/")
            // Prefer larger originals over /236x/ thumbnails.
            if raw.contains("/236x/") || raw.contains("/474x/") { continue }
            guard let url = URL(string: raw), seen.insert(url.absoluteString).inserted else { continue }
            out.append(url)
        }
        return out
    }

    private static func isPinImageHost(_ url: URL) -> Bool {
        (url.host?.lowercased() ?? "").contains("pinimg.com")
    }

    private static func clean(_ s: String?) -> String? {
        guard var t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        // "Title | Pinterest" / "Title on Pinterest"
        if let r = t.range(of: #"\s*[|\-–—]\s*Pinterest\s*$"#, options: [.regularExpression, .caseInsensitive]) {
            t = String(t[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
        }
        if let r = t.range(of: #"\s+on\s+Pinterest\s*$"#, options: [.regularExpression, .caseInsensitive]) {
            t = String(t[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
        }
        return t.isEmpty ? nil : t
    }
}
