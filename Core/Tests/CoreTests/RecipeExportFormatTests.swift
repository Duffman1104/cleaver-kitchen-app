import Foundation
import Testing
@testable import Core

@Suite("RecipeExportFormat (CK-11)")
struct RecipeExportFormatTests {
    @Test("a backup made before photos were included still decodes")
    func oldBackupDecodes() throws {
        let json = """
        {"exportedAt":"2026-01-02T03:04:05Z","recipes":[{"title":"Chili","servings":4,"tags":[],"isFavorite":false,
         "timesCooked":0,"ingredients":[{"originalText":"1 cup beans","item":"beans"}],"steps":[{"text":"Simmer 1.5 hours"}]}]}
        """
        let document = try RecipeExportDocument.decoder().decode(RecipeExportDocument.self, from: Data(json.utf8))
        #expect(document.recipes.count == 1)
        #expect(document.recipes[0].heroImage == nil)
        #expect(document.formatVersion == nil)
    }

    @Test("photo bytes round-trip through the JSON")
    func photoRoundTrip() throws {
        let photo = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46])
        let recipe = RecipeExport(id: UUID(), title: "Pie", summary: nil, sourceURL: nil, sourceName: nil, videoURL: nil,
                                  servings: 8, prepMinutes: nil, cookMinutes: nil, tags: [], course: nil, isFavorite: false,
                                  timesCooked: 0, rating: nil, personalNotes: nil, ingredients: [], steps: [], heroImage: photo)
        let document = RecipeExportDocument(exportedAt: Date(timeIntervalSince1970: 0), recipes: [recipe],
                                            formatVersion: RecipeExportDocument.currentFormatVersion)
        let data = try RecipeExportDocument.encoder().encode(document)
        let decoded = try RecipeExportDocument.decoder().decode(RecipeExportDocument.self, from: data)
        #expect(decoded.recipes[0].heroImage == photo)
        #expect(decoded.formatVersion == 2)
    }
}
