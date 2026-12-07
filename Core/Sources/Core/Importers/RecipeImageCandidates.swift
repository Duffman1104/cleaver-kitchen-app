import Foundation

/// Picks which image URLs are worth downloading as a recipe's photo, in what
/// order, and decides whether downloaded bytes are really an image. Pure
/// string/byte logic, no networking or UIKit — the app's `RecipeImageFetcher`
/// does the fetching, decoding, cropping and compression.
public enum RecipeImageCandidates {

    /// Most candidates the fetcher will try for one import.
    public static let maxCandidates = 6

    // MARK: - URL validation

    /// A usable photo URL: absolute http(s) (http is upgraded to https, since
    /// ATS blocks cleartext), a real public host, and not an obvious
    /// logo / icon / sprite / avatar / tracking pixel / vector file.
    public static func normalized(_ raw: String, relativeTo base: URL? = nil) -> URL? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.lowercased().hasPrefix("data:") else { return nil }
        if text.hasPrefix("//") { text = "https:" + text }
        guard var components = URLComponents(string: text) else { return nil }
        var url: URL?
        if components.scheme == nil, let base {
            url = URL(string: text, relativeTo: base)?.absoluteURL
            components = url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: true) } ?? components
        }
        guard let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        components.scheme = "https"
        if components.port == 80 { components.port = nil }
        guard let host = components.host?.lowercased(), isPublicHost(host) else { return nil }
        guard let result = components.url, isLikelyPhoto(result) else { return nil }
        return result
    }

    static func isPublicHost(_ host: String) -> Bool {
        if host == "localhost" || host.hasSuffix(".local") || host.hasSuffix(".internal") || !host.contains(".") { return false }
        // Literal private / loopback / link-local IPv4.
        let parts = host.split(separator: ".").compactMap { Int($0) }
        if parts.count == 4 {
            if parts[0] == 10 || parts[0] == 127 || parts[0] == 0 { return false }
            if parts[0] == 192 && parts[1] == 168 { return false }
            if parts[0] == 172 && (16...31).contains(parts[1]) { return false }
            if parts[0] == 169 && parts[1] == 254 { return false }
        }
        return true
    }

    /// Rejects URLs that are clearly not a dish photo. Conservative: when in
    /// doubt the URL stays a candidate (the fetcher also checks the pixels).
    public static func isLikelyPhoto(_ url: URL) -> Bool {
        let host = (url.host ?? "").lowercased()
        let path = url.path.lowercased()
        if path.hasSuffix(".svg") || path.hasSuffix(".ico") { return false }
        if path.hasSuffix(".mp4") || path.hasSuffix(".mov") || path.hasSuffix(".m3u8") || path.hasSuffix(".webm") { return false }
        if host == "pbs.twimg.com" {
            // Only tweet photos and video posters — not avatars, banners or emoji.
            return path.hasPrefix("/media/") || path.contains("_thumb/") || path.hasPrefix("/card_img/")
        }
        if host.hasSuffix("twimg.com") && !host.hasPrefix("pbs.") { return false }
        let junk = #"(?:^|[/_\-.])(?:favicon|logo|sprite|icon|icons|avatar|blank|spacer|pixel|placeholder|default[_-]?image|apple-touch-icon|rsrc\.php)(?:[/_\-.]|$)"#
        if path.range(of: junk, options: .regularExpression) != nil { return false }
        if path.range(of: #"(?:^|/)(?:1x1|pixel|tracking)\b"#, options: .regularExpression) != nil { return false }
        return true
    }

    // MARK: - X media

    /// Fetch order for one X photo: `name=large` (up to 2048 px — plenty for
    /// a 4:3 tile, and much lighter than the original), then `name=orig`,
    /// then the URL exactly as given. Video posters and card images are used
    /// as they are. Anything that isn't a tweet photo returns `[]`.
    public static func twitterMediaCandidates(for url: URL) -> [URL] {
        guard let host = url.host?.lowercased(), host == "pbs.twimg.com", url.path.hasPrefix("/media/") else {
            return isLikelyPhoto(url) && (url.host?.lowercased() == "pbs.twimg.com") ? [url] : []
        }
        var base = URLComponents(url: url, resolvingAgainstBaseURL: false)
        base?.scheme = "https"
        let items = base?.queryItems ?? []
        var format = items.first { $0.name == "format" }?.value
        var path = base?.path ?? url.path
        // "/media/ID.jpg" (extension, no format query) → format=jpg
        if format == nil, let dot = path.lastIndex(of: "."), path.index(after: dot) < path.endIndex {
            let ext = String(path[path.index(after: dot)...]).lowercased()
            if ["jpg", "jpeg", "png", "webp"].contains(ext) {
                format = ext == "jpeg" ? "jpg" : ext
                path = String(path[..<dot])
            }
        }
        func variant(_ name: String?) -> URL? {
            var c = URLComponents()
            c.scheme = "https"; c.host = "pbs.twimg.com"; c.path = path
            var q: [URLQueryItem] = []
            if let format { q.append(URLQueryItem(name: "format", value: format)) }
            if let name { q.append(URLQueryItem(name: "name", value: name)) }
            c.queryItems = q.isEmpty ? nil : q
            return c.url
        }
        var out: [URL] = []
        for candidate in [variant("large"), variant("orig"), variant(nil), url] {
            if let candidate, !out.contains(candidate) { out.append(candidate) }
        }
        return out
    }

    /// Expands raw X media URLs (from fxtwitter or the live page) into an
    /// ordered fetch list: the first photo's variants, then later photos'.
    public static func twitterCandidates(from urls: [URL]) -> [URL] {
        var out: [URL] = []
        for url in urls {
            for candidate in twitterMediaCandidates(for: url) where !out.contains(candidate) { out.append(candidate) }
        }
        return Array(out.prefix(maxCandidates))
    }

    // MARK: - YouTube

    /// Video thumbnails, best first. `maxresdefault` 404s on older videos, in
    /// which case the fetcher moves on to the next size.
    public static func youtubeThumbnails(for pageURL: URL) -> [URL] {
        guard let id = youtubeVideoID(from: pageURL) else { return [] }
        return ["maxresdefault", "sddefault", "hqdefault"].compactMap { URL(string: "https://i.ytimg.com/vi/\(id)/\($0).jpg") }
    }

    public static func youtubeVideoID(from url: URL) -> String? {
        guard let host = url.host?.lowercased() else { return nil }
        let valid = #"^[A-Za-z0-9_-]{11}$"#
        if host == "youtu.be" {
            let id = url.pathComponents.dropFirst().first ?? ""
            return id.range(of: valid, options: .regularExpression) != nil ? id : nil
        }
        guard SocialCaptionExtractor.isYouTubeHost(host) else { return nil }
        if let v = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "v" })?.value,
           v.range(of: valid, options: .regularExpression) != nil { return v }
        let comps = url.pathComponents
        if let i = comps.firstIndex(where: { ["shorts", "embed", "live", "v"].contains($0) }), i + 1 < comps.count,
           comps[i + 1].range(of: valid, options: .regularExpression) != nil { return comps[i + 1] }
        return nil
    }

    // MARK: - Web pages

    /// Every plausible photo URL in a page's `<head>`: `og:image`
    /// (+`:secure_url`), `twitter:image`, `<link rel="image_src">`, and any
    /// `extra` URLs (e.g. from schema.org JSON-LD), de-duplicated and ranked
    /// by `rank(_:)`. Relative URLs are resolved against `pageURL`.
    public static func candidates(fromHTML html: String, pageURL: URL?, extra: [URL] = []) -> [URL] {
        var raw: [String] = []
        for tag in matches(#"<meta\b[^>]*>"#, in: html) {
            let attrs = attributes(of: tag)
            let key = (attrs["property"] ?? attrs["name"] ?? attrs["itemprop"] ?? "").lowercased()
            guard let content = attrs["content"], !content.isEmpty else { continue }
            if ["og:image", "og:image:secure_url", "og:image:url", "twitter:image", "twitter:image:src", "image"].contains(key) {
                raw.append(content)
            }
        }
        for tag in matches(#"<link\b[^>]*>"#, in: html) {
            let attrs = attributes(of: tag)
            if (attrs["rel"] ?? "").lowercased() == "image_src", let href = attrs["href"] { raw.append(href) }
        }
        let fromHTML = raw.compactMap { normalized(SocialCaptionExtractor.unescapeHTMLEntities($0), relativeTo: pageURL) }
        return rank(extra.compactMap { normalized($0.absoluteString) } + fromHTML)
    }

    /// De-duplicates (ignoring scheme and fragment) and orders candidates:
    /// URLs that advertise a large size (`-1200x800`, `?w=1600`, a JSON-LD
    /// ImageObject's width/height) first, largest first; unknown sizes keep
    /// their original order after them; URLs advertising a thumbnail size
    /// (under 300 px) go last.
    public static func rank(_ urls: [URL], knownAreas: [URL: Int] = [:]) -> [URL] {
        var seen = Set<String>()
        var unique: [URL] = []
        for url in urls {
            var key = url.absoluteString.replacingOccurrences(of: "http://", with: "https://")
            if let hash = key.firstIndex(of: "#") { key = String(key[..<hash]) }
            if seen.insert(key).inserted { unique.append(url) }
        }
        func area(_ url: URL) -> Int? { knownAreas[url] ?? sizeHint(in: url) }
        let indexed = unique.enumerated().map { ($0.offset, $0.element, area($0.element)) }
        let large = indexed.filter { ($0.2 ?? 0) >= 300 * 300 }.sorted { ($0.2 ?? 0) > ($1.2 ?? 0) || (($0.2 ?? 0) == ($1.2 ?? 0) && $0.0 < $1.0) }
        let unknown = indexed.filter { $0.2 == nil }
        let small = indexed.filter { ($0.2 ?? Int.max) < 300 * 300 && $0.2 != nil }
        return Array((large + unknown + small).map(\.1).prefix(maxCandidates))
    }

    /// Pixel area a URL advertises: `-1200x800.jpg`, `/1200x800/`, `?w=1600`, `?width=1600`, `_w1200`.
    public static func sizeHint(in url: URL) -> Int? {
        let s = url.absoluteString
        if let g = firstGroups(#"[-_/.](\d{2,4})x(\d{2,4})(?=[-_/.?]|$)"#, in: s), let w = Int(g[0]), let h = Int(g[1]) { return w * h }
        if let g = firstGroups(#"[?&](?:w|width)=(\d{2,4})"#, in: s), let w = Int(g[0]) {
            if let h = firstGroups(#"[?&](?:h|height)=(\d{2,4})"#, in: s).flatMap({ Int($0[0]) }) { return w * h }
            return w * w * 3 / 4
        }
        if let g = firstGroups(#"[_-]w(\d{3,4})(?=[-_./?]|$)"#, in: s), let w = Int(g[0]) { return w * w * 3 / 4 }
        return nil
    }

    // MARK: - schema.org JSON-LD `image`

    /// Every URL in a schema.org `image` value (string, ImageObject, array of
    /// either), best first, with ImageObject `width`/`height` used as the size.
    public static func jsonLDImages(from any: Any?) -> [URL] {
        var urls: [URL] = []
        var areas: [URL: Int] = [:]
        func visit(_ value: Any?) {
            if let s = value as? String {
                if let url = normalized(s) { urls.append(url) }
            } else if let dict = value as? [String: Any] {
                let raw = (dict["url"] as? String) ?? (dict["contentUrl"] as? String)
                if let raw, let url = normalized(raw) {
                    urls.append(url)
                    if let w = number(dict["width"]), let h = number(dict["height"]) { areas[url] = w * h }
                }
            } else if let array = value as? [Any] {
                array.forEach(visit)
            }
        }
        visit(any)
        return rank(urls, knownAreas: areas)
    }

    private static func number(_ any: Any?) -> Int? {
        if let n = any as? Int { return n }
        if let d = any as? Double { return Int(d) }
        if let s = any as? String { return Int(s.filter(\.isNumber)) }
        return nil
    }

    // MARK: - Downloaded bytes

    public enum Format: String, Sendable { case jpeg, png, gif, webp, heic, avif }

    /// The image format a file's first bytes declare, or `nil` if they're not
    /// an image at all (an HTML error page, JSON, a redirect body…).
    public static func sniffFormat(_ data: Data) -> Format? {
        let b = [UInt8](data.prefix(16))
        guard b.count >= 12 else { return nil }
        if b[0] == 0xFF, b[1] == 0xD8, b[2] == 0xFF { return .jpeg }
        if b[0] == 0x89, b[1] == 0x50, b[2] == 0x4E, b[3] == 0x47 { return .png }
        if b[0] == 0x47, b[1] == 0x49, b[2] == 0x46, b[3] == 0x38 { return .gif }
        if b[0...3] == [0x52, 0x49, 0x46, 0x46], b[8...11] == [0x57, 0x45, 0x42, 0x50] { return .webp }
        if b[4...7] == [0x66, 0x74, 0x79, 0x70] { // "ftyp"
            let brand = String(decoding: b[8...11], as: UTF8.self)
            if ["heic", "heix", "hevc", "hevx", "mif1", "msf1", "heim", "heis"].contains(brand) { return .heic }
            if brand == "avif" || brand == "avis" { return .avif }
        }
        return nil
    }

    /// Whether a response is an actual image worth decoding: a 2xx status, an
    /// `image/*` content type (never SVG) — or a generic binary type whose
    /// bytes sniff as an image — and a sane size.
    public static func isAcceptableImageResponse(statusCode: Int, contentType: String?, data: Data, maxBytes: Int = 25_000_000) -> Bool {
        guard (200..<300).contains(statusCode), data.count >= 1_000, data.count <= maxBytes else { return false }
        let type = (contentType ?? "").lowercased().split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        if type.contains("svg") || type.hasPrefix("text/") || type.contains("json") || type.contains("xml") || type.contains("html") { return false }
        guard sniffFormat(data) != nil else { return false }
        return type.hasPrefix("image/") || type.isEmpty || type == "application/octet-stream" || type == "binary/octet-stream"
    }

    /// Whether decoded pixel dimensions are good enough for a recipe photo:
    /// at least 240 px on the short side, and not an extreme banner or strip.
    public static func isAcceptableSize(width: Int, height: Int) -> Bool {
        guard width > 0, height > 0, min(width, height) >= 240 else { return false }
        let ratio = Double(max(width, height)) / Double(min(width, height))
        return ratio <= 3.5
    }

    // MARK: - Helpers

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }

    private static func firstGroups(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<max(m.numberOfRanges, 1)).map { i in Range(m.range(at: i), in: text).map { String(text[$0]) } ?? "" }
    }

    private static func attributes(of tag: String) -> [String: String] {
        guard let regex = try? NSRegularExpression(pattern: #"([A-Za-z_:][\w:.\-]*)\s*=\s*(?:"([^"]*)"|'([^']*)')"#) else { return [:] }
        var out: [String: String] = [:]
        for m in regex.matches(in: tag, range: NSRange(tag.startIndex..., in: tag)) {
            guard let k = Range(m.range(at: 1), in: tag) else { continue }
            let v = Range(m.range(at: 2), in: tag).map { String(tag[$0]) } ?? Range(m.range(at: 3), in: tag).map { String(tag[$0]) } ?? ""
            out[String(tag[k]).lowercased()] = v
        }
        return out
    }
}

/// Crop / size math for turning any photo into the 4:3 image the Library tile
/// and recipe header show — pure, so it can be tested without UIKit.
public enum RecipeImageGeometry {
    public static let aspect = 4.0 / 3.0
    public static let maxWidth = 1600

    public struct Rect: Equatable, Sendable {
        public var x: Int, y: Int, width: Int, height: Int
    }

    /// The largest `aspect`-shaped window inside a `width`×`height` image,
    /// centred on `focus` (0…1 in each axis, e.g. from saliency) and clamped
    /// to the image. Never stretches: only crops.
    public static func cropRect(width: Int, height: Int, focusX: Double = 0.5, focusY: Double = 0.5, aspect: Double = aspect) -> Rect {
        guard width > 0, height > 0 else { return Rect(x: 0, y: 0, width: max(width, 0), height: max(height, 0)) }
        let current = Double(width) / Double(height)
        var w = width, h = height
        if current > aspect { w = max(1, Int((Double(height) * aspect).rounded())) }
        else if current < aspect { h = max(1, Int((Double(width) / aspect).rounded())) }
        let cx = Double(width) * min(max(focusX, 0), 1)
        let cy = Double(height) * min(max(focusY, 0), 1)
        let x = min(max(Int((cx - Double(w) / 2).rounded()), 0), width - w)
        let y = min(max(Int((cy - Double(h) / 2).rounded()), 0), height - h)
        return Rect(x: x, y: y, width: w, height: h)
    }

    /// Output size for a crop: scaled down to `maxWidth` (never up).
    public static func outputSize(cropWidth: Int, cropHeight: Int, maxWidth: Int = maxWidth) -> (width: Int, height: Int) {
        guard cropWidth > maxWidth else { return (cropWidth, cropHeight) }
        let scale = Double(maxWidth) / Double(cropWidth)
        return (maxWidth, max(1, Int((Double(cropHeight) * scale).rounded())))
    }
}
