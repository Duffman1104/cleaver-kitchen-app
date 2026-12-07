import Foundation
import Testing
@testable import Core

/// Deterministic RNG so tests can assert exact picks instead of just
/// membership, wherever the scenario doesn't leave a real tie to break.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

@Suite("MealPlanSuggester")
struct MealPlanSuggesterTests {
    let suggester = MealPlanSuggester()

    private func candidate(_ title: String, tags: [String] = [], course: RecipeCourse, isFavorite: Bool = false) -> MealPlanCandidate {
        MealPlanCandidate(id: UUID(), title: title, tags: tags, course: course, isFavorite: isFavorite)
    }

    @Test("no recipes tagged for a course means no suggestion for it")
    func noCandidatesForCourse() {
        var rng = SeededGenerator(state: 1)
        let candidates = [candidate("Pie", course: .dessert)]
        #expect(suggester.suggest(course: .side, from: candidates, using: &rng) == nil)
    }

    @Test("a favorited recipe is chosen over a non-favorited one in the same course")
    func favoritesPreferred() {
        var rng = SeededGenerator(state: 42)
        let notFavorited = candidate("Weeknight Pasta", course: .main, isFavorite: false)
        let favorited = candidate("Sunday Roast", course: .main, isFavorite: true)
        let picked = suggester.suggest(course: .main, from: [notFavorited, favorited], using: &rng)
        #expect(picked?.id == favorited.id)
    }

    @Test("pairing prefers a candidate sharing a tag with the reference dish")
    func tagOverlapPreferred() {
        var rng = SeededGenerator(state: 7)
        let unrelatedSide = candidate("Caprese Salad", tags: ["Italian"], course: .side)
        let matchingSide = candidate("Mexican Rice", tags: ["Mexican"], course: .side)
        let picked = suggester.suggest(course: .side, from: [unrelatedSide, matchingSide], pairingWithTags: ["Mexican"], using: &rng)
        #expect(picked?.id == matchingSide.id)
    }

    @Test("excluded ids are never picked, even when they're the only favorite")
    func excludedIDsAreSkipped() {
        var rng = SeededGenerator(state: 3)
        let favorite = candidate("Sunday Roast", course: .main, isFavorite: true)
        let fallback = candidate("Weeknight Pasta", course: .main, isFavorite: false)
        let picked = suggester.suggest(course: .main, from: [favorite, fallback], excluding: [favorite.id], using: &rng)
        #expect(picked?.id == fallback.id)
    }

    @Test("a candidate from a different course is never picked")
    func courseFilterIsRespected() {
        var rng = SeededGenerator(state: 9)
        let dessert = candidate("Pie", course: .dessert)
        #expect(suggester.suggest(course: .side, from: [dessert], using: &rng) == nil)
    }

    @Test("no tag overlap at all still returns a pick from the whole eligible pool")
    func noOverlapFallsBackToWholePool() {
        var rng = SeededGenerator(state: 11)
        let sideA = candidate("Caprese Salad", tags: ["Italian"], course: .side)
        let sideB = candidate("Garlic Bread", tags: ["Italian"], course: .side)
        let picked = suggester.suggest(course: .side, from: [sideA, sideB], pairingWithTags: ["Mexican"], using: &rng)
        #expect(picked != nil)
        #expect([sideA.id, sideB.id].contains(picked!.id))
    }
}
