import Core
import SwiftData
import PhotosUI
import SwiftUI

/// Spec §5.1 "From a photo": cookbook page or handwritten card → on-device
/// Vision OCR → heuristic structuring → the same editable review screen
/// every other import path uses.
struct PhotoImportView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @StateObject private var coordinator = ImportCoordinator()

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var capturedImage: UIImage?
    @State private var isShowingCamera = false
    @State private var isShowingFileImporter = false
    @State private var isRecognizingText = false
    @State private var recognizedText = ""
    @State private var ocrErrorMessage: String?
    @State private var draft: RecipeDraft?
    /// "Tag Lines" mode: each recognized line with a role the user can change.
    @State private var isTagging = false
    @State private var taggedLines: [PhotoTaggedLine] = []

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let capturedImage {
                        Image(uiImage: capturedImage)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 220)
                            .frame(maxWidth: .infinity)
                    } else {
                        ContentUnavailableView(
                            "No Photo Yet",
                            systemImage: "camera",
                            description: Text("Take a photo of a recipe card or cookbook page, or choose one from your library.")
                        )
                    }
                }

                Section {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button {
                            isShowingCamera = true
                        } label: {
                            Label("Take Photo", systemImage: "camera")
                        }
                    }
                    PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                        Label("Choose from Library", systemImage: "photo.on.rectangle")
                    }
                    Button {
                        isShowingFileImporter = true
                    } label: {
                        Label("Choose from Files", systemImage: "folder")
                    }
                    .accessibilityIdentifier("photo-import-files")
                }

                if isRecognizingText {
                    Section {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Recognizing text…")
                        }
                    }
                }

                if let ocrErrorMessage {
                    Section {
                        Text(ocrErrorMessage)
                            .foregroundStyle(.red)
                    }
                }

                if !recognizedText.isEmpty {
                    Section {
                        Picker("Recognized Text", selection: $isTagging) {
                            Text("Edit Text").tag(false)
                            Text("Tag Lines").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("photo-import-mode")
                        if isTagging {
                            ForEach($taggedLines) { $line in
                                TaggedLineRow(line: $line)
                            }
                        } else {
                            TextEditor(text: $recognizedText)
                                .frame(minHeight: 220)
                        }
                    } header: {
                        Text("Recognized Text")
                    } footer: {
                        Text(isTagging
                             ? "Each line is marked as we read it. Tap a tag to fix it, then Continue."
                             : "Fix any misread words, or switch to Tag Lines to say which lines are ingredients and which are steps.")
                    }
                    .onChange(of: isTagging) { _, tagging in
                        if tagging { taggedLines = PhotoRecipeText.classify(recognizedText) }
                    }
                }

                if let errorMessage = coordinator.errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Import from Photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if coordinator.isImporting {
                        ProgressView()
                    } else {
                        Button("Continue") {
                            Task {
                                if isTagging {
                                    var tagged = PhotoRecipeText.draft(from: taggedLines)
                                    if tagged.title.isEmpty { tagged.title = String(localized: "Untitled Recipe") }
                                    tagged.sourceName = String(localized: "Photo", comment: "Source name for a recipe imported from a photo")
                                    draft = tagged
                                } else {
                                    draft = await coordinator.importRecipe(fromPlainText: recognizedText, sourceName: String(localized: "Photo", comment: "Source name for a recipe imported from a photo"))
                                }
                            }
                        }
                        .disabled(recognizedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .fileImporter(isPresented: $isShowingFileImporter, allowedContentTypes: PickedImageLoader.fileTypes,
                          allowsMultipleSelection: false) { result in
                guard case .success(let urls) = result, let url = urls.first else { return }
                Task {
                    if let uiImage = await PickedImageLoader.image(fromFile: url) {
                        capturedImage = uiImage
                        recognizeText(from: uiImage)
                    } else {
                        ocrErrorMessage = String(localized: "That file couldn\u{2019}t be read as an image. Try a JPEG, HEIC or PNG.")
                    }
                }
            }
            .fullScreenCover(isPresented: $isShowingCamera) {
                CameraCaptureView(
                    onCapture: { image in
                        isShowingCamera = false
                        capturedImage = image
                        recognizeText(from: image)
                    },
                    onCancel: { isShowingCamera = false }
                )
                .ignoresSafeArea()
            }
            .onChange(of: selectedPhotoItem) { _, newItem in
                Task {
                    if let data = try? await newItem?.loadTransferable(type: Data.self),
                       let uiImage = UIImage(data: data) {
                        capturedImage = uiImage
                        recognizeText(from: uiImage)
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
        }
    }

    private func recognizeText(from image: UIImage) {
        ocrErrorMessage = nil
        isRecognizingText = true
        Task {
            defer { isRecognizingText = false }
            do {
                recognizedText = try await PhotoOCR.recognizeText(in: image)
                isTagging = false
                if recognizedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ocrErrorMessage = String(localized: "Couldn't find any text in that photo. Try a clearer, well-lit shot.")
                }
            } catch {
                ocrErrorMessage = String(localized: "Text recognition failed: \(error.localizedDescription)")
            }
        }
    }
}

/// One recognized line with a menu to change what it is.
private struct TaggedLineRow: View {
    @Binding var line: PhotoTaggedLine

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(line.text)
                .font(.subheadline)
                .foregroundStyle(line.role == .ignore ? .secondary : .primary)
                .strikethrough(line.role == .ignore)
                .frame(maxWidth: .infinity, alignment: .leading)
            Menu {
                Picker("Line is", selection: $line.role) {
                    ForEach(PhotoLineRole.allCases, id: \.self) { Text($0.localizedLabel).tag($0) }
                }
            } label: {
                Text(line.role.localizedLabel)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(tint.opacity(0.15), in: Capsule())
                    .foregroundStyle(tint)
            }
            .accessibilityLabel("\(line.text), tagged \(line.role.localizedLabel)")
        }
    }

    private var tint: Color {
        switch line.role {
        case .title: .purple
        case .ingredient: .green
        case .step: .blue
        case .continuation: .teal
        case .note, .meta: .orange
        case .ignore: .gray
        }
    }
}
