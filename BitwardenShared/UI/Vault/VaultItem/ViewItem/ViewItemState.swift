import BitwardenKit
import BitwardenResources
@preconcurrency import BitwardenSdk
import Foundation

// MARK: - ViewItemState

/// The state of a `ViewItemProcessor`.
struct ViewItemState: Equatable, Sendable {
    // MARK: Properties

    /// A flag indicating if the current cipher can be cloned.
    var canClone: Bool {
        switch loadingState {
        case let .data(state):
            state.cipher.organizationId == nil
        case .error, .loading:
            false
        }
    }

    /// Whether the cipher can be edited.
    var canEdit: Bool {
        loadingState.data?.cipher.deletedDate == nil
    }

    /// Whether the item can be moved into a folder ("Move to folder" of the "…" menu): editable and not deleted.
    var canMoveToFolder: Bool {
        guard let cipher = loadingState.data?.cipher else { return false }
        return cipher.deletedDate == nil && cipher.edit
    }

    /// The user's folders ("Move to folder").
    var folders = [FolderView]()

    /// Whether the item was saved on this device only and still has to be sent to the server.
    var isNotSentYet = false

    /// The current state. If this state is not `.loading`, this value will contain an associated value with the
    /// appropriate internal state.
    var loadingState: LoadingState<CipherItemState> = .loading(nil)

    /// A flag indicating if the user has Premium features.
    var hasPremiumFeatures = false

    /// The view's navigation title.
    var navigationTitle: String {
        guard let item = loadingState.data else { return "" }
        return switch item.type {
        case .bankAccount: Localizations.viewBankAccount
        case .card: Localizations.viewCard
        case .driversLicense: Localizations.viewLicense
        case .identity: Localizations.viewIdentity
        case .login: Localizations.viewLogin
        case .passport: Localizations.viewPassport
        case .secureNote: Localizations.viewNote
        case .sshKey: Localizations.viewSSHKey
        }
    }

    /// The password history of the item.
    var passwordHistory: [PasswordHistoryView]?

    /// A toast message to show in the view.
    var toast: Toast?

    /// The URL to open in the device's web browser.
    var url: URL?
}

extension ViewItemState {
    // MARK: Initialization

    /// Creates a new `ViewItemState` from a provided `CipherView` from the vault.
    ///
    /// - Parameters:
    ///   - cipherView: The `CipherView` to create this state with.
    ///   - hasPremium: Does the account have Premium features.
    ///   - iconBaseURL: The base url used to fetch icons.
    ///
    init?(
        cipherView: CipherView,
        hasPremium: Bool,
        iconBaseURL: URL?,
    ) {
        guard let cipherItemState = CipherItemState(
            existing: cipherView,
            hasPremium: hasPremium,
            iconBaseURL: iconBaseURL,
        ) else { return nil }
        self.init(loadingState: .data(cipherItemState))
        hasPremiumFeatures = cipherItemState.accountHasPremium
        passwordHistory = cipherView.passwordHistory
    }
}
