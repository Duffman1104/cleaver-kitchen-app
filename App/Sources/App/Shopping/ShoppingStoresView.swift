import Core
import SwiftData
import SwiftUI

/// 2.3.1: Manage Stores — add, rename, reorder and delete the stores the
/// shopping list can be split between. "Any store" is built in. Deleting a
/// store moves its items to Any store. Syncs through iCloud like the list.
struct ShoppingStoresView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var storeRecords: [ShoppingStore]
    @Query private var items: [ShoppingItem]
    @State private var isAdding = false
    @State private var renaming: ShoppingStore?
    @State private var pendingDelete: ShoppingStore?

    private var stores: [ShoppingStore] { ShoppingStores.ordered(storeRecords) }
    private var manager: ShoppingListManager { ShoppingListManager(modelContext: modelContext) }

    private func count(_ storeID: UUID?) -> Int {
        items.filter { ShoppingStores.effectiveStoreID(of: $0, stores: stores) == storeID }.count
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent {
                        Text("\(count(nil))").monospacedDigit()
                    } label: {
                        Label(ShoppingStores.localizedAnyStoreName, systemImage: "cart")
                    }
                    .accessibilityIdentifier("store-row-any")
                } footer: {
                    Text("Items you haven't assigned, or that you can buy anywhere. They show with every store.")
                }
                Section {
                    ForEach(stores) { store in
                        Button {
                            renaming = store
                        } label: {
                            LabeledContent {
                                Text("\(count(store.id))").monospacedDigit()
                            } label: {
                                Label(store.name, systemImage: "storefront")
                            }
                        }
                        .foregroundStyle(.primary)
                        .accessibilityIdentifier("store-row-\(store.name)")
                        .accessibilityHint("Renames the store")
                        .swipeActions {
                            Button(role: .destructive) { pendingDelete = store } label: { Label("Delete", systemImage: "trash") }
                        }
                        .contextMenu {
                            Button { renaming = store } label: { Label("Rename", systemImage: "pencil") }
                            Button(role: .destructive) { pendingDelete = store } label: { Label("Delete", systemImage: "trash") }
                        }
                    }
                    .onMove { from, to in
                        var reordered = stores
                        reordered.move(fromOffsets: from, toOffset: to)
                        try? manager.reorder(reordered)
                    }
                    Button {
                        isAdding = true
                    } label: {
                        Label("Add Store", systemImage: "plus")
                    }
                    .accessibilityIdentifier("add-store")
                } header: {
                    Text("Your stores")
                } footer: {
                    Text("Split one list between stores like Kroger and Costco, then shop one store at a time. Long-press or swipe an item on the list to choose its store.")
                }
            }
            .navigationTitle("Stores")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("stores-done") }
                if stores.count > 1 {
                    ToolbarItem(placement: .topBarLeading) { EditButton() }
                }
            }
            .sheet(isPresented: $isAdding) {
                NewStoreSheet { try manager.createStore(named: $0) }
            }
            .sheet(item: $renaming) { store in
                NewStoreSheet(title: "Rename Store", initialName: store.name, actionTitle: "Save") {
                    try manager.rename(store, to: $0)
                }
            }
            .alert("Delete \u{201C}\(pendingDelete?.name ?? "")\u{201D}?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })) {
                Button("Cancel", role: .cancel) {}
                Button("Delete Store", role: .destructive) {
                    if let store = pendingDelete { try? manager.delete(store) }
                }
            } message: {
                Text("Its items stay on your list under \(ShoppingStores.localizedAnyStoreName).")
            }
        }
    }
}

/// Name entry for a new (or renamed) store, with inline validation.
struct NewStoreSheet: View {
    var title: LocalizedStringKey = "New Store"
    var initialName = ""
    var actionTitle: LocalizedStringKey = "Add"
    let onSave: (String) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var problem: String?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Store name, e.g. Costco", text: $name)
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit(save)
                        .accessibilityIdentifier("store-name-field")
                } footer: {
                    if let problem {
                        Text(problem).foregroundStyle(.red).accessibilityIdentifier("store-name-problem")
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(actionTitle, action: save)
                        .disabled(ShoppingStores.cleanName(name).isEmpty)
                        .accessibilityIdentifier("store-name-save")
                }
            }
            .onAppear {
                if name.isEmpty { name = initialName }
                focused = true
            }
        }
        .presentationDetents([.medium])
    }

    private func save() {
        do {
            try onSave(name)
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}
