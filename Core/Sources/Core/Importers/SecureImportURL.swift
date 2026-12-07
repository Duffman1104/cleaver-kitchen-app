import Foundation

/// CK-10: iOS App Transport Security blocks plain http:// loads (the app
/// declares no exception), so a pasted or shared http link failed with a
/// technical error. Recipe sites almost all serve https, so the link is
/// upgraded before fetching.
public enum SecureImportURL {
    public static func isInsecure(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "http"
    }

    /// The https form of an http URL (host, path, query and fragment kept;
    /// an explicit :80 dropped). Any other URL is returned unchanged.
    public static func upgraded(_ url: URL) -> URL {
        guard isInsecure(url), var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        components.scheme = "https"
        if components.port == 80 { components.port = nil }
        return components.url ?? url
    }
}
