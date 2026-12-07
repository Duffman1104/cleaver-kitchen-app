import Core
import SwiftData
import SwiftUI

struct ImportURLSheet: View {
    /// "Link" imports a recipe page or social post by URL; "Text" imports
    /// recipe text pasted straight from somewhere (the always-works fallback
    /// for posts that can't be fetched, e.g. long or protected X posts).
    enum Mode: String, CaseIterable, Identifiable {
        case link, text
        var id: String { rawValue }
        var label: String { self == .link ? String(localized: "Link", comment: "Import from a web link") : String(localized: "Text", comment: "Import from pasted text") }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @StateObject private var coordinator = ImportCoordinator()
    @State private var mode: Mode
    @State private var urlString = ""
    @State private var pastedText = ""
    @State private var draft: RecipeDraft?
    @State private var browserURL: URL?

    init(initialMode: Mode = .link) {
        _mode = State(initialValue: initialMode)
    }

    private var canImport: Bool {
        switch mode {
        case .link: !urlString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .text: !pastedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Import from", selection: $mode) {
                        ForEach(Mode.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("import-mode-picker")
                    .onChange(of: mode) { _, _ in coordinator.errorMessage = nil; coordinator.xFallbackURL = nil; coordinator.notesOnlyDraft = nil }
                }

                switch mode {
                case .link:
                    Section {
                        TextField("https://...", text: $urlString)
                            .textContentType(.URL)
                            .keyboardType(.URL)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .accessibilityIdentifier("import-url-field")
                    } header: {
                        Text("Recipe URL")
                    } footer: {
                        Text("Works with recipe sites, YouTube, Instagram, X (x.com), and Pinterest pins (pin.it or pinterest.com/pin/…). For Pinterest, Share → Cleaver Kitchen from the pin, or paste the pin link — Cleaver follows the recipe website behind the pin when there is one. Board links aren't supported.")
                    }
                case .text:
                    Section {
                        TextEditor(text: $pastedText)
                            .frame(minHeight: 220)
                            .accessibilityIdentifier("import-text-field")
                        PasteButton(payloadType: String.self) { strings in
                            if let first = strings.first { pastedText = first }
                        }
                    } header: {
                        Text("Recipe Text")
                    } footer: {
                        Text("Paste a recipe from a post, note, or message. Put the title on the first line, then ingredients and steps (with “Ingredients” and “Steps” headings or numbered steps). Hashtags, links and “follow me” lines are ignored. You can check and edit everything before saving.")
                    }
                }

                if let errorMessage = coordinator.errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("import-error")
                        NotesOnlyImportButton(coordinator: coordinator) { draft = $0 }
                        if let xURL = coordinator.xFallbackURL {
                            Button {
                                browserURL = xURL
                            } label: {
                                Label("Open in In-App Browser", systemImage: "safari")
                            }
                            .accessibilityIdentifier("import-open-browser")
                            Button {
                                mode = .text
                            } label: {
                                Label(XPostURL(url: xURL) != nil ? "Paste Post Text Instead" : "Paste Recipe Text Instead", systemImage: "doc.on.clipboard")
                            }
                            .accessibilityIdentifier("import-paste-text")
                        }
                    }
                }
            }
            .navigationTitle("Import Recipe")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if coordinator.isImporting {
                        ProgressView()
                    } else {
                        Button("Import") {
                            Task {
                                switch mode {
                                case .link:
                                    draft = await coordinator.importRecipe(fromURLString: urlString)
                                case .text:
                                    // X's "Copy"/"Share" text often ends with the post link — keep it as the source.
                                    let link = XPostURL.firstPostURL(in: pastedText)
                                    draft = await coordinator.importRecipe(
                                        fromPlainText: pastedText,
                                        sourceURL: link,
                                        sourceName: link == nil ? String(localized: "Pasted text", comment: "Source name for a recipe pasted as text") : "X",
                                        isSocialPost: true
                                    )
                                }
                            }
                        }
                        .disabled(!canImport)
                        .accessibilityIdentifier("import-confirm")
                    }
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
            .sheet(isPresented: Binding(
                get: { browserURL != nil },
                set: { if !$0 { browserURL = nil } }
            )) {
                WebImportView(initialURL: browserURL)
            }
        }
    }
}
