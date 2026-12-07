import Foundation

/// Parses schema.org's ISO 8601 durations ("PT20M", "PT1H15M", "P0DT0H45M0S")
/// into whole minutes. Recipe sites are inconsistent about which components
/// they include, so every component is optional.
public enum ISO8601Duration {
    private static let pattern = try! NSRegularExpression(
        pattern: #"^P(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+(?:\.\d+)?)S)?)?$"#
    )

    public static func minutes(from string: String?) -> Int? {
        guard let string, !string.isEmpty else { return nil }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        guard let match = pattern.firstMatch(in: trimmed, range: range) else { return nil }

        func group(_ index: Int) -> Double {
            guard let r = Range(match.range(at: index), in: trimmed) else { return 0 }
            return Double(trimmed[r]) ?? 0
        }

        let days = group(1)
        let hours = group(2)
        let mins = group(3)
        let secs = group(4)

        // A bare "P" or "PT" with no components isn't a real duration.
        if match.range(at: 1).location == NSNotFound,
           match.range(at: 2).location == NSNotFound,
           match.range(at: 3).location == NSNotFound,
           match.range(at: 4).location == NSNotFound {
            return nil
        }

        let totalMinutes = days * 24 * 60 + hours * 60 + mins + secs / 60
        return Int(totalMinutes.rounded())
    }
}
