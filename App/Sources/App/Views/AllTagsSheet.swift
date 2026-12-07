import Core
import SwiftData
import SwiftUI

/// 2.6.0: every tag in the Library, grouped (My Tags, then auto tags by
/// Meal / Cuisine / Main Protein / …), multi-select. Recipes must have
/// every selected tag; counts are how many recipes each tag would leave.
/// Replaces the Fix & Polish 1.2 single-select list.
struct AllTagsSheet: View {
    @Binding var selected: Set<String>
    /// Entries for a given selection (faceted counts), from `LibraryView`.
    let entries: (Set<String>) -> [TagEntry]
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private var current: [TagEntry] {
        let all = entries(selected)
        let key = TagName.key(search)
        guard !key.isEmpty else { return all }
        return all.filter { $0.key.contains(key) }
    }

    private func byName(_ list: [TagEntry]) -> [TagEntry] {
        list.sorted { a, b in
            if a.isSelected != b.isSelected { return a.isSelected }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    var body: some View {
        NavigationStack {
            let list = current
            let mine = byName(list.filter { !$0.isAuto })
            List {
                if !selected.isEmpty {
                    Section {
                        Button(role: .destructive) {
                            selected = []
                        } label: {
                            Label("Clear Tag Filter", systemImage: "xmark.circle")
                        }
                        .accessibilityIdentifier("tag-sheet-clear")
                    } footer: {
                        Text("Showing recipes that have every selected tag.")
                    }
                }
                if !mine.isEmpty {
                    Section("My Tags") {
                        ForEach(mine) { row($0) }
                    }
                }
                ForEach(AutoTagGroup.allCases) { group in
                    let autos = byName(list.filter { $0.isAuto && $0.autoTag?.group == group })
                    if !autos.isEmpty {
                        Section {
                            ForEach(autos) { row($0) }
                        } header: {
                            Label(group.localizedLabel, systemImage: group.systemImage)
                        }
                    }
                }
                if list.isEmpty {
                    Text(search.isEmpty ? String(localized: "No tags yet.") : String(localized: "No tags match \u{201C}\(search)\u{201D}."))
                        .foregroundStyle(.secondary)
                }
                Section {
                    NavigationLink {
                        ManageTagsView()
                    } label: {
                        Label("Manage Tags", systemImage: "slider.horizontal.3")
                    }
                    .accessibilityIdentifier("manage-tags-link")
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a tag")
            .navigationTitle("Tags")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func row(_ entry: TagEntry) -> some View {
        Button {
            if selected.contains(entry.key) { selected.remove(entry.key) } else { selected.insert(entry.key) }
        } label: {
            HStack {
                Image(systemName: entry.isAuto ? "sparkles" : "tag")
                    .foregroundStyle(entry.isAuto ? Color.accentColor : .secondary)
                    .frame(width: 22)
                    .accessibilityHidden(true)
                Text(entry.name).foregroundStyle(.primary)
                Spacer()
                Text("\(entry.count)").foregroundStyle(.secondary).monospacedDigit()
                Image(systemName: entry.isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(entry.isSelected ? Color.accentColor : Color.secondary.opacity(0.5))
            }
        }
        .disabled(entry.count == 0 && !entry.isSelected)
        .accessibilityLabel(entry.isAuto ? String(localized: "\(entry.name), auto tag") : entry.name)
        .accessibilityValue(String(localized: "\(entry.count) recipes", comment: "Plural on the count"))
        .accessibilityAddTraits(entry.isSelected ? .isSelected : [])
    }
}

/// One-time repair of tags saved before 2.4.0 (comma-joined mega-tags,
/// case duplicates). Rewrites the existing `tags` array only — no schema change.
enum TagCleanup {
    static let doneKey = "tagCleanupV1Done"

    @MainActor
    static func runOnce(in context: ModelContext, defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: doneKey) else { return }
        guard let recipes = try? context.fetch(FetchDescriptor<Recipe>()) else { return }
        var changed = false
        for recipe in recipes {
            let cleaned = TagNormalizer.normalize(recipe.tags)
            if cleaned != recipe.tags {
                recipe.tags = cleaned
                changed = true
            }
        }
        if changed { try? context.save() }
        defaults.set(true, forKey: doneKey)
    }
}
