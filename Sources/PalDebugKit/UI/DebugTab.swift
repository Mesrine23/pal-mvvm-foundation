#if canImport(UIKit)
import SwiftUI

/// A debug-menu tab with the built-in tabs' chrome: a navigation stack with an inline
/// title, a Done button that closes the menu, and a tab-bar item.
///
/// Wrap each tab you pass to ``PalDebugTools/present(extraTabs:)`` in one:
///
/// ```swift
/// PalDebugTools.shared.present {
///     DebugTab("Session", systemImage: "key") {
///         SessionDebugView(model: session)
///     }
/// }
/// ```
///
/// The menu runs in a window of its own, so environment values your app sets on its
/// root view don't reach the tab: pass what it needs through its initializer.
public struct DebugTab<Content: View>: View {

    private let title: String
    private let systemImage: String
    private let content: Content

    /// Creates a debug-menu tab.
    /// - Parameters:
    ///   - title: The tab's title, shown as given in its navigation bar and tab-bar item.
    ///   - systemImage: The SF Symbol for its tab-bar item.
    ///   - content: The tab's content.
    public init(_ title: String, systemImage: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.systemImage = systemImage
        self.content = content()
    }

    public var body: some View {
        NavigationStack {
            content
                .navigationTitle(Text(verbatim: title))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            PalDebugTools.shared.dismiss()
                        } label: {
                            Text(verbatim: "Done")
                        }
                    }
                }
        }
        .tabItem {
            Label {
                Text(verbatim: title)
            } icon: {
                Image(systemName: systemImage)
            }
        }
    }
}
#endif
