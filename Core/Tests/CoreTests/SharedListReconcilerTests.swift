import Foundation
import Testing
@testable import Core

@Suite struct SharedListReconcilerTests {
    let t0 = Date(timeIntervalSince1970: 1000)
    func v(_ item: String, checked: Bool = false, qty: Double? = nil, at: TimeInterval = 1000) -> SharedListValue {
        SharedListValue(item: item, quantity: qty, isChecked: checked, modifiedAt: Date(timeIntervalSince1970: at))
    }

    @Test func keyNormalizes() {
        #expect(SharedListKey.key(for: "  Jalapeño   Peppers ") == "jalapeno peppers")
        let name = SharedListKey.recordName(for: "crème fraîche")
        let ascii = name.allSatisfy { $0.isASCII }
        #expect(ascii)
        #expect(SharedListKey.key(fromRecordName: name) == "crème fraîche")
        #expect(SharedListKey.key(fromRecordName: "bogus") == nil)
    }

    @Test func firstShareUploadsEverything() {
        let p = SharedListReconciler.plan(local: ["a": v("a"), "b": v("b")], baseline: [:], remote: [:])
        #expect(Set(p.upload.keys) == ["a", "b"])
        #expect(p.applyLocal.isEmpty && p.deleteLocal.isEmpty && p.deleteRemote.isEmpty)
        #expect(p.newBaseline.count == 2)
    }

    @Test func joiningMergesBothLists() {
        let p = SharedListReconciler.plan(local: ["a": v("a")], baseline: [:], remote: ["b": v("b")])
        #expect(Set(p.upload.keys) == ["a"])
        #expect(Set(p.applyLocal.keys) == ["b"])
    }

    @Test func remoteEditApplies() {
        let p = SharedListReconciler.plan(local: ["a": v("a")], baseline: ["a": v("a")], remote: ["a": v("a", qty: 2)])
        #expect(p.applyLocal["a"]?.quantity == 2)
        #expect(p.upload.isEmpty)
    }

    @Test func localDeletePropagates() {
        let p = SharedListReconciler.plan(local: [:], baseline: ["a": v("a")], remote: ["a": v("a")])
        #expect(p.deleteRemote == ["a"])
        #expect(p.newBaseline["a"] == nil)
    }

    @Test func remoteDeletePropagates() {
        let p = SharedListReconciler.plan(local: ["a": v("a")], baseline: ["a": v("a")], remote: [:])
        #expect(p.deleteLocal == ["a"])
    }

    @Test func editBeatsDelete() {
        let p = SharedListReconciler.plan(local: ["a": v("a", qty: 3)], baseline: ["a": v("a")], remote: [:])
        #expect(p.upload["a"]?.quantity == 3)
        #expect(p.deleteLocal.isEmpty)
    }

    @Test func conflictLaterWinsButCheckedSticks() {
        let p = SharedListReconciler.plan(local: ["a": v("a", checked: true, qty: 1, at: 1100)],
                                          baseline: ["a": v("a")],
                                          remote: ["a": v("a", qty: 5, at: 1200)])
        let w = p.newBaseline["a"]
        #expect(w?.quantity == 5)
        #expect(w?.isChecked == true)
        #expect(p.upload["a"] != nil && p.applyLocal["a"] != nil)
    }

    @Test func identicalEditsAreQuiet() {
        let p = SharedListReconciler.plan(local: ["a": v("a", checked: true, at: 1100)], baseline: ["a": v("a")],
                                          remote: ["a": v("a", checked: true, at: 1200)])
        #expect(p.upload.isEmpty && p.applyLocal.isEmpty)
    }

    @Test func steadyStateIsNoOp() {
        let p = SharedListReconciler.plan(local: ["a": v("a")], baseline: ["a": v("a")], remote: ["a": v("a")])
        var expected = SharedListPlan()
        expected.newBaseline = ["a": v("a")]
        #expect(p == expected)
    }
}

import CloudKit
@Suite struct SharedListRecordTests {
    @Test func roundTrip() {
        let zone = SharedListRecord.ownerZoneID
        let value = SharedListValue(item: "Crème fraîche", quantity: 1.5, unit: "cup", aisle: "Dairy & Eggs",
                                    isChecked: true, storeName: "Costco", addedBy: "Sample User",
                                    modifiedAt: Date(timeIntervalSince1970: 5))
        let r = SharedListRecord.makeRecord(key: SharedListKey.key(for: value.item), value: value, zoneID: zone)
        #expect(r.recordType == "SharedListItem")
        #expect(r.recordID.zoneID.zoneName == "SharedShoppingList")
        let back = SharedListRecord.decode(r)
        #expect(back?.key == "creme fraiche")
        #expect(back?.value == value)
    }

    @Test func optionalsStayNil() {
        let r = SharedListRecord.makeRecord(key: "salt", value: SharedListValue(item: "salt"), zoneID: SharedListRecord.ownerZoneID)
        let back = SharedListRecord.decode(r)?.value
        #expect(back?.quantity == nil && back?.unit == nil && back?.storeName == nil)
    }

    @Test func foreignRecordIgnored() {
        let r = CKRecord(recordType: "CD_ShoppingItem")
        #expect(SharedListRecord.decode(r) == nil)
    }
}
