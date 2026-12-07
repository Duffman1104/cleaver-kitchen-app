import Foundation
import Testing
@testable import Core

@Suite("SampleNudgePolicy")
struct SampleNudgePolicyTests {
    private func makeDefaults() -> UserDefaults {
        let name = "SampleNudgePolicyTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func ids(_ menu: SampleDinner.Menu) -> [UUID] { menu.dishes.map(SampleDinner.stableID(for:)) }

    @Test("plans made of sample dishes map to their menu")
    func menuDetection() {
        #expect(SampleDinner.Menu(planDishIDs: ids(.dinner)) == .dinner)
        #expect(SampleDinner.Menu(planDishIDs: ids(.thanksgiving)) == .thanksgiving)
        #expect(SampleDinner.Menu(planDishIDs: Array(ids(.thanksgiving).prefix(2))) == .thanksgiving)
        #expect(SampleDinner.Menu(planDishIDs: ids(.dinner) + [ids(.thanksgiving)[0]]) == .dinner)
        #expect(SampleDinner.Menu(planDishIDs: []) == nil)
        #expect(SampleDinner.Menu(planDishIDs: ids(.dinner) + [UUID()]) == nil, "a user's own recipe means it's not a sample plan")
    }

    @Test("nudge shows at most once per sample menu")
    func oncePerMenu() {
        let p = SampleNudgePolicy(defaults: makeDefaults())
        #expect(p.menuToNudge(afterFinishing: ids(.dinner)) == .dinner)
        p.markShown(.dinner)
        #expect(p.menuToNudge(afterFinishing: ids(.dinner)) == nil)
        #expect(p.menuToNudge(afterFinishing: ids(.thanksgiving)) == .thanksgiving)
        p.markShown(.thanksgiving)
        #expect(p.menuToNudge(afterFinishing: ids(.thanksgiving)) == nil)
        #expect(p.menuToNudge(afterFinishing: [UUID(), UUID()]) == nil)
        p.reset()
        #expect(p.menuToNudge(afterFinishing: ids(.thanksgiving)) == .thanksgiving)
    }
}

@Suite("CookPlanShare")
struct CookPlanShareTests {
    @Test("footer carries the exact text and campaign link")
    func footer() {
        #expect(CookPlanShare.footerText == "Planned with Cleaver Kitchen · Plan yours free:")
        #expect(CookPlanShare.appStoreURL.absoluteString == "https://apps.apple.com/app/apple-store/id6812535127?pt=129464690&ct=tg-share&mt=8")
        #expect(CookPlanShare.footerLine.hasSuffix("ct=tg-share&mt=8"))
        let items = URLComponents(url: CookPlanShare.appStoreURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.first { $0.name == "ct" }?.value == "tg-share")
        #expect(items.first { $0.name == "pt" }?.value == "129464690")
    }

    @Test("titles and file names")
    func titles() {
        #expect(CookPlanShare.title(dishIDs: SampleDinner.Menu.thanksgiving.dishes.map(SampleDinner.stableID(for:))) == "Thanksgiving Dinner")
        #expect(CookPlanShare.title(dishIDs: [UUID(), UUID()]) == "Cook Together Plan")
        #expect(CookPlanShare.fileBaseName(title: "Thanksgiving Dinner") == "Thanksgiving Dinner – Cook Plan")
        #expect(CookPlanShare.fileBaseName(title: "Cook Together Plan") == "Cleaver Cook Plan")
        #expect(CookPlanShare.fileBaseName(title: "A/B: test?") == "AB test – Cook Plan")
    }

    @Test("short plan fits on one page")
    func onePage() {
        let pages = CookPlanShare.paginate(rowHeights: Array(repeating: 50, count: 8), firstPageCapacity: 500, pageCapacity: 700)
        #expect(pages == [0..<8])
    }

    @Test("long plan spans pages, rows kept whole and in order")
    func multiPage() {
        let heights = Array(repeating: 60.0, count: 40)
        let pages = CookPlanShare.paginate(rowHeights: heights, firstPageCapacity: 480, pageCapacity: 660)
        #expect(pages.first == 0..<8)
        #expect(pages[1] == 8..<19)
        #expect(pages.flatMap { Array($0) } == Array(0..<40))
        for page in pages.dropFirst() {
            #expect(page.map { heights[$0] }.reduce(0, +) <= 660)
        }
        #expect(pages.count == 4)
    }

    @Test("oversized row gets its own page; empty plan is one empty page")
    func edgeCases() {
        let pages = CookPlanShare.paginate(rowHeights: [100, 900, 100], firstPageCapacity: 500, pageCapacity: 600)
        #expect(pages == [0..<1, 1..<2, 2..<3])
        #expect(CookPlanShare.paginate(rowHeights: [], firstPageCapacity: 500, pageCapacity: 600) == [0..<0])
    }
}
