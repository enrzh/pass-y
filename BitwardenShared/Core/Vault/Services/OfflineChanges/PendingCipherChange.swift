import BitwardenKit
import BitwardenSdk
import Foundation
import Networking

// MARK: - PendingCipherChange

/// An item added or edited while the server could not be reached, kept until it is sent. It is self-contained (the
/// encrypted item) and stored apart from the synced vault, so neither a sync nor a logout loses it; it is removed when
/// the server has it, or with the account's deletion.
///
struct PendingCipherChange: Codable, Equatable {
    // MARK: Types

    /// What has to be sent.
    enum Kind: String, Codable {
        /// A new item (its ID exists only on this device).
        case add
        /// A change to an item of the server.
        case update
    }

    // MARK: Properties

    /// What has to be sent.
    var kind: Kind

    /// The encrypted item as it is shown on this device.
    var item: CipherDetailsResponseModel

    /// The ID of the user who encrypted the item.
    var encryptedFor: String

    /// The ID of the key used to encrypt the item.
    var encryptedByKeyId: String?

    /// Changes with every edit, to notice an edit made while the change was being sent.
    var version = UUID()

    /// The item's ID.
    var cipherId: String { item.id }
}

// MARK: - PendingCipherChangesResult

/// What sending the pending changes did.
///
struct PendingCipherChangesResult: Equatable {
    /// The number of changes the server now has.
    var sent = 0

    /// The number of changes saved as a separate copy because the item changed or vanished on the server.
    var copies = 0

    /// The number of changes the server refused; they stay pending.
    var failed = 0
}

// MARK: - Error

extension Error {
    /// Whether the server could not be reached (as opposed to a server that answered with a refusal).
    var isServerUnreachable: Bool {
        if let urlError = self as? URLError {
            return urlError.code != .cancelled
        }
        if let responseError = self as? ResponseValidationError {
            // A reverse proxy in front of a stopped server.
            return [502, 503, 504].contains(responseError.response.statusCode)
        }
        return false
    }
}
