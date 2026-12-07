import Foundation

/// A URL handed off from `CleaverShareExtension` (the "Share to Cleaver"
/// sheet from Safari, YouTube, or Instagram) to the main app. The extension
/// and the app are separate processes — there's no in-memory object to hand
/// a `URL` through directly, so this goes through the same App Group
/// UserDefaults suite `SharedActiveTimer`/`SharedTimerStorage` already use
/// to cross that boundary for the widget.
///
/// Carries either a link (`urlString`) or — when someone shares *selected
/// text* (e.g. the text of a recipe post on X) rather than a link — the raw
/// text itself (`text`), which the app imports through `TextImporter`.
public struct SharedImportRequest: Codable, Sendable, Equatable {
    /// Longest text payload stored; the App Group defaults aren't meant for
    /// large blobs, and no recipe post comes close.
    public static let maxTextLength = 20_000

    public var urlString: String?
    public var text: String?
    /// Name of an image file the extension saved in the App Group's
    /// `SharedImports` folder (a photo that came along with the shared
    /// link/text). The app uses it as the recipe photo and deletes it.
    public var imageFilename: String?

    public init(urlString: String) {
        self.urlString = urlString
        self.text = nil
    }

    public init(text: String) {
        self.urlString = nil
        self.text = String(text.prefix(Self.maxTextLength))
    }

    /// Decides what a shared string is: a lone link, text that *contains* an
    /// X post or Pinterest pin link (share-sheet text is often
    /// "<caption> <link>" — the link is the better thing to import), or raw
    /// recipe text. `nil` for blank input.
    public init?(sharedString raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if !trimmed.contains(where: \.isWhitespace), let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            self.init(urlString: trimmed)
        } else if let postURL = XPostURL.firstPostURL(in: trimmed) {
            self.init(urlString: postURL.absoluteString)
        } else if let pinURL = PinterestURL.firstURL(in: trimmed) {
            self.init(urlString: pinURL.absoluteString)
        } else {
            self.init(text: trimmed)
        }
    }
}

public enum SharedImportRequestStorage {
    /// Largest shared image kept (the extension has a small memory budget, so
    /// it copies the file's bytes without decoding them).
    public static let maxImageBytes = 15_000_000

    private static var imageDirectory: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppGroup.identifier)?
            .appendingPathComponent("SharedImports", isDirectory: true)
    }

    /// Saves image bytes shared alongside a link/text; returns the file name
    /// to put in `SharedImportRequest.imageFilename`, or `nil` if the bytes
    /// aren't a real image or are too big.
    public static func writeImage(_ data: Data) -> String? {
        guard data.count <= maxImageBytes, let format = RecipeImageCandidates.sniffFormat(data), let dir = imageDirectory else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // Drop leftovers from imports that never reached the app.
        if let old = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) {
            for file in old {
                let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                if Date().timeIntervalSince(modified) > 86_400 { try? FileManager.default.removeItem(at: file) }
            }
        }
        let name = "\(UUID().uuidString).\(format.rawValue)"
        do { try data.write(to: dir.appendingPathComponent(name), options: .atomic) } catch { return nil }
        return name
    }

    /// Reads and deletes a saved shared image.
    public static func takeImage(named name: String) -> Data? {
        guard !name.contains("/"), let url = imageDirectory?.appendingPathComponent(name) else { return nil }
        defer { try? FileManager.default.removeItem(at: url) }
        return try? Data(contentsOf: url)
    }

    private static let key = "sharedImportRequest"

    private static var defaults: UserDefaults? {
        UserDefaults(suiteName: AppGroup.identifier)
    }

    /// Called from `ShareViewController` right before it wakes the main app
    /// via `extensionContext.open(_:)` — the app reads this back out once
    /// `RootView` sees the resulting `cleaver://import` URL.
    public static func write(_ request: SharedImportRequest?) {
        guard let defaults else { return }
        guard let request else {
            defaults.removeObject(forKey: key)
            return
        }
        if let data = try? JSONEncoder().encode(request) {
            defaults.set(data, forKey: key)
        }
    }

    /// Consumes (clears, not just reads) the pending request, so relaunching
    /// the app later doesn't re-trigger an import that already happened.
    public static func consume() -> SharedImportRequest? {
        guard let defaults, let data = defaults.data(forKey: key) else { return nil }
        defaults.removeObject(forKey: key)
        return try? JSONDecoder().decode(SharedImportRequest.self, from: data)
    }
}
