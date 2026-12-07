import Core
import SwiftUI

/// "Filed under: C" — shows which Library A–Z section a recipe lands in and
/// lets the user pick another (A–Z or #) or go back to automatic. Used on
/// the Review Import screen (bound to the draft) and on Recipe detail
/// (bound to the saved recipe). `filingLetter == nil` means automatic: the
/// letter follows the title (`RecipeGrouping`), so editing the title
/// re-suggests it; a picked letter stays put through renames.
struct FilingLetterRow: View {
    let title: String
    @Binding var filingLetter: String?
    /// Detail screen: also show an explicit "Reset to automatic" button
    /// while an override is set.
    var showsResetButton = false

    private var autoLetter: String { RecipeGrouping.sectionLetter(for: title) }
    private var override: String? { RecipeGrouping.normalizedFilingLetter(filingLetter) }
    private var current: String { override ?? autoLetter }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Filed under")
                Spacer()
                Menu {
                    Button {
                        filingLetter = nil
                    } label: {
                        menuLabel(String(localized: "Automatic (\(autoLetter))", comment: "Library letter picker: the letter picked from the title"), selected: override == nil)
                    }
                    .accessibilityIdentifier("filing-letter-automatic")
                    Divider()
                    ForEach(RecipeGrouping.allLetters, id: \.self) { letter in
                        Button {
                            filingLetter = letter
                        } label: {
                            menuLabel(letter == RecipeGrouping.otherLetter ? String(localized: "# (numbers & symbols)") : letter,
                                      selected: override == letter)
                        }
                        .accessibilityIdentifier("filing-letter-\(letter)")
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(current)
                            .font(.body.weight(.semibold))
                            .accessibilityIdentifier("filing-letter-value")
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption)
                    }
                }
                .accessibilityIdentifier("filing-letter-menu")
                .accessibilityLabel("Filed under \(current)")
                .accessibilityHint("Choose the Library section for this recipe")
            }
            Text(override == nil
                 ? "Automatic \u{2014} follows the title."
                 : "Chosen by you \u{2014} stays even if you rename the recipe.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("filing-letter-mode")
            if showsResetButton, override != nil {
                Button("Reset to Automatic (\(autoLetter))") {
                    filingLetter = nil
                }
                .font(.subheadline)
                .accessibilityIdentifier("filing-letter-reset")
            }
        }
    }

    @ViewBuilder
    private func menuLabel(_ text: String, selected: Bool) -> some View {
        if selected {
            Label(text, systemImage: "checkmark")
        } else {
            Text(text)
        }
    }
}
