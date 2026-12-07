import CoreGraphics

/// Pure, testable layout rules for the iPhone Duo (and iPad / iPhone widths).
/// The App target maps these onto SwiftUI views.
public enum DuoPoseKind: String, CaseIterable, Sendable {
    case standard
    case laptopFolded
    case flatOpen
    case closedOuterDisplay
}

public enum DuoLayoutRules {
    /// Narrowest container (pt) we treat as the Duo's inner canvas. The outer
    /// display is 466 pt wide, the inner one 669 pt (portrait) / 951 pt.
    public static let innerCanvasMinWidth: CGFloat = 560

    /// Resolve the Cooking Mode pose from the last hinge status and the
    /// container we are actually laid out in.
    ///
    /// The container size is the source of truth for *which screen* we are
    /// on. Hinge events can arrive late (or not at all for a scene that
    /// moved from the outer to the inner display while backgrounded), and
    /// trusting a stale `closed` status kept the 466 pt outer layout on the
    /// 669 pt inner canvas — the black / stuck-landscape Cooking Mode.
    public static func pose(hingeStatus: String?, containerSize: CGSize?) -> DuoPoseKind {
        guard let hingeStatus else { return .standard }
        let width = containerSize.map { min($0.width, max($0.width, $0.height)) } ?? 0
        let known = (containerSize?.width ?? 0) > 1
        let isInnerCanvas = known && width >= innerCanvasMinWidth
        switch hingeStatus {
        case "closed":
            return (known && isInnerCanvas) ? .flatOpen : .closedOuterDisplay
        case "partiallyOpen":
            return (known && !isInnerCanvas) ? .closedOuterDisplay : .laptopFolded
        case "fullyOpen":
            return (known && !isInnerCanvas) ? .closedOuterDisplay : .flatOpen
        default:
            return .standard
        }
    }

    /// Library grid columns for a given container width (pt). Phones keep
    /// three ~110 pt cards; wider canvases (Duo inner, iPad, landscape) get
    /// bigger cards and as many columns as fit, so the grid fills the width.
    public static func libraryColumnCount(width: CGFloat) -> Int {
        guard width > 0 else { return 3 }
        let usable = width - 32 // .padding() on both sides
        if width < innerCanvasMinWidth {
            return max(2, min(4, Int((usable + 12) / (96 + 12))))
        }
        return max(3, Int((usable + 20) / (150 + 20)))
    }

    /// Insets that keep content clear of reserved (occluded) regions such as
    /// the outer display's vertical status/tab rail. `regions` are frames in
    /// the container's coordinate space; only regions hugging an edge count.
    public static func edgeInsets(
        avoiding regions: [CGRect],
        in size: CGSize,
        edgeTolerance: CGFloat = 2
    ) -> (top: CGFloat, leading: CGFloat, bottom: CGFloat, trailing: CGFloat) {
        var top: CGFloat = 0, leading: CGFloat = 0, bottom: CGFloat = 0, trailing: CGFloat = 0
        for r in regions where r.width > 0 && r.height > 0 {
            let tall = r.height >= r.width
            if tall, r.maxX >= size.width - edgeTolerance {
                trailing = max(trailing, size.width - r.minX)
            } else if tall, r.minX <= edgeTolerance {
                leading = max(leading, r.maxX)
            } else if !tall, r.minY <= edgeTolerance {
                top = max(top, r.maxY)
            } else if !tall, r.maxY >= size.height - edgeTolerance {
                bottom = max(bottom, size.height - r.minY)
            }
        }
        let cap = size.width / 3
        return (min(top, size.height / 3), min(leading, cap), min(bottom, size.height / 3), min(trailing, cap))
    }
}
