import CloudKit
import Foundation

/// 3.12: CloudKit layout for the shared shopping list. It sits entirely
/// outside the SwiftData mirror (`CD_*` record types in the default zone),
/// in its own custom zone, so the existing schema is untouched.
public enum SharedListRecord {
    public static let zoneName = "SharedShoppingList"
    public static let recordType = "SharedListItem"
    public static var ownerZoneID: CKRecordZone.ID {
        CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName)
    }

    enum Field {
        static let item = "item", quantity = "quantity", unit = "unit", aisle = "aisle"
        static let isChecked = "isChecked", storeName = "storeName", addedBy = "addedBy"
        static let modifiedAt = "modifiedAt"
    }

    public static func recordID(forKey key: String, zoneID: CKRecordZone.ID) -> CKRecord.ID {
        CKRecord.ID(recordName: SharedListKey.recordName(for: key), zoneID: zoneID)
    }

    /// Writes `value` into `record` (a fresh one, or the server copy so its
    /// change tag is kept).
    public static func apply(_ value: SharedListValue, to record: CKRecord) {
        record[Field.item] = value.item as NSString
        record[Field.quantity] = value.quantity.map { NSNumber(value: $0) }
        record[Field.unit] = value.unit as NSString?
        record[Field.aisle] = value.aisle as NSString
        record[Field.isChecked] = NSNumber(value: value.isChecked ? 1 : 0)
        record[Field.storeName] = value.storeName as NSString?
        record[Field.addedBy] = value.addedBy as NSString?
        record[Field.modifiedAt] = value.modifiedAt as NSDate
    }

    public static func makeRecord(key: String, value: SharedListValue, zoneID: CKRecordZone.ID) -> CKRecord {
        let r = CKRecord(recordType: recordType, recordID: recordID(forKey: key, zoneID: zoneID))
        apply(value, to: r)
        return r
    }

    /// Reads a record back. Returns nil if it isn't a `SharedListItem`, or
    /// if its name doesn't decode to a key.
    public static func decode(_ record: CKRecord) -> (key: String, value: SharedListValue)? {
        guard record.recordType == recordType,
              let key = SharedListKey.key(fromRecordName: record.recordID.recordName),
              let item = record[Field.item] as? String else { return nil }
        let v = SharedListValue(
            item: item,
            quantity: (record[Field.quantity] as? NSNumber)?.doubleValue,
            unit: record[Field.unit] as? String,
            aisle: (record[Field.aisle] as? String) ?? "Other",
            isChecked: ((record[Field.isChecked] as? NSNumber)?.intValue ?? 0) != 0,
            storeName: record[Field.storeName] as? String,
            addedBy: record[Field.addedBy] as? String,
            modifiedAt: (record[Field.modifiedAt] as? Date) ?? .distantPast
        )
        return (key, v)
    }
}
