import Foundation
import Testing
@testable import Core

@Suite("RecipeSourceKey (CK-09)")
struct RecipeSourceKeyTests {
    private func key(_ s: String) -> String? { RecipeSourceKey.key(for: URL(string: s)) }

    @Test("the same page matches across scheme, www, slash, fragment and tracking")
    func samePage() {
        let base = key("https://www.example.com/recipes/chili/")
        #expect(base == "example.com/recipes/chili")
        #expect(key("http://example.com/recipes/chili") == base)
        #expect(key("https://EXAMPLE.com/recipes/chili#recipe") == base)
        #expect(key("https://example.com/recipes/chili?utm_source=pinterest&fbclid=abc") == base)
    }

    @Test("different pages or meaningful queries don't match")
    func differentPages() {
        #expect(key("https://example.com/recipes/chili") != key("https://example.com/recipes/stew"))
        #expect(key("https://example.com/r?id=1") != key("https://example.com/r?id=2"))
        #expect(key("https://example.com/r?b=2&a=1") == key("https://example.com/r?a=1&b=2"))
    }

    @Test("no link, or a non-web link, has no key")
    func noKey() {
        #expect(RecipeSourceKey.key(for: nil) == nil)
        #expect(key("mailto:a@b.com") == nil)
    }

    @Test("firstMatch finds the existing recipe")
    func firstMatch() {
        let library: [(String, URL?)] = [("Stew", URL(string: "https://example.com/stew")), ("Chili", URL(string: "https://www.example.com/chili/"))]
        let match = RecipeSourceKey.firstMatch(for: URL(string: "http://example.com/chili"), in: library, sourceURL: { $0.1 })
        #expect(match?.0 == "Chili")
        #expect(RecipeSourceKey.firstMatch(for: nil, in: library, sourceURL: { $0.1 }) == nil)
    }
}
