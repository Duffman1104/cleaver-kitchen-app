import Foundation

/// What a YouTube video description or Instagram post caption extracts down
/// to: plain text ready for `TextImporter`'s LLM/heuristic fallback (the same
/// path pasted text and OCR'd photos already go through), plus a source
/// attribution string for `Recipe.sourceName`.
public struct SocialCaptionResult: Equatable, Sendable {
    public var text: String
    public var sourceName: String
}

/// Neither YouTube nor Instagram publishes Recipe JSON-LD, so `JSONLDImporter`
/// never finds anything on those pages — but a recipe video's description or
/// a recipe post's caption is usually just the recipe as plain text (often
/// with "INGREDIENTS" / "METHOD" headers `HeuristicTextRecipeExtractor`
/// already knows how to split on). Rather than fall back to the page's full
/// visible text (mostly nav chrome, comments, and related-content noise on
/// these sites), pull just the caption/description straight out of the
/// page's own embedded metadata.
///
/// Pure string parsing over an already-fetched HTML string — no networking
/// here, matching `JSONLDImporter`'s split between Core (parse) and the App
/// target (fetch), per spec §8.
public enum SocialCaptionExtractor {
    public static func isYouTubeHost(_ host: String) -> Bool {
        let host = host.lowercased()
        return ["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com", "youtu.be"].contains(host)
    }

    public static func isInstagramHost(_ host: String) -> Bool {
        let host = host.lowercased()
        return host == "instagram.com" || host == "www.instagram.com"
    }

    public static func isXHost(_ host: String) -> Bool {
        XPostURL.isXHost(host)
    }

    /// Single entry point for callers that just have a URL's host and its
    /// HTML — returns `nil` for any host this doesn't recognize, or if the
    /// recognized page didn't contain what was expected (a redesign, a
    /// login wall, a deleted video).
    public static func extract(fromHTML html: String, host: String) -> SocialCaptionResult? {
        if isYouTubeHost(host) {
            return extractYouTube(fromHTML: html)
        } else if isInstagramHost(host) {
            return extractInstagram(fromHTML: html)
        } else if isXHost(host) {
            // x.com itself serves a JS app shell with no post text in it, so
            // "HTML" here means X's oEmbed `<blockquote>` snippet — the page
            // is read via `XPostExtractor` (oEmbed / live DOM) instead.
            return XPostExtractor.parseEmbedHTML(html).map(XPostExtractor.recipeText(from:))
        }
        return nil
    }

    // MARK: - YouTube

    /// YouTube video pages are server-rendered with the video's full
    /// metadata inline as a JSON blob (`ytInitialPlayerResponse`) — no JS
    /// execution needed, so this works from a cold `URLSession` fetch, not
    /// just a live `WKWebView`. `title` and `shortDescription` sit next to
    /// each other inside `videoDetails`, so once `shortDescription` is
    /// found, the nearest preceding `"title":"..."` (within the same
    /// object) is the video's own title rather than some unrelated bit of
    /// the page's other embedded JSON.
    static func extractYouTube(fromHTML html: String) -> SocialCaptionResult? {
        guard let description = jsonStringValue(forKey: "shortDescription", in: html) else { return nil }
        guard !description.text.isEmpty else { return nil }

        let searchWindowStart = html.index(description.range.lowerBound, offsetBy: -600, limitedBy: html.startIndex) ?? html.startIndex
        let window = String(html[searchWindowStart..<description.range.lowerBound])
        let title = jsonStringValue(forKey: "title", in: window, backwards: true)?.text

        let combined = [title, description.text].compactMap { $0 }.joined(separator: "\n\n")
        return SocialCaptionResult(text: combined, sourceName: "YouTube")
    }

    // MARK: - Instagram

    /// Instagram (like most sites that want their links to unfurl nicely
    /// elsewhere) renders `og:description` server-side even for a logged-out
    /// crawler. Its classic format is
    /// `"12K likes, 340 comments - handle on date: "the actual caption""` —
    /// this strips that wrapper down to just the caption and pulls the
    /// handle out for attribution. Falls back to the raw content when a
    /// redesign doesn't match that shape, rather than dropping it.
    static func extractInstagram(fromHTML html: String) -> SocialCaptionResult? {
        guard let content = metaContent(forProperty: "og:description", in: html) else { return nil }
        let unescaped = content.unescapingHTMLEntities()
        guard !unescaped.isEmpty else { return nil }

        // Everything up through "on Instagram: " is the like/comment-count
        // wrapper, not part of the post itself — slicing right after it
        // (rather than anchoring/parsing the whole string) is what survives
        // the count format varying, which it does in practice.
        if let wrapperRange = unescaped.range(of: #"on\s+Instagram:\s*"#, options: [.regularExpression, .caseInsensitive]) {
            let caption = String(unescaped[wrapperRange.upperBound...])
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"“”").union(.whitespacesAndNewlines))
            let handle = firstCapturedGroup(pattern: #"\(@([\w.]+)\)"#, in: unescaped)
            if !caption.isEmpty {
                return SocialCaptionResult(text: caption, sourceName: handle.map { "Instagram @\($0)" } ?? "Instagram")
            }
        }

        return SocialCaptionResult(text: unescaped, sourceName: "Instagram")
    }

    // MARK: - Helpers

    /// Shared with `XPostExtractor` (the `String` extension below is file-private).
    static func unescapeHTMLEntities(_ text: String) -> String {
        text.unescapingHTMLEntities()
    }

    /// Finds `"key":"value"` in JSON embedded verbatim in an HTML page and
    /// decodes `value` (handling `\n`, `\"`, `&`, etc.) by handing the
    /// matched literal to `JSONDecoder` rather than hand-rolling unescaping.
    private static func jsonStringValue(forKey key: String, in text: String, backwards: Bool = false) -> (text: String, range: Range<String.Index>)? {
        let pattern = "\"\(key)\":\"((?:[^\"\\\\]|\\\\.)*)\""
        var options: String.CompareOptions = [.regularExpression]
        if backwards { options.insert(.backwards) }
        guard let range = text.range(of: pattern, options: options) else { return nil }
        let matched = String(text[range])
        let jsonLiteral = matched.dropFirst("\"\(key)\":".count)
        guard let data = jsonLiteral.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(String.self, from: data)
        else { return nil }
        return (decoded, range)
    }

    private static func firstCapturedGroup(pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let nsRange = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: nsRange), match.numberOfRanges > 1,
              let groupRange = Range(match.range(at: 1), in: text)
        else { return nil }
        return String(text[groupRange])
    }

    private static func metaContent(forProperty property: String, in html: String) -> String? {
        let pattern = #"<meta\s+property="\#(property)"\s+content="((?:[^"\\]|\\.)*)"\s*/?>"#
        guard let match = firstCapturedGroup(pattern: pattern, in: html) else { return nil }
        return match
    }
}

private extension String {
    func unescapingHTMLEntities() -> String {
        var result = self
        let named: [(String, String)] = [
            ("&nbsp;", " "), ("&amp;", "&"), ("&quot;", "\""), ("&#39;", "'"),
            ("&apos;", "'"), ("&lt;", "<"), ("&gt;", ">"),
        ]
        for (entity, replacement) in named {
            result = result.replacingOccurrences(of: entity, with: replacement)
        }
        result = replacingNumericEntities(pattern: #"&#x([0-9A-Fa-f]+);"#, in: result, radix: 16)
        result = replacingNumericEntities(pattern: #"&#(\d+);"#, in: result, radix: 10)
        return result
    }
}

private func replacingNumericEntities(pattern: String, in text: String, radix: Int) -> String {
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
    let nsRange = NSRange(text.startIndex..., in: text)
    var result = text
    let matches = regex.matches(in: text, range: nsRange).reversed()
    for match in matches {
        guard let fullRange = Range(match.range, in: result),
              let codeRange = Range(match.range(at: 1), in: result),
              let code = UInt32(result[codeRange], radix: radix),
              let scalar = Unicode.Scalar(code)
        else { continue }
        result.replaceSubrange(fullRange, with: String(Character(scalar)))
    }
    return result
}
