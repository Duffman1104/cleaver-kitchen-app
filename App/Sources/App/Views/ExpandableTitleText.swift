import SwiftUI

/// A title that may truncate on screen but always exposes the full string to
/// VoiceOver. **Tap** reveals the full name in a popover. Long-press is left
/// alone so parent context menus (Delete / Archive / …) still work — iOS has
/// no mouse hover, and long-pressing for the name used to fight the delete menu.
struct ExpandableTitleText: View {
    let title: String
    var lineLimit: Int = 2
    var font: Font = .body
    var alignment: TextAlignment = .leading
    var reservesSpace: Bool = false

    @State private var showingFullTitle = false
    @Environment(\.minimumScaleFactor) private var minimumScaleFactor
    @State private var limitedHeight: CGFloat = 0
    @State private var fullHeight: CGFloat = 0

    /// Only a title that is actually cut off becomes tappable. Short titles
    /// stay plain text so taps reach the parent (picker row toggles, card
    /// navigation) — build 17 made every title a button, which stole the
    /// Cook Together picker's row tap.
    private var isTruncated: Bool { fullHeight > limitedHeight + 1 }

    var body: some View {
        Text(title)
            .font(font)
            .lineLimit(lineLimit, reservesSpace: reservesSpace)
            .truncationMode(.tail)
            .multilineTextAlignment(alignment)
            .frame(maxWidth: .infinity, alignment: frameAlignment)
            .background(alignment: .topLeading) {
                // Two hidden copies at the visible width (widened by any
                // minimumScaleFactor, since shrunk text fits more per line):
                // one capped at `lineLimit`, one unlimited. Taller unlimited ⇒
                // the visible title is really cut off.
                GeometryReader { box in
                    ZStack(alignment: .topLeading) {
                        measuringText(lineLimit: nil)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in if abs(h - fullHeight) > 0.5 { fullHeight = h } }
                        measuringText(lineLimit: lineLimit)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in if abs(h - limitedHeight) > 0.5 { limitedHeight = h } }
                    }
                    .frame(width: box.size.width / max(minimumScaleFactor, 0.5), alignment: .topLeading)
                    .hidden()
                }
                .accessibilityHidden(true)
            }
            .overlay {
                if isTruncated {
                    // A real Button (not onTapGesture / onLongPressGesture) so:
                    // • tap → full-name popover
                    // • long-press bubbles to the parent's `.contextMenu` (Library delete)
                    Button {
                        showingFullTitle = true
                    } label: {
                        Color.clear.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .modifier(TruncatedTitleAccessibility(isTruncated: isTruncated) { showingFullTitle = true })
            .accessibilityIdentifier("expandable-title")
            // Only a truncated title carries a popover. An always-attached
            // popover publishes a presentation preference on every pass; in the
            // nav bar's principal slot that re-invalidated the bar's layout each
            // time the hosting size changed (Duo fold / unfold) and the main
            // thread spun forever — Cooking Mode went black on the inner screen.
            .modifier(FullTitlePopover(enabled: isTruncated, title: title, isPresented: $showingFullTitle))
    }

    private func measuringText(lineLimit: Int?) -> some View {
        Text(title)
            .font(font)
            .lineLimit(lineLimit)
            .multilineTextAlignment(alignment)
            .minimumScaleFactor(1)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var frameAlignment: Alignment {
        switch alignment {
        case .leading: .leading
        case .trailing: .trailing
        case .center: .center
        @unknown default: .leading
        }
    }
}

extension View {
    /// Inline nav title: tap for the full name; VoiceOver always gets `title`.
    func expandableRecipeNavigationTitle(_ title: String) -> some View {
        modifier(ExpandableRecipeNavigationTitleModifier(title: title))
    }
}

private struct ExpandableRecipeNavigationTitleModifier: ViewModifier {
    let title: String

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    ExpandableTitleText(
                        title: title,
                        lineLimit: 1,
                        font: .headline,
                        alignment: .center
                    )
                    // A fixed width: the bar must not size this item from its
                    // own content. With `maxWidth` the measured truncation
                    // toggled the tappable overlay / popover, which resized
                    // the item, which re-measured — an endless layout loop on
                    // the Duo fold (main thread at 100%, Cooking Mode black).
                    .frame(width: 240)
                    .accessibilityIdentifier("nav-recipe-title")
                }
            }
    }
}

/// VoiceOver always reads the full title; only a truncated title also gets the
/// button trait / hint / action, so short titles don't hijack the parent row.
private struct TruncatedTitleAccessibility: ViewModifier {
    let isTruncated: Bool
    let show: () -> Void

    func body(content: Content) -> some View {
        if isTruncated {
            content
                .accessibilityHint("Shows the full name")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { show() }
        } else {
            content
        }
    }
}

private struct FullTitlePopover: ViewModifier {
    let enabled: Bool
    let title: String
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        if enabled {
        content.popover(isPresented: $isPresented, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
            ScrollView {
                Text(title)
                    .font(.body)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding()
            }
            .frame(minWidth: 220, idealWidth: 280, maxWidth: 320)
            .frame(maxHeight: 240)
            .presentationCompactAdaptation(.popover)
            .accessibilityLabel("Full name: \(title)")
        }
        } else {
            content
        }
    }
}
