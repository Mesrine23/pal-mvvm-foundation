import Foundation
import PalNetworking
import PalPersistence
#if canImport(UIKit)
import SwiftUI
#endif

/// The composition root and entry point for Pal's debug suite.
///
/// Activation is **runtime + default-OFF**: nothing happens until ``enable(environments:for:)``
/// is called (the consumer app does this behind its own `DEBUGKIT` compilation flag).
/// Insert ``inspectorInterceptor`` and ``mockInterceptor`` outermost in the client's
/// chain and ``outgoingRequestInterceptor`` innermost; route the client's
/// `baseURLProvider` through ``EnvironmentResolver``; observe ``environmentChanges``
/// to run your reset on a switch; and present via ``present()``.
@MainActor
public final class PalDebugTools {

    /// The shared instance.
    public static let shared = PalDebugTools()

    /// Whether the suite has been enabled this session (default `false`).
    public private(set) var isEnabled = false

    let logStore = NetworkLogStore()
    let mockRegistry = MockRegistry(store: .standard)
    let environmentStore = EnvironmentStore(loadsSavedSelection: false)

    private init() {}

    /// Turns the suite on and registers a client's environments.
    ///
    /// Until the first call in a launch, the suite does nothing: the inspector
    /// records nothing, the mock interceptor answers nothing, ``EnvironmentResolver``
    /// returns its fallback, and saved mocks and environments stay unread. Call it
    /// before the client's first request.
    /// - Parameters:
    ///   - environments: The selectable environments (empty if you only want Logs/Mocks).
    ///   - clientID: The client they belong to. Defaults to ``ClientID/default``.
    public func enable(environments: [APIEnvironment] = [], for clientID: ClientID = .default) {
        isEnabled = true
        DebugKitActivation.shared.activate()
        environmentStore.loadSavedSelection()
        if !environments.isEmpty {
            environmentStore.register(environments, for: clientID)
        }
    }

    /// The network inspector — insert it **outermost** in the client's chain. It
    /// records nothing until ``enable(environments:for:)`` runs. It keeps each call's
    /// headers and whole bodies, with up to 50 MB of bodies for the whole log. It sees
    /// the request headers a call starts with; with ``outgoingRequestInterceptor``
    /// innermost, Logs show them as sent.
    public var inspectorInterceptor: any Interceptor {
        DebugInspectorInterceptor(store: logStore) { DebugKitActivation.shared.isActive }
    }

    /// The response mocker — insert it just inside the inspector. It answers
    /// nothing until ``enable(environments:for:)`` runs.
    public var mockInterceptor: any Interceptor {
        MockInterceptor(registry: mockRegistry, logStore: logStore) { DebugKitActivation.shared.isActive }
    }

    /// The outgoing-request capture — insert it **innermost**, after `AuthInterceptor`,
    /// so Logs show each call's request headers as sent: with the token and whatever
    /// your own interceptors add, redacted as the inspector redacts. A retried or
    /// refreshed call shows its last attempt's. It finds its call through
    /// ``inspectorInterceptor``, so without that interceptor around it, it does nothing,
    /// and it does nothing until ``enable(environments:for:)`` runs.
    public var outgoingRequestInterceptor: any Interceptor {
        OutgoingRequestCapture(store: logStore) { DebugKitActivation.shared.isActive }
    }

    /// Emits whenever the active environment changes; observe it to run your reset.
    /// Each access returns an **independent subscription** — safe to observe from
    /// several tasks, and safe to resubscribe after an observing task was cancelled.
    public var environmentChanges: AsyncStream<EnvironmentChanged> { environmentStore.changes() }

    #if canImport(UIKit)
    private let window = DebugWindow()

    /// Presents the debug menu in an overlay window above all app content.
    public func present() {
        present { EmptyView() }
    }

    /// Presents the debug menu with app-supplied tabs after Logs, API and Mocks.
    ///
    /// Wrap each tab in a ``DebugTab`` to give it the built-in tabs' title, Done button
    /// and tab-bar item. The tabs go with each call, so present the menu from one
    /// function that every trigger calls, the shake and a debug button alike. The menu
    /// runs in a window of its own: environment values set on your root view don't
    /// reach the tabs.
    public func present<ExtraTabs: View>(@ViewBuilder extraTabs: @escaping () -> ExtraTabs) {
        guard isEnabled else { return }
        window.present(
            rootView: PalDebugMenu(
                logStore: logStore,
                mockRegistry: mockRegistry,
                environmentStore: environmentStore,
                extraTabs: extraTabs
            )
        )
    }

    /// Dismisses the debug menu.
    public func dismiss() {
        window.dismiss()
    }
    #endif
}
