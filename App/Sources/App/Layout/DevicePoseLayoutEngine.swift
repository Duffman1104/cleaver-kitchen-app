import os
import Core
import Foundation
import SwiftUI

/// Which Cooking Mode layout to render (spec §5.4 / §8 "Layout engine").
///
/// Real detection (iOS 27.1+): hinge status via `onHingeChange` + optional
/// reserved-region hints. Layout itself prefers `ArrangementView`; hinge is
/// for pose mapping / effects. Nil hinge ⇒ non-Duo ⇒ `.standard`.
///
/// DEBUG builds still honor `debugOverride` so Duo layouts can be previewed
/// on a normal Simulator / device (and on Duo sim before hinge events fire).
enum DevicePose: String, CaseIterable, Identifiable, Sendable {
    case standard
    case laptopFolded
    case flatOpen
    case closedOuterDisplay

    var id: String { rawValue }

    var label: String {
        switch self {
        case .standard: "iPhone (standard)"
        case .laptopFolded: "Duo · laptop fold"
        case .flatOpen: "Duo · flat open"
        case .closedOuterDisplay: "Duo · closed (outer)"
        }
    }
}

/// Live hinge + size-class snapshot used to resolve `DevicePose`.
struct DevicePoseSnapshot: Equatable, Sendable {
    var hingeStatusRaw: String?
    /// Degrees when known; effects only — do not compute frames from this.
    var hingeAngleDegrees: Double?
    var hasActiveDivision: Bool?
    var horizontalSizeClass: UserInterfaceSizeClass?
    /// Size of the Cooking Mode container. Decides outer vs inner canvas when
    /// a hinge event is late or missing (fold / unfold mid-step).
    var containerSize: CGSize?

    static let empty = DevicePoseSnapshot()
}

enum DevicePoseLayoutEngine {
    private static let debugOverrideKey = "cleaver.debugDevicePose"

    /// DEBUG-only override. `nil` means "use real detection". Persisted across
    /// launches so a pose you pick while previewing sticks until you clear it.
    static var debugOverride: DevicePose? {
        get {
#if DEBUG
            // Screenshot runs reflect real hinge detection; they ignore a pose
            // left over from manual previewing unless a test passes one
            // explicitly as `-cleaver.debugDevicePose <pose>`.
            let args = ProcessInfo.processInfo.arguments
            if args.contains("-UITestScreenshots"), !args.contains("-\(debugOverrideKey)") { return nil }
            guard let raw = UserDefaults.standard.string(forKey: debugOverrideKey) else { return nil }
            return DevicePose(rawValue: raw)
#else
            return nil
#endif
        }
        set {
#if DEBUG
            if let newValue {
                UserDefaults.standard.set(newValue.rawValue, forKey: debugOverrideKey)
            } else {
                UserDefaults.standard.removeObject(forKey: debugOverrideKey)
            }
#else
            _ = newValue
#endif
        }
    }

    /// Resolve pose from hinge + reserved-region hints.
    /// - Nil / missing hinge ⇒ `.standard` (non-Duo).
    /// - Prefer hinge status for pose; division region can confirm laptop fold.
    static func current(
        horizontalSizeClass: UserInterfaceSizeClass?,
        snapshot: DevicePoseSnapshot = .empty
    ) -> DevicePose {
#if DEBUG
        if let override = debugOverride {
            return override
        }
#endif
        return pose(from: snapshot.withHorizontalSizeClass(horizontalSizeClass))
    }

    static func pose(from snapshot: DevicePoseSnapshot) -> DevicePose {
        let kind = DuoLayoutRules.pose(
            hingeStatus: snapshot.hingeStatusRaw,
            containerSize: snapshot.containerSize
        )
        return DevicePose(rawValue: kind.rawValue) ?? .standard
    }
}

private extension DevicePoseSnapshot {
    func withHorizontalSizeClass(_ sizeClass: UserInterfaceSizeClass?) -> DevicePoseSnapshot {
        var copy = self
        if copy.horizontalSizeClass == nil {
            copy.horizontalSizeClass = sizeClass
        }
        return copy
    }
}

// MARK: - Hinge observation (iOS 27.1+)

extension View {
    /// Attach Duo hinge observation. No-ops on older OS / when SDK lacks Duo APIs
    /// (`DUO_SDK` compilation condition unset).
    @ViewBuilder
    func cleaverOnHingePoseChange(
        _ snapshot: Binding<DevicePoseSnapshot>
    ) -> some View {
#if DUO_SDK
        if #available(iOS 27.1, *) {
            self.onHingeChange { _, context in
                var next = snapshot.wrappedValue
                if let hinge = context.hinge {
                    // DeviceHinge.Status is a Hashable struct (not an enum), so
                    // compare equality rather than switching.
                    if hinge.status == .closed {
                        next.hingeStatusRaw = "closed"
                    } else if hinge.status == .partiallyOpen {
                        next.hingeStatusRaw = "partiallyOpen"
                    } else if hinge.status == .fullyOpen {
                        next.hingeStatusRaw = "fullyOpen"
                    } else {
                        next.hingeStatusRaw = nil
                    }
                    next.hingeAngleDegrees = hinge.angle.degrees
                } else {
                    next.hingeStatusRaw = nil
                    next.hingeAngleDegrees = nil
                }
                if next != snapshot.wrappedValue { snapshot.wrappedValue = next }
            }
        } else {
            self
        }
#else
        self
#endif
    }

    /// Sample reserved regions (fold + camera occlusions) into the pose snapshot.
    /// Layout still prefers ArrangementView; this only refines pose / chrome padding.
    @ViewBuilder
    func cleaverSampleReservedRegions(
        _ snapshot: Binding<DevicePoseSnapshot>
    ) -> some View {
#if DUO_SDK
        if #available(iOS 27.1, *) {
            self.background {
                GeometryReader { proxy in
                    Color.clear
                        .onAppear {
                            applyReservedRegions(proxy: proxy, snapshot: snapshot)
                        }
                        .onChange(of: proxy.size) { _, _ in
                            applyReservedRegions(proxy: proxy, snapshot: snapshot)
                        }
                }
                .allowsHitTesting(false)
            }
        } else {
            self
        }
#else
        self
#endif
    }
}

#if DUO_SDK
@available(iOS 27.1, *)
private func applyReservedRegions(
    proxy: GeometryProxy,
    snapshot: Binding<DevicePoseSnapshot>
) {
    let divisions = proxy.reservedRegions(kind: .division, options: .includeInactive)
    let activeDivision = divisions.contains(where: \.isActive)
    var next = snapshot.wrappedValue
    next.hasActiveDivision = activeDivision || divisions.contains { $0.frame.width > 0.5 }
    next.containerSize = proxy.size
    if next != snapshot.wrappedValue { snapshot.wrappedValue = next }
}
#endif

// MARK: - Reserved-region insets (Duo outer rail)

/// Keeps tab content clear of system-reserved regions, e.g. the Duo outer
/// display's vertical status / tab rail on the right edge, which the system
/// draws over the app's content instead of shrinking the safe area.
struct ReservedRegionInsets: ViewModifier {
    @State private var insets = EdgeInsets()

    func body(content: Content) -> some View {
        content
            .safeAreaPadding(insets)
            .background {
                GeometryReader { geo in
                    Color.clear
                        .onAppear { update(geo) }
                        .onChange(of: geo.size) { update(geo) }
                }
            }
    }

    private func update(_ geo: GeometryProxy) {
        var next = EdgeInsets()
#if DUO_SDK
        if #available(iOS 27.1, *) {
            let frames = geo.reservedRegions(kind: .occlusion)
                .filter(\.isActive)
                .map(\.frame)
            let e = DuoLayoutRules.edgeInsets(avoiding: frames, in: geo.size)
            // The safe area may already cover part of a region.
            next = EdgeInsets(
                top: max(0, e.top - geo.safeAreaInsets.top),
                leading: max(0, e.leading - geo.safeAreaInsets.leading),
                bottom: max(0, e.bottom - geo.safeAreaInsets.bottom),
                trailing: max(0, e.trailing - geo.safeAreaInsets.trailing)
            )
#if DEBUG
            Logger(subsystem: "com.bradwikholm.cleaver", category: "duo")
                .debug("occlusion regions \(frames.description, privacy: .public) size \(geo.size.debugDescription, privacy: .public) -> \(next.trailing)")
#endif
        }
#endif
        _ = geo
        if next != insets { insets = next }
    }
}

extension View {
    func avoidingReservedRegions() -> some View { modifier(ReservedRegionInsets()) }
}
