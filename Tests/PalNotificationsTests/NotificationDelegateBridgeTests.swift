import Foundation
import os
import Testing
@preconcurrency import UserNotifications
@testable import PalNotifications

/// The system makes `UNNotification*` objects only for real notifications, so these
/// tests allocate bare ones: every field reads as empty, which is all the bridge needs.
private func bareInstance<Object: AnyObject>(of type: Object.Type) throws -> Object {
    try #require(class_createInstance(type, 0) as? Object)
}

/// Where the system's delegate call arrives from.
enum CallOrigin: CaseIterable {
    case mainThread
    case backgroundThread

    var queue: DispatchQueue {
        switch self {
        case .mainThread: .main
        case .backgroundThread: .global()
        }
    }
}

/// UIKit asserts that a tap's completion handler is called on the main thread, and
/// crashes the app on a real iPhone when it isn't.
@Suite(.timeLimit(.minutes(1))) struct NotificationDelegateBridgeTests {

    @Test(arguments: CallOrigin.allCases)
    func aTapIsForwardedOnceThenCompletedOnTheMainThread(origin: CallOrigin) async throws {
        let forwarded = OSAllocatedUnfairLock(initialState: 0)
        nonisolated(unsafe) let delegate: any UNUserNotificationCenterDelegate = NotificationDelegateBridge(
            onResponse: { _ in forwarded.withLock { $0 += 1 } },
            presentation: { _ in .standard }
        )
        nonisolated(unsafe) let center = try bareInstance(of: UNUserNotificationCenter.self)
        nonisolated(unsafe) let response = try bareInstance(of: UNNotificationResponse.self)
        nonisolated(unsafe) let didReceive = try #require(
            delegate.userNotificationCenter(_:didReceive:withCompletionHandler:)
        )

        let completion = await withCheckedContinuation { continuation in
            origin.queue.async {
                didReceive(center, response) {
                    continuation.resume(returning: (
                        isOnMainThread: Thread.isMainThread,
                        forwardedBefore: forwarded.withLock { $0 }
                    ))
                }
            }
        }

        #expect(completion.isOnMainThread)
        #expect(completion.forwardedBefore == 1)
    }

    @Test(arguments: CallOrigin.allCases)
    func aForegroundNotificationIsAnsweredOnTheMainThread(origin: CallOrigin) async throws {
        nonisolated(unsafe) let delegate: any UNUserNotificationCenterDelegate = NotificationDelegateBridge(
            onResponse: { _ in },
            presentation: { _ in [.banner, .list] }
        )
        nonisolated(unsafe) let center = try bareInstance(of: UNUserNotificationCenter.self)
        nonisolated(unsafe) let notification = try bareInstance(of: UNNotification.self)
        nonisolated(unsafe) let willPresent = try #require(
            delegate.userNotificationCenter(_:willPresent:withCompletionHandler:)
        )

        let completion = await withCheckedContinuation { continuation in
            origin.queue.async {
                willPresent(center, notification) { options in
                    continuation.resume(returning: (isOnMainThread: Thread.isMainThread, options: options))
                }
            }
        }

        #expect(completion.isOnMainThread)
        #expect(completion.options == [.banner, .list])
    }
}
