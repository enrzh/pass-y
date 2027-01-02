import BitwardenKit
import BitwardenResources
import BitwardenSdk
import Foundation

// MARK: - VaultGroupState

/// The state of a `VaultGroupView`.
struct VaultGroupState: Equatable, Sendable {
    // MARK: Types

    /// The type of button to display in the view to add a new item. This is used for both the empty
    /// state new item button and the floating action button.
    ///
    enum NewItemButtonType: Equatable {
        /// The standard button which performs an action on tap.
        case button

        /// A button which displays a menu.
        case menu
    }

    // MARK: Properties

    /// The title of the add item button.
    var addItemButtonTitle: String {
        switch group {
        case .bankAccount:
            Localizations.addBankAccount
        case .card:
            Localizations.addCard
        case .driversLicense:
            Localizations.addLicense
        case .collection, .folder:
            Localizations.addItem
        case .identity:
            Localizations.addIdentity
        case .login:
            Localizations.addLogin
        case .secureNote:
            Localizations.addNote
        default:
            Localizations.addItem
        }
    }

    /// Whether the vault filter can be shown.
    var canShowVaultFilter = true

    /// Whether there is data for the vault group.
    var emptyData: Bool {
        loadingState.data.isEmptyOrNil
    }

    /// The number of items the row that opened this page showed (`nil` when unknown). Until the first stream value
    /// arrives the page shows this count under its title, so the title block never changes its layout.
    var expectedItemCount: Int?

    /// The type of the new item button in the empty state and FAB to display based on which group
    /// type is shown.
    var newItemButtonType: NewItemButtonType? {
        if let cipherType = CipherType(group: group), !itemTypesUserCanCreate.contains(cipherType) {
            return nil
        }

        switch group {
        case .bankAccount, .card, .driversLicense, .identity, .login, .passport, .secureNote:
            return .button
        case .collection, .folder, .noFolder:
            return .menu
        case .archive, .sshKey, .totp, .trash:
            return nil
        }
    }

    /// The `VaultListGroup` being displayed.
    var group: VaultListGroup = .login

    /// Whether the user has a Premium account.
    var hasPremium: Bool = false

    /// The base url used to fetch icons.
    var iconBaseURL: URL?

    /// List of available item type for creation.
    var itemTypesUserCanCreate: [CipherType] = []

    /// Whether the policy is enforced to disable personal vault ownership.
    var isPersonalOwnershipDisabled: Bool = false

    /// Whether the list is in Select mode (Apple Passwords).
    var isSelecting = false

    /// The ids of the items selected in Select mode.
    var selection = Set<String>()

    /// Is the view searching.
    var isSearching: Bool = false

    /// The ids of the items Select mode can act on (ciphers; no folder or code rows).
    var selectableIds: Set<String> {
        Set((loadingState.data ?? []).flatMap(\.items).filter(\.isCipherItem).map(\.id))
    }

    /// Whether every selectable item is selected ("Deselect All" instead of "Select All").
    var isEverythingSelected: Bool {
        let selectableIds = selectableIds
        return !selectableIds.isEmpty && selectableIds.isSubset(of: selection)
    }

    /// Whether the selected items can be archived from this page (everywhere but in the archive itself).
    var canArchiveSelection: Bool { group != .archive }

    /// The current loading state.
    var loadingState: LoadingState<[VaultListSection]> = .loading(nil)

    /// The string to use in the empty view.
    var noItemsString: String {
        switch group {
        case .archive:
            Localizations.archiveEmptyDescriptionLong
        case .bankAccount:
            Localizations.thereAreNoBankAccountsInYourVault
        case .card:
            Localizations.thereAreNoCardsInYourVault
        case .collection:
            Localizations.thereAreNoItemsInThisSharedFolder
        case .folder:
            Localizations.noItemsFolder
        case .identity:
            Localizations.thereAreNoIdentitiesInYourVault
        case .login:
            Localizations.thereAreNoLoginsInYourVault
        case .passport:
            Localizations.thereAreNoPassportsInYourVault
        case .secureNote:
            Localizations.thereAreNoNotesInYourVault
        case .sshKey:
            Localizations.thereAreNoSSHKeysInYourVault
        case .trash:
            Localizations.noItemsTrash
        default:
            Localizations.noItems
        }
    }

    /// The string to use as the title of the empty view.
    var noItemsTitle: String? {
        switch group {
        case .archive:
            Localizations.archiveIsEmpty
        default:
            nil
        }
    }

    /// The folders the user can move items to.
    var folders = [FolderView]()

    /// The list of organizations the user is a member of.
    var organizations = [Organization]()

    /// An array of results matching the `searchText`.
    var searchResults = [VaultListItem]()

    /// The text in the search bar.
    var searchText = ""

    /// The search vault filter used to display a single or all vaults for the user.
    var searchVaultFilterType = VaultFilterType.allVaults

    /// Whether to show the special web icons.
    var showWebIcons = true

    /// A toast message to show in the view.
    var toast: Toast?

    /// The url to open in the device's web browser.
    var url: URL?

    /// The state for showing the vault filter.
    var vaultFilterState: SearchVaultFilterRowState {
        SearchVaultFilterRowState(
            canShowVaultFilter: canShowVaultFilter,
            isPersonalOwnershipDisabled: isPersonalOwnershipDisabled,
            organizations: organizations,
            searchVaultFilterType: searchVaultFilterType,
        )
    }

    /// The vault filter used to display a single or all vaults for the user.
    let vaultFilterType: VaultFilterType

    /// The number of items the page shows: the loaded items, or the expected count while loading.
    var displayedItemCount: Int? {
        switch loadingState {
        case let .data(sections): sections.reduce(0) { $0 + $1.items.count }
        default: expectedItemCount
        }
    }
}

// MARK: - VaultGroupCacheKey

/// Identifies the content of a group page: the group and the vault filter it was opened with.
struct VaultGroupCacheKey: Hashable {
    /// The group shown.
    let group: VaultListGroup

    /// The vault filter applied.
    let filter: VaultFilterType
}
