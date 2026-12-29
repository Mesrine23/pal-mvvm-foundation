import SwiftUI

/// Renders one navigation context: a `NavigationStack` driven by a ``Router``'s
/// typed path, plus its flow modal — each presented modal gets a **nested
/// RouterView over the modal's child router**, so flows push internally and
/// dismiss as a unit.
///
/// A screen's identity is its route, and a modal's is its presentation: a different
/// route in the same place, or a new `present(_:style:)`, is a new screen with new
/// `@State`. An equal route keeps the screen it has.
///
/// Receives its router (created by the owning coordinator) — it never creates one.
/// The router is also published into the environment for descendant views.
///
/// ```swift
/// RouterView(router: coordinator.router, root: .list) { route in
///     factory.view(for: route)
/// }
/// ```
public struct RouterView<Route: Routable, Destination: View>: View {

    @Bindable private var router: Router<Route>
    private let root: Route
    private let destination: (Route) -> Destination

    /// Creates a router view.
    /// - Parameters:
    ///   - router: The router driving this stack — owned by a coordinator.
    ///   - root: The stack's base screen.
    ///   - destination: Builds the screen for a route (the feature's exhaustive
    ///     destination-factory switch).
    public init(
        router: Router<Route>,
        root: Route,
        @ViewBuilder destination: @escaping (Route) -> Destination
    ) {
        self._router = Bindable(router)
        self.root = root
        self.destination = destination
    }

    public var body: some View {
        #if os(iOS)
        stack.fullScreenCover(item: modalItem(matching: .fullScreenCover)) { modal in
            RouterView(router: modal.childRouter, root: modal.route, destination: destination).id(modal.id)
        }
        #else
        stack
        #endif
    }

    // The `.id`s here and on the modals: SwiftUI keeps a screen's `@State` when another one of
    // the same type takes its place, so the old one's ViewModel would stay on screen.
    private var stack: some View {
        NavigationStack(path: $router.path) {
            destination(root).id(root)
                .navigationDestination(for: Route.self) { route in
                    destination(route).id(route)
                }
        }
        .sheet(item: modalItem(matching: .sheet)) { modal in
            RouterView(router: modal.childRouter, root: modal.route, destination: destination).id(modal.id)
        }
        .environment(router)
    }

    private func modalItem(matching style: ModalStyle) -> Binding<PresentedModal<Route>?> {
        Binding(
            get: {
                guard let modal = router.presentedModal, presentationStyle(of: modal) == style else {
                    return nil
                }
                return modal
            },
            set: { newValue in
                if newValue == nil, let modal = router.presentedModal, presentationStyle(of: modal) == style {
                    router.dismiss()
                }
            }
        )
    }

    private func presentationStyle(of modal: PresentedModal<Route>) -> ModalStyle {
        #if os(iOS)
        modal.style
        #else
        .sheet
        #endif
    }
}
