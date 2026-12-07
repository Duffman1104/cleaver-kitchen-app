import Foundation

/// A link to a single post on X (formerly Twitter) — `x.com`, `twitter.com`,
/// either one's `www.`/`mobile.` host, the `/i/web/status/<id>` and
/// `/i/status/<id>` forms the share sheet sometimes produces, an X Article
/// (`/<handle>/article/<id>`), or a `t.co` short link (which can only be
/// resolved to a post by following its redirect, so it's flagged rather than
/// parsed).
///
/// Pure URL recognition with no networking, matching how
/// `SocialCaptionExtractor` splits Core (parse) from the App target (fetch).
public struct XPostURL: Equatable, Sendable {
    /// What the link points at.
    public enum Kind: Equatable, Sendable {
        /// `/<handle>/status/<id>` (also `/i/web/status/<id>`), possibly with a `/photo/1` or `/video/1` suffix.
        case status
        /// `/<handle>/article/<id>` — an X Article (long-form), which oEmbed doesn't serve.
        case article
        /// `t.co/<slug>` — has to be redirect-resolved before it means anything.
        case shortLink
    }

    public var kind: Kind
    /// The author's handle, if the URL carried one (`/i/web/status/<id>` doesn't).
    public var handle: String?
    /// Post (or article) ID. `nil` for a short link.
    public var statusID: String?
    /// The original URL, for short links (where nothing else is known yet).
    public var originalURL: URL

    // MARK: - Hosts

    private static let postHosts: Set<String> = [
        "x.com", "www.x.com", "mobile.x.com",
        "twitter.com", "www.twitter.com", "mobile.twitter.com",
    ]

    /// Any host that serves X's web app — including pages that aren't posts
    /// (a profile, the home timeline), which `WebImportView` uses to tell
    /// "this is X but not a post" apart from an ordinary recipe site.
    public static func isXHost(_ host: String) -> Bool {
        postHosts.contains(host.lowercased())
    }

    public static func isShortLinkHost(_ host: String) -> Bool {
        host.lowercased() == "t.co"
    }

    // MARK: - Parsing

    public init?(url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host?.lowercased()
        else { return nil }

        let parts = url.path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)

        if Self.isShortLinkHost(host) {
            guard let slug = parts.first, !slug.isEmpty else { return nil }
            self.init(kind: .shortLink, handle: nil, statusID: nil, originalURL: url)
            return
        }

        guard Self.isXHost(host) else { return nil }

        // /i/web/status/<id>, /i/status/<id>, /i/article/<id>
        if parts.count >= 3, parts[0] == "i", parts[1] == "web", parts[2] == "status", parts.count >= 4, Self.isNumeric(parts[3]) {
            self.init(kind: .status, handle: nil, statusID: parts[3], originalURL: url)
            return
        }
        if parts.count >= 3, parts[0] == "i", parts[1] == "status", Self.isNumeric(parts[2]) {
            self.init(kind: .status, handle: nil, statusID: parts[2], originalURL: url)
            return
        }
        if parts.count >= 3, parts[0] == "i", parts[1] == "article", Self.isNumeric(parts[2]) {
            self.init(kind: .article, handle: nil, statusID: parts[2], originalURL: url)
            return
        }

        // /<handle>/status/<id>[/photo/1|/video/1|/analytics…], /<handle>/statuses/<id>, /<handle>/article/<id>
        if parts.count >= 3, Self.isHandle(parts[0]) {
            let segment = parts[1].lowercased()
            guard Self.isNumeric(parts[2]) else { return nil }
            if segment == "status" || segment == "statuses" {
                self.init(kind: .status, handle: parts[0], statusID: parts[2], originalURL: url)
                return
            }
            if segment == "article" {
                self.init(kind: .article, handle: parts[0], statusID: parts[2], originalURL: url)
                return
            }
        }
        return nil
    }

    public init?(string: String) {
        guard let url = URL(string: string.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        self.init(url: url)
    }

    private init(kind: Kind, handle: String?, statusID: String?, originalURL: URL) {
        self.kind = kind
        self.handle = handle
        self.statusID = statusID
        self.originalURL = originalURL
    }

    // MARK: - Derived URLs

    public var isShortLink: Bool { kind == .shortLink }

    /// `https://x.com/<handle>/status/<id>` (or `/i/status/<id>` when the
    /// link didn't carry a handle) — the one form every endpoint is given,
    /// whatever host or suffix the user's link had. `nil` for short links
    /// and articles.
    public var canonicalURL: URL? {
        guard kind == .status, let statusID else { return nil }
        return URL(string: "https://x.com/\(handle ?? "i")/status/\(statusID)")
    }

    /// X's own, documented, keyless oEmbed endpoint. `publish.twitter.com`
    /// currently 301-redirects to `publish.x.com`; `URLSession` follows it.
    public var oEmbedRequestURL: URL? {
        guard let canonicalURL else { return nil }
        var components = URLComponents(string: "https://publish.twitter.com/oembed")
        components?.queryItems = [
            URLQueryItem(name: "url", value: canonicalURL.absoluteString),
            URLQueryItem(name: "omit_script", value: "1"),
        ]
        return components?.url
    }

    /// Pulls the first X post link (or `t.co` link) out of free text — what
    /// X's "Share via…" text looks like is "<post text> https://x.com/…", and
    /// the share extension and paste box both use this to tell "a post link
    /// plus commentary" apart from "raw recipe text".
    public static func firstPostURL(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        for match in detector.matches(in: text, range: range) {
            if let url = match.url, XPostURL(url: url) != nil { return url }
        }
        return nil
    }

    private static func isNumeric(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy(\.isASCII) && text.allSatisfy(\.isNumber)
    }

    private static func isHandle(_ text: String) -> Bool {
        // 1–15 letters/digits/underscores (the long tail of legacy handles
        // is longer than that, so allow a little headroom).
        !text.isEmpty && text.count <= 20 && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
            && !["i", "home", "explore", "search", "settings", "intent", "share", "messages"].contains(text.lowercased())
    }
}
