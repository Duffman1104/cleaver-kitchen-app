import Foundation

/// One recipe's exported shape — everything the user has put into it
/// (course, tags, personal rating/notes) plus its imported content,
/// independent of SwiftData's own storage details so the file is portable
/// and doesn't leak relationship plumbing (`aisle`, `stepIndices`, internal
/// `id`s) that only matters inside this app.
public struct RecipeExport: Codable, Sendable {
    /// Optional (rather than always written) so a file exported before this
    /// field existed still decodes fine — `RecipeBackupImporter` just mints
    /// a fresh id when it's missing. Carrying the real id through lets a
    /// restored recipe relink with any `MealPlanItem`/`ShoppingItem` that
    /// still references it, instead of every restore silently orphaning
    /// those references.
    public var id: UUID?
    public var title: String
    public var summary: String?
    public var sourceURL: URL?
    public var sourceName: String?
    public var videoURL: URL?
    public var servings: Int
    public var prepMinutes: Int?
    public var cookMinutes: Int?
    public var tags: [String]
    public var course: String?
    public var isFavorite: Bool
    public var timesCooked: Int
    public var rating: Int?
    public var personalNotes: String?
    /// Library A–Z override ("A"…"Z" / "#"); absent = automatic. Optional so
    /// older backups decode fine.
    public var filingLetter: String? = nil
    public var ingredients: [RecipeExportIngredient]
    public var steps: [RecipeExportStep]
    /// CK-11: the recipe photo (JPEG bytes, base64 in the JSON). Optional so
    /// backups made before photos were included still restore; older app
    /// versions ignore the key.
    public var heroImage: Data? = nil
}

public struct RecipeExportIngredient: Codable, Sendable {
    public var originalText: String
    public var quantity: Double?
    public var unit: String?
    public var item: String
    public var prep: String?
    public var note: String?
    public var section: String?
}

public struct RecipeExportStep: Codable, Sendable {
    public var text: String
    public var section: String?
}

public struct RecipeExportDocument: Codable, Sendable {
    public var exportedAt: Date
    public var recipes: [RecipeExport]
    /// 2 = photos included (CK-11). Absent in older backups.
    public var formatVersion: Int? = nil

    public init(exportedAt: Date, recipes: [RecipeExport], formatVersion: Int? = nil) {
        self.exportedAt = exportedAt
        self.recipes = recipes
        self.formatVersion = formatVersion
    }

    public static let currentFormatVersion = 2

    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}
