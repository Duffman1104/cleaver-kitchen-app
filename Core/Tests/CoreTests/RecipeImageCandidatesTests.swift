import Foundation
import Testing
@testable import Core

@Suite("RecipeImageCandidates")
struct RecipeImageCandidatesTests {
    private func url(_ s: String) -> URL { URL(string: s)! }
    private func bytes(_ prefix: [UInt8], count: Int = 4_000) -> Data {
        Data(prefix + [UInt8](repeating: 0x20, count: max(0, count - prefix.count)))
    }

    // MARK: - Validation

    @Test("Accepts real photo URLs; upgrades http; resolves relative and protocol-relative URLs")
    func normalizedAccepts() {
        #expect(RecipeImageCandidates.normalized("https://example.com/a/pasta.jpg") == url("https://example.com/a/pasta.jpg"))
        #expect(RecipeImageCandidates.normalized("http://example.com/pasta.jpg") == url("https://example.com/pasta.jpg"))
        #expect(RecipeImageCandidates.normalized("//cdn.example.com/p.webp") == url("https://cdn.example.com/p.webp"))
        #expect(RecipeImageCandidates.normalized("/img/p.jpg", relativeTo: url("https://example.com/recipes/pasta")) == url("https://example.com/img/p.jpg"))
        #expect(RecipeImageCandidates.normalized("  https://example.com/p.jpg?w=1200&h=800 ")?.absoluteString == "https://example.com/p.jpg?w=1200&h=800")
    }

    @Test("Rejects non-URLs, data URIs, other schemes, private hosts, vectors, icons and logos")
    func normalizedRejects() {
        for bad in ["", "   ", "data:image/png;base64,AAAA", "javascript:alert(1)", "file:///etc/passwd", "ftp://example.com/a.jpg",
                    "/relative/only.jpg", "https://localhost/a.jpg", "https://192.168.1.4/a.jpg", "https://10.0.0.2/a.jpg",
                    "https://127.0.0.1/a.jpg", "https://printer.local/a.jpg", "https://intranet/a.jpg",
                    "https://example.com/logo.png", "https://example.com/assets/favicon.ico", "https://example.com/hero.svg",
                    "https://example.com/img/sprite.png", "https://example.com/avatar/me.jpg", "https://static.cdninstagram.com/rsrc.php/v3/x.png",
                    "https://example.com/clip.mp4", "https://example.com/pixel/1x1.gif"] {
            #expect(RecipeImageCandidates.normalized(bad) == nil, "\(bad)")
        }
        // Words that merely contain "logo" are fine.
        #expect(RecipeImageCandidates.normalized("https://example.com/catalogue/pasta.jpg") != nil)
    }

    @Test("Only tweet photos and video posters on pbs.twimg.com are photos — not avatars, banners or emoji")
    func twimgFiltering() {
        #expect(RecipeImageCandidates.isLikelyPhoto(url("https://pbs.twimg.com/media/GaBc.jpg")))
        #expect(RecipeImageCandidates.isLikelyPhoto(url("https://pbs.twimg.com/ext_tw_video_thumb/1/pu/img/x.jpg")))
        #expect(!RecipeImageCandidates.isLikelyPhoto(url("https://pbs.twimg.com/profile_images/1/me_normal.jpg")))
        #expect(!RecipeImageCandidates.isLikelyPhoto(url("https://pbs.twimg.com/profile_banners/1/2")))
        #expect(!RecipeImageCandidates.isLikelyPhoto(url("https://abs.twimg.com/emoji/v2/72x72/1f36f.png")))
    }

    // MARK: - X media

    @Test("Bare media URL → name=large first, then orig, then the URL as given")
    func twitterBare() {
        let out = RecipeImageCandidates.twitterMediaCandidates(for: url("https://pbs.twimg.com/media/GaBcDeF.jpg"))
        #expect(out.map(\.absoluteString) == [
            "https://pbs.twimg.com/media/GaBcDeF?format=jpg&name=large",
            "https://pbs.twimg.com/media/GaBcDeF?format=jpg&name=orig",
            "https://pbs.twimg.com/media/GaBcDeF?format=jpg",
            "https://pbs.twimg.com/media/GaBcDeF.jpg",
        ])
    }

    @Test("A small / 900x900 / thumb variant is upgraded; format is kept")
    func twitterUpgrade() {
        for name in ["small", "900x900", "medium", "thumb", "360x360"] {
            let out = RecipeImageCandidates.twitterMediaCandidates(for: url("https://pbs.twimg.com/media/Zz9?format=png&name=\(name)"))
            #expect(out.first?.absoluteString == "https://pbs.twimg.com/media/Zz9?format=png&name=large", "\(name)")
            #expect(out.dropFirst().first?.absoluteString == "https://pbs.twimg.com/media/Zz9?format=png&name=orig", "\(name)")
        }
    }

    @Test("fxtwitter's real shape — extension in the path plus ?name=orig — is normalised to large first")
    func twitterFxShape() {
        let out = RecipeImageCandidates.twitterMediaCandidates(for: url("https://pbs.twimg.com/media/GGulqyCXwAAFnSD.jpg?name=orig"))
        #expect(out.first?.absoluteString == "https://pbs.twimg.com/media/GGulqyCXwAAFnSD?format=jpg&name=large")
        #expect(out.contains { $0.absoluteString == "https://pbs.twimg.com/media/GGulqyCXwAAFnSD?format=jpg&name=orig" })
        #expect(out.allSatisfy { $0.host == "pbs.twimg.com" })
    }

    @Test("Video posters are used as given; anything else returns nothing")
    func twitterPoster() {
        let poster = url("https://pbs.twimg.com/ext_tw_video_thumb/184/pu/img/yGf.jpg")
        #expect(RecipeImageCandidates.twitterMediaCandidates(for: poster) == [poster])
        #expect(RecipeImageCandidates.twitterMediaCandidates(for: url("https://example.com/media/a.jpg")).isEmpty)
        #expect(RecipeImageCandidates.twitterMediaCandidates(for: url("https://pbs.twimg.com/profile_images/1/a.jpg")).isEmpty)
    }

    @Test("Several photos: the first photo's variants come first, list is capped")
    func twitterMany() {
        let urls = (1...5).map { url("https://pbs.twimg.com/media/P\($0).jpg") }
        let out = RecipeImageCandidates.twitterCandidates(from: urls)
        #expect(out.count == RecipeImageCandidates.maxCandidates)
        #expect(out.first?.absoluteString.contains("P1") == true)
        #expect(out.prefix(4).allSatisfy { $0.absoluteString.contains("P1") })
    }

    // MARK: - YouTube

    @Test("YouTube video IDs from watch, youtu.be, shorts and embed links")
    func youtubeIDs() {
        let id = "dQw4w9WgXcQ"
        for link in ["https://www.youtube.com/watch?v=\(id)&t=3s", "https://youtu.be/\(id)?si=x", "https://www.youtube.com/shorts/\(id)",
                     "https://m.youtube.com/embed/\(id)"] {
            #expect(RecipeImageCandidates.youtubeVideoID(from: url(link)) == id, "\(link)")
        }
        #expect(RecipeImageCandidates.youtubeVideoID(from: url("https://www.youtube.com/@chef")) == nil)
        #expect(RecipeImageCandidates.youtubeVideoID(from: url("https://example.com/watch?v=\(id)")) == nil)
        #expect(RecipeImageCandidates.youtubeThumbnails(for: url("https://youtu.be/\(id)")).map(\.absoluteString) == [
            "https://i.ytimg.com/vi/\(id)/maxresdefault.jpg", "https://i.ytimg.com/vi/\(id)/sddefault.jpg", "https://i.ytimg.com/vi/\(id)/hqdefault.jpg",
        ])
    }

    // MARK: - HTML

    @Test("og:image in either attribute order, entity-decoded, relative URLs resolved, twitter:image and image_src found")
    func htmlMeta() {
        let html = """
        <html><head>
        <meta content="https://cdn.example.com/p.jpg?a=1&amp;b=2" property="og:image">
        <meta property='og:image:secure_url' content='https://cdn.example.com/secure.jpg'/>
        <meta name="twitter:image" content="/img/tw.jpg">
        <link rel="image_src" href="//cdn.example.com/linked.png">
        <meta property="og:title" content="Not an image">
        <meta property="og:image" content="https://example.com/logo.png">
        </head></html>
        """
        let out = RecipeImageCandidates.candidates(fromHTML: html, pageURL: url("https://example.com/recipes/x")).map(\.absoluteString)
        #expect(out.contains("https://cdn.example.com/p.jpg?a=1&b=2"))
        #expect(out.contains("https://cdn.example.com/secure.jpg"))
        #expect(out.contains("https://example.com/img/tw.jpg"))
        #expect(out.contains("https://cdn.example.com/linked.png"))
        #expect(!out.contains { $0.contains("logo") }, "logos are not photos")
        #expect(out.count == 4)
    }

    @Test("Duplicates collapse and larger advertised sizes rank first, thumbnails last")
    func ranking() {
        let urls = [url("https://x.com/a-150x150.jpg"), url("https://x.com/b.jpg"), url("https://x.com/c-1200x800.jpg"),
                    url("http://x.com/b.jpg"), url("https://x.com/d.jpg?w=1600"), url("https://x.com/b.jpg#frag")]
        let out = RecipeImageCandidates.rank(urls).map(\.absoluteString)
        #expect(out == ["https://x.com/d.jpg?w=1600", "https://x.com/c-1200x800.jpg", "https://x.com/b.jpg", "https://x.com/a-150x150.jpg"])
    }

    @Test("Size hints from file names and query strings")
    func sizeHints() {
        #expect(RecipeImageCandidates.sizeHint(in: url("https://x.com/pasta-1200x800.jpg")) == 960_000)
        #expect(RecipeImageCandidates.sizeHint(in: url("https://x.com/pasta.jpg?width=800&height=600")) == 480_000)
        #expect(RecipeImageCandidates.sizeHint(in: url("https://x.com/pasta.jpg")) == nil)
    }

    // MARK: - JSON-LD

    @Test("schema.org image: strings, ImageObjects with sizes, arrays — largest first, invalid dropped")
    func jsonLD() {
        let value: [Any] = [
            "https://x.com/square.jpg",
            ["@type": "ImageObject", "url": "https://x.com/wide.jpg", "width": 1600, "height": 900] as [String: Any],
            ["@type": "ImageObject", "url": "https://x.com/big.jpg", "width": "2400", "height": "1600"] as [String: Any],
            "data:image/png;base64,AAAA",
            "https://x.com/logo.png",
        ]
        let out = RecipeImageCandidates.jsonLDImages(from: value).map(\.absoluteString)
        #expect(out == ["https://x.com/big.jpg", "https://x.com/wide.jpg", "https://x.com/square.jpg"])
        #expect(RecipeImageCandidates.jsonLDImages(from: "https://x.com/one.jpg").count == 1)
        #expect(RecipeImageCandidates.jsonLDImages(from: nil).isEmpty)
    }

    @Test("A Recipe JSON-LD draft keeps the first image as hero and offers the rest as candidates")
    func draftCandidates() throws {
        let draft = try #require(try JSONLDImporter().importHTML(JSONLDFixtures.nytCookingStyle, sourceURL: url("https://cooking.nytimes.com/recipes/1")).first)
        #expect(draft.heroImageURL == url("https://example.com/chicken-1.jpg"))
        #expect(draft.imageCandidates?.count == 2)
    }

    // MARK: - Bytes

    @Test("Magic bytes identify JPEG, PNG, GIF, WebP, HEIC and AVIF — and not HTML or JSON")
    func sniff() {
        #expect(RecipeImageCandidates.sniffFormat(bytes([0xFF, 0xD8, 0xFF, 0xE0])) == .jpeg)
        #expect(RecipeImageCandidates.sniffFormat(bytes([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) == .png)
        #expect(RecipeImageCandidates.sniffFormat(bytes(Array("GIF89a".utf8))) == .gif)
        #expect(RecipeImageCandidates.sniffFormat(bytes(Array("RIFF".utf8) + [0, 0, 0, 0] + Array("WEBPVP8 ".utf8))) == .webp)
        #expect(RecipeImageCandidates.sniffFormat(bytes([0, 0, 0, 0x18] + Array("ftypheic".utf8))) == .heic)
        #expect(RecipeImageCandidates.sniffFormat(bytes([0, 0, 0, 0x18] + Array("ftypavif".utf8))) == .avif)
        #expect(RecipeImageCandidates.sniffFormat(bytes(Array("<!DOCTYPE html>".utf8))) == nil)
        #expect(RecipeImageCandidates.sniffFormat(bytes(Array("{\"error\":1}".utf8))) == nil)
        #expect(RecipeImageCandidates.sniffFormat(Data([0xFF, 0xD8])) == nil)
    }

    @Test("A response is accepted only for 2xx + an image content type (or generic binary) + image bytes + sane size")
    func responses() {
        let jpeg = bytes([0xFF, 0xD8, 0xFF, 0xE0])
        let accept = RecipeImageCandidates.isAcceptableImageResponse
        #expect(accept(200, "image/jpeg", jpeg, 25_000_000))
        #expect(accept(200, "image/jpeg; charset=binary", jpeg, 25_000_000))
        #expect(accept(200, "application/octet-stream", jpeg, 25_000_000))
        #expect(accept(200, nil, jpeg, 25_000_000))
        #expect(!accept(404, "image/jpeg", jpeg, 25_000_000))
        #expect(!accept(301, "image/jpeg", jpeg, 25_000_000))
        #expect(!accept(200, "text/html", jpeg, 25_000_000), "HTML content type")
        #expect(!accept(200, "image/svg+xml", jpeg, 25_000_000))
        #expect(!accept(200, "image/jpeg", bytes(Array("<html>".utf8)), 25_000_000), "an HTML body labelled as an image")
        #expect(!accept(200, "image/jpeg", Data([0xFF, 0xD8, 0xFF]), 25_000_000), "too small to be a photo")
        #expect(!accept(200, "image/jpeg", jpeg, 3_000), "over the size cap")
    }

    @Test("Decoded size: tiny images, pixels, and extreme banners are rejected")
    func sizes() {
        #expect(RecipeImageCandidates.isAcceptableSize(width: 1200, height: 800))
        #expect(RecipeImageCandidates.isAcceptableSize(width: 1080, height: 1920))
        #expect(!RecipeImageCandidates.isAcceptableSize(width: 1, height: 1))
        #expect(!RecipeImageCandidates.isAcceptableSize(width: 200, height: 150))
        #expect(!RecipeImageCandidates.isAcceptableSize(width: 3000, height: 400), "banner strip")
        #expect(!RecipeImageCandidates.isAcceptableSize(width: 0, height: 100))
    }

    // MARK: - Crop / size geometry

    @Test("Landscape photos are cropped from the sides to 4:3, centred by default")
    func cropLandscape() {
        let r = RecipeImageGeometry.cropRect(width: 3000, height: 1500) // 2:1
        #expect(r == .init(x: 500, y: 0, width: 2000, height: 1500))
        #expect(Double(r.width) / Double(r.height) == 4.0 / 3.0)
    }

    @Test("Portrait photos are cropped top/bottom; the focus point moves the window and is clamped")
    func cropPortrait() {
        let centred = RecipeImageGeometry.cropRect(width: 1080, height: 1920)
        #expect(centred.width == 1080 && centred.height == 810)
        #expect(centred.y == 555)
        let top = RecipeImageGeometry.cropRect(width: 1080, height: 1920, focusY: 0.0)
        #expect(top.y == 0)
        let bottom = RecipeImageGeometry.cropRect(width: 1080, height: 1920, focusY: 1.0)
        #expect(bottom.y + bottom.height == 1920)
        let wild = RecipeImageGeometry.cropRect(width: 1080, height: 1920, focusX: 9, focusY: -4)
        #expect(wild.y == 0 && wild.x == 0)
    }

    @Test("An image that's already 4:3 is untouched; the crop never exceeds the image")
    func cropExact() {
        #expect(RecipeImageGeometry.cropRect(width: 1600, height: 1200) == .init(x: 0, y: 0, width: 1600, height: 1200))
        for (w, h) in [(500, 333), (333, 500), (4000, 100), (7, 9), (1, 1)] {
            let r = RecipeImageGeometry.cropRect(width: w, height: h, focusX: 0.9, focusY: 0.1)
            #expect(r.x >= 0 && r.y >= 0 && r.x + r.width <= w && r.y + r.height <= h, "\(w)x\(h)")
        }
    }

    @Test("Output is scaled down to 1600 wide, never up")
    func outputSize() {
        #expect(RecipeImageGeometry.outputSize(cropWidth: 4000, cropHeight: 3000) == (1600, 1200))
        #expect(RecipeImageGeometry.outputSize(cropWidth: 800, cropHeight: 600) == (800, 600))
    }
}

@Suite("X media extraction")
struct XMediaExtractionTests {
    @Test("oEmbed flags posts with attached media (pic.twitter.com) but carries no photo URL")
    func oEmbedMedia() throws {
        let withMedia = try #require(XPostExtractor.parseOEmbed(Data(XPostFixtures.oEmbedLongTruncated.utf8)))
        #expect(withMedia.hasMedia)
        #expect(withMedia.imageURLs.isEmpty)
        let plain = try #require(XPostExtractor.parseOEmbed(Data(XPostFixtures.oEmbedShort.utf8)))
        #expect(!plain.hasMedia)
    }

    @Test("fxtwitter: photos, else a video's poster frame")
    func fxMedia() throws {
        let photo = #"{"tweet":{"text":"Pasta","author":{"screen_name":"a","name":"A"},"media":{"photos":[{"type":"photo","url":"https://pbs.twimg.com/media/AAA.jpg","width":1200,"height":900},{"type":"photo","url":"https://pbs.twimg.com/media/BBB.jpg"}],"all":[]}}}"#
        let content = try #require(XPostExtractor.parseFxTwitter(Data(photo.utf8)))
        #expect(content.imageURLs.map(\.absoluteString) == ["https://pbs.twimg.com/media/AAA.jpg", "https://pbs.twimg.com/media/BBB.jpg"])
        #expect(content.hasMedia)

        let video = #"{"tweet":{"text":"Pasta","media":{"all":[{"type":"video","url":"https://video.twimg.com/x.mp4","thumbnail_url":"https://pbs.twimg.com/ext_tw_video_thumb/1/pu/img/p.jpg"}]}}}"#
        let poster = try #require(XPostExtractor.parseFxTwitter(Data(video.utf8)))
        #expect(poster.imageURLs.map(\.absoluteString) == ["https://pbs.twimg.com/ext_tw_video_thumb/1/pu/img/p.jpg"])

        let none = try #require(XPostExtractor.parseFxTwitter(Data(XPostFixtures.fxTwitterRecipe.utf8)))
        #expect(none.imageURLs.isEmpty)
    }

    @Test("Browser thread: photos from every post by the author in order, avatars/emoji/other hosts dropped, duplicates removed")
    func browserThreadMedia() throws {
        let json = #"""
        {"posts":[
         {"id":"1","handle":"a","name":"A","text":"Pasta","quoted":"","media":["https://pbs.twimg.com/media/AAA?format=jpg&name=small","https://pbs.twimg.com/profile_images/9/me.jpg","https://abs.twimg.com/emoji/v2/72x72/1f36f.png"],"quotedMedia":["https://pbs.twimg.com/media/QQQ?format=jpg"]},
         {"id":"2","handle":"a","name":"A","text":"2/ Boil","quoted":"","media":["https://pbs.twimg.com/media/BBB?format=png&name=small","https://pbs.twimg.com/media/AAA?format=jpg&name=small"]},
         {"id":"3","handle":"b","name":"B","text":"nice!","quoted":"","media":["https://pbs.twimg.com/media/ZZZ?format=jpg"]}
        ],"article":null}
        """#
        let content = try #require(XPostExtractor.parseBrowserPayload(json, focalStatusID: "1"))
        #expect(content.imageURLs.map(\.absoluteString) == ["https://pbs.twimg.com/media/AAA?format=jpg&name=small", "https://pbs.twimg.com/media/BBB?format=png&name=small"])
    }

    @Test("A quoted post's photo is used only when the thread has none; articles use their own images")
    func quotedAndArticleMedia() throws {
        let quoted = #"{"posts":[{"id":"1","handle":"a","name":"A","text":"making this tonight","quoted":"Easy Chili\n1 lb beef","media":[],"quotedMedia":["https://pbs.twimg.com/media/QQQ?format=jpg"]}]}"#
        #expect(try #require(XPostExtractor.parseBrowserPayload(quoted, focalStatusID: "1")).imageURLs.count == 1)
        let article = #"{"posts":[{"id":"1","handle":"a","name":"A","text":"link","quoted":"","media":["https://pbs.twimg.com/media/PPP?format=jpg"]}],"article":{"title":"Sourdough","text":"Ingredients\n500 g flour","media":["https://pbs.twimg.com/media/ART?format=jpg"]}}"#
        #expect(try #require(XPostExtractor.parseBrowserPayload(article, focalStatusID: "1")).imageURLs.map(\.absoluteString) == ["https://pbs.twimg.com/media/ART?format=jpg"])
        // Existing payloads without media fields still parse.
        #expect(try #require(XPostExtractor.parseBrowserPayload(XPostFixtures.browserThread, focalStatusID: "1001")).imageURLs.isEmpty)
    }

    @Test("The page script reports tweet media separately for quoted cards, and never avatars")
    func scriptMentionsMedia() {
        let script = XPostExtractor.browserExtractionScript
        #expect(script.contains("pbs\\.twimg\\.com"))
        #expect(script.contains("quotedMedia"))
        #expect(script.contains("poster"))
    }

    @Test("SharedImportRequest: image file name round-trips and old payloads still decode")
    func sharedRequestImage() throws {
        var request = SharedImportRequest(urlString: "https://x.com/a/status/1")
        request.imageFilename = "abc.jpeg"
        let decoded = try JSONDecoder().decode(SharedImportRequest.self, from: JSONEncoder().encode(request))
        #expect(decoded.imageFilename == "abc.jpeg")
        let old = try JSONDecoder().decode(SharedImportRequest.self, from: Data(#"{"urlString":"https://example.com"}"#.utf8))
        #expect(old.imageFilename == nil)
    }
}
