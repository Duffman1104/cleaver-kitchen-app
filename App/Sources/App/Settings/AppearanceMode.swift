import SwiftUI

/// User-facing appearance override (spec §10 Settings screen: "units").
/// Persisted via `@AppStorage`; `.system` means "don't override" — follow
/// the device's own light/dark setting.
enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: String(localized: "System", comment: "Appearance setting")
        case .light: String(localized: "Light", comment: "Appearance setting")
        case .dark: String(localized: "Dark", comment: "Appearance setting")
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}
