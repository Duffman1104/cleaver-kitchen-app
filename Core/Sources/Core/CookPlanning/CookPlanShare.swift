import Foundation

/// 2.3.1 "Share Plan": the text and layout rules for a shared Cook Together
/// timeline (PDF / image). Drawing lives in the app (ImageRenderer); this is
/// the testable part.
public enum CookPlanShare {
    public static let footerText = "Planned with Cleaver Kitchen · Plan yours free:"
    /// App Store link with the "tg-share" campaign token.
    public static let appStoreURL = URL(string: "https://apps.apple.com/app/apple-store/id6812535127?pt=129464690&ct=tg-share&mt=8")!
    public static var footerLine: String { "\(footerText) \(appStoreURL.absoluteString)" }

    /// US Letter in points (AirPrint scales it for A4).
    public static let pageWidth: Double = 612
    public static let pageHeight: Double = 792
    public static let margin: Double = 40
    /// Space reserved at the bottom of every page for the footer.
    public static let footerHeight: Double = 44

    /// Heading for the shared plan: the sample menu's name, or a generic one.
    public static func title(dishIDs: [UUID]) -> String {
        SampleDinner.Menu(planDishIDs: dishIDs)?.title ?? "Cook Together Plan"
    }

    /// File name without extension, e.g. "Thanksgiving Dinner – Cook Plan".
    public static func fileBaseName(title: String) -> String {
        let cleaned = title.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty || cleaned == "Cook Together Plan" ? "Cleaver Cook Plan" : "\(cleaned) – Cook Plan"
    }

    /// Splits rows of the given heights into pages. The first page has
    /// `firstPageCapacity` points for rows (below the plan header), later
    /// pages `pageCapacity`. Rows are never split; a row taller than a page
    /// gets a page to itself. Every row lands on exactly one page, in order.
    public static func paginate(rowHeights: [Double], firstPageCapacity: Double, pageCapacity: Double) -> [Range<Int>] {
        guard !rowHeights.isEmpty else { return [0..<0] }
        var pages: [Range<Int>] = []
        var start = 0
        var used = 0.0
        var capacity = firstPageCapacity
        for (index, height) in rowHeights.enumerated() {
            if index > start, used + height > capacity {
                pages.append(start..<index)
                start = index
                used = 0
                capacity = pageCapacity
            }
            used += height
        }
        pages.append(start..<rowHeights.count)
        return pages
    }
}
