#if os(macOS)
import AppKit
import Observation
import SwiftUI
import Testing
@testable import PalNavigation

private enum ScreenRoute: Routable {
    case root
    case detail(Int)
}

@MainActor
private final class ScreenViewModel {
    let id: Int
    init(id: Int) { self.id = id }
}

/// Asks the live screens which ViewModel each one holds.
@MainActor
@Observable
private final class RollCall {
    private(set) var round = 0
    @ObservationIgnored private(set) var answers: [Int: ScreenViewModel] = [:]

    func start() {
        answers.removeAll()
        round += 1
    }

    func answer(_ viewModel: ScreenViewModel) { answers[viewModel.id] = viewModel }
}

/// Owns its ViewModel with `@State`, as the PalNavigation guide tells screens to.
private struct DetailScreen: View {

    @State private var viewModel: ScreenViewModel
    private let rollCall: RollCall

    init(viewModel: ScreenViewModel, rollCall: RollCall) {
        _viewModel = State(initialValue: viewModel)
        self.rollCall = rollCall
    }

    var body: some View {
        Text(verbatim: "\(viewModel.id)")
            .onChange(of: rollCall.round, initial: true) { rollCall.answer(viewModel) }
    }
}

/// A `RouterView` in a window that is never shown, so SwiftUI renders it for real.
@MainActor
private final class HostedRouterView {

    let router = Router<ScreenRoute>()
    private let rollCall = RollCall()
    private let window = NSWindow(
        contentRect: CGRect(x: 0, y: 0, width: 400, height: 400), styleMask: [.titled], backing: .buffered, defer: false
    )

    init() {
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: RouterView(router: router, root: .root) { [rollCall] route in
            // Reading it re-runs this closure every round, as any re-render of the stack does in an app.
            let _ = rollCall.round
            switch route {
            case .root: Text(verbatim: "root")
            case .detail(let id): DetailScreen(viewModel: ScreenViewModel(id: id), rollCall: rollCall)
            }
        })
    }

    /// The ViewModel of the live screen for `id`, or `nil` if there never is one.
    func viewModel(for id: Int, timeout: Duration = .seconds(5)) async -> ScreenViewModel? {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            rollCall.start()
            window.contentView?.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(20))
            if let viewModel = rollCall.answers[id] { return viewModel }
        }
        return nil
    }
}

@MainActor
@Suite("RouterView screen identity", .serialized)
struct RouterViewIdentityTests {

    @Test("replace(with:) shows the new route's screen, not the old one's state")
    func replaceShowsTheNewRoute() async {
        let host = HostedRouterView()
        host.router.push(.detail(1))
        #expect(await host.viewModel(for: 1) != nil)

        host.router.replace(with: [.detail(2)])

        #expect(await host.viewModel(for: 2) != nil)
    }

    @Test("popToRoot then push in one update shows the new route's screen")
    func popToRootThenPushShowsTheNewRoute() async {
        let host = HostedRouterView()
        host.router.push(.detail(1))
        #expect(await host.viewModel(for: 1) != nil)

        host.router.popToRoot()
        host.router.push(.detail(2))

        #expect(await host.viewModel(for: 2) != nil)
    }

    @Test("A screen keeps its ViewModel while others are pushed over it and popped")
    func coveredScreenKeepsItsViewModel() async throws {
        let host = HostedRouterView()
        host.router.push(.detail(1))
        let original = try #require(await host.viewModel(for: 1))

        host.router.push(.detail(2))
        #expect(await host.viewModel(for: 2) != nil)
        host.router.pop()

        #expect(await host.viewModel(for: 1) === original)
    }

    @Test("A screen keeps its ViewModel when the new stack has the same route at its depth")
    func equalRouteKeepsItsViewModel() async throws {
        let host = HostedRouterView()
        host.router.push(.detail(1))
        let original = try #require(await host.viewModel(for: 1))

        host.router.navigate(to: [.detail(1), .detail(2)], strategy: .replace)
        #expect(await host.viewModel(for: 2) != nil)
        host.router.pop()

        #expect(await host.viewModel(for: 1) === original)
    }
}
#endif
