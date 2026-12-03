import UIKit

/// Taps a hands-free player can feel: a light one when the mic opens, a firm one when the table needs them,
/// a soft one when something they said was taken.
enum Haptics {
    static func micOpens() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func needsYou() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
    static func accepted() { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
}
