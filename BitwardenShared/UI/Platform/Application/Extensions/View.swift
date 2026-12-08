import BitwardenKit
import BitwardenResources
import SwiftUI

// MARK: - View

/// Helper functions extended off the `View` protocol.
///
extension View {
    /// Focuses next field in sequence, from the given `FocusState`.
    /// Requires a currently active focus state and a next field available in the sequence.
    /// (https://stackoverflow.com/a/71531523)
    ///
    /// Example usage:
    /// ```
    /// .onSubmit { self.focusNextField($focusedField) }
    /// ```
    /// Given that `focusField` is an enum that represents the focusable fields. For example:
    /// ```
    /// @FocusState private var focusedField: Field?
    /// enum Field: Int, Hashable {
    ///    case name
    ///    case country
    ///    case city
    /// }
    /// ```
    ///
    /// - Parameter field: next field to be focused.
    ///
    func focusNextField<F: RawRepresentable>(_ field: FocusState<F?>.Binding) where F.RawValue == Int {
        guard let currentValue = field.wrappedValue else { return }
        let nextValue = currentValue.rawValue + 1
        if let newValue = F(rawValue: nextValue) {
            field.wrappedValue = newValue
        }
    }

    /// Dismisses the keyboard when the view appears.
    /// Safe for use in both app targets and app extensions.
    ///
    func dismissKeyboardOnAppear() -> some View {
        background(KeyboardDismissOnAppearView())
    }
}

// MARK: - KeyboardDismissOnAppearView

/// A transparent UIViewRepresentable that dismisses the keyboard when it appears.
/// Uses `window?.endEditing(true)` to avoid `UIApplication.shared`, making it
/// safe for use in both app targets and app extensions.
///
private struct KeyboardDismissOnAppearView: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.backgroundColor = .clear

        // Wait a bit so the animation ends and also until the keyboard is actually shown to be dismissed.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            view.window?.endEditing(true)
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
