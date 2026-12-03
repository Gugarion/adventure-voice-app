import SwiftUI

/// Settings > Appearance: dark (as the app has always looked), light, or following the iPhone.
enum AppAppearance: String, CaseIterable, Identifiable {
    case system, dark, light
    static let key = "appearance"
    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "Same as iPhone"
        case .dark: return "Dark"
        case .light: return "Light"
        }
    }

    var scheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }
}
