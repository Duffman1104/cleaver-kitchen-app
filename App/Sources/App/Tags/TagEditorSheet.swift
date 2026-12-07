import Core
import SwiftData
import SwiftUI

/// A user tag with a remove button (recipe screen, Review Import, editor).
struct RemovableTagChip: View {
    let text: String
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "tag.fill")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .lineLimit(1)
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove tag \(text)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.thinMaterial, in: Capsule())
    }
}

/// An auto tag chip; tapping it offers Keep as My Tag / Hide.
struct AutoTagMenuChip: View {
    let tag: AutoTag
    let onKeep: () -> Void
    let onHide: (() -> Void)?

    var body: some View {
        Menu {
            Button(action: onKeep) {
                Label("Keep as My Tag", systemImage: "tag")
            }
            if let onHide {
                Button(role: .destructive, action: onHide) {
                    Label("Hide on This Recipe", systemImage: "eye.slash")
                }
            }
        } label: {
            TagCapsule(name: tag.localizedLabel, isAuto: true)
        }
        .accessibilityHint("Shows options for this auto tag")
        .accessibilityIdentifier("auto-tag-\(tag.rawValue)")
    }
}

/// 2.6.0 tag editor: add a new tag (with suggestions from the Library),
/// tick existing tags on and off, and keep, hide or show auto tags. Works
/// on a plain `[String]` so the Review Import screen can use it too; the
/// caller saves in `onChange`.
struct TagEditorSheet: View {
    let recipeTitle: String
    @Binding var tags: [String]
    /// Auto tags to show (already minus hidden and minus ones the user's
    /// own tags already say).
    var autoTags: [AutoTag]
    var hiddenAutoTags: [AutoTag] = []
    var onHideAuto: ((AutoTag) -> Void)?
    var onShowAuto: ((AutoTag) -> Void)?
    var onChange: () -> Void = {}

    @Query private var recipes: [Recipe]
    @AppStorage(TagSettings.showAutoTagsKey) private var showAutoTags = true
    @Environment(\.dismiss) private var dismiss
    @State private var newTag = ""
    @FocusState private var isFieldFocused: Bool

    /// Every user tag in the Library (most used first), one spelling each.
    private var libraryTags: [TagEntry] {
        let tagged = recipes.filter { !$0.isArchived }.map { TaggedRecipe(id: $0.id, userTags: $0.tags, autoTags: []) }
        return TagBrowser.entries(for: tagged, selected: [], label: \.localizedLabel, includeEmpty: true)
    }

    private var typedKey: String { TagName.key(newTag) }

    private var suggestions: [TagEntry] {
        guard !typedKey.isEmpty else { return [] }
        return libraryTags.filter { $0.key.contains(typedKey) && !TagEditing.contains($0.name, in: tags) }.prefix(6).map { $0 }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("New tag, e.g. Date Night", text: $newTag)
                            .focused($isFieldFocused)
                            .submitLabel(.done)
                            .onSubmit(addTyped)
                            .textInputAutocapitalization(.words)
                            .accessibilityIdentifier("tag-editor-field")
                        Button("Add", action: addTyped)
                            .disabled(TagEditing.cleanName(newTag) == nil || TagEditing.contains(newTag, in: tags))
                            .accessibilityIdentifier("tag-editor-add")
                    }
                    ForEach(suggestions) { entry in
                        Button {
                            add(entry.name)
                            newTag = ""
                        } label: {
                            Label(entry.name, systemImage: "tag")
                        }
                    }
                } header: {
                    Text("Add a Tag")
                }

                Section {
                    if tags.isEmpty {
                        Text("No tags yet. Add your own, like \u{201C}Weeknight\u{201D} or \u{201C}Grandma\u{2019}s\u{201D}.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        FlowLayout(spacing: 8) {
                            ForEach(tags, id: \.self) { tag in
                                RemovableTagChip(text: tag) { remove(tag) }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("On This Recipe")
                }

                if showAutoTags && (!autoTags.isEmpty || !hiddenAutoTags.isEmpty) {
                    Section {
                        ForEach(autoTags) { tag in
                            HStack {
                                Label(tag.localizedLabel, systemImage: "sparkles")
                                    .foregroundStyle(Color.accentColor)
                                Spacer()
                                Button("Keep") { add(tag.localizedLabel) }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel("Keep \(tag.localizedLabel) as my tag")
                                if let onHideAuto {
                                    Button("Hide") {
                                        onHideAuto(tag)
                                        onChange()
                                    }
                                    .buttonStyle(.borderless)
                                    .tint(.red)
                                    .padding(.leading, 8)
                                    .accessibilityLabel("Hide \(tag.localizedLabel)")
                                }
                            }
                        }
                        ForEach(hiddenAutoTags) { tag in
                            HStack {
                                Label(tag.localizedLabel, systemImage: "eye.slash")
                                    .foregroundStyle(.secondary)
                                Spacer()
                                if let onShowAuto {
                                    Button("Show") {
                                        onShowAuto(tag)
                                        onChange()
                                    }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel("Show \(tag.localizedLabel)")
                                }
                            }
                        }
                    } header: {
                        Text("Auto Tags")
                    } footer: {
                        Text("Cleaver adds these from the recipe\u{2019}s title, ingredients, steps and times. Hide any that don\u{2019}t fit, or keep one as your own tag.")
                    }
                }

                let others = libraryTags.filter { !TagEditing.contains($0.name, in: tags) }
                if !others.isEmpty {
                    Section {
                        ForEach(others) { entry in
                            Button {
                                add(entry.name)
                            } label: {
                                HStack {
                                    Label(entry.name, systemImage: "tag")
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Text("\(entry.totalCount)")
                                        .foregroundStyle(.secondary)
                                    Image(systemName: "plus.circle")
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                            .accessibilityLabel("Add tag \(entry.name)")
                        }
                    } header: {
                        Text("Your Other Tags")
                    }
                }
            }
            .navigationTitle(recipeTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        addTyped()
                        dismiss()
                    }
                    .accessibilityIdentifier("tag-editor-done")
                }
            }
        }
    }

    private func addTyped() {
        guard TagEditing.cleanName(newTag) != nil else { return }
        // Reuse the Library's spelling when the tag already exists ("italian" → "Italian").
        let existing = libraryTags.first { $0.key == typedKey }?.name
        add(existing ?? newTag)
        newTag = ""
    }

    private func add(_ name: String) {
        let next = TagEditing.adding(name, to: tags)
        guard next != tags else { return }
        tags = next
        onChange()
    }

    private func remove(_ name: String) {
        tags = TagEditing.removing(name, from: tags)
        onChange()
    }
}

/// The tag editor for a saved recipe: saves as you go and recomputes the
/// recipe's auto tags (its own tags feed them).
struct RecipeTagEditorSheet: View {
    @Bindable var recipe: Recipe
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        TagEditorSheet(
            recipeTitle: recipe.title,
            tags: $recipe.tags,
            autoTags: recipe.displayedAutoTags,
            hiddenAutoTags: recipe.hiddenAutoTagList,
            onHideAuto: { recipe.hideAutoTag($0) },
            onShowAuto: { recipe.showAutoTag($0) },
            onChange: {
                recipe.refreshAutoTags()
                try? modelContext.save()
            }
        )
    }
}

/// Tags on the Review Import screen, before the recipe is saved.
struct DraftTagsSection: View {
    @Binding var draft: RecipeDraft
    @AppStorage(TagSettings.showAutoTagsKey) private var showAutoTags = true
    @State private var isEditing = false

    private var computedAutoTags: [AutoTag] {
        let course = CourseClassifier.course(forTitle: draft.title)?.rawValue
        return AutoTagger.tags(for: draft.autoTagInput(course: course))
    }

    private var visibleAutoTags: [AutoTag] {
        TagEditing.visibleAutoTags(computed: computedAutoTags, hidden: draft.hiddenAutoTags)
    }

    private var displayedAutoTags: [AutoTag] {
        TagEditing.displayedAutoTags(visibleAutoTags, userTags: draft.tags, label: \.localizedLabel)
    }

    private var hiddenAutoTags: [AutoTag] {
        let hidden = Set(draft.hiddenAutoTags ?? [])
        return computedAutoTags.filter { hidden.contains($0.rawValue) }
    }

    var body: some View {
        Section {
            FlowLayout(spacing: 8) {
                ForEach(draft.tags, id: \.self) { tag in
                    RemovableTagChip(text: tag) {
                        draft.tags = TagEditing.removing(tag, from: draft.tags)
                    }
                }
                if showAutoTags {
                    ForEach(displayedAutoTags) { tag in
                        AutoTagMenuChip(tag: tag, onKeep: {
                            draft.tags = TagEditing.adding(tag.localizedLabel, to: draft.tags)
                        }, onHide: { hide(tag) })
                    }
                }
                Button {
                    isEditing = true
                } label: {
                    Label("Add Tag", systemImage: "plus.circle.fill")
                        .font(.subheadline)
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("import-add-tag")
            }
            .padding(.vertical, 4)
        } header: {
            Text("Tags")
        } footer: {
            if showAutoTags && !displayedAutoTags.isEmpty {
                Text("Tags with a sparkle are added automatically. Tap one to keep or hide it.")
            }
        }
        .sheet(isPresented: $isEditing) {
            TagEditorSheet(
                recipeTitle: draft.title.isEmpty ? String(localized: "Tags") : draft.title,
                tags: $draft.tags,
                autoTags: displayedAutoTags,
                hiddenAutoTags: hiddenAutoTags,
                onHideAuto: { hide($0) },
                onShowAuto: { tag in
                    draft.hiddenAutoTags?.removeAll { $0 == tag.rawValue }
                    if draft.hiddenAutoTags?.isEmpty == true { draft.hiddenAutoTags = nil }
                }
            )
        }
    }

    private func hide(_ tag: AutoTag) {
        var hidden = draft.hiddenAutoTags ?? []
        if !hidden.contains(tag.rawValue) { hidden.append(tag.rawValue) }
        draft.hiddenAutoTags = hidden
    }
}
