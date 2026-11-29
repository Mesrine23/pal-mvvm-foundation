#if canImport(UIKit)
import SwiftUI
import UIKit

public extension View {

    /// Calls `action` when the device is shaken. The only way to detect a shake —
    /// it rides UIKit's motion responder chain, which SwiftUI doesn't surface. While
    /// a text field or text view is being edited, the shake goes to it instead, and
    /// the detector takes the shake back when editing ends.
    func onShake(perform action: @escaping () -> Void) -> some View {
        background(ShakeDetector(onShake: action))
    }
}

private struct ShakeDetector: UIViewControllerRepresentable {
    let onShake: () -> Void

    func makeUIViewController(context: Context) -> ShakeResponderController {
        ShakeResponderController(onShake: onShake)
    }

    func updateUIViewController(_ controller: ShakeResponderController, context: Context) {
        controller.onShake = onShake
    }
}

private final class ShakeResponderController: UIViewController {
    var onShake: () -> Void
    private var editingChanges = 0

    init(onShake: @escaping () -> Void) {
        self.onShake = onShake
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var canBecomeFirstResponder: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(editingBegan), name: UITextField.textDidBeginEditingNotification, object: nil)
        center.addObserver(self, selector: #selector(editingBegan), name: UITextView.textDidBeginEditingNotification, object: nil)
        center.addObserver(self, selector: #selector(editingEnded(_:)), name: UITextField.textDidEndEditingNotification, object: nil)
        center.addObserver(self, selector: #selector(editingEnded(_:)), name: UITextView.textDidEndEditingNotification, object: nil)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        becomeFirstResponder()
    }

    override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake {
            onShake()
        }
    }

    @objc private func editingBegan() {
        editingChanges &+= 1
    }

    // A text field that stops editing leaves its window with no first responder, so
    // shakes would no longer reach this controller. It takes the role back a turn
    // later, unless editing began again meanwhile (focus moving to the next field).
    @objc private func editingEnded(_ notification: Notification) {
        guard let window = viewIfLoaded?.window, (notification.object as? UIView)?.window === window else { return }
        editingChanges &+= 1
        let change = editingChanges
        DispatchQueue.main.async { [weak self] in
            guard let self, self.editingChanges == change, self.viewIfLoaded?.window != nil else { return }
            self.becomeFirstResponder()
        }
    }
}
#endif
