import BitwardenKit
import BitwardenSdk
import Foundation

// MARK: - OfflineVaultCopy

/// The iCloud offline copy of a vault (Settings > Vault > iCloud offline copy): exactly the ciphertext the server already
/// holds for the account plus what the SDK needs to open it with the master password. It holds no plaintext, no key that
/// opens the data without the master password and no tokens.
///
/// - Items: the personal items of the export filter (`ExportVaultService.fetchAllCiphersToExport`: no trash, no
///   organization items, no restricted item types; archived items included), without attachments.
/// - Folders: the folders as stored (encrypted names).
/// - Unlock: the master-password-wrapped user key with KDF and salt (`masterPasswordUnlock`), the account cryptographic
///   state (wrapped private key; signing key and signed security state for V2 accounts), the e-mail and the user ID.
///
struct OfflineVaultCopy: Codable, Equatable {
    // MARK: Types

    /// An item: the server's encrypted response model without attachments.
    typealias Item = CipherDetailsResponseModel

    // MARK: Constants

    /// The current format version. A reader rejects a higher version.
    static let currentFormatVersion = 1

    // MARK: Properties

    /// The format version of this file.
    var formatVersion: Int = OfflineVaultCopy.currentFormatVersion

    /// When the copy was made.
    var createdDate: Date

    /// The account's user ID.
    var userId: String

    /// The account's e-mail address (shown to pick a copy and needed by the SDK).
    var email: String

    /// The account's server URL (to match the copy to the server chosen at the login).
    var serverURL: String?

    /// The account's server URLs, to restore the account. Missing in older copies.
    var environmentURLs: EnvironmentURLData?

    /// The master-password-wrapped user key, its KDF configuration and salt.
    var masterPasswordUnlock: MasterPasswordUnlockResponseModel

    /// The account cryptographic state (keys wrapped by the user key).
    var accountCryptographicState: WrappedAccountCryptographicState

    /// The encrypted items.
    var items: [Item]

    /// The encrypted folders.
    var folders: [FolderResponseModel]
}

// MARK: - OfflineCopySummary

/// Whose copy it is and how old.
///
struct OfflineCopySummary: Equatable, Identifiable, Hashable {
    /// The file name of the copy (one per account).
    let fileName: String

    /// The account's user ID.
    let userId: String

    /// The account's e-mail address.
    let email: String

    /// The account's server URL.
    let serverURL: String?

    /// The account's server URLs.
    var environmentURLs: EnvironmentURLData?

    /// When the copy was made.
    let createdDate: Date

    /// The number of items in the copy.
    let itemCount: Int

    var id: String { fileName }
}

// MARK: - OfflineCopyList

/// The copies found on this device and in iCloud.
///
struct OfflineCopyList: Equatable {
    /// The readable copies, newest first.
    var copies = [OfflineCopySummary]()

    /// The number of copies in iCloud that are not downloaded yet (their download was started).
    var pendingDownloads = 0

    /// The iCloud state.
    var availability = OfflineCopyCloudAvailability.unavailable
}

// MARK: - OfflineCopyCloudAvailability

/// Whether the app's iCloud container can be used.
///
enum OfflineCopyCloudAvailability: Codable, Equatable {
    /// The container is available.
    case available

    /// No iCloud account is signed in (or iCloud Drive is off for the app).
    case signedOut

    /// The container cannot be reached (iCloud is signed in but the container is not provisioned or not ready).
    case unavailable
}

// MARK: - OfflineCopySettings

/// The per-account configuration of the iCloud offline copy, stored in `AppSettingsStore`. The switch is on while a
/// configuration exists. It holds no vault data.
///
struct OfflineCopySettings: Codable, Equatable {
    /// The time of the last successful write to iCloud.
    var lastCloudWriteDate: Date?

    /// The time of the last successful write of the local copy.
    var lastLocalWriteDate: Date?

    /// The fingerprint (SHA-256 of the copy without its date) of the last written copy, to skip writes without changes.
    var lastFingerprint: String?

    /// The time the copy was last compared with the stored vault (written or found unchanged).
    var lastCheckDate: Date?

    /// The error of the last attempt, `nil` when it succeeded.
    var lastFailure: OfflineCopyFailure?
}

// MARK: - OfflineCopyFailure

/// Why writing the copy failed. Persisted so the settings page can show it.
///
enum OfflineCopyFailure: Codable, Equatable, Error {
    /// The copy could not be built from the local data (no synced vault yet, missing account data).
    case buildFailed

    /// iCloud is not signed in; the copy is kept on this device only until it is.
    case iCloudSignedOut

    /// The iCloud container is not available; the copy is kept on this device only until it is.
    case iCloudUnavailable

    /// Writing a file failed (the message is the system description).
    case writeFailed(String)
}

// MARK: - OfflineCopyIneligibility

/// Why the offline copy cannot be used for an account.
///
enum OfflineCopyIneligibility: Equatable {
    /// An organization policy disables the personal vault export.
    case disabledByPolicy

    /// The account has no master password (SSO with trusted devices, Key Connector).
    case noMasterPassword
}

// MARK: - OfflineCopyStatus

/// The state of the iCloud offline copy of an account, as shown in Settings > Vault.
///
struct OfflineCopyStatus: Equatable {
    /// The status while the copy is off.
    static let off = OfflineCopyStatus()

    /// Whether the switch is on.
    var isEnabled = false

    /// Why the copy cannot be switched on, `nil` when it can.
    var ineligibility: OfflineCopyIneligibility?

    /// The iCloud state.
    var availability = OfflineCopyCloudAvailability.available

    /// The time of the last successful write to iCloud.
    var lastCloudWriteDate: Date?

    /// The time the copy was last compared with the stored vault.
    var lastCheckDate: Date?

    /// The error of the last attempt.
    var lastFailure: OfflineCopyFailure?
}

// MARK: - OfflineCopyError

/// Errors of the offline copy calls.
///
enum OfflineCopyError: Error, Equatable {
    /// The copy file could not be read or has an unknown format.
    case unreadable

    /// The copy was made by a newer app version.
    case unsupportedVersion

    /// The master password does not open the copy.
    case wrongPassword

    /// A copy in iCloud is not downloaded yet.
    case stillDownloading

    /// The account cannot use the offline copy.
    case ineligible(OfflineCopyIneligibility)

    /// The copy on this device was deleted, but iCloud could not be reached, so the copy in iCloud may remain.
    case iCloudCopyNotDeleted
}
