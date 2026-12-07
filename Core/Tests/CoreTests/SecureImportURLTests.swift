import Foundation
import Testing
@testable import Core

/// CK-10 (verify first). Code check at 58d05d9: `importRecipe(fromURLString:)`
/// accepts any scheme starting with "http" and fetches it as-is with
/// `URLSession`, and project.yml declares no NSAppTransportSecurity
/// exception, so iOS's App Transport Security refuses a plain http:// load
/// (NSURLErrorAppTransportSecurityRequiresSecureConnection, -1022) and the
/// user sees "Couldn't load that page: …" with no in-app browser fallback.
/// These tests were written and run before the fix (they failed: nothing
/// upgraded http links).
@Suite("SecureImportURL (CK-10)")
struct SecureImportURLTests {
    @Test("http is rewritten to https, keeping host, path and query")
    func upgradesHTTP() {
        let url = URL(string: "http://www.example.com/recipes/chili?serves=4#notes")!
        #expect(SecureImportURL.upgraded(url).absoluteString == "https://www.example.com/recipes/chili?serves=4#notes")
    }

    @Test("scheme case doesn't matter")
    func upgradesUppercase() {
        #expect(SecureImportURL.upgraded(URL(string: "HTTP://example.com/a")!).scheme == "https")
    }

    @Test("https links are left alone")
    func keepsHTTPS() {
        let url = URL(string: "https://example.com/a")!
        #expect(SecureImportURL.upgraded(url) == url)
    }

    @Test("an explicit :80 port is dropped (it would be wrong for https)")
    func dropsPort80() {
        #expect(SecureImportURL.upgraded(URL(string: "http://example.com:80/a")!).absoluteString == "https://example.com/a")
    }

    @Test("isInsecure tells the app when it rewrote the link")
    func reportsInsecure() {
        #expect(SecureImportURL.isInsecure(URL(string: "http://example.com")!))
        #expect(!SecureImportURL.isInsecure(URL(string: "https://example.com")!))
    }
}
