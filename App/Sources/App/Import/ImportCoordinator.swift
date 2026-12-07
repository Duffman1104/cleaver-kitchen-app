import Core
import Foundation
import SwiftData

/// Fetches a page's HTML and hands it to `JSONLDImporter`, with a plain-text
/// heuristic fallback when a page has no JSON-LD. Networking lives here
/// rather than in Core, which stays a pure, testable value-transform layer
/// per spec §8 ("Core (Swift package, no UI)").
@MainActor
final class ImportCoordinator: ObservableObject {
    @Published var isImporting = false
    @Published var errorMessage: String?
    /// Set when an X post couldn't be read: the post's URL, so the sheet can
    /// offer "Open in In-App Browser" / "Paste Post Text" instead of a dead end.
    @Published var xFallbackURL: URL?
    /// Set when a social post's text was read but couldn't be sorted into
    /// ingredients and steps reliably: a draft with the text in Notes only,
    /// offered as "Import Text as Notes, Then Edit" instead of a messy guess.
    @Published var notesOnlyDraft: RecipeDraft?
    /// CK-09: set by `saveDraft` when the draft's link is already in the
    /// library; the sheet asks "Open it, or save a copy?"
    /// (`.duplicateRecipePrompt`).
    @Published var duplicatePrompt: DuplicateRecipePrompt?

    /// Settings → Importing. Off unless the user turns it on: reading a long
    /// X post in full needs a non-X server (see `fetchFromFxTwitter`).
    nonisolated static let xThirdPartyFallbackKey = "xImportUseFxTwitter"

    private let jsonLDImporter = JSONLDImporter()
    private let textImporter = TextImporter(extractor: HeuristicTextRecipeExtractor())

    // MARK: - Plain "Import from URL" sheet (no live browser available)

    func importRecipe(fromURLString urlString: String) async -> RecipeDraft? {
        errorMessage = nil
        xFallbackURL = nil
        notesOnlyDraft = nil
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)

        // Share-sheet text is often "<caption> <link>" — prefer an embedded
        // X or Pinterest link over treating the whole string as a URL.
        var url: URL
        if let direct = URL(string: trimmed), ["http", "https"].contains(direct.scheme?.lowercased() ?? "") {
            url = direct
        } else if let embedded = XPostURL.firstPostURL(in: trimmed) {
            url = embedded
        } else if let pin = PinterestURL.firstURL(in: trimmed) {
            url = pin
        } else if let other = Self.firstWebLink(in: trimmed) {
            url = other
        } else {
            errorMessage = String(localized: "That doesn't look like a valid URL.")
            return nil
        }

        // CK-10: App Transport Security blocks http:// (no exception is
        // declared), so fetch the https version of the page instead.
        let upgradedFromHTTP = SecureImportURL.isInsecure(url)
        url = SecureImportURL.upgraded(url)

        isImporting = true
        defer { isImporting = false }

        if let postURL = XPostURL(url: url) {
            return await importXPost(postURL)
        }
        if let pin = PinterestURL(url: url) {
            return await importPinterest(pin)
        }

        return await importWebPage(from: url, upgradedFromHTTP: upgradedFromHTTP)
    }

    // MARK: - YouTube / Instagram

    /// Neither site publishes Recipe JSON-LD, so `tryJSONLD` always misses on
    /// these hosts — this reads the video description or post caption
    /// straight out of the page instead of falling through to the generic
    /// visible-text fallback, which on these sites is mostly nav chrome,
    /// comments, and related-content links rather than the recipe itself.
    /// YouTube's video pages are server-rendered (works from a cold fetch);
    /// Instagram's `og:description` is present server-side too, though a
    /// logged-in fetch from `WebImportView`'s live `WKWebView` is more
    /// likely to see the full caption on a post that requires a session.
    func trySocialCaption(fromHTML html: String, sourceURL: URL) async -> RecipeDraft? {
        guard let host = sourceURL.host,
              let result = SocialCaptionExtractor.extract(fromHTML: html, host: host)
        else { return nil }
        // YouTube's own thumbnail (maxres first), then the page's og:image —
        // the cover frame for Instagram/TikTok posts.
        let candidates = RecipeImageCandidates.candidates(
            fromHTML: html, pageURL: sourceURL, extra: RecipeImageCandidates.youtubeThumbnails(for: sourceURL)
        )
        return await structureFromPlainText(result.text, sourceURL: sourceURL, sourceName: result.sourceName, imageCandidates: candidates)
    }

    // MARK: - X (x.com / twitter.com / t.co)

    private enum XFailure {
        case truncated, thread, unavailable, unreadable, article

        func message(canSuggestBrowser: Bool) -> String {
            let tail = canSuggestBrowser
                ? String(localized: "Open it in the in-app browser or share the post text instead.")
                : String(localized: "Scroll until the post is showing (sign in to X if it asks), then try again, or share the post text instead.")
            let reason: String
            switch self {
            case .truncated:
                reason = String(localized: "X only gives out the first part of long posts, so this one is cut off.")
            case .thread:
                reason = String(localized: "This post starts a thread, and X only gives out one post at a time, so the recipe is incomplete.")
            case .unavailable:
                reason = String(localized: "Couldn't read this post. It may be private, from a protected account, or deleted.")
            case .unreadable:
                reason = String(localized: "Couldn't read this post.")
            case .article:
                reason = String(localized: "Couldn't read this X Article without opening it.")
            }
            return reason + " " + tail
        }
    }

    /// Reads a public X post with no login and no API key, from X's own
    /// keyless oEmbed endpoint (`publish.twitter.com/oembed`), then runs the
    /// text through the same heuristic recipe extractor as every other text
    /// source. oEmbed only returns the first ~280 characters of a long post;
    /// when that happens this stops with a clear message, unless the user has
    /// opted into the third-party fallback in Settings.
    func importXPost(_ original: XPostURL, canSuggestBrowser: Bool = true) async -> RecipeDraft? {
        func fail(_ failure: XFailure, link: URL?) -> RecipeDraft? {
            errorMessage = failure.message(canSuggestBrowser: canSuggestBrowser)
            if canSuggestBrowser { xFallbackURL = link }
            return nil
        }

        var post = original
        if post.isShortLink {
            guard let resolved = await resolveShortLink(post.originalURL), let resolvedPost = XPostURL(url: resolved), !resolvedPost.isShortLink else {
                return fail(.unreadable, link: original.originalURL)
            }
            post = resolvedPost
        }
        let browserLink = post.canonicalURL ?? post.originalURL

        guard post.kind == .status, let oEmbedURL = post.oEmbedRequestURL else {
            return fail(.article, link: browserLink)
        }

        var request = URLRequest(url: oEmbedURL)
        request.timeoutInterval = 15
        let status: Int
        let data: Data
        do {
            let (body, response) = try await Self.xSession.data(for: request)
            data = body
            status = (response as? HTTPURLResponse)?.statusCode ?? 0
        } catch {
            errorMessage = String(localized: "Couldn't reach X: \(error.localizedDescription)")
                + (canSuggestBrowser ? " " + String(localized: "You can still open the post in the in-app browser or share its text.") : "")
            if canSuggestBrowser { xFallbackURL = browserLink }
            return nil
        }

        guard status == 200, var content = XPostExtractor.parseOEmbed(data) else {
            return fail(status == 404 || status == 403 ? .unavailable : .unreadable, link: browserLink)
        }

        // oEmbed never includes a photo's URL (only a pic.twitter.com link), so
        // photos need the opt-in mirror or the in-app browser (see `Settings`).
        let optedIn = UserDefaults.standard.bool(forKey: Self.xThirdPartyFallbackKey)
        var photos = content.imageURLs
        var photoMissing = false
        if content.isTruncated {
            guard optedIn, let full = await fetchFromFxTwitter(post, handle: content.handle) else {
                return fail(.truncated, link: browserLink)
            }
            content = full
            photos = full.imageURLs
        } else if content.hasMedia {
            if optedIn, let full = await fetchFromFxTwitter(post, handle: content.handle), !full.imageURLs.isEmpty {
                photos = full.imageURLs
            } else {
                photoMissing = true
            }
        }

        if content.looksLikeThreadStart {
            return fail(.thread, link: browserLink)
        }

        var draft = await finishSocialPost(
            XPostExtractor.parseRecipe(from: content),
            sourceURL: browserLink,
            sourceName: Self.sourceName(for: content),
            fromPostLink: canSuggestBrowser ? browserLink : nil,
            photoCandidates: RecipeImageCandidates.twitterCandidates(from: photos)
        )
        if photoMissing, draft != nil, draft?.heroImageData == nil {
            let how = canSuggestBrowser
                ? String(localized: "Open the post in the in-app browser to bring its photo in, or add one below.")
                : String(localized: "Add one below.", comment: "Add a photo below")
            let existing = draft?.reviewNotices ?? []
            draft?.reviewNotices = existing + [Self.xPhotoNoticePrefix + " " + how]
        }
        return draft
    }

    /// Content already read from the live X page by the in-app browser.
    func importXContent(_ content: XPostContent, sourceURL: URL?) async -> RecipeDraft? {
        errorMessage = nil
        xFallbackURL = nil
        notesOnlyDraft = nil
        return await finishSocialPost(
            XPostExtractor.parseRecipe(from: content),
            sourceURL: sourceURL,
            sourceName: Self.sourceName(for: content),
            fromPostLink: nil,
            photoCandidates: RecipeImageCandidates.twitterCandidates(from: content.imageURLs)
        )
    }

    /// Start of the review notice for an X post whose photo didn't come
    /// through; also used to drop that notice once a photo is attached.
    static var xPhotoNoticePrefix: String {
        String(localized: "This post has a photo, but X doesn't share photos through a plain link.")
    }

    private static func sourceName(for content: XPostContent) -> String {
        content.handle.flatMap { $0.isEmpty ? nil : "X @\($0)" } ?? "X"
    }

    /// Turns a parsed post into a draft, or — when the post doesn't have an
    /// ingredient list or real steps — says so instead of guessing.
    private func finishSocialPost(_ parse: SocialPostParse, sourceURL: URL?, sourceName: String?, fromPostLink: URL?, photoCandidates: [URL] = []) async -> RecipeDraft? {
        if parse.reliability == .unusable {
            errorMessage = String(localized: "Cleaver Kitchen couldn't find an ingredient list or step-by-step instructions in this post, so nothing was imported. Guessing would put the wrong lines in your recipe. If the recipe is in the post, paste its text with “Ingredients” and “Steps” headings (or numbered steps). You can also import the text as notes and fill in the recipe yourself.")
            if !parse.cleanedLines.isEmpty {
                notesOnlyDraft = SocialPostRecipeParser.notesOnlyDraft(from: parse, sourceURL: sourceURL, sourceName: sourceName)
            }
            if let fromPostLink { xFallbackURL = fromPostLink }
            return nil
        }
        var draft = SocialPostRecipeParser.draft(from: parse, sourceURL: sourceURL, sourceName: sourceName)
        await attachPhoto(to: &draft, candidates: photoCandidates, referer: sourceURL)
        return draft
    }

    /// OPT-IN ONLY (Settings → Importing → "Read long X posts via
    /// fxtwitter.com"). The only keyless way found to get a long post's
    /// whole text, but it sends the post's handle and ID to api.fxtwitter.com,
    /// a third-party server — so it never runs unless the user turns it on.
    private func fetchFromFxTwitter(_ post: XPostURL, handle: String?) async -> XPostContent? {
        guard let id = post.statusID, let handle = post.handle ?? handle,
              let url = URL(string: "https://api.fxtwitter.com/\(handle)/status/\(id)")
        else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        guard let (data, response) = try? await Self.xSession.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return XPostExtractor.parseFxTwitter(data)
    }

    /// `t.co/<slug>` answers with a 301 to the real URL; read that `Location`
    /// instead of loading the destination page (an X app shell with nothing
    /// in it).
    private func resolveShortLink(_ url: URL) async -> URL? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        guard let (_, response) = try? await Self.xSession.data(for: request, delegate: StopAtRedirect()),
              let http = response as? HTTPURLResponse,
              let location = http.value(forHTTPHeaderField: "Location")
        else { return nil }
        return URL(string: location, relativeTo: url)?.absoluteURL
    }

    /// Ephemeral so X's cookies (it sets Cloudflare ones on every response)
    /// aren't kept in the app's shared cookie jar.
    private static let xSession = URLSession(configuration: .ephemeral)

    private final class StopAtRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(
            _ session: URLSession, task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }


    /// A web link inside pasted text: "Look at this https://site.com/recipe",
    /// or a bare "site.com/recipe" with no https:// (typed, or copied from
    /// Notes). Uses the system link detector, so plain words don't match.
    static func firstWebLink(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        for match in detector.matches(in: text, options: [], range: range) {
            guard let found = match.url else { continue }
            if found.scheme == "http" || found.scheme == "https" { return found }
            // The detector turns "site.com/x" into "http://site.com/x"; any
            // other scheme (mailto:, tel:) isn't a recipe page.
        }
        return nil
    }

    /// Fetches and parses a non-X, non-Pinterest recipe page (JSON-LD / caption / text).
    private func importWebPage(from url: URL, upgradedFromHTTP: Bool = false) async -> RecipeDraft? {
        do {
            // A browser-like request: several recipe sites answer a bare
            // CFNetwork request with 403 (and so give no recipe or photo).
            var pageRequest = URLRequest(url: url)
            pageRequest.timeoutInterval = 20
            pageRequest.setValue(Self.browserUserAgent, forHTTPHeaderField: "User-Agent")
            pageRequest.setValue("text/html,application/xhtml+xml;q=0.9,*/*;q=0.5", forHTTPHeaderField: "Accept")
            let (data, response) = try await URLSession.shared.data(for: pageRequest)
            // An error page (404, or a site that blocks apps with 403) would
            // otherwise be "imported" as a junk recipe made of its text.
            if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
                let statusCode = http.statusCode
                errorMessage = statusCode == 404 || statusCode == 410
                    ? String(localized: "That page wasn't found (error \(statusCode)). Check the link and try again.")
                    : String(localized: "That site didn't let Cleaver Kitchen read the page (error \(statusCode)). Open it in the in-app browser and tap Import there, or paste the recipe text.")
                xFallbackURL = url
                return nil
            }
            guard let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                errorMessage = String(localized: "Couldn't read that page's content.")
                return nil
            }
            if let draft = await trySocialCaption(fromHTML: html, sourceURL: url) {
                return draft
            }
            if let draft = await tryJSONLD(fromHTML: html, sourceURL: url) {
                return draft
            }
            guard errorMessage == nil else { return nil } // a real parse error, not just "none found"
            if let draft = await tryHTMLRecipeRegion(fromHTML: html, sourceURL: url) {
                return draft
            }
            let cleaned = HTMLRecipeExtractor.visibleText(fromHTML: html)
            return await structureFromPlainText(
                cleaned.isEmpty ? strippedVisibleText(fromHTML: html) : cleaned, sourceURL: url, sourceName: url.host,
                imageCandidates: RecipeImageCandidates.candidates(fromHTML: html, pageURL: url),
                isWebPageText: true
            )
        } catch {
            if upgradedFromHTTP {
                // CK-10: the site has no working https version.
                errorMessage = String(localized: "That link starts with http://, and the secure version of the page didn't load. Open it in the in-app browser and tap Import there, or paste the recipe text.")
                xFallbackURL = url
            } else {
                errorMessage = String(localized: "Couldn't load that page: \(error.localizedDescription)")
            }
            return nil
        }

    }

    // MARK: - Pinterest (pin.it / pinterest.com)

    /// User-initiated pin or board link. Boards can't be listed without the
    /// Pinterest API (not used — see `PinterestURL`); a pin is resolved to
    /// its outbound recipe site when one exists, otherwise the pin's own
    /// title/description/image go to Review Import.
    private func importPinterest(_ original: PinterestURL) async -> RecipeDraft? {
        var pin = original
        if pin.kind == .shortLink {
            guard let resolved = await resolveShortLink(pin.originalURL),
                  let resolvedPin = PinterestURL(url: resolved)
            else {
                errorMessage = String(localized: "That pin.it link couldn't be opened. Open the pin in Pinterest and use Share → Cleaver Kitchen, or paste the recipe website link from the pin.")
                return nil
            }
            pin = resolvedPin
        }

        if pin.kind == .board {
            errorMessage = String(localized: "Board links can't be imported in one go (Pinterest doesn't allow apps to read a whole board without their API, which Cleaver doesn't use). Open a pin on the board, then Share → Cleaver Kitchen, or paste that pin's link.")
            return nil
        }

        do {
            var pageRequest = URLRequest(url: pin.originalURL)
            pageRequest.timeoutInterval = 20
            pageRequest.setValue(Self.browserUserAgent, forHTTPHeaderField: "User-Agent")
            pageRequest.setValue("text/html,application/xhtml+xml;q=0.9,*/*;q=0.5", forHTTPHeaderField: "Accept")
            let (data, response) = try await Self.xSession.data(for: pageRequest)
            let finalURL = (response as? HTTPURLResponse)?.url ?? pin.originalURL
            guard let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                errorMessage = String(localized: "Couldn't read that Pinterest pin.")
                return nil
            }
            let content = PinterestPinExtractor.extract(fromHTML: html, pageURL: finalURL)

            // Prefer the recipe website the pin points at (what ReciMe / Peel do).
            var unreadableDestinationHost: String?
            if let destination = content.destinationURL,
               !PinterestURL.isPinterestHost(destination.host ?? "") {
                var draft = await importWebPage(from: destination)
                if var d = draft {
                    if d.sourceName == nil || d.sourceName?.contains("pinterest") == true {
                        d.sourceName = destination.host
                    }
                    // Keep the pin image as a fallback candidate when the
                    // destination page has none.
                    if d.heroImageURL == nil, d.imageCandidates?.isEmpty != false, !content.imageURLs.isEmpty {
                        d.imageCandidates = content.imageURLs
                        d.heroImageURL = content.imageURLs.first
                    }
                    var notices = d.reviewNotices ?? []
                    let site = destination.host ?? String(localized: "the linked site")
                    notices.insert(String(localized: "Imported via Pinterest — recipe taken from \(site)."), at: 0)
                    d.reviewNotices = notices
                    draft = d
                }
                if draft != nil { return draft }
                // Destination failed; fall through to pin text/image (and
                // drop the destination's error, which no longer applies).
                unreadableDestinationHost = destination.host ?? String(localized: "the linked site")
                errorMessage = nil
                xFallbackURL = nil
            }

            let text = PinterestPinExtractor.recipeText(from: content)
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !content.imageURLs.isEmpty else {
                errorMessage = String(localized: "That pin has no recipe website link and no description to import. Open the pin in Pinterest and copy the recipe site link, or paste the recipe text.")
                return nil
            }
            var draft = await structureFromPlainText(
                text.isEmpty ? (content.title ?? String(localized: "Pinterest recipe")) : text,
                sourceURL: finalURL,
                sourceName: "Pinterest",
                imageCandidates: content.imageURLs
            )
            if var d = draft {
                var notices = d.reviewNotices ?? []
                if let host = unreadableDestinationHost {
                    notices.insert(String(localized: "Couldn't read the recipe site this pin links to (\(host)) — imported the pin's title, description and photo instead. Check ingredients and steps before saving."), at: 0)
                } else {
                    notices.insert(String(localized: "This Pinterest pin had no recipe website link — imported the pin's title, description and photo. Check ingredients and steps before saving."), at: 0)
                }
                d.reviewNotices = notices
                if d.title.isEmpty || d.title == "Untitled Recipe" || d.title == String(localized: "Untitled Recipe"), let title = content.title {
                    d.title = title
                }
                draft = d
            }
            return draft
        } catch {
            errorMessage = String(localized: "Couldn't load that Pinterest pin: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - Shared (share extension)

    /// A photo the extension saved alongside the link/text is the best photo
    /// there is (the user was looking at it), so it wins over anything fetched.
    func importRecipe(from request: SharedImportRequest) async -> RecipeDraft? {
        let sharedPhoto: Data? = await {
            guard let name = request.imageFilename, let raw = SharedImportRequestStorage.takeImage(named: name) else { return nil }
            return await Task.detached { RecipeImageProcessor.process(raw) }.value
        }()
        var draft: RecipeDraft?
        if let text = request.text, !text.isEmpty {
            draft = await importRecipe(fromPlainText: text, sourceName: String(localized: "Shared text", comment: "Source name for a recipe imported from shared text"), isSocialPost: true)
        } else {
            draft = await importRecipe(fromURLString: request.urlString ?? "")
        }
        if let sharedPhoto, draft != nil {
            draft?.heroImageData = sharedPhoto
            let kept = draft?.reviewNotices?.filter { !$0.hasPrefix("This post has a photo") && !$0.hasPrefix(Self.xPhotoNoticePrefix) }
            draft?.reviewNotices = kept
        }
        return draft
    }

    // MARK: - In-browser import (`WebImportView` already has the rendered page)

    /// JSON-LD only, no fallback — returns nil silently when the page just
    /// has none (`errorMessage` is only set for a genuine parse failure, so
    /// callers can tell the two apart and pick their own fallback).
    func tryJSONLD(fromHTML html: String, sourceURL: URL) async -> RecipeDraft? {
        do {
            guard var draft = try jsonLDImporter.importHTML(html, sourceURL: sourceURL).first else { return nil }
            // schema.org images first, then the page's og:image / twitter:image.
            let candidates = RecipeImageCandidates.candidates(
                fromHTML: html, pageURL: sourceURL, extra: draft.imageCandidates ?? draft.heroImageURL.map { [$0] } ?? []
            )
            await attachPhoto(to: &draft, candidates: candidates, referer: sourceURL)
            return draft
        } catch ImportError.noRecipeFound {
            return nil
        } catch {
            errorMessage = String(localized: "Couldn't parse that page: \(error.localizedDescription)")
            return nil
        }
    }

    /// No JSON-LD: find the recipe in the page's own structure (Ingredients /
    /// Instructions headings, lists, recipe-card classes, microdata) with
    /// page chrome stripped — see `HTMLRecipeExtractor`. Nil when the page
    /// has no credible recipe region.
    func tryHTMLRecipeRegion(fromHTML html: String, sourceURL: URL) async -> RecipeDraft? {
        guard var draft = HTMLRecipeExtractor.extract(fromHTML: html, sourceURL: sourceURL) else { return nil }
        await attachPhoto(to: &draft, candidates: RecipeImageCandidates.candidates(fromHTML: html, pageURL: sourceURL), referer: sourceURL)
        return draft
    }

    // MARK: - Plain text: OCR'd photos, and both fallbacks above

    /// - Parameter isSocialPost: `true` for text the user pasted or shared
    ///   from a social post — it's read with `SocialPostRecipeParser`, which
    ///   strips links, hashtags, thread markers and engagement lines and only
    ///   puts genuine instructions in the steps (see that type), and refuses
    ///   to import when there's no ingredient list or real steps.
    ///   Left `false` for OCR'd photos, whose text is already in its own shape.
    /// - Parameter imageCandidates: photo URLs found on the page the text came
    ///   from (e.g. its og:image); the first usable one becomes the recipe photo.
    /// - Parameter isWebPageText: `true` for a web page's whole visible text
    ///   (no recipe card found): the result goes through `ImportQualityGate`,
    ///   which drops page chrome from the steps and shows "Please check".
    func importRecipe(fromPlainText text: String, sourceURL: URL? = nil, sourceName: String? = nil, isSocialPost: Bool = false, imageCandidates: [URL] = [], isWebPageText: Bool = false) async -> RecipeDraft? {
        errorMessage = nil
        notesOnlyDraft = nil
        isImporting = true
        defer { isImporting = false }
        if isSocialPost {
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                errorMessage = String(localized: "There's no text to work with.")
                return nil
            }
            // Pasted/shared text often ends with the post's link: that link is
            // the source, and the place to look for the post's photo.
            let link = sourceURL ?? Self.firstLink(in: text)
            let photos = await photoCandidates(forPastedTextLink: link)
            return await finishSocialPost(
                XPostExtractor.parseRecipe(fromPastedText: text), sourceURL: link, sourceName: sourceName,
                fromPostLink: nil, photoCandidates: photos
            )
        }
        return await structureFromPlainText(text, sourceURL: sourceURL, sourceName: sourceName, imageCandidates: imageCandidates, isWebPageText: isWebPageText)
    }

    private static func firstLink(in text: String) -> URL? {
        if let post = XPostURL.firstPostURL(in: text) { return post }
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        for match in detector.matches(in: text, range: range) {
            // Only links actually written with http(s):// — never "flour.Mix"-style accidents.
            guard let url = match.url, url.scheme == "http" || url.scheme == "https", url.host != nil,
                  let r = Range(match.range, in: text), text[r].lowercased().hasPrefix("http")
            else { continue }
            return url
        }
        return nil
    }

    /// Photo candidates for a link found in pasted/shared text. An X post
    /// link needs the opt-in mirror to expose its media; any other link is
    /// read for its og:image (a short, size-limited fetch of the page head).
    private func photoCandidates(forPastedTextLink link: URL?) async -> [URL] {
        guard let link else { return [] }
        if let post = XPostURL(url: link) {
            guard UserDefaults.standard.bool(forKey: Self.xThirdPartyFallbackKey) else { return [] }
            var resolved = post
            if post.isShortLink {
                guard let url = await resolveShortLink(post.originalURL), let again = XPostURL(url: url), !again.isShortLink else { return [] }
                resolved = again
            }
            guard let content = await fetchFromFxTwitter(resolved, handle: nil) else { return [] }
            return RecipeImageCandidates.twitterCandidates(from: content.imageURLs)
        }
        var request = URLRequest(url: link)
        request.timeoutInterval = 10
        request.setValue(Self.browserUserAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await Self.pageSession.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              data.count < 6_000_000,
              let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
        else { return [] }
        let extra = (try? jsonLDImporter.importHTML(html, sourceURL: link).first?.imageCandidates) ?? nil
        return RecipeImageCandidates.candidates(fromHTML: html, pageURL: link, extra: extra ?? [])
    }

    private static let browserUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    private static let pageSession = URLSession(configuration: .ephemeral)

    private func structureFromPlainText(_ text: String, sourceURL: URL?, sourceName: String?, imageCandidates: [URL] = [], isWebPageText: Bool = false) async -> RecipeDraft? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorMessage = String(localized: "There's no text to work with.")
            return nil
        }
        do {
            var draft = try await textImporter.importText(text, sourceURL: sourceURL, sourceName: sourceName)
            if isWebPageText {
                ImportQualityGate.apply(to: &draft)
            }
            await attachPhoto(to: &draft, candidates: imageCandidates, referer: sourceURL)
            return draft
        } catch {
            errorMessage = String(localized: "Couldn't turn that into a recipe: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - Saving

    /// Inserts and saves a reviewed draft, surfacing any failure via
    /// `errorMessage` instead of losing it silently. Shared by every import
    /// sheet's "Save" action.
    ///
    /// CK-09: a draft whose source link is already in the library (archived
    /// recipes included) isn't saved; `duplicatePrompt` is set instead and
    /// `false` returned. "Save a Copy" calls back with `allowDuplicate`.
    func saveDraft(_ draft: RecipeDraft, in modelContext: ModelContext, allowDuplicate: Bool = false) -> Bool {
        if !allowDuplicate, draft.sourceURL != nil {
            let existing = (try? modelContext.fetch(FetchDescriptor<Recipe>())) ?? []
            if let match = RecipeSourceKey.firstMatch(for: draft.sourceURL, in: existing, sourceURL: { $0.sourceURL }) {
                duplicatePrompt = DuplicateRecipePrompt(existing: match, draft: draft)
                return false
            }
        }
        let recipe = Recipe(draft: draft)
        modelContext.insert(recipe)
        do {
            try modelContext.save()
            // Backup restores go through Settings, not this path.
            ReviewPromptPolicy().recordSuccessfulImport()
            ReviewPromptSignal.postSuccessfulImport()
            return true
        } catch {
            errorMessage = String(localized: "Couldn't save that recipe: \(error.localizedDescription)")
            return false
        }
    }

    // MARK: - Helpers

    /// Fetches the best available photo into `draft.heroImageData` (4:3,
    /// compressed — see `RecipeImageProcessor`). Best effort by design: a
    /// recipe with no photo, or whose photo fails to load, still imports fine,
    /// so no failure here is ever surfaced as an import error.
    private func attachPhoto(to draft: inout RecipeDraft, candidates: [URL], referer: URL?) async {
        guard draft.heroImageData == nil, !candidates.isEmpty else { return }
        if let photo = await RecipeImageFetcher.fetchBest(from: candidates, referer: referer) {
            draft.heroImageData = photo.data
            draft.heroImageURL = photo.source
        }
    }

    /// Crude HTML→text for the cold-fetch fallback: drop script/style
    /// blocks, strip remaining tags, unescape a few common entities, and
    /// collapse whitespace. Not a substitute for a real DOM — `WebImportView`
    /// uses the live page's own `innerText` instead, which is cleaner; this
    /// is what lets a page with no JSON-LD produce *something* when there's
    /// no browser involved.
    private func strippedVisibleText(fromHTML html: String) -> String {
        var text = html
        for pattern in [#"(?is)<script.*?</script>"#, #"(?is)<style.*?</style>"#] {
            text = text.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        text = text.replacingOccurrences(of: #"(?i)<br\s*/?>"#, with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?i)</p>"#, with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        for (entity, replacement) in [("&nbsp;", " "), ("&amp;", "&"), ("&quot;", "\""), ("&#39;", "'"), ("&lt;", "<"), ("&gt;", ">")] {
            text = text.replacingOccurrences(of: entity, with: replacement)
        }
        return text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }
}

/// CK-09: payload for the "Already in your library" prompt.
struct DuplicateRecipePrompt: Identifiable {
    let id = UUID()
    let existing: Recipe
    let draft: RecipeDraft
}
