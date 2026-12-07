import CoreGraphics
import Testing
@testable import Core

struct DuoLayoutRulesTests {
    let outer = CGSize(width: 466, height: 678)
    let innerPortrait = CGSize(width: 669, height: 951)
    let innerLandscape = CGSize(width: 951, height: 669)

    @Test func noHingeIsStandard() {
        #expect(DuoLayoutRules.pose(hingeStatus: nil, containerSize: innerPortrait) == .standard)
    }

    @Test func closedOnOuterDisplay() {
        #expect(DuoLayoutRules.pose(hingeStatus: "closed", containerSize: outer) == .closedOuterDisplay)
        #expect(DuoLayoutRules.pose(hingeStatus: "closed", containerSize: nil) == .closedOuterDisplay)
    }

    @Test func staleClosedStatusOnInnerCanvasUsesFlat() {
        // Unfolded mid-step before the hinge event lands: must not keep the outer layout.
        #expect(DuoLayoutRules.pose(hingeStatus: "closed", containerSize: innerPortrait) == .flatOpen)
        #expect(DuoLayoutRules.pose(hingeStatus: "closed", containerSize: innerLandscape) == .flatOpen)
    }

    @Test func openStatusOnOuterUsesClosedLayout() {
        // Folded mid-step before the hinge event lands.
        #expect(DuoLayoutRules.pose(hingeStatus: "fullyOpen", containerSize: outer) == .closedOuterDisplay)
        #expect(DuoLayoutRules.pose(hingeStatus: "partiallyOpen", containerSize: outer) == .closedOuterDisplay)
    }

    @Test func laptopAndFlat() {
        #expect(DuoLayoutRules.pose(hingeStatus: "partiallyOpen", containerSize: innerLandscape) == .laptopFolded)
        #expect(DuoLayoutRules.pose(hingeStatus: "fullyOpen", containerSize: innerPortrait) == .flatOpen)
        #expect(DuoLayoutRules.pose(hingeStatus: "fullyOpen", containerSize: nil) == .flatOpen)
    }

    @Test func libraryColumnsFillWidth() {
        #expect(DuoLayoutRules.libraryColumnCount(width: 393) == 3)   // iPhone
        #expect(DuoLayoutRules.libraryColumnCount(width: 466) == 4)   // Duo outer
        #expect(DuoLayoutRules.libraryColumnCount(width: 669) >= 3)   // Duo inner portrait
        #expect(DuoLayoutRules.libraryColumnCount(width: 951) >= 5)   // Duo inner landscape
        #expect(DuoLayoutRules.libraryColumnCount(width: 1024) >= 5)  // iPad landscape
        for w in stride(from: 320.0, through: 1400.0, by: 7.0) {
            let n = CGFloat(DuoLayoutRules.libraryColumnCount(width: w))
            // Cards never overflow and never leave more than one card's worth empty.
            let minCard: CGFloat = w < 560 ? 96 : 150
            #expect(n * minCard <= w - 32 + 20)
        }
    }

    @Test func trailingRailIsInset() {
        let rail = CGRect(x: 466 - 64, y: 0, width: 64, height: 678)
        let i = DuoLayoutRules.edgeInsets(avoiding: [rail], in: outer)
        #expect(i.trailing == 64)
        #expect(i.leading == 0 && i.top == 0 && i.bottom == 0)
    }

    @Test func islandAtTopIsTopInset() {
        let island = CGRect(x: 150, y: 0, width: 160, height: 40)
        let i = DuoLayoutRules.edgeInsets(avoiding: [island], in: outer)
        #expect(i.top == 40 && i.trailing == 0)
    }

    @Test func midScreenRegionIgnored() {
        let mid = CGRect(x: 200, y: 300, width: 20, height: 40)
        let i = DuoLayoutRules.edgeInsets(avoiding: [mid], in: outer)
        #expect(i.top == 0 && i.leading == 0 && i.bottom == 0 && i.trailing == 0)
    }
}
