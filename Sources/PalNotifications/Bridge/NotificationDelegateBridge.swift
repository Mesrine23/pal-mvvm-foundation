import Foundation
import UserNotifications

/// Occupies the `UNUserNotificationCenterDelegate` seat and forwards the system
/// callbacks as `Sendable` values — extracted *before* leaving the delegate
/// context, since the `UN` classes must not cross isolation boundaries.
///
/// Implements the completion-handler callbacks, not their `async` forms: Swift calls
/// an `async` form's handler on a background thread, and UIKit asserts the main thread
/// when a tap completes, which crashes the app on a device.
final class NotificationDelegateBridge: NSObject, UNUserNotificationCenterDelegate {

    private let onResponse: @Sendable (NotificationResponse) -> Void
    private let presentation: @Sendable (DeliveredNotification) -> NotificationPresentation

    init(
        onResponse: @escaping @Sendable (NotificationResponse) -> Void,
        presentation: @escaping @Sendable (DeliveredNotification) -> NotificationPresentation
    ) {
        self.onResponse = onResponse
        self.presentation = presentation
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        onResponse(NotificationResponse(response))
        completeOnMainThread(completionHandler)
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let options = presentation(DeliveredNotification(notification)).unOptions
        completeOnMainThread { completionHandler(options) }
    }

    private func completeOnMainThread(_ completion: @escaping () -> Void) {
        // The system's handler isn't `Sendable`; it is handed over once and called only there.
        nonisolated(unsafe) let completion = completion
        DispatchQueue.main.async { completion() }
    }
}
