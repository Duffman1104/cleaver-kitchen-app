import Foundation

/// 2.5.0 Siri: turns what someone said ("milk and eggs", "2 lemons, bread")
/// into individual shopping-list entries. Pure and unit tested; the App
/// Intent in the app target does the SwiftData write.
public struct VoiceListEntry: Sendable, Equatable {
    public var item: String
    public var quantity: Double?
    public init(item: String, quantity: Double? = nil) {
        self.item = item
        self.quantity = quantity
    }
}

public enum VoiceListParser {
    private static let numberWords: [String: Double] = [
        "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
        "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11,
        "twelve": 12, "a dozen": 12, "dozen": 12, "half a dozen": 6,
    ]

    /// Splits on commas, "and", "&", "plus" and newlines. A leading number
    /// ("2", "two", "a dozen") becomes the quantity. Duplicates within one
    /// utterance are combined (quantities summed when both have one).
    /// `defaultQuantity` (the intent's explicit quantity) applies only when
    /// a single item was spoken.
    public static func parse(_ raw: String, defaultQuantity: Double? = nil, known: [String] = []) -> [VoiceListEntry] {
        let vocab = GroceryVocabulary.commonKeys.union(GroceryVocabulary.keys(for: known))
        var text = " " + raw.lowercased().replacingOccurrences(of: "\u{2019}", with: "'") + " "
        for sep in [" and ", " & ", " plus ", " n ", " 'n' ", " 'n ", " with ", " also ", " then ", "\n", ";"] {
            text = text.replacingOccurrences(of: sep, with: ",")
        }
        var result: [VoiceListEntry] = []
        for piece in text.split(separator: ",").flatMap({ segment(String($0), vocab: vocab) }) {
            var name = piece.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            guard !name.isEmpty else { continue }
            var qty: Double?
            var matchedWord: String?
            // Longest number-word phrases first.
            for word in numberWords.keys.sorted(by: { $0.count > $1.count }) where name.hasPrefix(word + " ") {
                qty = numberWords[word]
                matchedWord = word
                name = String(name.dropFirst(word.count + 1))
                break
            }
            if qty == nil, let first = name.split(separator: " ").first, let n = Double(first), name.count > first.count {
                qty = n
                name = String(name.dropFirst(first.count + 1))
            }
            if name.hasPrefix("of ") { name = String(name.dropFirst(3)) }
            name = name.trimmingCharacters(in: .whitespaces)
            // "some milk" / "more eggs" → just the item, no quantity.
            for filler in ["some ", "more ", "the "] where name.hasPrefix(filler) {
                name = String(name.dropFirst(filler.count))
            }
            guard !name.isEmpty else { continue }
            // Bare articles ("a"/"an") aren't really a count the user wants listed.
            if matchedWord == "a" || matchedWord == "an" { qty = nil }
            if let i = result.firstIndex(where: { $0.item == name }) {
                if let q = qty { result[i].quantity = (result[i].quantity ?? 0) + q }
            } else {
                result.append(VoiceListEntry(item: name, quantity: qty))
            }
        }
        if result.count == 1, result[0].quantity == nil, let d = defaultQuantity, d > 0 {
            result[0].quantity = d
        }
        return result
    }

    /// Splits a comma-less run like "milk butter eggs" or "2 lemons 3 onions
    /// almond milk" into items. Known grocery phrases (longest match, up to
    /// 3 words) are items; unknown words directly before a known one are
    /// treated as its description ("whole wheat bread", "organic eggs");
    /// a number starts a new item. A chunk with no known words at all is left
    /// whole ("coca cola" stays one item even if it weren't in the list).
    static func segment(_ chunk: String, vocab: Set<String>) -> [String] {
        let words = chunk.split(separator: " ").map(String.init).filter { !$0.isEmpty }
            .flatMap { GroceryVocabulary.splitCompound($0.trimmingCharacters(in: .punctuationCharacters), vocab: vocab) ?? [$0] }
        guard words.count > 1 else { return [chunk] }
        let numberish: (String) -> Bool = { Double($0) != nil || numberWords[$0] != nil }
        func strip(_ w: String) -> String { w.trimmingCharacters(in: .punctuationCharacters) }
        var items: [[String]] = []
        var pending: [String] = []       // unknown words + a leading quantity
        var sawKnown = false
        var i = 0
        while i < words.count {
            let w = strip(words[i])
            // A count starts a new item; flush any dangling unknown words first.
            if numberish(w), pending.contains(where: { !numberish(strip($0)) }) {
                items.append(pending); pending = []
            }
            var matched = 0
            for n in stride(from: min(3, words.count - i), through: 1, by: -1) {
                let phrase = words[i..<(i + n)].map(strip).joined(separator: " ")
                if vocab.contains(GroceryVocabulary.key(phrase)) { matched = n; break }
            }
            if matched > 0, !numberish(w) || matched > 1 {
                sawKnown = true
                items.append(pending + words[i..<(i + matched)].map(strip))
                pending = []
                i += matched
            } else {
                pending.append(w)
                i += 1
            }
        }
        if !pending.isEmpty {
            // Trailing unknown words ("... eggs tortilla chips"): their own item,
            // unless they're only a quantity/filler, which joins the last item.
            if pending.allSatisfy({ numberish($0) || ["some", "more", "the"].contains($0) }), !items.isEmpty {
                items[items.count - 1] += pending
            } else {
                items.append(pending)
            }
        }
        guard sawKnown else { return [chunk] }
        return items.map { $0.joined(separator: " ") }
    }

    /// SiriKit Lists hands over `INAddTasksIntent.taskTitles`, which may be
    /// one title holding the whole phrase ("milk and eggs") *or* Siri's own
    /// split (["milk", "eggs"]), sometimes with stray "and" fragments. Parse
    /// every title and merge, so both shapes give the same list.
    public static func parse(titles: [String], known: [String] = []) -> [VoiceListEntry] {
        var result: [VoiceListEntry] = []
        for entry in titles.flatMap({ parse($0, known: known) }) {
            if let i = result.firstIndex(where: { $0.item == entry.item }) {
                if let q = entry.quantity { result[i].quantity = (result[i].quantity ?? 0) + q }
            } else {
                result.append(entry)
            }
        }
        return result
    }

    /// Whether a SiriKit list name the user spoke means Cleaver's shopping
    /// list. Cleaver has one list, so `nil` (no list named) also counts.
    public static func isShoppingListName(_ name: String?) -> Bool {
        guard let name = name?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return true }
        let words = ["shopping", "grocery", "groceries", "cleaver", "ck", "store", "market", "list"]
        return words.contains { name.contains($0) }
    }

    /// "milk", "milk and eggs", "milk, eggs, and bread".
    public static func spokenList(_ names: [String]) -> String {
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        case 2: return "\(names[0]) and \(names[1])"
        default: return names.dropLast().joined(separator: ", ") + ", and " + names.last!
        }
    }
}
