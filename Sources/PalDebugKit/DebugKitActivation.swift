import os

/// Whether ``PalDebugTools/enable(environments:for:)`` has run in this launch. The
/// inspector, the mock interceptor and ``EnvironmentResolver`` read it off the main
/// actor, so until the app turns the suite on, nothing records, answers or switches.
final class DebugKitActivation: Sendable {

    static let shared = DebugKitActivation()

    private let state = OSAllocatedUnfairLock(initialState: false)

    var isActive: Bool {
        state.withLock { $0 }
    }

    func activate() {
        state.withLock { $0 = true }
    }
}
