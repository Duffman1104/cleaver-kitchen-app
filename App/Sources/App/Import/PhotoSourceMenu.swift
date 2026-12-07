import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Reusable "Take Photo" / "Choose from Library" / "Choose from Files"
/// trigger — used for adding/replacing a recipe's photo on Review Import and
/// inline on the recipe detail screen.
///
/// The pickers are presented with `.photosPicker(isPresented:)` /
/// `.fileImporter(isPresented:)` attached *outside* the `Menu`, from plain
/// buttons inside it. Build 13 and earlier embedded a `PhotosPicker` view as
/// a menu item: the picker opened, but the menu item (and the selection
/// binding it owned) was torn down when the menu closed, so the chosen
/// image never came back and nothing was attached.
struct PhotoSourceMenu: View {
    let label: String
    let systemImage: String
    /// In a Form row: make the whole row the tap target, not just the
    /// label text (a Menu's hit area is otherwise only its label).
    var fillsRow = false
    let onPicked: (UIImage) -> Void

    @State private var isShowingCamera = false
    @State private var isShowingPhotoPicker = false
    @State private var isShowingFileImporter = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        Menu {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button {
                    isShowingCamera = true
                } label: {
                    Label("Take Photo", systemImage: "camera")
                }
            }
            Button {
                isShowingPhotoPicker = true
            } label: {
                Label("Choose from Library", systemImage: "photo.on.rectangle")
            }
            Button {
                isShowingFileImporter = true
            } label: {
                Label("Choose from Files", systemImage: "folder")
            }
        } label: {
            if isLoading {
                HStack(spacing: 6) {
                    ProgressView()
                    Text("Adding Photo…")
                }
            } else {
                Label(label, systemImage: systemImage)
                    .frame(maxWidth: fillsRow ? .infinity : nil, alignment: .leading)
                    .contentShape(Rectangle())
            }
        }
        .disabled(isLoading)
        .photosPicker(isPresented: $isShowingPhotoPicker, selection: $selectedPhotoItem, matching: .images,
                      preferredItemEncoding: .compatible)
        .fileImporter(isPresented: $isShowingFileImporter, allowedContentTypes: PickedImageLoader.fileTypes,
                      allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                deliver { await PickedImageLoader.image(fromFile: url) }
            case .failure(let error):
                errorMessage = String(localized: "Couldn\u{2019}t open that file: \(error.localizedDescription)")
            }
        }
        .fullScreenCover(isPresented: $isShowingCamera) {
            CameraCaptureView(
                onCapture: { image in
                    isShowingCamera = false
                    onPicked(image)
                },
                onCancel: { isShowingCamera = false }
            )
            .ignoresSafeArea()
        }
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            // Cleared so picking the same photo again still fires.
            selectedPhotoItem = nil
            deliver { await PickedImageLoader.image(from: newItem) }
        }
        .alert("Couldn\u{2019}t Add Photo", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func deliver(_ load: @escaping () async -> UIImage?) {
        isLoading = true
        Task {
            let image = await load()
            isLoading = false
            if let image {
                onPicked(image)
            } else if errorMessage == nil {
                errorMessage = String(localized: "That image couldn\u{2019}t be read. Try a JPEG, HEIC or PNG photo.")
            }
        }
    }
}

/// Turns a Photos selection or a Files URL into a `UIImage`.
enum PickedImageLoader {
    /// HEIC, JPEG, PNG — plus any other image type UIKit can decode.
    static let fileTypes: [UTType] = [.heic, .heif, .jpeg, .png, .image]

    static func image(from item: PhotosPickerItem) async -> UIImage? {
        guard let data = try? await item.loadTransferable(type: Data.self) else { return nil }
        return await Task.detached { UIImage(data: data) }.value
    }

    /// `.fileImporter` URLs are security-scoped (Files, iCloud Drive, other
    /// providers): access must be opened before reading and closed after.
    /// Reading goes through a file coordinator so iCloud Drive files that
    /// aren't downloaded yet are fetched first.
    static func image(fromFile url: URL) async -> UIImage? {
        await Task.detached {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            var data: Data?
            var coordinationError: NSError?
            NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { readURL in
                data = try? Data(contentsOf: readURL)
            }
            if data == nil { data = try? Data(contentsOf: url) }
            return data.flatMap(UIImage.init(data:))
        }.value
    }
}
