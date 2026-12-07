import Foundation
import Testing
@testable import Core

@Suite("SocialCaptionExtractor")
struct SocialCaptionExtractorTests {
    @Test("Recognizes YouTube hosts")
    func youtubeHosts() {
        #expect(SocialCaptionExtractor.isYouTubeHost("www.youtube.com"))
        #expect(SocialCaptionExtractor.isYouTubeHost("youtu.be"))
        #expect(SocialCaptionExtractor.isYouTubeHost("m.youtube.com"))
        #expect(!SocialCaptionExtractor.isYouTubeHost("example.com"))
    }

    @Test("Recognizes Instagram hosts")
    func instagramHosts() {
        #expect(SocialCaptionExtractor.isInstagramHost("www.instagram.com"))
        #expect(SocialCaptionExtractor.isInstagramHost("instagram.com"))
        #expect(!SocialCaptionExtractor.isInstagramHost("threads.net"))
    }

    @Test("Pulls title and description out of an embedded ytInitialPlayerResponse blob")
    func youtubeDescription() throws {
        let result = SocialCaptionExtractor.extractYouTube(fromHTML: SocialCaptionFixtures.youtubeWatchPage)
        let unwrapped = try #require(result)
        #expect(unwrapped.sourceName == "YouTube")
        #expect(unwrapped.text.hasPrefix("Weeknight Fried Rice\n\n"))
        #expect(unwrapped.text.contains("INGREDIENTS:"))
        #expect(unwrapped.text.contains("Scramble eggs & set aside.")) // & decoded
        #expect(unwrapped.text.contains("2 cups cooked rice"))
    }

    @Test("Returns nil when the page has no shortDescription blob")
    func youtubeNoMatch() {
        #expect(SocialCaptionExtractor.extractYouTube(fromHTML: "<html><body>Not a video page</body></html>") == nil)
    }

    @Test("Strips Instagram's like/comment wrapper and pulls the handle")
    func instagramCaption() throws {
        let result = SocialCaptionExtractor.extractInstagram(fromHTML: SocialCaptionFixtures.instagramPostPage)
        let unwrapped = try #require(result)
        #expect(unwrapped.sourceName == "Instagram @chefjamie")
        #expect(unwrapped.text.hasPrefix("Crispy Smashed Potatoes"))
        #expect(unwrapped.text.contains("Salt & pepper")) // &amp; decoded
        #expect(!unwrapped.text.contains("Likes"))
        #expect(!unwrapped.text.hasSuffix("\""))
    }

    @Test("Falls back to the raw og:description when the wrapper format doesn't match")
    func instagramFallback() throws {
        let html = #"<html><head><meta property="og:description" content="Just a caption, no wrapper here" /></head></html>"#
        let result = SocialCaptionExtractor.extractInstagram(fromHTML: html)
        let unwrapped = try #require(result)
        #expect(unwrapped.sourceName == "Instagram")
        #expect(unwrapped.text == "Just a caption, no wrapper here")
    }

    @Test("Returns nil when there's no og:description at all")
    func instagramNoMatch() {
        #expect(SocialCaptionExtractor.extractInstagram(fromHTML: "<html><head></head></html>") == nil)
    }

    @Test("extract(fromHTML:host:) dispatches by host and returns nil for unrelated ones")
    func dispatch() {
        #expect(SocialCaptionExtractor.extract(fromHTML: SocialCaptionFixtures.youtubeWatchPage, host: "www.youtube.com") != nil)
        #expect(SocialCaptionExtractor.extract(fromHTML: SocialCaptionFixtures.instagramPostPage, host: "www.instagram.com") != nil)
        #expect(SocialCaptionExtractor.extract(fromHTML: SocialCaptionFixtures.youtubeWatchPage, host: "cooking.nytimes.com") == nil)
    }
}
