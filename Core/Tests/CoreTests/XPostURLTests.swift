import Foundation
import Testing
@testable import Core

@Suite("XPostURL")
struct XPostURLTests {
    @Test("Recognizes x.com / twitter.com status URLs on every host variant",
          arguments: [
            "https://x.com/chefmara/status/1847973920655151167",
            "https://www.x.com/chefmara/status/1847973920655151167",
            "https://mobile.x.com/chefmara/status/1847973920655151167",
            "https://twitter.com/chefmara/status/1847973920655151167",
            "https://www.twitter.com/chefmara/status/1847973920655151167",
            "https://mobile.twitter.com/chefmara/status/1847973920655151167",
            "http://TWITTER.com/chefmara/status/1847973920655151167?s=20&t=abc",
            "https://x.com/chefmara/status/1847973920655151167/photo/1",
            "https://x.com/chefmara/status/1847973920655151167/video/1",
            "https://x.com/chefmara/statuses/1847973920655151167",
          ])
    func statusVariants(_ string: String) throws {
        let url = try #require(XPostURL(string: string))
        #expect(url.kind == .status)
        #expect(url.handle == "chefmara")
        #expect(url.statusID == "1847973920655151167")
        #expect(url.canonicalURL?.absoluteString == "https://x.com/chefmara/status/1847973920655151167")
    }

    @Test("Handles the handle-less /i/web/status and /i/status forms")
    func handleLess() throws {
        let web = try #require(XPostURL(string: "https://twitter.com/i/web/status/123456"))
        #expect(web.handle == nil)
        #expect(web.statusID == "123456")
        #expect(web.canonicalURL?.absoluteString == "https://x.com/i/status/123456")
        #expect(XPostURL(string: "https://x.com/i/status/123456")?.statusID == "123456")
    }

    @Test("t.co links are flagged as short links, not parsed")
    func shortLinks() throws {
        let url = try #require(XPostURL(string: "https://t.co/Gl68wSce00"))
        #expect(url.isShortLink)
        #expect(url.statusID == nil)
        #expect(url.canonicalURL == nil)
        #expect(XPostURL(string: "https://t.co/") == nil)
    }

    @Test("X Articles are recognized but have no oEmbed URL")
    func articles() throws {
        let url = try #require(XPostURL(string: "https://x.com/chefmara/article/2000123"))
        #expect(url.kind == .article)
        #expect(url.oEmbedRequestURL == nil)
    }

    @Test("Rejects profiles, other hosts, look-alike hosts, and non-numeric IDs",
          arguments: [
            "https://x.com/chefmara",
            "https://x.com/home",
            "https://x.com/chefmara/status/abc",
            "https://x.com/chefmara/likes/123",
            "https://example.com/chefmara/status/123",
            "https://notx.com/chefmara/status/123",
            "https://x.com.evil.example/chefmara/status/123",
            "ftp://x.com/chefmara/status/123",
            "https://www.instagram.com/p/abc/",
          ])
    func rejects(_ string: String) {
        #expect(XPostURL(string: string) == nil)
    }

    @Test("oEmbed request goes to publish.twitter.com with the canonical URL and omit_script=1")
    func oEmbedURL() throws {
        let url = try #require(XPostURL(string: "https://mobile.twitter.com/chefmara/status/42?s=20"))
        let request = try #require(url.oEmbedRequestURL)
        let components = try #require(URLComponents(url: request, resolvingAgainstBaseURL: false))
        #expect(components.host == "publish.twitter.com")
        #expect(components.path == "/oembed")
        #expect(components.queryItems?.first { $0.name == "url" }?.value == "https://x.com/chefmara/status/42")
        #expect(components.queryItems?.first { $0.name == "omit_script" }?.value == "1")
    }

    @Test("Host helpers")
    func hosts() {
        #expect(XPostURL.isXHost("x.com"))
        #expect(XPostURL.isXHost("Mobile.Twitter.com"))
        #expect(!XPostURL.isXHost("t.co"))
        #expect(XPostURL.isShortLinkHost("t.co"))
        #expect(SocialCaptionExtractor.isXHost("twitter.com"))
    }

    @Test("Finds an X post link inside shared text")
    func linkInText() {
        let text = "Garlic butter shrimp 🍤 https://x.com/chefmara/status/42?s=20 via @chefmara"
        #expect(XPostURL.firstPostURL(in: text)?.absoluteString == "https://x.com/chefmara/status/42?s=20")
        #expect(XPostURL.firstPostURL(in: "see https://example.com/recipe") == nil)
        #expect(XPostURL.firstPostURL(in: "no links at all") == nil)
    }

    @Test("SharedImportRequest routes a shared string: lone link, text with an X link, or raw text")
    func sharedRouting() {
        #expect(SharedImportRequest(sharedString: "https://x.com/chefmara/status/42")?.urlString == "https://x.com/chefmara/status/42")
        #expect(SharedImportRequest(sharedString: "  https://example.com/pasta  ")?.urlString == "https://example.com/pasta")
        let withLink = SharedImportRequest(sharedString: "Yum https://twitter.com/chefmara/status/42")
        #expect(withLink?.urlString == "https://twitter.com/chefmara/status/42")
        #expect(withLink?.text == nil)
        let raw = SharedImportRequest(sharedString: "Pancakes\n1 cup flour\n1 egg\nWhisk and fry.")
        #expect(raw?.urlString == nil)
        #expect(raw?.text?.hasPrefix("Pancakes") == true)
        #expect(SharedImportRequest(sharedString: "   \n ") == nil)
    }

    @Test("SharedImportRequest round-trips, caps text, and still decodes the old URL-only shape")
    func sharedCoding() throws {
        let request = SharedImportRequest(text: String(repeating: "a", count: SharedImportRequest.maxTextLength + 50))
        #expect(request.text?.count == SharedImportRequest.maxTextLength)
        let decoded = try JSONDecoder().decode(SharedImportRequest.self, from: JSONEncoder().encode(request))
        #expect(decoded == request)

        let legacy = try JSONDecoder().decode(SharedImportRequest.self, from: Data(#"{"urlString":"https://example.com"}"#.utf8))
        #expect(legacy.urlString == "https://example.com")
        #expect(legacy.text == nil)
    }
}
