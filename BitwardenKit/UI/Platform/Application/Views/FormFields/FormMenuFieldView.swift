import SwiftUI

// MARK: - FormMenuField

/// The data necessary for displaying a `FormMenuFieldView`.
///
public struct FormMenuField<State, T: Menuable>: Equatable, Identifiable {
    // MARK: Properties

    /// The accessibility identifier to apply to the field.
    public let accessibilityIdentifier: String?

    /// The footer text displayed below the menu field.
    public let footer: String?

    /// A key path for updating the backing value for the menu field.
    public let keyPath: WritableKeyPath<State, T>

    /// The options displayed in the menu.
    public let options: [T]

    /// The current selection.
    public let selection: T

    /// The title of the field.
    public let title: String

    // MARK: Identifiable

    public var id: String {
        "FormMenuField-\(title)"
    }

    // MARK: Initialization

    /// Initialize a `FormMenuField`.
    ///
    /// - Parameters:
    ///   - accessibilityIdentifier: The accessibility identifier given to the menu field.
    ///   - footer: The footer text displayed below the menu field.
    ///   - keyPath: A key path for updating the backing value for the menu field.
    ///   - options: The options displayed in the menu.
    ///   - selection: The current selection.
    ///   - title: The title of the field.
    public init(
        accessibilityIdentifier: String?,
        footer: String? = nil,
        keyPath: WritableKeyPath<State, T>,
        options: [T],
        selection: T,
        title: String,
    ) {
        self.accessibilityIdentifier = accessibilityIdentifier
        self.footer = footer
        self.keyPath = keyPath
        self.options = options
        self.selection = selection
        self.title = title
    }
}

// MARK: - FormMenuFieldView
