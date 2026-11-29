import BitwardenKit
import BitwardenSdk
import Combine
import Foundation
import Networking

// MARK: - CipherService

/// A protocol for a `CipherService` which manages syncing and updates to the user's ciphers.
///
protocol CipherService {
    /// Adds a cipher for the current user both in the backend and in local storage.
    ///
    /// - Parameters:
    ///   - cipher: The cipher to add.
    ///   - encryptedByKeyId: The hex-encoded ID of the key used to encrypt the `cipher`.
    ///   - encryptedFor: The user ID who encrypted the `cipher`.
    /// - Returns: The cipher as persisted to local storage, including the id assigned by the backend.
    ///
    @discardableResult
    func addCipherWithServer(_ cipher: Cipher, encryptedByKeyId: String?, encryptedFor: String) async throws -> Cipher

    /// Archives a cipher for the current user both in the backend and in local storage.
    ///
    /// - Parameters:
    ///  - id: The id of the cipher to be archived.
    ///  - cipher: The cipher that the user is archiving.
    ///
    func archiveCipherWithServer(id: String, _ cipher: Cipher) async throws

    /// Shares multiple ciphers with an organization and updates the locally stored data.
    ///
    /// - Parameters:
    ///   - encryptionContexts: The encryption contexts containing the ciphers and per-cipher encryption metadata.
    ///   - collectionIds: The collection IDs to associate with the ciphers.
    func bulkShareCiphersWithServer(
        _ encryptionContexts: [EncryptionContext],
        collectionIds: [String],
    ) async throws

    /// Returns the count of ciphers in the data store for the current user.
    ///
    func cipherCount() async throws -> Int

    /// Whether an item of the current user still has to be sent to the server.
    ///
    /// - Parameter id: The item's ID.
    ///
    func hasPendingChange(cipherId id: String) async -> Bool

    /// Sends the items added or edited while the server could not be reached.
    ///
    /// - Parameter makeConflictCopy: Turns an item the server refused as outdated into a new item (renamed, without ID).
    /// - Returns: What was sent.
    /// - Throws: When the server cannot be reached; the remaining changes stay pending.
    ///
    @discardableResult
    func sendPendingChanges(
        makeConflictCopy: @escaping (Cipher) async throws -> EncryptionContext,
    ) async throws -> PendingCipherChangesResult

    /// Delete a cipher's attachment for the current user both in the backend and in local storage.
    ///
    /// - Parameters:
    ///   - attachmentId: The id of the attachment to delete.
    ///   - cipherId: The id of the cipher that owns the attachment.
    ///
    /// - Returns: The updated cipher with one less attachment.
    ///
    func deleteAttachmentWithServer(attachmentId: String, cipherId: String) async throws -> Cipher?

    /// Deletes a cipher for the current user both in the backend and in local storage.
    ///
    /// - Parameter id: The id of cipher item to be deleted.
    ///
    func deleteCipherWithServer(id: String) async throws

    /// Deletes a cipher for the current user in local storage.
    ///
    /// - Parameter id: The id of cipher item to be deleted.
    ///
    func deleteCipherWithLocalStorage(id: String) async throws

    /// Download the data of an attachment.
    ///
    /// - Parameters:
    ///   - id: The id of the attachment to download.
    ///   - cipherId: The id of the cipher that owns the attachment.
    ///
    /// - Returns: The url of the temporary file location if it was able to be downloaded.
    ///
    func downloadAttachment(withId id: String, cipherId: String) async throws -> URL?

    /// Attempt to fetch a cipher for the current user with the given id.
    ///
    /// - Parameter id: The id of the cipher to find.
    /// - Returns: The cipher if it was found and `nil` if not.
    ///
    func fetchCipher(withId id: String) async throws -> Cipher?

    /// Fetches all the ciphers for the current user.
    ///
    /// - Returns: The ciphers belonging to the current user.
    ///
    func fetchAllCiphers() async throws -> [Cipher]

    /// Checks whether the current user has any personal ciphers (ciphers with no organization).
    ///
    /// This is more efficient than `fetchAllCiphers()` when you only need to check existence.
    ///
    /// - Returns: `true` if at least one cipher with `organizationId == nil` exists, `false` otherwise.
    ///
    func hasPersonalCiphers() async throws -> Bool

    /// Attempts to synchronize a cipher with the server.
    ///
    /// This method fetches the updated cipher value from the server and updates the value in the
    /// local storage.
    ///
    /// - Parameter id: The id of the cipher to fetch.
    ///
    func syncCipherWithServer(withId id: String) async throws

    /// Replaces the persisted list of ciphers for the current user.
    ///
    /// - Parameters:
    ///   - ciphers: The updated list of ciphers for the user.
    ///   - userId: The user ID associated with the ciphers.
    ///
    func replaceCiphers(_ ciphers: [CipherDetailsResponseModel], userId: String) async throws

    /// Restores a cipher from trash both in the backend and in local storage.
    ///
    /// - Parameters:
    ///  - id: The id of the cipher to be restored.
    ///  - cipher: The cipher that the user is restoring.
    ///
    func restoreCipherWithServer(id: String, _ cipher: Cipher) async throws

    /// Save an attachment to a cipher for the current user, both in the backend and in local storage.
    ///
    /// - Parameters:
    ///   - cipher: The cipher to add the attachment to.
    ///   - attachment: The encrypted attachment data to save.
    ///
    /// - Returns: The updated cipher with one more attachment.
    ///
    func saveAttachmentWithServer(cipher: Cipher, attachment: AttachmentEncryptResult) async throws -> Cipher

    /// Shares a cipher with an organization and updates the locally stored data.
    ///
    /// - Parameters:
    ///   - cipher: The cipher to share.
    ///   - encryptedByKeyId: The hex-encoded ID of the key used to encrypt the `cipher`.
    ///   - encryptedFor: The user ID who encrypted the `cipher`.
    func shareCipherWithServer(_ cipher: Cipher, encryptedByKeyId: String?, encryptedFor: String) async throws

    /// Soft deletes a cipher for the current user both in the backend and in local storage.
    ///
    /// - Parameter cipher: The  cipher item to be soft deleted.
    ///
    func softDeleteCipherWithServer(id: String, _ cipher: Cipher) async throws

    /// Unarchive a cipher both in the backend and in local storage.
    ///
    /// - Parameters:
    ///  - id: The id of the cipher to be unarchived.
    ///  - cipher: The cipher that the user is unarchiving.
    ///
    func unarchiveCipherWithServer(id: String, _ cipher: Cipher) async throws

    /// Updates the cipher's collections for the current user both in the backend and in local storage.
    ///
    /// - Parameter cipher: The cipher to update.
    ///
    func updateCipherCollectionsWithServer(_ cipher: Cipher) async throws

    /// Updates the cipher for the current user both in the backend and in local storage.
    ///
    /// - Parameters:
    ///   - cipher: The cipher to update.
    ///   - encryptedByKeyId: The hex-encoded ID of the key used to encrypt the `cipher`.
    ///   - encryptedFor: The user ID who encrypted the `cipher`.
    func updateCipherWithServer(_ cipher: Cipher, encryptedByKeyId: String?, encryptedFor: String) async throws

    /// Updates the cipher for the current user in local storage only.
    ///
    /// - Parameter cipher: The cipher to update.
    ///
    func updateCipherWithLocalStorage(_ cipher: Cipher) async throws

    // MARK: Publishers

    /// A publisher that emits cipher changes (upsert, delete, replace) as they occur for the current user.
    ///
    /// - Returns: A publisher that emits cipher changes.
    ///
    func cipherChangesPublisher() async throws -> AnyPublisher<CipherChange, Never>

    /// A publisher for the list of ciphers for the current user.
    ///
    /// - Returns: The list of encrypted ciphers.
    ///
    func ciphersPublisher() async throws -> AnyPublisher<[Cipher], Error>
}

// MARK: - DefaultCipherService

class DefaultCipherService: CipherService {
    // MARK: Properties

    /// Holds the changes made while the server could not be reached.
    private let appSettingsStore: AppSettingsStore?

    /// Whether this process keeps and sends pending changes (the main app only, so nothing is sent twice).
    private let handlesPendingChanges: Bool

    /// The service used to make cipher related API requests.
    private let cipherAPIService: CipherAPIService

    /// The data store for managing the persisted ciphers for the user.
    private let cipherDataStore: CipherDataStore

    /// The service used to make file related API requests.
    private let fileAPIService: FileAPIService

    /// Whether pending changes are being sent (one sender at a time, so a new item is not created twice).
    private var isSendingPendingChanges = false

    /// Guards the pending changes and `isSendingPendingChanges`.
    private let pendingLock = NSLock()

    /// The service used by the application to manage account state.
    private let stateService: StateService

    /// The clock.
    private let timeProvider: TimeProvider

    // MARK: Initialization

    /// Initialize a `DefaultCipherService`.
    ///
    /// - Parameters:
    ///   - cipherAPIService: The service used to make cipher related API requests.
    ///   - cipherDataStore: The data store for managing the persisted ciphers for the user.
    ///   - fileAPIService: The service used to make file related API requests.
    ///   - stateService: The service used by the application to manage account state.
    ///   - appSettingsStore: Holds changes made while the server cannot be reached.
    ///   - handlesPendingChanges: Whether this process keeps and sends them (the main app).
    ///   - timeProvider: The clock.
    ///
    init(
        cipherAPIService: CipherAPIService,
        cipherDataStore: CipherDataStore,
        fileAPIService: FileAPIService,
        stateService: StateService,
        appSettingsStore: AppSettingsStore? = nil,
        handlesPendingChanges: Bool = true,
        timeProvider: TimeProvider = CurrentTime(),
    ) {
        self.appSettingsStore = appSettingsStore
        self.handlesPendingChanges = handlesPendingChanges
        self.timeProvider = timeProvider
        self.cipherAPIService = cipherAPIService
        self.cipherDataStore = cipherDataStore
        self.fileAPIService = fileAPIService
        self.stateService = stateService
    }
}

extension DefaultCipherService {
    @discardableResult
    func addCipherWithServer(
        _ cipher: Cipher,
        encryptedByKeyId: String?,
        encryptedFor: String,
    ) async throws -> Cipher {
        let userId = try await stateService.getActiveAccountId()

        do {
            return try await sendNewCipher(
                cipher,
                encryptedByKeyId: encryptedByKeyId,
                encryptedFor: encryptedFor,
                userId: userId,
            )
        } catch {
            guard await canKeepForLater(cipher, after: error, userId: userId) else { throw error }
            // The ID exists only on this device until the server assigns its own.
            let localCipher = cipher.copy(id: UUID().uuidString.lowercased(), revisionDate: cipher.revisionDate)
            try await keepForLater(PendingCipherChange(
                kind: .add,
                item: CipherDetailsResponseModel(cipher: localCipher),
                encryptedFor: encryptedFor,
                encryptedByKeyId: encryptedByKeyId,
            ), userId: userId)
            return localCipher
        }
    }

    func archiveCipherWithServer(id: String, _ cipher: Cipher) async throws {
        let userID = try await stateService.getActiveAccountId()

        // Archive cipher on backend.
        var response = try await cipherAPIService.archiveCipher(withID: id)

        // The API doesn't return the collectionIds, so manually add them back.
        response.collectionIds = cipher.collectionIds

        // Archive cipher on local storage
        try await cipherDataStore.upsertCipher(Cipher(responseModel: response), userId: userID)
    }

    func bulkShareCiphersWithServer(
        _ encryptionContexts: [EncryptionContext],
        collectionIds: [String],
    ) async throws {
        let userId = try await stateService.getActiveAccountId()

        // Share the ciphers with the backend.
        let response = try await cipherAPIService.bulkShareCiphers(
            encryptionContexts,
            collectionIds: collectionIds,
        )

        // Create a dictionary for quick lookup of original ciphers by ID.
        let ciphersById = Dictionary(uniqueKeysWithValues: encryptionContexts.compactMap { context in
            context.cipher.id.map { ($0, context.cipher) }
        })

        // Update ciphers in local storage.
        for cipherResponse in response.data {
            // Find the original cipher to preserve fields not returned by the API.
            let originalCipher = ciphersById[cipherResponse.id]

            // The API doesn't return all fields, so preserve them from the original cipher.
            let updatedCipher = Cipher(
                cipherMiniResponseModel: cipherResponse,
                collectionIds: collectionIds,
                originalCipher: originalCipher,
            )
            try await cipherDataStore.upsertCipher(updatedCipher, userId: userId)
        }
    }

    func cipherCount() async throws -> Int {
        let userId = try await stateService.getActiveAccountId()
        return try await cipherDataStore.cipherCount(userId: userId)
    }

    func deleteAttachmentWithServer(attachmentId: String, cipherId: String) async throws -> Cipher? {
        let userId = try await stateService.getActiveAccountId()

        // Delete attachment from the backend.
        let response = try await cipherAPIService.deleteAttachment(withID: attachmentId, cipherId: cipherId)

        // Remove the attachment from the cipher.
        guard let cipher = try await cipherDataStore.fetchCipher(withId: cipherId, userId: userId) else { return nil }
        var attachments = cipher.attachments ?? []
        if let index = attachments.firstIndex(where: { $0.id == attachmentId }) {
            attachments.remove(at: index)
        }
        let updatedCipher = cipher.update(
            attachments: attachments,
            revisionDate: response.cipher.revisionDate,
        )

        // Update the cipher in local storage.
        try await cipherDataStore.upsertCipher(updatedCipher, userId: userId)

        // Return the updated cipher.
        return updatedCipher
    }

    func deleteCipherWithServer(id: String) async throws {
        let userId = try await stateService.getActiveAccountId()

        // An item the server does not know yet is only removed here.
        if pendingChange(cipherId: id, userId: userId)?.kind != .add {
            // Delete cipher from the backend.
            _ = try await cipherAPIService.deleteCipher(withID: id)
        }
        removePendingChange(cipherId: id, userId: userId)

        // Delete cipher from local storage.
        try await cipherDataStore.deleteCipher(id: id, userId: userId)
    }

    func deleteCipherWithLocalStorage(id: String) async throws {
        let userId = try await stateService.getActiveAccountId()
        try await cipherDataStore.deleteCipher(id: id, userId: userId)
    }

    func downloadAttachment(withId id: String, cipherId: String) async throws -> URL? {
        // Get the url that contains the downloadable data for the attachment.
        let response = try await cipherAPIService.downloadAttachment(withId: id, cipherId: cipherId)

        // Download the data from the url.
        return try await cipherAPIService.downloadAttachmentData(from: response.url)
    }

    func fetchCipher(withId id: String) async throws -> Cipher? {
        let userId = try await stateService.getActiveAccountId()
        return try await cipherDataStore.fetchCipher(withId: id, userId: userId)
    }

    func fetchAllCiphers() async throws -> [Cipher] {
        let userId = try await stateService.getActiveAccountId()
        return try await cipherDataStore.fetchAllCiphers(userId: userId)
    }

    func hasPersonalCiphers() async throws -> Bool {
        let userId = try await stateService.getActiveAccountId()
        return try await cipherDataStore.hasPersonalCiphers(userId: userId)
    }

    func syncCipherWithServer(withId id: String) async throws {
        let userId = try await stateService.getActiveAccountId()
        guard pendingChange(cipherId: id, userId: userId) == nil else { return }
        let response = try await cipherAPIService.getCipher(withId: id)
        let cipher = Cipher(responseModel: response)
        try await cipherDataStore.upsertCipher(cipher, userId: userId)
    }

    func replaceCiphers(_ ciphers: [CipherDetailsResponseModel], userId: String) async throws {
        try await cipherDataStore.replaceCiphers(ciphers.map(Cipher.init), userId: userId)
        // Changes that could not be sent yet stay visible.
        for change in pendingChanges(userId: userId) {
            try await cipherDataStore.upsertCipher(Cipher(responseModel: change.item), userId: userId)
        }
    }

    func restoreCipherWithServer(id: String, _ cipher: Cipher) async throws {
        let userID = try await stateService.getActiveAccountId()

        // Restore cipher from backend.
        _ = try await cipherAPIService.restoreCipher(withID: id)

        // Restore cipher from local storage
        try await cipherDataStore.upsertCipher(cipher, userId: userID)
    }

    func saveAttachmentWithServer(cipher: Cipher, attachment: AttachmentEncryptResult) async throws -> Cipher {
        guard let cipherId = cipher.id else { throw CipherAPIServiceError.updateMissingId }

        let userId = try await stateService.getActiveAccountId()

        // Create the cipher attachment in the backend
        var response = try await cipherAPIService.saveAttachment(
            cipherId: cipherId,
            fileName: attachment.attachment.fileName,
            fileSize: Int(attachment.attachment.size ?? ""),
            key: attachment.attachment.key,
        )

        // Upload the attachment data to the server.
        try await fileAPIService.uploadCipherAttachment(
            attachmentId: response.attachmentId,
            cipherId: response.cipherResponse.id,
            data: attachment.contents,
            fileName: attachment.attachment.fileName ?? "",
            type: response.fileUploadType,
            url: response.url,
        )

        // The API doesn't return the collectionIds, so manually add them back.
        response.cipherResponse.collectionIds = cipher.collectionIds

        // Update the cipher in local storage.
        let updatedCipher = Cipher(responseModel: response.cipherResponse)
        try await cipherDataStore.upsertCipher(updatedCipher, userId: userId)

        // Return the updated cipher.
        return updatedCipher
    }

    func shareCipherWithServer(_ cipher: Cipher, encryptedByKeyId: String?, encryptedFor: String) async throws {
        let userId = try await stateService.getActiveAccountId()

        // Share the cipher from the backend.
        var response = try await cipherAPIService.shareCipher(
            cipher,
            encryptedByKeyId: encryptedByKeyId,
            encryptedFor: encryptedFor,
        )

        // The API doesn't return the collectionIds, so manually add them back.
        response.collectionIds = cipher.collectionIds

        // Update the cipher in local storage.
        try await cipherDataStore.upsertCipher(Cipher(responseModel: response), userId: userId)
    }

    func softDeleteCipherWithServer(id: String, _ cipher: BitwardenSdk.Cipher) async throws {
        let userId = try await stateService.getActiveAccountId()

        // An item the server does not know yet is only removed here (there is no server trash for it).
        if pendingChange(cipherId: id, userId: userId)?.kind == .add {
            removePendingChange(cipherId: id, userId: userId)
            try await cipherDataStore.deleteCipher(id: id, userId: userId)
            return
        }

        // Soft delete cipher from the backend.
        _ = try await cipherAPIService.softDeleteCipher(withID: id)
        removePendingChange(cipherId: id, userId: userId)

        // Soft delete cipher from local storage.
        try await cipherDataStore.upsertCipher(cipher, userId: userId)
    }

    func unarchiveCipherWithServer(id: String, _ cipher: BitwardenSdk.Cipher) async throws {
        let userID = try await stateService.getActiveAccountId()

        // Unarchive cipher from backend.
        var response = try await cipherAPIService.unarchiveCipher(withID: id)

        // The API doesn't return the collectionIds, so manually add them back.
        response.collectionIds = cipher.collectionIds

        // Unarchive cipher from local storage
        try await cipherDataStore.upsertCipher(Cipher(responseModel: response), userId: userID)
    }

    func updateCipherCollectionsWithServer(_ cipher: Cipher) async throws {
        let userId = try await stateService.getActiveAccountId()

        // Update the cipher collections in the backend.
        let response = try await cipherAPIService.updateCipherCollections(cipher)

        if let cipherResponse = response.cipher {
            try await cipherDataStore.upsertCipher(Cipher(responseModel: cipherResponse), userId: userId)
        } else {
            // A nil cipher indicates the user no longer has access to it after the update.
            guard let cipherId = cipher.id else { throw UpdateCipherCollectionsRequestError.missingCipherId }
            try await cipherDataStore.deleteCipher(id: cipherId, userId: userId)
        }
    }

    func updateCipherWithServer(_ cipher: Cipher, encryptedByKeyId: String?, encryptedFor: String) async throws {
        let userId = try await stateService.getActiveAccountId()
        let pending = pendingChange(cipherId: cipher.id, userId: userId)

        // An item the server does not know yet: only the pending item changes.
        if pending?.kind == .add {
            try await keepForLater(PendingCipherChange(
                kind: .add,
                item: CipherDetailsResponseModel(cipher: cipher),
                encryptedFor: encryptedFor,
                encryptedByKeyId: encryptedByKeyId,
            ), userId: userId)
            return
        }

        do {
            // Update the cipher in the backend.
            var response: CipherDetailsResponseModel = if cipher.edit {
                try await cipherAPIService.updateCipher(
                    cipher,
                    encryptedByKeyId: encryptedByKeyId,
                    encryptedFor: encryptedFor,
                )
            } else {
                // if the cipher is not editable, update the favorite status and folder only.
                try await cipherAPIService.updateCipherPreference(cipher)
            }

            // The API doesn't return the collectionIds, so manually add them back.
            response.collectionIds = cipher.collectionIds

            // Update the cipher in local storage.
            try await cipherDataStore.upsertCipher(Cipher(responseModel: response), userId: userId)
            removePendingChange(cipherId: cipher.id, userId: userId)
        } catch {
            guard cipher.id != nil, cipher.edit, await canKeepForLater(cipher, after: error, userId: userId) else {
                throw error
            }
            try await keepForLater(PendingCipherChange(
                kind: .update,
                item: CipherDetailsResponseModel(cipher: cipher),
                encryptedFor: encryptedFor,
                encryptedByKeyId: encryptedByKeyId,
            ), userId: userId)
        }
    }

    func updateCipherWithLocalStorage(_ cipher: Cipher) async throws {
        let userId = try await stateService.getActiveAccountId()
        try await cipherDataStore.upsertCipher(cipher, userId: userId)
    }

    // MARK: Publishers

    func cipherChangesPublisher() async throws -> AnyPublisher<CipherChange, Never> {
        let userId = try await stateService.getActiveAccountId()
        return cipherDataStore.cipherChangesPublisher(userId: userId)
    }

    func ciphersPublisher() async throws -> AnyPublisher<[Cipher], Error> {
        let userId = try await stateService.getActiveAccountId()
        return cipherDataStore.cipherPublisher(userId: userId)
    }
} // swiftlint:disable:this file_length

// MARK: - Pending changes

extension DefaultCipherService {
    func hasPendingChange(cipherId id: String) async -> Bool {
        guard let userId = try? await stateService.getActiveAccountId() else { return false }
        return pendingChange(cipherId: id, userId: userId) != nil
    }

    @discardableResult
    func sendPendingChanges(
        makeConflictCopy: @escaping (Cipher) async throws -> EncryptionContext,
    ) async throws -> PendingCipherChangesResult {
        var result = PendingCipherChangesResult()
        let userId = try await stateService.getActiveAccountId()
        guard handlesPendingChanges, !pendingChanges(userId: userId).isEmpty else { return result }
        // A vault restored from the iCloud copy has no session: its changes wait for the next login.
        guard (try? await stateService.isAuthenticated(userId: userId)) != false else { return result }
        let isAlreadySending = pendingLock.withLock {
            defer { isSendingPendingChanges = true }
            return isSendingPendingChanges
        }
        guard !isAlreadySending else { return result }
        defer { pendingLock.withLock { isSendingPendingChanges = false } }

        for change in pendingChanges(userId: userId) {
            // The API uses the active account's token.
            guard try await stateService.getActiveAccountId() == userId else { break }
            do {
                try await send(change, userId: userId)
                result.sent += 1
            } catch where error.isServerUnreachable {
                throw error
            } catch where change.kind == .update && error.isOutdatedOrMissingItem {
                do {
                    let copy = try await makeConflictCopy(Cipher(responseModel: change.item))
                    try await sendNewCipher(
                        copy.cipher,
                        encryptedByKeyId: copy.encryptedByKeyId,
                        encryptedFor: copy.encryptedFor,
                        userId: userId,
                    )
                    removePendingChange(cipherId: change.cipherId, userId: userId, version: change.version)
                    // The server's version replaces the local one with the next sync.
                    result.copies += 1
                } catch where error.isServerUnreachable {
                    throw error
                } catch {
                    result.failed += 1
                }
            } catch {
                result.failed += 1
            }
        }
        return result
    }

    /// Whether a failed add or edit can be kept to be sent later: only in the main app, only for personal items, and
    /// only when the server could not be reached or this device has no session (a vault restored from the iCloud copy).
    private func canKeepForLater(_ cipher: Cipher, after error: Error, userId: String) async -> Bool {
        guard handlesPendingChanges, appSettingsStore != nil,
              cipher.organizationId == nil, cipher.collectionIds.isEmpty
        else { return false }
        if error.isServerUnreachable { return true }
        return (try? await stateService.isAuthenticated(userId: userId)) == false
    }

    /// Stores a pending change (keeping the kind of an earlier one) and shows it in the vault.
    private func keepForLater(_ change: PendingCipherChange, userId: String) async throws {
        updatePendingChanges(userId: userId) { changes in
            if let index = changes.firstIndex(where: { $0.cipherId == change.cipherId }) {
                var merged = change
                merged.kind = changes[index].kind
                changes[index] = merged
            } else {
                changes.append(change)
            }
        }
        try await cipherDataStore.upsertCipher(Cipher(responseModel: change.item), userId: userId)
    }

    /// The pending change of an item.
    private func pendingChange(cipherId: String?, userId: String) -> PendingCipherChange? {
        guard let cipherId else { return nil }
        return pendingChanges(userId: userId).first { $0.cipherId == cipherId }
    }

    /// The pending changes of an account.
    private func pendingChanges(userId: String) -> [PendingCipherChange] {
        appSettingsStore?.pendingCipherChanges(userId: userId) ?? []
    }

    /// Removes the pending change of an item, with `version` only when it was not edited since.
    private func removePendingChange(cipherId: String?, userId: String, version: UUID? = nil) {
        guard pendingChange(cipherId: cipherId, userId: userId) != nil else { return }
        updatePendingChanges(userId: userId) { changes in
            changes.removeAll { $0.cipherId == cipherId && (version == nil || $0.version == version) }
        }
    }

    /// Sends one pending change and removes it.
    private func send(_ change: PendingCipherChange, userId: String) async throws {
        let cipher = Cipher(responseModel: change.item)
        switch change.kind {
        case .add:
            // The server compares the revision date with the time it creates the item.
            let created = try await sendNewCipher(
                cipher.copy(id: cipher.id, revisionDate: timeProvider.presentTime),
                encryptedByKeyId: change.encryptedByKeyId,
                encryptedFor: change.encryptedFor,
                userId: userId,
            )
            let editedMeanwhile = pendingChange(cipherId: change.cipherId, userId: userId)
                .flatMap { $0.version == change.version ? nil : $0 }
            removePendingChange(cipherId: change.cipherId, userId: userId)
            try await cipherDataStore.deleteCipher(id: change.cipherId, userId: userId)
            if let editedMeanwhile, let serverId = created.id {
                let edited = Cipher(responseModel: editedMeanwhile.item)
                    .copy(id: serverId, revisionDate: created.revisionDate)
                try await keepForLater(PendingCipherChange(
                    kind: .update,
                    item: CipherDetailsResponseModel(cipher: edited),
                    encryptedFor: editedMeanwhile.encryptedFor,
                    encryptedByKeyId: editedMeanwhile.encryptedByKeyId,
                ), userId: userId)
            }
        case .update:
            var response = try await cipherAPIService.updateCipher(
                cipher,
                encryptedByKeyId: change.encryptedByKeyId,
                encryptedFor: change.encryptedFor,
            )
            response.collectionIds = cipher.collectionIds
            if let current = pendingChange(cipherId: change.cipherId, userId: userId),
               current.version != change.version {
                // Edited while sending: keep the newer edit, based on what the server has now.
                let edited = Cipher(responseModel: current.item)
                    .copy(id: change.cipherId, revisionDate: response.revisionDate)
                var rebased = current
                rebased.item = try CipherDetailsResponseModel(cipher: edited)
                try await keepForLater(rebased, userId: userId)
            } else {
                removePendingChange(cipherId: change.cipherId, userId: userId)
                try await cipherDataStore.upsertCipher(Cipher(responseModel: response), userId: userId)
            }
        }
    }

    /// Creates an item on the server and in local storage.
    @discardableResult
    private func sendNewCipher(
        _ cipher: Cipher,
        encryptedByKeyId: String?,
        encryptedFor: String,
        userId: String,
    ) async throws -> Cipher {
        // Add the cipher in the backend.
        var response: CipherDetailsResponseModel = if cipher.collectionIds.isEmpty {
            try await cipherAPIService.addCipher(cipher, encryptedByKeyId: encryptedByKeyId, encryptedFor: encryptedFor)
        } else {
            try await cipherAPIService.addCipherWithCollections(
                cipher,
                encryptedByKeyId: encryptedByKeyId,
                encryptedFor: encryptedFor,
            )
        }

        // The API doesn't return the collectionIds, so manually add them back.
        response.collectionIds = cipher.collectionIds

        // Add the cipher in local storage.
        let addedCipher = Cipher(responseModel: response)
        try await cipherDataStore.upsertCipher(addedCipher, userId: userId)
        return addedCipher
    }

    /// Changes the pending changes of an account.
    private func updatePendingChanges(userId: String, _ change: (inout [PendingCipherChange]) -> Void) {
        pendingLock.withLock {
            var changes = pendingChanges(userId: userId)
            change(&changes)
            appSettingsStore?.setPendingCipherChanges(changes.isEmpty ? nil : changes, userId: userId)
        }
    }
}

private extension Error {
    /// Whether the server refused an edit because its item is newer or gone.
    var isOutdatedOrMissingItem: Bool {
        if let responseError = self as? ResponseValidationError {
            return responseError.response.statusCode == 404
        }
        guard let message = (self as? ServerError)?.message.lowercased() else { return false }
        return ["out of date", "doesn't exist", "does not exist", "not found"].contains { message.contains($0) }
    }
}
