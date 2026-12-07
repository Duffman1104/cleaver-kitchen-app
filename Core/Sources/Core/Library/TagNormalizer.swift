import Foundation

/// 2.4.0 (Fix & Polish 1.2): tags are always single, trimmed, case-deduped
/// values. Some sites ship `keywords` as an array whose element is itself a
/// comma-joined string ("American, Christmas, Breakfast"), which used to land
/// as one giant tag chip.
public enum TagNormalizer {
    /// Longest tag we keep; anything longer is almost certainly a sentence.
    public static let maxLength = 40

    public static func normalize(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for value in raw {
            for piece in value.split(whereSeparator: { $0 == "," || $0 == ";" || $0 == "|" || $0 == "\n" }) {
                let tag = piece.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !tag.isEmpty, tag.count <= maxLength else { continue }
                let key = tag.lowercased()
                if seen.insert(key).inserted { result.append(tag) }
            }
        }
        return result
    }
}
