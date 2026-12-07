import Foundation
import SwiftData
import Testing
@testable import Core

@Suite("ShoppingStores")
struct ShoppingStoresTests {
    private let kroger = ShoppingStore(name: "Kroger", sortOrder: 0, createdAt: Date(timeIntervalSince1970: 100))
    private let costco = ShoppingStore(name: "Costco", sortOrder: 1, createdAt: Date(timeIntervalSince1970: 200))

    private func item(_ name: String, aisle: String = "Other", store: ShoppingStore? = nil, checked: Bool = false) -> ShoppingItem {
        ShoppingItem(item: name, aisle: aisle, isChecked: checked, storeID: store?.id)
    }

    @Test("names are cleaned and validated")
    func names() {
        #expect(ShoppingStores.cleanName("  Trader   Joe's \n") == "Trader Joe's")
        #expect(ShoppingStores.cleanName(String(repeating: "x", count: 80)).count == ShoppingStores.maxNameLength)
        #expect(ShoppingStores.problem(withName: "  ", existing: []) != nil)
        #expect(ShoppingStores.problem(withName: "any STORE", existing: []) != nil)
        #expect(ShoppingStores.problem(withName: "kroger ", existing: [kroger]) != nil)
        #expect(ShoppingStores.problem(withName: "Kroger", existing: [kroger], excluding: kroger.id) == nil, "renaming may keep its own name")
        #expect(ShoppingStores.problem(withName: "Aldi", existing: [kroger, costco]) == nil)
    }

    @Test("existing and unassigned items fall under Any store")
    func anyStoreDefault() {
        let legacy = item("milk") // pre-2.3.1 row: storeID nil
        let orphan = ShoppingItem(item: "eggs", storeID: UUID()) // store deleted / not synced yet
        let sections = ShoppingStores.sections(items: [legacy, orphan], stores: [kroger])
        #expect(sections.count == 1)
        #expect(sections[0].storeID == nil)
        #expect(sections[0].title == "Any store")
        #expect(Set(sections[0].items.map(\.item)) == ["milk", "eggs"])
    }

    @Test("grouped by store in store order, Any store last, empty stores hidden")
    func grouping() {
        let aldi = ShoppingStore(name: "Aldi", sortOrder: 2)
        let items = [item("paper towels", store: costco), item("apples", aisle: "Produce", store: kroger),
                     item("bread", aisle: "Bakery", store: kroger), item("salt")]
        let sections = ShoppingStores.sections(items: items, stores: [costco, aldi, kroger])
        #expect(sections.map(\.title) == ["Kroger", "Costco", "Any store"])
        #expect(sections[0].items.map(\.item) == ["apples", "bread"], "store-walk aisle order within a store (2.4.0)")
    }

    @Test("checked items sink to the bottom of their store")
    func checkedLast() {
        let items = [item("a", aisle: "A", store: kroger, checked: true), item("b", aisle: "B", store: kroger)]
        #expect(ShoppingStores.sections(items: items, stores: [kroger])[0].items.map(\.item) == ["b", "a"])
    }

    @Test("filtering to one store shows it plus Any store items")
    func filter() {
        let items = [item("tp", store: costco), item("apples", store: kroger), item("salt")]
        let krogerOnly = ShoppingStores.sections(items: items, stores: [kroger, costco], filter: .store(kroger.id))
        #expect(krogerOnly.map(\.title) == ["Kroger", "Any store"])
        #expect(!krogerOnly.flatMap(\.items).contains { $0.item == "tp" })
        let aldi = ShoppingStore(name: "Aldi", sortOrder: 5)
        let empty = ShoppingStores.sections(items: [item("tp", store: costco)], stores: [kroger, costco, aldi], filter: .store(aldi.id))
        #expect(empty.map(\.title) == ["Aldi"], "the chosen store's heading shows even when empty")
        #expect(empty[0].items.isEmpty)
        #expect(ShoppingStores.validated(.store(UUID()), stores: [kroger]) == .allStores)
        #expect(ShoppingStores.validated(.store(kroger.id), stores: [kroger]) == .store(kroger.id))
    }

    @Test("same-name stores from two devices: oldest kept")
    func duplicates() {
        let krogerFromIPad = ShoppingStore(name: "kroger ", sortOrder: 0, createdAt: Date(timeIntervalSince1970: 500))
        let pairs = ShoppingStores.duplicates(in: [krogerFromIPad, costco, kroger])
        #expect(pairs.count == 1)
        #expect(pairs[0].extra === krogerFromIPad)
        #expect(pairs[0].keeper === kroger)
    }

    @Test("SyncDeduper merges duplicate stores and moves their items")
    func dedupeInStore() throws {
        let container = try ModelContainer(for: SharedModelContainer.schema,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let context = ModelContext(container)
        let keep = ShoppingStore(name: "Costco", createdAt: Date(timeIntervalSince1970: 1))
        let extra = ShoppingStore(name: "COSTCO", createdAt: Date(timeIntervalSince1970: 2))
        context.insert(keep)
        context.insert(extra)
        let moved = ShoppingItem(item: "rice", storeID: extra.id)
        let untouched = ShoppingItem(item: "milk")
        context.insert(moved)
        context.insert(untouched)
        try context.save()
        let result = try SyncDeduper.run(in: context)
        #expect(result.mergedStores == 1)
        let stores = try context.fetch(FetchDescriptor<ShoppingStore>())
        #expect(stores.map(\.id) == [keep.id])
        #expect(moved.storeID == keep.id)
        #expect(untouched.storeID == nil)
        #expect(try SyncDeduper.run(in: context).changed == false)
    }
}

/// A 2.3.0 store (ShoppingItem without storeID, no ShoppingStore) opens
/// with the 2.3.1 schema: lightweight migration, rows kept, storeID nil.
@Suite("2.3.1 shopping store migration")
struct ShoppingStoreMigrationTests {
    enum V230 {
        @Model
        final class ShoppingItem {
            var item: String = ""
            var quantity: Double?
            var unit: String?
            var aisle: String = "Other"
            var isChecked: Bool = false
            var sourceRecipeIDs: [UUID] = []
            var isManual: Bool = false
            init(item: String, aisle: String, isChecked: Bool) {
                self.item = item
                self.aisle = aisle
                self.isChecked = isChecked
            }
        }
    }

    @Test("existing items survive and land in Any store")
    func migrates() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("migr-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("Cleaver.sqlite")
        do {
            let old = try ModelContainer(for: Schema([V230.ShoppingItem.self]),
                                         configurations: ModelConfiguration(schema: Schema([V230.ShoppingItem.self]), url: url, cloudKitDatabase: .none))
            let context = ModelContext(old)
            context.insert(V230.ShoppingItem(item: "milk", aisle: "Dairy", isChecked: false))
            context.insert(V230.ShoppingItem(item: "flour", aisle: "Baking", isChecked: true))
            try context.save()
        }
        let new = try ModelContainer(for: SharedModelContainer.schema,
                                     configurations: ModelConfiguration(schema: SharedModelContainer.schema, url: url, cloudKitDatabase: .none))
        let context = ModelContext(new)
        let items = try context.fetch(FetchDescriptor<ShoppingItem>(sortBy: [SortDescriptor(\.item)]))
        #expect(items.map(\.item) == ["flour", "milk"])
        #expect(items.allSatisfy { $0.storeID == nil })
        #expect(items.first?.isChecked == true)
        #expect(try context.fetch(FetchDescriptor<ShoppingStore>()).isEmpty)
        let sections = ShoppingStores.sections(items: items, stores: [])
        #expect(sections.map(\.title) == ["Any store"])
        // New stores and assignments save fine on the migrated store.
        let store = ShoppingStore(name: "Kroger")
        context.insert(store)
        items[0].storeID = store.id
        try context.save()
    }
}
