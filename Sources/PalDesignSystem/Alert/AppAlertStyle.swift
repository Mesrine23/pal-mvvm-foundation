import Foundation

/// How `.appAlert(_:style:)` draws an ``AppAlert``: Pal's themed card, or the
/// system alert for an app limited to system components. The style is chosen at
/// each call; `.appAlert(_:)` always draws the themed card.
///
/// The system alert differs from the card: its buttons keep their listed order,
/// primary first, except that iOS moves a cancel button to the leading side; it
/// can't change while it's on screen, so a value set meanwhile isn't shown and
/// dismissing the first clears it; and a tap outside doesn't close it.
public struct AppAlertStyle: Sendable, Equatable {

    /// Pal's themed card, the same as `.appAlert(_:)`.
    public static let themed = AppAlertStyle(usesSystemAlert: false)

    /// The system alert, through SwiftUI's `.alert`: title, message and buttons,
    /// with `.destructive` and `.cancel` mapped to SwiftUI's button roles. The
    /// kind's icon and tint aren't shown.
    public static let system = AppAlertStyle(usesSystemAlert: true)

    let usesSystemAlert: Bool
}
