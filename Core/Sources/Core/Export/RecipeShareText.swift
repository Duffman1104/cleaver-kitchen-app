import Foundation

/// Formats a recipe as plain text for Messages, Mail, and the system share
/// sheet. English labels are the default so Core tests stay locale-stable;
/// the app passes `Labels.localized` so headers follow the device language.
///
/// The convenience that reads a saved `Recipe` lives in
/// `RecipeShareText+Recipe.swift` (SwiftData, so it isn't part of the Linux
/// test target). This file stays Foundation-only so the formatter itself
/// can be tested with Linux Swift.
public enum RecipeShareText {
    public struct Labels: Sendable {
        public var servings: @Sendable (Int) -> String
        public var prep: @Sendable (Int) -> String
        public var cook: @Sendable (Int) -> String
        public var ingredientsHeading: String
        public var stepsHeading: String
        public var sourceLabel: String
        public var footer: String
        public var untitled: String

        public init(
            servings: @escaping @Sendable (Int) -> String,
            prep: @escaping @Sendable (Int) -> String,
            cook: @escaping @Sendable (Int) -> String,
            ingredientsHeading: String,
            stepsHeading: String,
            sourceLabel: String,
            footer: String,
            untitled: String
        ) {
            self.servings = servings
            self.prep = prep
            self.cook = cook
            self.ingredientsHeading = ingredientsHeading
            self.stepsHeading = stepsHeading
            self.sourceLabel = sourceLabel
            self.footer = footer
            self.untitled = untitled
        }

        public static let english = Labels(
            servings: { $0 == 1 ? "1 serving" : "\($0) servings" },
            prep: { "\($0) min prep" },
            cook: { "\($0) min cook" },
            ingredientsHeading: "Ingredients",
            stepsHeading: "Steps",
            sourceLabel: "Source",
            footer: "Shared from Cleaver Kitchen",
            untitled: "Untitled recipe"
        )
    }

    /// Same App Store link already used on a shared Cook Together plan
    /// (`CookPlanShare.appStoreURL`). Kept as a literal here so this file
    /// stays Linux-testable (CookPlanShare pulls in SwiftData via sample menus).
    public static let appStoreURL = URL(string: "https://apps.apple.com/app/apple-store/id6812535127?pt=129464690&ct=tg-share&mt=8")!

    public static func metaLines(
        servings: Int?,
        prepMinutes: Int?,
        cookMinutes: Int?,
        labels: Labels = .english
    ) -> [String] {
        var lines: [String] = []
        if let servings, servings > 0 {
            lines.append(labels.servings(servings))
        }
        if let prepMinutes {
            lines.append(labels.prep(prepMinutes))
        }
        if let cookMinutes {
            lines.append(labels.cook(cookMinutes))
        }
        return lines
    }

    public static func plainText(
        title: String,
        summary: String? = nil,
        servings: Int? = nil,
        prepMinutes: Int? = nil,
        cookMinutes: Int? = nil,
        ingredientSections: [(String?, [String])] = [],
        stepSections: [(String?, [String])] = [],
        sourceName: String? = nil,
        sourceURL: URL? = nil,
        labels: Labels = .english,
        appStoreURL: URL? = appStoreURL
    ) -> String {
        plainText(
            title: title,
            summary: summary,
            metaLines: metaLines(servings: servings, prepMinutes: prepMinutes, cookMinutes: cookMinutes, labels: labels),
            ingredientsHeading: labels.ingredientsHeading,
            ingredientSections: ingredientSections,
            stepsHeading: labels.stepsHeading,
            stepSections: stepSections,
            sourceName: sourceName,
            sourceURL: sourceURL,
            sourceLabel: labels.sourceLabel,
            footer: labels.footer,
            untitled: labels.untitled,
            appStoreURL: appStoreURL
        )
    }

    public static func plainText(
        title: String,
        summary: String? = nil,
        metaLines: [String] = [],
        ingredientsHeading: String = Labels.english.ingredientsHeading,
        ingredientSections: [(String?, [String])] = [],
        stepsHeading: String = Labels.english.stepsHeading,
        stepSections: [(String?, [String])] = [],
        sourceName: String? = nil,
        sourceURL: URL? = nil,
        sourceLabel: String = Labels.english.sourceLabel,
        footer: String = Labels.english.footer,
        untitled: String = Labels.english.untitled,
        appStoreURL: URL? = appStoreURL
    ) -> String {
        var blocks: [String] = []

        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        blocks.append(trimmedTitle.isEmpty ? untitled : trimmedTitle)

        if let summary = trimmed(summary) {
            blocks.append(summary)
        }

        let meta = metaLines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if !meta.isEmpty {
            blocks.append(meta.joined(separator: "\n"))
        }

        if let ingredients = sectionBlock(heading: ingredientsHeading, sections: ingredientSections, bullet: "• ") {
            blocks.append(ingredients)
        }

        if let steps = numberedSectionBlock(heading: stepsHeading, sections: stepSections) {
            blocks.append(steps)
        }

        if let source = sourceBlock(name: sourceName, url: sourceURL, label: sourceLabel) {
            blocks.append(source)
        }

        var footerLines: [String] = []
        if let footer = trimmed(footer) {
            footerLines.append(footer)
        }
        if let appStoreURL {
            footerLines.append(appStoreURL.absoluteString)
        }
        if !footerLines.isEmpty {
            blocks.append(footerLines.joined(separator: "\n"))
        }

        return blocks.joined(separator: "\n\n")
    }

    /// Groups already-sorted items by their section heading, dropping blank lines.
    public static func groupedLines<T>(
        _ items: [T],
        section: (T) -> String?,
        line: (T) -> String
    ) -> [(String?, [String])] {
        var groups: [(String?, [String])] = []
        for item in items {
            guard let text = trimmed(line(item)) else { continue }
            let heading = trimmed(section(item))
            if let lastIndex = groups.indices.last, groups[lastIndex].0 == heading {
                groups[lastIndex].1.append(text)
            } else {
                groups.append((heading, [text]))
            }
        }
        return groups
    }

    public static func ingredientLine(
        originalText: String,
        quantity: Double? = nil,
        unit: String? = nil,
        item: String = "",
        prep: String? = nil
    ) -> String {
        if let text = trimmed(originalText) {
            return text
        }
        var parts: [String] = []
        if let quantity {
            parts.append(QuantityFormatter.string(for: quantity, useFractions: !QuantityFormatter.isMetric(unit)))
        }
        if let unit = trimmed(unit) {
            parts.append(unit)
        }
        if let item = trimmed(item) {
            parts.append(item)
        }
        if let prep = trimmed(prep) {
            parts.append("(\(prep))")
        }
        return parts.joined(separator: " ")
    }

    // MARK: - Private

    private static func sectionBlock(
        heading: String,
        sections: [(String?, [String])],
        bullet: String
    ) -> String? {
        var firstNamed = false
        var seen = false
        let rendered = sections.compactMap { section, lines -> String? in
            let body = lines.compactMap { trimmed($0) }.map { "\(bullet)\($0)" }
            guard !body.isEmpty else { return nil }
            let title = trimmed(section)
            if !seen {
                firstNamed = title != nil
                seen = true
            }
            if let title {
                return ([title] + body).joined(separator: "\n")
            }
            return body.joined(separator: "\n")
        }
        guard !rendered.isEmpty, let heading = trimmed(heading) else { return nil }
        let gap = firstNamed ? "\n\n" : "\n"
        return heading + gap + rendered.joined(separator: "\n\n")
    }

    private static func numberedSectionBlock(
        heading: String,
        sections: [(String?, [String])]
    ) -> String? {
        var number = 1
        var rendered: [String] = []
        var firstNamed = false
        for (section, lines) in sections {
            let body = lines.compactMap { trimmed($0) }.map { line -> String in
                defer { number += 1 }
                return "\(number). \(line)"
            }
            guard !body.isEmpty else { continue }
            let title = trimmed(section)
            if rendered.isEmpty {
                firstNamed = title != nil
            }
            if let title {
                rendered.append(([title] + body).joined(separator: "\n"))
            } else {
                rendered.append(body.joined(separator: "\n"))
            }
        }
        guard !rendered.isEmpty, let heading = trimmed(heading) else { return nil }
        let gap = firstNamed ? "\n\n" : "\n"
        return heading + gap + rendered.joined(separator: "\n\n")
    }

    private static func sourceBlock(name: String?, url: URL?, label: String) -> String? {
        let name = trimmed(name)
        let urlString = url.flatMap { trimmed($0.absoluteString) }
        guard name != nil || urlString != nil else { return nil }
        if let name, let urlString {
            let heading = trimmed(label).map { "\($0): \(name)" } ?? name
            return "\(heading)\n\(urlString)"
        }
        if let name {
            return trimmed(label).map { "\($0): \(name)" } ?? name
        }
        if let urlString {
            return trimmed(label).map { "\($0): \(urlString)" } ?? urlString
        }
        return nil
    }

    private static func trimmed(_ string: String?) -> String? {
        guard let string else { return nil }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
