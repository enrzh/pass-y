import BitwardenKit
import Foundation

// MARK: - OfflineCopyState

/// The state of the read-only iCloud offline copy viewer.
///
struct OfflineCopyState: Equatable {
    // MARK: Types

    /// What the viewer shows.
    enum Phase: Equatable {
        /// Looking for copies.
        case loading

        /// No copy found (or the copies are still being downloaded from iCloud).
        case empty

        /// More than one copy: pick one.
        case choose

        /// A copy is picked: enter the master password.
        case locked

        /// The copy is open.
        case open
    }

    // MARK: Properties

    /// What the viewer shows.
    var phase = Phase.loading

    /// The copies found.
    var list = OfflineCopyList()

    /// The picked copy.
    var selectedCopy: OfflineCopySummary?

    /// The entered master password.
    var masterPassword = ""

    /// Whether the master password is shown.
    var isPasswordRevealed = false

    /// Whether the copy is being opened.
    var isOpening = false

    /// The message below the password field (wrong password ...).
    var errorMessage: String?

    /// The items of the open copy.
    var items = [OfflineCopyItem]()

    /// The number of items that could not be decrypted.
    var undecryptableItemCount = 0

    /// The current verification codes by TOTP key.
    var totpCodes = [String: TOTPCodeModel]()

    /// The search text.
    var searchText = ""

    /// The IDs of the items pushed on the viewer's navigation stack (the open item page).
    var navigationPath = [String]()

    /// A toast.
    var toast: Toast?

    // MARK: Computed Properties

    /// The items matching the search text.
    var filteredItems: [OfflineCopyItem] {
        items.filter { $0.matches(searchText) }
    }

    /// The item with an ID, `nil` when the copy is closed.
    func item(id: String) -> OfflineCopyItem? {
        items.first { $0.id == id }
    }

    /// Whether the open button is enabled.
    var isOpenButtonEnabled: Bool {
        !masterPassword.isEmpty && !isOpening
    }
}
