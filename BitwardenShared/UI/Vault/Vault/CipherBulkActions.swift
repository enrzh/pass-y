import BitwardenKit
import BitwardenSdk
import Foundation

// MARK: - CipherBulkOutcome

/// The result of a delete or move over several ciphers: every id is tried on its own, so a failure
/// never leaves the rest untouched and the caller can report exactly what happened.
struct CipherBulkOutcome: Equatable {
    /// The ids that were processed.
    var succeededIds = [String]()

    /// The ids that failed (cipher not found or the repository threw).
    var failedIds = [String]()

    /// The failed ids of an archive that were recovered from the trash and could not go back: they are in the vault.
    var leftTrashIds = [String]()

    /// Whether every id was processed.
    var isComplete: Bool { failedIds.isEmpty }
}

// MARK: - CipherBulkSelection

/// The ciphers of a bulk action, split by what the user may do with them. Denied ciphers are never sent to the
/// repository; they count as failed, so they are reported and stay selected.
struct CipherBulkSelection: Equatable {
    /// The ids the action runs on.
    let allowedIds: [String]

    /// The ids the user lacks the permission for.
    let deniedIds: [String]

    /// The number of ciphers.
    var count: Int { allowedIds.count + deniedIds.count }

    /// Splits the cipher rows of `items`; other rows (groups, codes) are left out.
    init(_ items: [VaultListItem], allowed: (VaultListItem) -> Bool) {
        let ciphers = items.filter { $0.cipherId != nil }
        allowedIds = ciphers.filter(allowed).compactMap(\.cipherId)
        deniedIds = ciphers.filter { !allowed($0) }.compactMap(\.cipherId)
    }

    /// The outcome of the action with the denied ids added as failed.
    func merged(_ outcome: CipherBulkOutcome) -> CipherBulkOutcome {
        var merged = outcome
        merged.failedIds += deniedIds
        return merged
    }
}

// MARK: - CipherBulkActions

/// Delete, move, restore and archive for several ciphers, shared by the group list and the home search results.
enum CipherBulkActions {
    /// Deletes the ciphers: soft delete (to the trash) or permanent (inside the trash).
    ///
    /// A cipher that cannot be fetched counts as failed (never as deleted).
    static func delete(
        ids: [String],
        permanent: Bool,
        repository: VaultRepository,
        errorReporter: ErrorReporter,
    ) async -> CipherBulkOutcome {
        var outcome = CipherBulkOutcome()
        for id in ids {
            do {
                if permanent {
                    try await repository.deleteCipher(id)
                } else if let cipher = try await repository.fetchCipher(withId: id) {
                    try await repository.softDeleteCipher(cipher)
                } else {
                    outcome.failedIds.append(id)
                    continue
                }
                outcome.succeededIds.append(id)
            } catch {
                errorReporter.log(error: error)
                outcome.failedIds.append(id)
            }
        }
        return outcome
    }

    /// Recovers the ciphers from the trash.
    ///
    /// An archived item keeps its archive date in the trash, so it goes back to the archive.
    static func restore(
        ids: [String],
        repository: VaultRepository,
        errorReporter: ErrorReporter,
    ) async -> CipherBulkOutcome {
        await perform(ids: ids, repository: repository, errorReporter: errorReporter) { _, cipher in
            try await repository.restoreCipher(cipher)
        }
    }

    /// Archives the ciphers. A cipher in the trash is recovered first: the lists show a deleted cipher only in the
    /// trash, whatever its archive date, and the archive request does not clear the deleted date.
    ///
    /// If the archive step fails after the recovery, the cipher is put back into the trash, so a failed item stays
    /// where it was. Without the delete permission (or if that fails too) it stays in the vault and is listed in
    /// `leftTrashIds`.
    static func archive(
        ids: [String],
        repository: VaultRepository,
        errorReporter: ErrorReporter,
    ) async -> CipherBulkOutcome {
        var leftTrashIds = [String]()
        var outcome = await perform(ids: ids, repository: repository, errorReporter: errorReporter) { id, cipher in
            guard cipher.deletedDate != nil else {
                if cipher.archivedDate == nil { try await repository.archiveCipher(cipher) }
                return
            }
            try await repository.restoreCipher(cipher)
            // Archived before it was deleted: recovered, it is in the archive again.
            guard cipher.archivedDate == nil else { return }
            do {
                // Fetched again: the recovery may have changed the stored cipher (its key, its revision date).
                let restored = try await repository.fetchCipher(withId: id) ?? cipher
                try await repository.archiveCipher(restored.update(deletedDate: nil))
            } catch {
                guard cipher.permissions?.delete ?? true else {
                    leftTrashIds.append(id)
                    throw error
                }
                do {
                    let current = try await repository.fetchCipher(withId: id) ?? cipher
                    try await repository.softDeleteCipher(current.update(deletedDate: nil))
                } catch {
                    errorReporter.log(error: error)
                    leftTrashIds.append(id)
                }
                throw error
            }
        }
        outcome.leftTrashIds = leftTrashIds
        return outcome
    }

    /// Moves the ciphers into a folder (`nil` = no folder).
    static func move(
        ids: [String],
        folderId: String?,
        repository: VaultRepository,
        errorReporter: ErrorReporter,
    ) async -> CipherBulkOutcome {
        await perform(ids: ids, repository: repository, errorReporter: errorReporter) { _, cipher in
            try await repository.updateCipher(cipher.update(folderId: folderId))
        }
    }

    /// Fetches every cipher and runs the operation on it, each on its own. A cipher that cannot be fetched or whose
    /// operation throws counts as failed.
    private static func perform(
        ids: [String],
        repository: VaultRepository,
        errorReporter: ErrorReporter,
        operation: (_ id: String, _ cipher: CipherView) async throws -> Void,
    ) async -> CipherBulkOutcome {
        var outcome = CipherBulkOutcome()
        for id in ids {
            do {
                guard let cipher = try await repository.fetchCipher(withId: id) else {
                    outcome.failedIds.append(id)
                    continue
                }
                try await operation(id, cipher)
                outcome.succeededIds.append(id)
            } catch {
                errorReporter.log(error: error)
                outcome.failedIds.append(id)
            }
        }
        return outcome
    }
}

extension VaultListItem {
    /// The cipher id of a cipher row (`nil` for group and TOTP rows).
    var cipherId: String? {
        if case let .cipher(cipherListView, _) = itemType { return cipherListView.id }
        return nil
    }
}
