#if canImport(UIKit)
import SwiftUI
import UIKit

/// A read-only `UITextView` for a whole body. It lays out only what's on screen, so
/// a long body stays responsive, and it gives select, copy and find, which SwiftUI's
/// `Text` doesn't.
struct BodyTextView: UIViewRepresentable {

    /// Lets the screen around the text view open its find bar.
    @MainActor
    final class Controller {

        fileprivate weak var textView: UITextView?

        /// Shows the text view's find bar.
        func presentFind() {
            textView?.findInteraction?.presentFindNavigator(showingReplace: false)
        }
    }

    let text: String
    let controller: Controller

    func makeUIView(context: Context) -> UITextView {
        // TextKit 1: TextKit 2 places a far find match by estimated line heights, so in
        // a long body it scrolls to, and highlights, the wrong line.
        let view = UITextView(usingTextLayoutManager: false)
        view.layoutManager.allowsNonContiguousLayout = true
        view.isEditable = false
        view.isSelectable = true
        view.isFindInteractionEnabled = true
        view.alwaysBounceVertical = true
        view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        view.font = .monospacedSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .caption1).pointSize, weight: .regular)
        view.text = text
        context.coordinator.shownText = text
        controller.textView = view
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        if context.coordinator.shownText != text {
            view.text = text
            context.coordinator.shownText = text
        }
        controller.textView = view
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    /// Remembers the text last handed to the view, so an update doesn't reset it.
    @MainActor
    final class Coordinator {
        var shownText = ""
    }
}
#endif
