#if canImport(UIKit)
import SwiftUI

/// The shake menu: a tab bar over Logs / API / Mocks, plus any app-supplied tabs.
struct PalDebugMenu<ExtraTabs: View>: View {

    let logStore: NetworkLogStore
    let mockRegistry: MockRegistry
    let environmentStore: EnvironmentStore
    @ViewBuilder let extraTabs: () -> ExtraTabs

    var body: some View {
        TabView {
            DebugTab("Logs", systemImage: "list.bullet.rectangle") { LogsView(store: logStore) }
            DebugTab("API", systemImage: "network") { APIEnvironmentView(store: environmentStore) }
            DebugTab("Mocks", systemImage: "circle.dashed") { MocksView(registry: mockRegistry, logStore: logStore) }
            extraTabs()
        }
    }
}
#endif
