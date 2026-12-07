import Foundation

/// CK-09: a comparable form of a recipe's source link, so importing a link
/// that's already in the library can be caught. Ignores what doesn't change
/// the page: http vs https, "www.", a trailing slash, the #fragment, case
/// of the host, and tracking parameters (utm_*, fbclid, gclid, ...).
public enum RecipeSourceKey {
    private static let trackingParameters: Set<String> = [
        "fbclid", "gclid", "dclid", "msclkid", "igshid", "mc_cid", "mc_eid", "ref", "ref_src", "si", "t",
    ]

    public static func key(for url: URL?) -> String? {
        guard let url,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let rawHost = components.host?.lowercased(), !rawHost.isEmpty,
              ["http", "https"].contains(components.scheme?.lowercased() ?? "") else { return nil }
        let host = rawHost.hasPrefix("www.") ? String(rawHost.dropFirst(4)) : rawHost
        var path = components.percentEncodedPath
        while path.hasSuffix("/") { path.removeLast() }
        let query = (components.queryItems ?? [])
            .filter { item in
                let name = item.name.lowercased()
                return !name.hasPrefix("utm_") && !trackingParameters.contains(name)
            }
            .sorted { ($0.name, $0.value ?? "") < ($1.name, $1.value ?? "") }
            .map { "\($0.name)=\($0.value ?? "")" }
            .joined(separator: "&")
        return host + path + (query.isEmpty ? "" : "?" + query)
    }

    /// The first recipe (by the order given) whose source matches `url`.
    public static func firstMatch<T>(for url: URL?, in candidates: [T], sourceURL: (T) -> URL?) -> T? {
        guard let target = key(for: url) else { return nil }
        return candidates.first { key(for: sourceURL($0)) == target }
    }
}
