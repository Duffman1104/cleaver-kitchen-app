import Core
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Spec §5.1 "Share-sheet import": receives a URL, a post link, or selected
/// recipe text from Safari/Instagram/TikTok/X and hands it back to the main
/// app to finish the import.
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        Task { @MainActor [weak self] in
            var request = await self?.extractSharedRequest()
            // A picture shared along with the link/text (e.g. the dish photo
            // from a post) travels to the app too, via the App Group folder.
            if request != nil, let name = await self?.saveSharedImage() { request?.imageFilename = name }
            self?.presentShareView(request: request)
        }
    }

    private func presentShareView(request: SharedImportRequest?) {
        let shareView = ShareView(
            sharedRequest: request,
            onSave: { @Sendable [weak self] in
                Task { @MainActor in
                    self?.extensionContext?.completeRequest(returningItems: nil)
                }
            },
            onCancel: { @Sendable [weak self] in
                Task { @MainActor in
                    self?.extensionContext?.cancelRequest(
                        withError: NSError(domain: "com.bradwikholm.cleaver.share", code: 0)
                    )
                }
            },
            extensionContext: extensionContext
        )
        let hosting = UIHostingController(rootView: shareView)
        addChild(hosting)
        hosting.view.frame = view.bounds
        hosting.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(hosting.view)
        hosting.didMove(toParent: self)
    }

    /// A link wins over text when the host app provides both (the X app
    /// shares a post as URL + text); otherwise shared text is classified by
    /// `SharedImportRequest(sharedString:)` — an X post link inside the text
    /// still imports as that post, anything else is raw recipe text.
    private func extractSharedRequest() async -> SharedImportRequest? {
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        let providers = items.flatMap { $0.attachments ?? [] }

        var texts: [String] = []
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                if let string = await loadString(from: provider, type: .url),
                   let url = URL(string: string), url.scheme?.hasPrefix("http") == true {
                    return SharedImportRequest(urlString: string)
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                if let string = await loadString(from: provider, type: .plainText) { texts.append(string) }
            }
        }
        // No link anywhere: the first shared text (or the item's own text).
        let text = texts.first ?? items.compactMap { $0.attributedContentText?.string }.first
        return text.flatMap { SharedImportRequest(sharedString: $0) }
    }

    /// Copies an attached image (if the host app shared one) into the App
    /// Group's `SharedImports` folder without decoding it — extensions have a
    /// small memory budget; the app does the cropping and compression.
    private func saveSharedImage() async -> String? {
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        for provider in items.flatMap({ $0.attachments ?? [] }) where provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            let data: Data? = await withCheckedContinuation { continuation in
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    continuation.resume(returning: data)
                }
            }
            if let data, let name = SharedImportRequestStorage.writeImage(data) { return name }
        }
        return nil
    }

    private func loadString(from provider: NSItemProvider, type: UTType) async -> String? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: type.identifier) { loaded, _ in
                if let url = loaded as? URL {
                    continuation.resume(returning: url.absoluteString)
                } else {
                    continuation.resume(returning: loaded as? String)
                }
            }
        }
    }
}
