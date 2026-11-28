import BitwardenKit

// MARK: - OfflineCopyAction

/// Actions of the iCloud offline copy viewer.
///
enum OfflineCopyAction: Equatable {
    /// Another copy should be picked (back to the list of copies).
    case chooseAnotherCopy

    /// The close button was tapped.
    case close

    /// A field value should be copied.
    case copyField(OfflineCopyField)

    /// The lock button was tapped (closes the copy, keeps the viewer).
    case lock

    /// The master password changed.
    case masterPasswordChanged(String)

    /// The master password reveal button was tapped.
    case revealPasswordChanged(Bool)

    /// The navigation stack changed (an item page was opened or closed).
    case navigationPathChanged([String])

    /// The search text changed.
    case searchTextChanged(String)

    /// A copy was picked.
    case selectCopy(OfflineCopySummary)

    /// The toast was shown or hidden.
    case toastShown(Toast?)
}
