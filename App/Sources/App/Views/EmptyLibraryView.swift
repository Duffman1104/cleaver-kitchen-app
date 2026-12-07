import SwiftUI

/// What the Library shows before the first recipe: what the app does in one
/// line, one primary button ("Add your first recipe" → a link, a photo, or
/// the share sheet), and a secondary "Try a sample dinner".
struct EmptyLibraryView: View {
    /// CK-12: grows with the Text Size setting instead of a fixed point size.
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 64
    let isAddingSample: Bool
    let onAddFromLink: () -> Void
    let onAddFromPhoto: () -> Void
    let onTrySampleDinner: () -> Void
    let onTryThanksgiving: () -> Void

    @State private var isChoosingSource = false
    @State private var isShowingShareHowTo = false

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: "fork.knife.circle.fill")
                    .font(.system(size: iconSize))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)

                VStack(spacing: 8) {
                    Text("Your recipe library starts here")
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                    // Only what the app really does: import (link / photo / share sheet)
                    // and Cook Together (several dishes, one timeline).
                    Text("Save recipes from a link (including Pinterest pins), a photo, or the share sheet, then cook several dishes at once on one timeline.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("empty-library-description")
                }

                VStack(spacing: 12) {
                    Button {
                        isChoosingSource = true
                    } label: {
                        Label("Add your first recipe", systemImage: "plus")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .accessibilityIdentifier("empty-add-first-recipe")

                    Button {
                        onTrySampleDinner()
                    } label: {
                        HStack(spacing: 8) {
                            if isAddingSample { ProgressView() }
                            Label("Try a sample dinner", systemImage: "flame")
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(isAddingSample)
                    .accessibilityIdentifier("empty-try-sample-dinner")

                    Button {
                        onTryThanksgiving()
                    } label: {
                        Label("Try a Thanksgiving dinner", systemImage: "leaf")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(isAddingSample)
                    .accessibilityIdentifier("empty-try-thanksgiving")

                    Text("Each adds sample dishes (2 for dinner, 5 for Thanksgiving) and builds one timeline for them. Samples don't count toward your recipes, and you can remove them any time.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 6)
            }
            .padding(.horizontal, 28)
            .padding(.top, 48)
            .padding(.bottom, 24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .confirmationDialog("Add your first recipe", isPresented: $isChoosingSource, titleVisibility: .visible) {
            Button("From a link") { onAddFromLink() }
                .accessibilityIdentifier("empty-source-link")
            Button("From a photo") { onAddFromPhoto() }
                .accessibilityIdentifier("empty-source-photo")
            Button("Share from another app") { isShowingShareHowTo = true }
                .accessibilityIdentifier("empty-source-share")
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $isShowingShareHowTo) {
            ShareHowToSheet()
        }
    }
}

/// Short how-to for the share-sheet route (an extension can't be opened from
/// inside the app, so this explains it).
private struct ShareHowToSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 22) {
                Text("Send a recipe to Cleaver Kitchen from the app you found it in.")
                    .font(.title3.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                step(1, "Open a recipe page in Safari, or a recipe post in another app.")
                step(2, "Tap the Share button.")
                step(3, "Choose Cleaver Kitchen. If you don't see it, scroll the row of apps and tap More.")
                step(4, "Cleaver Kitchen opens with the recipe ready to review before you save it.")
                Spacer()
            }
            .padding(24)
            .navigationTitle("Share from another app")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("share-howto-done")
                }
            }
        }
        .presentationDetents([.large])
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(number)")
                .font(.subheadline.bold())
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(Color.accentColor, in: Circle())
            Text(text)
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}
