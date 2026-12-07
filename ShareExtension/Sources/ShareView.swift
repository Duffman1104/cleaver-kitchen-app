import Core
import Foundation
import SwiftUI

struct ShareView: View {
    let sharedRequest: SharedImportRequest?
    let onSave: @Sendable () -> Void
    let onCancel: @Sendable () -> Void
    let extensionContext: NSExtensionContext?

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if let sharedRequest {
                    Text(heading(for: sharedRequest))
                        .font(.headline)
                    Text(preview(for: sharedRequest))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(sharedRequest.text == nil ? 2 : 6)
                    if sharedRequest.imageFilename != nil {
                        Label("Photo included", systemImage: "photo")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Text("If Cleaver Kitchen doesn't open by itself, open it and the recipe will be waiting to import.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Couldn't find a link or recipe text to import.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding()
            .navigationTitle("Cleaver Kitchen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let sharedRequest {
                            openMainApp(with: sharedRequest, completion: onSave)
                        } else {
                            onSave()
                        }
                    }
                    .disabled(sharedRequest == nil)
                }
            }
        }
    }

    private func heading(for request: SharedImportRequest) -> LocalizedStringKey {
        if request.text != nil { return "Import this recipe text into Cleaver Kitchen?" }
        if let urlString = request.urlString, XPostURL(string: urlString) != nil { return "Import this X post into Cleaver Kitchen?" }
        return "Import this recipe into Cleaver Kitchen?"
    }

    private func preview(for request: SharedImportRequest) -> String {
        request.text ?? request.urlString ?? ""
    }

    /// `UIApplication.shared` isn't available from an extension, so this
    /// can't just call `open(_:)` directly. Instead: drop the URL in the App
    /// Group UserDefaults (`SharedImportRequestStorage`, same mechanism
    /// `SharedActiveTimer` uses to reach the widget) where the main app can
    /// read it back, then wake the main app with `extensionContext.open(_:)`
    /// — the extension-specific API made for exactly this handoff — using a
    /// custom `cleaver://import` URL that carries no payload of its own.
    /// `RootView`'s `.onOpenURL` picks it up from there.
    ///
    /// `completion` (which actually dismisses this extension) only runs
    /// inside `open`'s own completion handler, not right after calling it —
    /// `open` is asynchronous, and calling `completeRequest` immediately
    /// risks the OS tearing this extension process down before the open
    /// request actually reaches the host app.
    private func openMainApp(with request: SharedImportRequest, completion: @escaping @Sendable () -> Void) {
        SharedImportRequestStorage.write(request)
        guard let launchURL = URL(string: "cleaver://import") else {
            completion()
            return
        }
        extensionContext?.open(launchURL, completionHandler: { _ in completion() })
    }
}
