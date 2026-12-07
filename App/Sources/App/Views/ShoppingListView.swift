import CloudKit
import Core
import SwiftData
import SwiftUI

struct ShoppingListView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ShoppingItem.aisle) private var items: [ShoppingItem]
    /// 2.3.1: the user's stores (Kroger, Costco…). Any store = no record.
    @Query private var storeRecords: [ShoppingStore]
    /// 3.10: titles for the "for Lasagna" line under recipe items.
    @Query private var recipes: [Recipe]
    @State private var isShowingClearConfirmation = false
    @State private var isAddingItem = false
    @State private var isManagingStores = false
    @State private var newStoreForItem: ShoppingItem?
    /// "" = all stores, else the chosen store's id.
    @AppStorage("shoppingStoreFilter") private var storeFilterRaw = ""
    @AppStorage("shoppingGrouping") private var groupingRaw = Grouping.store.rawValue

    enum Grouping: String, CaseIterable, Identifiable {
        case store, aisle
        var id: String { rawValue }
        var label: String { self == .store ? String(localized: "Store", comment: "Group the shopping list by store") : String(localized: "Aisle", comment: "Group the shopping list by aisle") }
    }

    private var stores: [ShoppingStore] { ShoppingStores.ordered(storeRecords) }

    private var filter: ShoppingStores.Filter {
        guard let id = UUID(uuidString: storeFilterRaw) else { return .allStores }
        return ShoppingStores.validated(.store(id), stores: stores)
    }

    /// Store grouping only means something once there are stores; until
    /// then the list looks exactly like it did before 2.3.1 (by aisle).
    private var groupsByStore: Bool {
        !stores.isEmpty && (Grouping(rawValue: groupingRaw) ?? .store) == .store
    }

    /// Items left after the store filter: one store plus Any store items.
    private var visibleItems: [ShoppingItem] {
        guard case .store = filter else { return items }
        return ShoppingStores.sections(items: items, stores: stores, filter: filter).flatMap(\.items)
    }

    private struct DisplaySection: Identifiable {
        var id: String
        var title: String
        var items: [ShoppingItem]
        var isStore: Bool
    }

    private var sections: [DisplaySection] {
        if groupsByStore {
            return ShoppingStores.sections(items: items, stores: stores, filter: filter).map {
                DisplaySection(id: $0.id, title: $0.storeID == nil ? ShoppingStores.localizedAnyStoreName : $0.title, items: $0.items, isStore: true)
            }
        }
        return Dictionary(grouping: visibleItems, by: \.aisle)
            .sorted { AisleCategorizer.areInStoreOrder($0.key, $1.key) }
            .map { DisplaySection(id: "aisle-\($0.key)", title: AisleNames.localized($0.key), items: $0.value, isStore: false) }
    }

    private var defaultStoreForNewItem: UUID? {
        if case .store(let id) = filter { return id }
        return nil
    }

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        Group {
            if PadLayout.isWide(horizontalSizeClass) && !items.isEmpty {
                wideGrid
            } else {
                list
            }
        }
        // 2.5.0: ask for Siri in context, the first time the list opens.
        .task { SiriSetup.requestPermissionIfNeeded() }
        .modifier(ShoppingChrome(items: items, hasStores: !stores.isEmpty,
                                 groupingRaw: $groupingRaw,
                                 isManagingStores: $isManagingStores,
                                 isAddingItem: $isAddingItem,
                                 isShowingClearConfirmation: $isShowingClearConfirmation,
                                 clearList: clearList,
                                 clearChecked: clearChecked))
        .sheet(isPresented: $isAddingItem) {
            AddShoppingItemSheet(stores: stores, initialStoreID: defaultStoreForNewItem) { name, storeID in
                try? ShoppingListManager(modelContext: modelContext).addManualItem(named: name, storeID: storeID)
            }
            .padFormSheet()
        }
        .sheet(isPresented: $isManagingStores) {
            ShoppingStoresView()
                .padFormSheet()
        }
        .sheet(item: $newStoreForItem) { item in
            NewStoreSheet { name in
                let store = try ShoppingListManager(modelContext: modelContext).createStore(named: name)
                ShoppingListManager(modelContext: modelContext).assign(item, to: store.id)
            }
            .padFormSheet()
        }
    }

    /// "All stores · Kroger · Costco" chips: shop one store at a time.
    private var storeFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip(String(localized: "All stores"), selected: filter == .allStores, id: "store-filter-all") { storeFilterRaw = "" }
                ForEach(stores) { store in
                    filterChip(store.name, selected: filter == .store(store.id), id: "store-filter-\(store.name)") {
                        storeFilterRaw = store.id.uuidString
                    }
                }
            }
            .padding(.vertical, 4)
        }
        .accessibilityIdentifier("store-filter-bar")
    }

    private func filterChip(_ title: String, selected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(selected ? .semibold : .regular))
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(selected ? Color.accentColor.opacity(0.18) : Color(.secondarySystemFill), in: Capsule())
                .foregroundStyle(selected ? Color.accentColor : .primary)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func row(_ item: ShoppingItem, showsAisle: Bool) -> some View {
        ShoppingRow(item: item, showsAisle: showsAisle, sourceLine: sourceLine(for: item))
            .contextMenu {
                storeMenuContent(for: item)
                aisleMenu(for: item)
                Button(role: .destructive) {
                    delete(item)
                } label: {
                    Label("Delete Item", systemImage: "trash")
                }
            }
            // Fix & Polish 2.2: per-item delete. No full swipe, so a sloppy
            // swipe can't remove something by accident.
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button(role: .destructive) {
                    delete(item)
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                .accessibilityIdentifier("shopping-item-delete")
                Menu {
                    storeMenuContent(for: item)
                } label: {
                    Label("Store", systemImage: "storefront")
                }
                .tint(.indigo)
            }
    }

    /// Fix & Polish 3.9: move an item to another aisle; Cleaver remembers the
    /// choice for that item name on this device.
    private func aisleMenu(for item: ShoppingItem) -> some View {
        Menu {
            ForEach(AisleCategorizer.order, id: \.self) { aisle in
                Button {
                    withAnimation {
                        item.aisle = aisle
                        try? modelContext.save()
                    }
                    AisleMemory.remember(aisle, for: item.item)
                } label: {
                    if item.aisle == aisle { Label(aisle, systemImage: "checkmark") } else { Text(aisle) }
                }
            }
        } label: {
            Label("Aisle: \(AisleNames.localized(item.aisle))", systemImage: "square.grid.2x2")
        }
        .accessibilityIdentifier("shopping-item-aisle-menu")
    }

    /// "Any store", each store, "New Store…" — current one checked.
    @ViewBuilder
    private func storeMenuContent(for item: ShoppingItem) -> some View {
        let current = ShoppingStores.effectiveStoreID(of: item, stores: stores)
        Section("Store") {
            Button {
                ShoppingListManager(modelContext: modelContext).assign(item, to: nil)
            } label: {
                if current == nil { Label(ShoppingStores.localizedAnyStoreName, systemImage: "checkmark") } else { Text(ShoppingStores.localizedAnyStoreName) }
            }
            ForEach(stores) { store in
                Button {
                    ShoppingListManager(modelContext: modelContext).assign(item, to: store.id)
                } label: {
                    if current == store.id { Label(store.name, systemImage: "checkmark") } else { Text(store.name) }
                }
            }
            Button {
                newStoreForItem = item
            } label: {
                Label("New Store…", systemImage: "plus")
            }
        }
    }

    /// iPad: one card per store (or aisle), flowing into as many columns as fit.
    private var wideGrid: some View {
        ScrollView {
            if !stores.isEmpty {
                storeFilterBar.padding(.horizontal, 24).padding(.top, 8)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300, maximum: 480), spacing: 20, alignment: .top)], spacing: 20) {
                ForEach(sections) { group in
                    VStack(alignment: .leading, spacing: 10) {
                        sectionHeader(group).font(.headline)
                        if group.items.isEmpty {
                            Text("Nothing for this store yet.").font(.subheadline).foregroundStyle(.secondary)
                        }
                        ForEach(group.items) { item in
                            row(item, showsAisle: group.isStore)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 4)
                                .hoverEffect()
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
            .padding(24)
        }
        .background(Color(.systemGroupedBackground))
        .accessibilityIdentifier(groupsByStore ? "shopping-store-grid" : "shopping-aisle-grid")
    }

    private func sectionHeader(_ group: DisplaySection) -> some View {
        HStack(spacing: 6) {
            if group.isStore {
                Image(systemName: group.id == "any-store" ? "cart" : "storefront").foregroundStyle(.secondary)
            }
            Text(group.title)
            if group.isStore {
                Text("\(group.items.filter { !$0.isChecked }.count)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("shopping-section-\(group.title)")
    }

    private var list: some View {
        List {
            // Inside the list (not above it), so the large title still works.
            if !stores.isEmpty {
                Section {
                    storeFilterBar
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                .listRowBackground(Color.clear)
            }
            if items.isEmpty {
                ContentUnavailableView(
                    "Shopping List Is Empty",
                    systemImage: "cart",
                    description: Text("Add items from a recipe's detail screen, or tap + to add one yourself.")
                )
            } else {
                ForEach(sections) { group in
                    Section {
                        if group.items.isEmpty {
                            Text("Nothing for this store yet.").foregroundStyle(.secondary)
                        }
                        ForEach(group.items) { item in
                            row(item, showsAisle: group.isStore)
                        }
                    } header: {
                        sectionHeader(group)
                    }
                }
            }
        }
    }

    /// "for Lasagna" / "for Lasagna, Garlic Bread +1".
    private func sourceLine(for item: ShoppingItem) -> String? {
        guard !item.sourceRecipeIDs.isEmpty else { return nil }
        let titlesByID = Dictionary(recipes.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        let titles = item.sourceRecipeIDs.compactMap { titlesByID[$0] }
        guard !titles.isEmpty else { return nil }
        let shown = titles.prefix(2).joined(separator: ", ")
        let more = titles.count - 2
        return more > 0
            ? String(localized: "for \(shown) +\(more)", comment: "Shopping item: the recipes it's for, plus how many more")
            : String(localized: "for \(shown)", comment: "Shopping item: the recipes it's for")
    }

    private func delete(_ item: ShoppingItem) {
        withAnimation {
            modelContext.delete(item)
            try? modelContext.save()
        }
    }

    private func clearChecked() {
        for item in items where item.isChecked {
            modelContext.delete(item)
        }
        try? modelContext.save()
    }

    private func clearList() {
        for item in items {
            modelContext.delete(item)
        }
        try? modelContext.save()
    }
}

/// Add Item (2.3.1: with a store picker; defaults to the store being shown).
private struct AddShoppingItemSheet: View {
    let stores: [ShoppingStore]
    let initialStoreID: UUID?
    let onAdd: (String, UUID?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var storeID: UUID?
    @FocusState private var nameFocused: Bool

    init(stores: [ShoppingStore], initialStoreID: UUID?, onAdd: @escaping (String, UUID?) -> Void) {
        self.stores = stores
        self.initialStoreID = initialStoreID
        self.onAdd = onAdd
        _storeID = State(initialValue: initialStoreID)
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Item name", text: $name)
                        .focused($nameFocused)
                        .submitLabel(.done)
                        .onSubmit(add)
                        .accessibilityIdentifier("add-item-name")
                } footer: {
                    Text("Cleaver Kitchen files it under the aisle it most likely belongs in.")
                }
                Section("Store") {
                    Picker("Store", selection: $storeID) {
                        Text(ShoppingStores.localizedAnyStoreName).tag(UUID?.none)
                        ForEach(stores) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                    .accessibilityIdentifier("add-item-store")
                }
            }
            .navigationTitle("Add Item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: add)
                        .disabled(trimmed.isEmpty)
                        .accessibilityIdentifier("add-item-save")
                }
            }
            .onAppear { nameFocused = true }
        }
        .presentationDetents([.medium, .large])
    }

    private func add() {
        guard !trimmed.isEmpty else { return }
        onAdd(trimmed, storeID)
        dismiss()
    }
}

private struct ShoppingRow: View {
    @Bindable var item: ShoppingItem
    var showsAisle = false
    var sourceLine: String?
    @AppStorage("useMetricUnits") private var useMetricUnits = false

    var body: some View {
        Button {
            item.isChecked.toggle()
        } label: {
            HStack {
                Image(systemName: item.isChecked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(item.isChecked ? .green : .secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(label)
                        .strikethrough(item.isChecked)
                        .foregroundStyle(item.isChecked ? .secondary : .primary)
                    if let sourceLine {
                        Text(sourceLine)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                if showsAisle {
                    Spacer(minLength: 8)
                    Text(item.aisle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(item.isChecked ? "Checked off" : "Not checked off")
        .accessibilityAddTraits(item.isChecked ? .isSelected : [])
    }

    private var label: String {
        var quantity = item.quantity
        var unit = item.unit

        if useMetricUnits, let currentQuantity = quantity, let currentUnit = unit,
           let converted = UnitConverter.toMetricForDisplay(quantity: currentQuantity, unit: currentUnit) {
            // CK-07: already rounded for display (235 ml, 15 ml, 1.4 l).
            quantity = converted.quantity
            unit = converted.unit
        }

        var parts: [String] = []
        if let quantity {
            parts.append(QuantityFormatter.string(for: quantity, useFractions: !QuantityFormatter.isMetric(unit)))
        }
        if let unit {
            parts.append(L10n.displayUnit(unit, quantity: quantity))
            // Spanish reads "2 tazas de harina".
            if L10n.isSpanish { parts.append("de") }
        }
        parts.append(item.item)
        return parts.joined(separator: " ")
    }
}

/// Title, toolbar and alerts shared by the phone list and the iPad grid.
private struct ShoppingChrome: ViewModifier {
    let items: [ShoppingItem]
    let hasStores: Bool
    @Binding var groupingRaw: String
    @Binding var isManagingStores: Bool
    @Binding var isAddingItem: Bool
    @Binding var isShowingClearConfirmation: Bool
    let clearList: () -> Void
    let clearChecked: () -> Void
    @State private var isRemovingRecipeItems = false
    @State private var isConfirmingClearChecked = false
    @ObservedObject private var sharedList = SharedListSync.shared
    @State private var activeShare: ShareBox?
    @State private var shareError: String?
    @State private var isConfirmingLeaveShare = false

    struct ShareBox: Identifiable {
        let share: CKShare
        var id: String { share.recordID.recordName }
    }

    private func openShareSheet() {
        Task {
            do {
                activeShare = ShareBox(share: try await sharedList.prepareShare())
            } catch let error as SharedListError {
                shareError = error.localizedDescription
            } catch {
                shareError = SharedListSync.describe(error)
            }
        }
    }


    private var checkedCount: Int { items.filter(\.isChecked).count }

    func body(content: Content) -> some View {
        content
        .navigationTitle("Shopping List")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    isAddingItem = true
                } label: {
                    Label("Add Item", systemImage: "plus")
                }
                .keyboardShortcut("n", modifiers: .command)
                .accessibilityIdentifier("shopping-add-item")
            }
            // Fix & Polish 2.2 / 3.11: one "…" menu — store options plus the
            // removal actions (each confirmed), instead of a trash icon and a
            // separate store icon.
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Section {
                        if hasStores {
                            Picker("Group by", selection: $groupingRaw) {
                                ForEach(ShoppingListView.Grouping.allCases) { Text("Group by \($0.label)").tag($0.rawValue) }
                            }
                        }
                        Button {
                            isManagingStores = true
                        } label: {
                            Label("Manage Stores…", systemImage: "storefront")
                        }
                        .accessibilityIdentifier("manage-stores")
                    }
                    // 3.12: shared shopping list (iCloud sharing).
                    Section(sharedList.isSharing && sharedList.participantCount > 1
                            ? String(localized: "Shared with \(sharedList.participantCount - 1) others", comment: "Plural on the count")
                            : "") {
                        if sharedList.role == .participant {
                            Button(role: .destructive) {
                                isConfirmingLeaveShare = true
                            } label: {
                                Label("Leave Shared List…", systemImage: "person.2.slash")
                            }
                            .accessibilityIdentifier("shopping-leave-share")
                        } else {
                            Button {
                                openShareSheet()
                            } label: {
                                Label(sharedList.role == .owner ? "Manage Sharing…" : "Share List…",
                                      systemImage: sharedList.role == .owner ? "person.2.fill" : "person.badge.plus")
                            }
                            .accessibilityIdentifier("shopping-share-list")
                        }
                    }
                    if !items.isEmpty {
                        Section {
                            if checkedCount > 0 {
                                Button {
                                    isConfirmingClearChecked = true
                                } label: {
                                    Label("Clear Checked Items (\(checkedCount))…", systemImage: "checkmark.circle")
                                }
                                .accessibilityIdentifier("shopping-clear-checked")
                            }
                            if items.contains(where: { RecipeItemRemoval.isLinked($0, to: .allRecipes) }) {
                            Button {
                                isRemovingRecipeItems = true
                            } label: {
                                Label("Remove Recipe Items…", systemImage: "book.closed")
                            }
                            .accessibilityIdentifier("shopping-remove-recipe-items")
                        }
                        Button(role: .destructive) {
                            isShowingClearConfirmation = true
                        } label: {
                            Label("Clear List…", systemImage: "trash")
                        }
                        .accessibilityIdentifier("shopping-clear-list")
                        }
                    }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
                .accessibilityIdentifier("shopping-more-menu")
            }
        }
        .recipeItemRemovalDialog(isPresented: $isRemovingRecipeItems, target: .allRecipes, items: items)
        .sheet(item: $activeShare) { box in
            CloudSharingSheet(share: box.share) { activeShare = nil }
                .ignoresSafeArea()
        }
        .alert("Couldn't Share", isPresented: Binding(get: { shareError != nil }, set: { if !$0 { shareError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(shareError ?? "")
        }
        .alert("Leave Shared List?", isPresented: $isConfirmingLeaveShare) {
            Button("Cancel", role: .cancel) {}
            Button("Leave", role: .destructive) { Task { await sharedList.stopSharing() } }
        } message: {
            Text("Your list stays on this device, but it stops syncing with the people you shared it with.")
        }
        .alert("Clear Checked Items?", isPresented: $isConfirmingClearChecked) {
            Button("Cancel", role: .cancel) {}
            Button("Clear Checked", role: .destructive) { clearChecked() }
        } message: {
            Text("This removes the \(checkedCount) items you've checked off. Unchecked items stay on your list.", comment: "Plural on the count")
        }
        .alert("Clear Shopping List?", isPresented: $isShowingClearConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Clear List", role: .destructive) {
                clearList()
            }
        } message: {
            Text("This removes all \(items.count) items from your shopping list, including anything you've already checked off. This can't be undone.", comment: "Plural on the count")
        }
    }
}
