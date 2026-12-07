import Core
import SwiftData
import SwiftUI
import UIKit
import WebKit

/// Spec ask: let the user search/browse the web for a recipe inside the app,
/// then import whatever page they land on. Reads the page directly out of
/// the live `WKWebView` (its rendered DOM, with the user's own session and
/// cookies) rather than doing a second cold fetch — that sidesteps the bot
/// detection some recipe sites use against plain server-side requests, and
/// means a logged-in/paywalled page the user can actually see imports too.
struct WebImportView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @StateObject private var coordinator = ImportCoordinator()
    @StateObject private var webViewStore = WebViewStore()

    @State private var addressText = ""
    @State private var draft: RecipeDraft?
    @State private var isImportingPage = false
    @FocusState private var isAddressFieldFocused: Bool

    /// Where to start instead of the default search (used when an import
    /// sheet hands off a link it couldn't read on its own, e.g. an X post).
    let initialURL: URL?

    init(initialURL: URL? = nil) {
        self.initialURL = initialURL
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    TextField("Search or enter a URL", text: $addressText)
                        .textFieldStyle(.roundedBorder)
                        .keyboardType(.webSearch)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .focused($isAddressFieldFocused)
                        .onSubmit { navigate() }
                    Button("Go") { navigate() }
                        .accessibilityIdentifier("browser-go")
                        .disabled(addressText.trimmingCharacters(in: .whitespaces).isEmpty)
                    if isImportingPage || coordinator.isImporting {
                        ProgressView()
                            .frame(width: 22, height: 22)
                    } else {
                        Button {
                            copyURLAndImport()
                        } label: {
                            Image(systemName: "square.and.arrow.down")
                        }
                        // Distinct from the toolbar's "Import This Recipe" (this one
                        // also copies the page link).
                        .accessibilityLabel("Copy Link and Import")
                        .disabled(webViewStore.url == nil)
                    }
                }
                .padding([.horizontal, .top], 12)

                ZStack {
                    WebView(store: webViewStore)
                    if webViewStore.isLoading {
                        ProgressView()
                    }
                }

                if let errorMessage = coordinator.errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(.horizontal)
                        .padding(.top, 4)
                        .accessibilityIdentifier("web-import-error")
                    NotesOnlyImportButton(coordinator: coordinator) { draft = $0 }
                        .font(.footnote)
                        .padding(.bottom, 4)
                }
            }
            .navigationTitle("Find a Recipe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button {
                        webViewStore.webView?.goBack()
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .accessibilityLabel("Back")
                    .disabled(!webViewStore.canGoBack)

                    Button {
                        webViewStore.webView?.goForward()
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .accessibilityLabel("Forward")
                    .disabled(!webViewStore.canGoForward)

                    Spacer()

                    if isImportingPage || coordinator.isImporting {
                        ProgressView()
                    } else {
                        Button {
                            importCurrentPage()
                        } label: {
                            Label("Import This Recipe", systemImage: "square.and.arrow.down")
                        }
                        .disabled(webViewStore.url == nil)
                    }
                }
            }
            .onAppear {
                if webViewStore.url == nil {
                    addressText = initialURL?.absoluteString ?? "https://www.google.com/search?q=recipe"
                    navigate()
                }
            }
            .onChange(of: webViewStore.url) { _, newURL in
                // Keep the address bar in sync as the user navigates or
                // taps links — guarded by focus so it doesn't clobber text
                // they're actively selecting/editing.
                if let newURL, !isAddressFieldFocused {
                    addressText = newURL.absoluteString
                }
            }
            .navigationDestination(item: $draft) { draft in
                ImportPreviewView(draft: draft) { savedDraft in
                    if coordinator.saveDraft(savedDraft, in: modelContext) {
                        dismiss()
                    }
                }
                .duplicateRecipePrompt(coordinator: coordinator, modelContext: modelContext) { dismiss() }
            }
        }
    }

    /// Also copies the URL to the pasteboard (handy for sharing the link
    /// elsewhere), but the point of this button is the import itself — no
    /// more manually pasting into the "Import from URL" sheet.
    private func copyURLAndImport() {
        if let url = webViewStore.url {
            UIPasteboard.general.string = url.absoluteString
        }
        importCurrentPage()
    }

    private func navigate() {
        let trimmed = addressText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let url: URL?
        if trimmed.contains(" ") || !trimmed.contains(".") {
            var components = URLComponents(string: "https://www.google.com/search")
            components?.queryItems = [URLQueryItem(name: "q", value: trimmed)]
            url = components?.url
        } else if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            url = URL(string: trimmed)
        } else {
            url = URL(string: "https://\(trimmed)")
        }

        guard let url else { return }
        webViewStore.webView?.load(URLRequest(url: url))
    }

    private func importCurrentPage() {
        guard let webView = webViewStore.webView, let currentURL = webViewStore.url else { return }
        coordinator.errorMessage = nil
        isImportingPage = true

        Task { @MainActor in
            defer { isImportingPage = false }

            // X is a JS app: its HTML has no post text in it and its pages
            // carry no JSON-LD, so read the rendered post(s) out of the DOM.
            if let host = currentURL.host, XPostURL.isXHost(host) || XPostURL.isShortLinkHost(host) {
                draft = await importXPage(from: webView, url: currentURL)
                return
            }

            let html: String
            do {
                let result = try await webView.evaluateJavaScript("document.documentElement.outerHTML")
                guard let value = result as? String else {
                    coordinator.errorMessage = String(localized: "Couldn't read that page.")
                    return
                }
                html = value
            } catch {
                coordinator.errorMessage = String(localized: "Couldn't read that page.")
                return
            }

            if let found = await coordinator.trySocialCaption(fromHTML: html, sourceURL: currentURL) {
                draft = found
                return
            }

            if let found = await coordinator.tryJSONLD(fromHTML: html, sourceURL: currentURL) {
                draft = found
                return
            }
            guard coordinator.errorMessage == nil else { return }

            // No JSON-LD: find the recipe region in the rendered page
            // (Ingredients / Instructions headings, lists, recipe cards).
            if let found = await coordinator.tryHTMLRecipeRegion(fromHTML: html, sourceURL: currentURL) {
                draft = found
                return
            }

            // Last resort: the page's visible text with nav, footer, comments,
            // share bars and bios stripped (innerText keeps all of those), run
            // through the quality gate so a junky result says "Please check".
            do {
                let cleaned = HTMLRecipeExtractor.visibleText(fromHTML: html)
                var text = cleaned
                if text.isEmpty {
                    let textResult = try await webView.evaluateJavaScript("document.body.innerText")
                    guard let innerText = textResult as? String else { return }
                    text = innerText
                }
                draft = await coordinator.importRecipe(
                    fromPlainText: text,
                    sourceURL: currentURL,
                    sourceName: currentURL.host,
                    imageCandidates: RecipeImageCandidates.candidates(fromHTML: html, pageURL: currentURL),
                    isWebPageText: true
                )
            } catch {
                // Keep any earlier coordinator error; otherwise stay silent
                // (user can retry).
            }
        }
    }

    /// In-app browser path for X: runs `XPostExtractor.browserExtractionScript`
    /// in the live page (the post text, the same author's thread, a quoted
    /// post, an X Article's body), then the shared clean-up + heuristic
    /// extractor. Retries once because X renders the post a beat after
    /// `didFinish`. If the DOM yields nothing, falls back to the keyless
    /// oEmbed fetch before giving up.
    private func importXPage(from webView: WKWebView, url: URL) async -> RecipeDraft? {
        guard let post = XPostURL(url: url) else {
            coordinator.errorMessage = String(localized: "Open a specific post first, then tap Import.")
            return nil
        }

        for attempt in 0..<2 {
            if attempt > 0 { try? await Task.sleep(for: .seconds(1.5)) }
            if let json = try? await webView.evaluateJavaScript(XPostExtractor.browserExtractionScript) as? String,
               let content = XPostExtractor.parseBrowserPayload(json, focalStatusID: post.statusID) {
                if let found = await coordinator.importXContent(content, sourceURL: post.canonicalURL ?? url) {
                    return found
                }
                // X renders a beat after `didFinish`: look once more before
                // concluding the post isn't a recipe.
                if attempt == 0 { continue }
                return nil
            }
        }

        if post.kind == .status || post.isShortLink,
           let found = await coordinator.importXPost(post, canSuggestBrowser: false) {
            return found
        }
        if coordinator.errorMessage == nil {
            coordinator.errorMessage = String(localized: "Couldn't read this post. Scroll until the post is showing (sign in to X if it asks), then try again, or share the post text instead.")
        }
        return nil
    }
}
