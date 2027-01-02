import BitwardenKit

// MARK: - VaultGroupAction

/// Actions that can be processed by a `VaultGroupProcessor`.
enum VaultGroupAction: Equatable, Sendable {
    /// The add item button was pressed.
    ///
    /// - Parameter type: The type of item to add. If `nil` this will default to a type based on the
    ///     vault group being shown or `login` as a fallback.
    ///
    case addItemPressed(_ type: CipherType?)

    /// The url has been opened so clear the value in the state.
    case clearURL

    /// The copy TOTP Code button was pressed.
    ///
    case copyTOTPCode(_ code: String)

    /// "Edit folder" was chosen in the long-press menu of a folder the user created.
    case editFolder(_ item: VaultListItem)

    /// The user has started or stopped searching.
    case searchStateChanged(isSearching: Bool)

    /// The search bar's text was changed.
    ///
    case searchTextChanged(String)

    /// The selected vault filter for search changed.
    case searchVaultFilterChanged(VaultFilterType)

    /// The selection in Select mode changed (item ids).
    case selectionChanged(Set<String>)

    /// "Select All" (`true`) or "Deselect All" (`false`) was pressed in Select mode.
    case setAllSelected(Bool)

    /// Select mode was turned on or off (clears the selection).
    case setSelecting(Bool)

    /// The toast was shown or hidden.
    case toastShown(Toast?)
}
