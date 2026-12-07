import XCTest
@testable import Core

final class LibrarySortingTests: XCTestCase {
    struct R { let t: String; let cooked: Date?; let created: Date; let mins: Int? }

    func testRecentlyCooked() {
        let d = Date(timeIntervalSince1970: 1000)
        let items = [R(t: "a", cooked: nil, created: d, mins: nil),
                     R(t: "b", cooked: d.addingTimeInterval(10), created: d, mins: nil),
                     R(t: "c", cooked: d.addingTimeInterval(50), created: d, mins: nil),
                     R(t: "d", cooked: nil, created: d.addingTimeInterval(5), mins: nil)]
        XCTAssertEqual(LibrarySorting.recentlyCooked(items, lastCooked: \.cooked, created: \.created).map(\.t), ["c", "b", "d", "a"])
    }

    func testCookTime() {
        let d = Date()
        let items = [R(t: "Zed", cooked: nil, created: d, mins: nil), R(t: "slow", cooked: nil, created: d, mins: 90),
                     R(t: "fast", cooked: nil, created: d, mins: 15), R(t: "Abe", cooked: nil, created: d, mins: nil)]
        XCTAssertEqual(LibrarySorting.cookTime(items, minutes: \.mins, title: \.t).map(\.t), ["fast", "slow", "Abe", "Zed"])
        XCTAssertNil(LibrarySorting.totalMinutes(prep: nil, cook: nil))
        XCTAssertEqual(LibrarySorting.totalMinutes(prep: 10, cook: nil), 10)
    }
}
