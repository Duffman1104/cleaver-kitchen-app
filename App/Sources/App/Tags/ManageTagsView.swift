import Core
import SwiftData
import SwiftUI

/// 2.6.0: the user's own tags in one place: create (then pick recipes for
/// it), rename (merges into an existing tag of that name), delete (with a
/// confirmation; removes the tag from recipes, never the recipes), and tap
/// a tag to choose which recipes have it. Plus the auto-tag settings.
struct ManageTagsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Recipe.title) private var recipes: [Recipe]
    @AppStorage(TagSettings.showAutoTagsKey) private var showAutoTags = true

    @State private var renaming: TagEntry?
    @State private var renameText = ""
    @State private var deleting: TagEntry?
    @State private var isCreating = false
    @State private var newName = ""
    @State private var pickingFor: TagTarget?
    @State private var isConfirmingRestore = false

    private var entries: [TagEntry] {
        let tagged = recipes.map { TaggedRecipe(id: $0.id, userTags: $0.tags, autoTags: []) }
        return TagBrowser.entries(for: tagged, selected: [], label: \.localizedLabel, includeEmpty: true)
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private var hiddenCount: Int { recipes.filter(\.hasHiddenAutoTags).count }

    var body: some View {
        List {
            Section {
                if entries.isEmpty {
                    Text("You haven\u{2019}t made any tags yet. Tap + to make one, then pick the recipes that get it.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(entries) { entry in
                    Button {
                        pickingFor = TagTarget(name: entry.name)
                    } label: {
                        HStack {
                            Label(entry.name, systemImage: "tag")
                                .foregroundStyle(.primary)
                            Spacer()
                            Text("\(entry.totalCount)")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .accessibilityHint("Choose which recipes have this tag")
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            deleting = entry
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        Button {
                            renameText = entry.name
                            renaming = entry
                        } label: {
                            Label("Rename", systemImage: "pencil")
                        }
                        .tint(.orange)
                    }
                    .contextMenu {
                        Button {
                            renameText = entry.name
                            renaming = entry
                        } label: {
                            Label("Rename", systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            deleting = entry
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            } header: {
                Text("My Tags")
            } footer: {
                if !entries.isEmpty {
                    Text("Tap a tag to choose its recipes. Swipe left to rename or delete it.")
                }
            }

            Section {
                Toggle(isOn: $showAutoTags) {
                    Label("Show Auto Tags", systemImage: "sparkles")
                }
                .accessibilityIdentifier("show-auto-tags-toggle")
                if showAutoTags {
                    NavigationLink {
                        AutoTagOverviewView()
                    } label: {
                        Label("What Gets Tagged Automatically", systemImage: "info.circle")
                    }
                }
                if hiddenCount > 0 {
                    Button {
                        isConfirmingRestore = true
                    } label: {
                        Label("Show Hidden Auto Tags Again", systemImage: "eye")
                    }
                }
            } header: {
                Text("Auto Tags")
            } footer: {
                Text("Cleaver tags recipes by meal, cuisine, main protein, diet, cooking time and method. They\u{2019}re marked with a sparkle and never replace your own tags.")
            }
        }
        .navigationTitle("Manage Tags")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    newName = ""
                    isCreating = true
                } label: {
                    Label("New Tag", systemImage: "plus")
                }
                .accessibilityIdentifier("new-tag-button")
            }
        }
        .navigationDestination(item: $pickingFor) { target in
            TagRecipesPicker(tagName: target.name)
        }
        .alert("New Tag", isPresented: $isCreating) {
            TextField("Tag name", text: $newName)
                .textInputAutocapitalization(.words)
            Button("Cancel", role: .cancel) {}
            Button("Next") { createTag() }
        } message: {
            Text("Next, pick the recipes that get this tag.")
        }
        .alert(
            "Rename Tag",
            isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
            presenting: renaming
        ) { entry in
            TextField("Tag name", text: $renameText)
                .textInputAutocapitalization(.words)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { rename(entry, to: renameText) }
        } message: { entry in
            Text("Renames \u{201C}\(entry.name)\u{201D} on every recipe that has it. If you already have a tag with the new name, the two are combined.")
        }
        .alert(
            "Delete Tag?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { entry in
            Button("Cancel", role: .cancel) {}
            Button("Delete Tag", role: .destructive) { delete(entry) }
        } message: { entry in
            Text("Removes \u{201C}\(entry.name)\u{201D} from every recipe that has it. The recipes themselves aren\u{2019}t changed.")
        }
        .alert("Show hidden auto tags?", isPresented: $isConfirmingRestore) {
            Button("Cancel", role: .cancel) {}
            Button("Show Them") { restoreHidden() }
        } message: {
            Text("Auto tags you hid on \(hiddenCount) recipes will show again.", comment: "Plural on the count")
        }
    }

    private func createTag() {
        guard let name = TagEditing.cleanName(newName) else { return }
        // An existing tag of that name keeps its spelling.
        let existing = entries.first { $0.key == TagName.key(name) }?.name
        pickingFor = TagTarget(name: existing ?? name)
    }

    private func rename(_ entry: TagEntry, to raw: String) {
        guard let name = TagEditing.cleanName(raw), name != entry.name else { return }
        // Every spelling of the old tag ("italian", "Italian") is renamed.
        for recipe in recipes where TagEditing.contains(entry.name, in: recipe.tags) {
            let next = TagEditing.renaming(entry.name, to: name, in: recipe.tags)
            if next != recipe.tags {
                recipe.tags = next
                recipe.refreshAutoTags()
            }
        }
        try? modelContext.save()
    }

    private func delete(_ entry: TagEntry) {
        for recipe in recipes where TagEditing.contains(entry.name, in: recipe.tags) {
            recipe.tags = TagEditing.removing(entry.name, from: recipe.tags)
            recipe.refreshAutoTags()
        }
        try? modelContext.save()
    }

    private func restoreHidden() {
        for recipe in recipes where recipe.hasHiddenAutoTags {
            recipe.hiddenAutoTags = nil
        }
        try? modelContext.save()
    }
}

struct TagTarget: Identifiable, Hashable {
    let name: String
    var id: String { TagName.key(name) }
}

/// Every recipe with a checkmark for one tag: tap to add or remove it.
/// How a new tag gets its recipes, and how to tag many recipes at once.
struct TagRecipesPicker: View {
    let tagName: String
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Recipe.title) private var recipes: [Recipe]
    @State private var search = ""

    private var active: [Recipe] {
        let list = recipes.filter { !$0.isArchived }
        guard !search.isEmpty else { return list }
        return list.filter { TagBrowser.searchMatches(query: search, title: $0.title, tagNames: $0.tags) }
    }

    private var taggedCount: Int { recipes.filter { !$0.isArchived && TagEditing.contains(tagName, in: $0.tags) }.count }

    var body: some View {
        List {
            Section {
                ForEach(active) { recipe in
                    let isOn = TagEditing.contains(tagName, in: recipe.tags)
                    Button {
                        toggle(recipe, isOn: isOn)
                    } label: {
                        HStack {
                            Text(recipe.title)
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                            Spacer()
                            Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(isOn ? Color.accentColor : Color.secondary.opacity(0.5))
                        }
                    }
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            } footer: {
                Text("\(taggedCount) recipes have this tag.", comment: "Plural on the count")
            }
        }
        .searchable(text: $search, prompt: "Search recipes")
        .navigationTitle(tagName)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func toggle(_ recipe: Recipe, isOn: Bool) {
        recipe.tags = isOn ? TagEditing.removing(tagName, from: recipe.tags) : TagEditing.adding(tagName, to: recipe.tags)
        recipe.refreshAutoTags()
        try? modelContext.save()
    }
}

/// Which auto tags the Library has, by group, with counts.
struct AutoTagOverviewView: View {
    @Query private var recipes: [Recipe]

    private var counts: [AutoTag: Int] {
        var counts: [AutoTag: Int] = [:]
        for recipe in recipes where !recipe.isArchived {
            for tag in recipe.visibleAutoTags { counts[tag, default: 0] += 1 }
        }
        return counts
    }

    var body: some View {
        let counts = self.counts
        List {
            Section {
                Text("Cleaver looks at each recipe\u{2019}s title, ingredients, steps and times. A recipe is Quick at 30 minutes or less, and Vegetarian or Vegan only when every ingredient is. To fix a tag on one recipe, open it and tap the tag.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(AutoTagGroup.allCases) { group in
                Section {
                    ForEach(AutoTag.allCases.filter { $0.group == group }) { tag in
                        HStack {
                            Text(tag.localizedLabel)
                            Spacer()
                            Text("\(counts[tag] ?? 0)")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                } header: {
                    Label(group.localizedLabel, systemImage: group.systemImage)
                }
            }
        }
        .navigationTitle("Auto Tags")
        .navigationBarTitleDisplayMode(.inline)
    }
}
