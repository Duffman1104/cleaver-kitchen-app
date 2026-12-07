import Core
import SwiftData
import SwiftUI

/// Presented when `RootView` gets woken up by `CleaverShareExtension` (the
/// "Share to Cleaver" sheet from Safari, YouTube, Instagram, or X — a link,
/// or selected recipe text) — runs the same import pipeline `ImportURLSheet`
/// uses, just kicked off automatically instead of waiting for the user to
/// paste anything themselves.
struct SharedImportSheet: View {
    let request: SharedImportRequest
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @StateObject private var coordinator = ImportCoordinator()
    @State private var draft: RecipeDraft?
    @State private var hasStarted = false
    @State private var browserURL: URL?
    @State private var isShowingTextPaste = false

    var body: some View {
        NavigationStack {
            Group {
                if let draft {
                    ImportPreviewView(draft: draft) { savedDraft in
                        if coordinator.saveDraft(savedDraft, in: modelContext) {
                            dismiss()
                        }
                    }
                    .duplicateRecipePrompt(coordinator: coordinator, modelContext: modelContext) { dismiss() }
                } else if let errorMessage = coordinator.errorMessage {
                    VStack(spacing: 12) {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                            .accessibilityIdentifier("shared-import-error")
                        NotesOnlyImportButton(coordinator: coordinator) { draft = $0 }
                        if let xURL = coordinator.xFallbackURL {
                            Button {
                                browserURL = xURL
                            } label: {
                                Label("Open in In-App Browser", systemImage: "safari")
                            }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("shared-import-open-browser")
                            Button {
                                isShowingTextPaste = true
                            } label: {
                                Label("Paste Post Text Instead", systemImage: "doc.on.clipboard")
                            }
                            .accessibilityIdentifier("shared-import-paste-text")
                        }
                        Button("Cancel") { dismiss() }
                    }
                    .padding()
                } else {
                    ProgressView("Importing…")
                }
            }
            .navigationTitle("Import Recipe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { browserURL != nil },
            set: { if !$0 { browserURL = nil } }
        )) {
            WebImportView(initialURL: browserURL)
        }
        .sheet(isPresented: $isShowingTextPaste) {
            ImportURLSheet(initialMode: .text)
        }
        .task {
            guard !hasStarted else { return }
            hasStarted = true
            draft = await coordinator.importRecipe(from: request)
        }
    }
}
