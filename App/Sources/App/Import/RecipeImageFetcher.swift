import Core
import Foundation

/// Downloads a recipe's photo from a ranked list of candidate URLs
/// (`RecipeImageCandidates`), trying them in order and keeping the first one
/// that is a real, decodable, big-enough image. Everything is best effort:
/// any failure (bad URL, timeout, 403, HTML instead of an image, a corrupt
/// file, a tiny thumbnail) just moves on to the next candidate, and if none
/// work the result is `nil` — the import carries on without a photo.
enum RecipeImageFetcher {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 25
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    private static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    /// The processed (4:3, ≤1600 px, JPEG) bytes of the first usable candidate.
    static func fetchBest(from candidates: [URL], referer: URL? = nil) async -> (data: Data, source: URL)? {
        var tried = Set<URL>()
        for candidate in candidates.prefix(RecipeImageCandidates.maxCandidates * 2) {
            guard tried.insert(candidate).inserted, !Task.isCancelled else { continue }
            if let data = await fetch(candidate, referer: referer) { return (data, candidate) }
        }
        return nil
    }

    /// One candidate: download, check it's really an image, decode, crop, compress.
    static func fetch(_ url: URL, referer: URL?) async -> Data? {
        guard let safe = RecipeImageCandidates.normalized(url.absoluteString) ?? (url.scheme == "https" ? url : nil) else { return nil }
        var request = URLRequest(url: safe)
        request.setValue("image/jpeg,image/png,image/webp,image/heic,image/*;q=0.8,*/*;q=0.5", forHTTPHeaderField: "Accept")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let referer, let scheme = referer.scheme, let host = referer.host {
            request.setValue("\(scheme)://\(host)/", forHTTPHeaderField: "Referer")
        }
        guard let (file, response) = try? await session.download(for: request) else { return nil }
        defer { try? FileManager.default.removeItem(at: file) }
        guard let http = response as? HTTPURLResponse else { return nil }
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size > 0, size <= 25_000_000, let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return nil }
        guard RecipeImageCandidates.isAcceptableImageResponse(
            statusCode: http.statusCode, contentType: http.value(forHTTPHeaderField: "Content-Type"), data: data
        ) else { return nil }
        // Decoding is CPU-heavy: keep it off the main actor.
        return await Task.detached(priority: .userInitiated) { RecipeImageProcessor.process(data) }.value
    }
}
