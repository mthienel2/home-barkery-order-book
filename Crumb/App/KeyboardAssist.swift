import UIKit

/// App-wide keyboard behavior, set up once at launch so every screen and sheet gets it:
/// - Number, decimal and phone keypads get a toolbar with a Done button (they have no return key).
/// - Tapping a number field selects what's there, so typing replaces it instead of appending.
/// - Tapping anywhere outside a text field closes the keyboard. Taps still reach buttons and rows.
/// SwiftUI text fields are UITextFields underneath, which is what makes a global hook possible.
@MainActor
final class KeyboardAssist: NSObject, UIGestureRecognizerDelegate {
    static let shared = KeyboardAssist()
    private static let tapName = "crumb.dismissKeyboard"
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(textFieldDidBegin(_:)), name: UITextField.textDidBeginEditingNotification, object: nil)
        center.addObserver(self, selector: #selector(windowDidBecomeKey(_:)), name: UIWindow.didBecomeKeyNotification, object: nil)
    }

    // MARK: Done button and select-all

    private static let keypads: Set<UIKeyboardType> = [.decimalPad, .numberPad, .asciiCapableNumberPad, .phonePad, .numbersAndPunctuation]

    @objc private func textFieldDidBegin(_ note: Notification) {
        guard let field = note.object as? UITextField, Self.keypads.contains(field.keyboardType) else { return }
        if field.inputAccessoryView == nil {
            let bar = UIToolbar()
            bar.items = [
                UIBarButtonItem(systemItem: .flexibleSpace),
                UIBarButtonItem(title: "Done", style: .done, target: field, action: #selector(UIResponder.resignFirstResponder)),
            ]
            bar.tintColor = UIColor(red: 0xD6 / 255, green: 0x33 / 255, blue: 0x6C / 255, alpha: 1) // Sprinkles.accent
            bar.sizeToFit()
            field.inputAccessoryView = bar
            field.reloadInputViews()
        }
        if field.keyboardType != .phonePad, !(field.text ?? "").isEmpty {
            DispatchQueue.main.async { field.selectAll(nil) }
        }
    }

    // MARK: Tap outside to dismiss

    @objc private func windowDidBecomeKey(_ note: Notification) {
        guard let window = note.object as? UIWindow,
              !(window.gestureRecognizers ?? []).contains(where: { $0.name == Self.tapName }) else { return }
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.name = Self.tapName
        tap.cancelsTouchesInView = false
        tap.delaysTouchesBegan = false
        tap.delaysTouchesEnded = false
        tap.delegate = self
        window.addGestureRecognizer(tap)
    }

    @objc private func handleTap(_ tap: UITapGestureRecognizer) {
        tap.view?.endEditing(true)
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // Let taps on a text field or text view through untouched, so moving between fields works.
        var view = touch.view
        while let v = view {
            if v is UITextField || v is UITextView { return false }
            view = v.superview
        }
        return true
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}
