#if canImport(UIKit)
import SwiftUI
import UIKit

/// An editable `UITextView` that keeps what's typed: smart quotes, smart dashes,
/// smart insert and delete, autocorrection, capitalization, spell-check and inline
/// predictions are off, so a typed JSON body stays valid JSON. SwiftUI's
/// `TextEditor` can't turn smart punctuation off.
struct PlainTextEditor: UIViewRepresentable {

    @Binding var text: String

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.smartInsertDeleteType = .no
        view.autocorrectionType = .no
        view.autocapitalizationType = .none
        view.spellCheckingType = .no
        view.inlinePredictionType = .no
        view.backgroundColor = .clear
        view.font = .monospacedSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .caption1).pointSize, weight: .regular)
        view.text = text
        view.delegate = context.coordinator
        context.coordinator.shownText = text
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.text = $text
        // While it's being edited, the view holds the newest text, and a binding read
        // during an update can lag a keystroke behind it: writing that back drops a key.
        guard !view.isFirstResponder, context.coordinator.shownText != text else { return }
        view.text = text
        context.coordinator.shownText = text
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    /// Hands each edit to the binding, and remembers the text the view shows, so an
    /// update with that same text doesn't reset the view and its cursor.
    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var text: Binding<String>
        var shownText = ""

        init(text: Binding<String>) {
            self.text = text
        }

        func textViewDidChange(_ textView: UITextView) {
            shownText = textView.text
            text.wrappedValue = textView.text
        }
    }
}
#endif
