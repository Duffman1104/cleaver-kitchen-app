import Foundation
import Testing
@testable import Core

@Suite("Pinterest URL + pin extract")
struct PinterestImportTests {
    @Test("recognizes pins, boards and pin.it", arguments: [
        ("https://www.pinterest.com/pin/424605071126047814/", PinterestURL.Kind.pin),
        ("https://pinterest.com/pin/ABC-def_012345/", PinterestURL.Kind.pin),
        ("https://www.pinterest.com/foodie/weeknight-dinners/", PinterestURL.Kind.board),
        ("https://pin.it/3AbCdEf", PinterestURL.Kind.shortLink),
        ("https://www.pinterest.co.uk/user/board/section/", PinterestURL.Kind.board),
    ])
    func kinds(url: String, kind: PinterestURL.Kind) throws {
        let parsed = try #require(PinterestURL(url: URL(string: url)!))
        #expect(parsed.kind == kind)
    }

    @Test("rejects non-Pinterest and bare chrome paths")
    func rejects() {
        #expect(PinterestURL(url: URL(string: "https://example.com/pin/1")!) == nil)
        #expect(PinterestURL(url: URL(string: "https://www.pinterest.com/ideas/")!) == nil)
        #expect(PinterestURL(url: URL(string: "https://www.pinterest.com/")!) == nil)
    }

    @Test("firstURL finds a pin inside share text")
    func firstURL() {
        let text = "Dinner idea https://pin.it/3AbCdEf tonight!"
        #expect(PinterestURL.firstURL(in: text)?.absoluteString == "https://pin.it/3AbCdEf")
        #expect(SharedImportRequest(sharedString: text)?.urlString == "https://pin.it/3AbCdEf")
    }

    @Test("extractor prefers the outbound recipe URL and cleans the title")
    func extractDestination() {
        let html = """
        <html><head>
        <meta property="og:title" content="Burnt Basque Cheesecake | Pinterest" />
        <meta property="og:description" content="Creamy center, burnt top." />
        <meta property="og:image" content="https://i.pinimg.com/originals/ab/cd/ef.jpg" />
        </head><body>
        <script>{"grid_title":"Burnt Basque Cheesecake","link":"https://www.example.com/recipes/basque-cheesecake","closeup_unified_description":"Creamy center."}</script>
        <a data-test-id="pin-closeup-link" href="https://www.example.com/recipes/basque-cheesecake">Visit</a>
        </body></html>
        """
        let content = PinterestPinExtractor.extract(
            fromHTML: html, pageURL: URL(string: "https://www.pinterest.com/pin/123/")!
        )
        #expect(content.destinationURL?.host == "www.example.com")
        #expect(content.title == "Burnt Basque Cheesecake")
        #expect(content.description == "Creamy center, burnt top.")
        #expect(content.imageURLs.contains(where: { $0.absoluteString.contains("pinimg.com") }))
        let text = PinterestPinExtractor.recipeText(from: content)
        #expect(text.contains("Burnt Basque Cheesecake"))
        #expect(text.contains("Creamy center"))
    }

    @Test("pin with no destination still yields title/description text")
    func imageOnlyPin() {
        let html = """
        <meta property="og:title" content="My Sourdough on Pinterest" />
        <meta property="og:description" content="Flour, water, salt. Bake hot." />
        """
        let content = PinterestPinExtractor.extract(
            fromHTML: html, pageURL: URL(string: "https://www.pinterest.com/pin/9/")!
        )
        #expect(content.destinationURL == nil)
        #expect(content.title == "My Sourdough")
        #expect(PinterestPinExtractor.recipeText(from: content).contains("Flour, water, salt"))
    }

    @Test("ignores pinimg and pinterest hosts as destinations")
    func ignoresInternal() {
        let html = #""link":"https://i.pinimg.com/originals/x.jpg""#
        let content = PinterestPinExtractor.extract(
            fromHTML: html, pageURL: URL(string: "https://www.pinterest.com/pin/1/")!
        )
        #expect(content.destinationURL == nil)
    }
}
