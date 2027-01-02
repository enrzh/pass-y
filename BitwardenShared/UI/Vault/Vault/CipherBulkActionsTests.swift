import BitwardenKitMocks
import BitwardenSdk
import Foundation
import TestHelpers
import Testing

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - CipherBulkActionsTests

@MainActor
struct CipherBulkActionsTests {
    // MARK: Properties

    let errorReporter = MockErrorReporter()
    let repository = MockVaultRepository()

    // MARK: Tests

    /// An item that was archived before it was deleted is in the archive again once it is recovered: no archive request.
    @Test
    func archive_trashedAndArchived_onlyRestores() async {
        repository.fetchCipherResult = .success(.fixture(archivedDate: .now, deletedDate: .now, id: "1"))
        let outcome = await CipherBulkActions.archive(ids: ["1"], repository: repository, errorReporter: errorReporter)
        #expect(outcome.succeededIds == ["1"])
        #expect(repository.restoredCipher.map(\.id) == ["1"])
        #expect(repository.archiveCipher.isEmpty)
    }

    /// An item that is already in the archive is left alone.
    @Test
    func archive_archived_doesNothing() async {
        repository.fetchCipherResult = .success(.fixture(archivedDate: .now, id: "1"))
        let outcome = await CipherBulkActions.archive(ids: ["1"], repository: repository, errorReporter: errorReporter)
        #expect(outcome.isComplete)
        #expect(repository.restoredCipher.isEmpty)
        #expect(repository.archiveCipher.isEmpty)
    }

    /// If the recovery fails nothing else happens: the item is still in the trash.
    @Test
    func archive_restoreFails() async {
        repository.fetchCipherResult = .success(.fixture(deletedDate: .now, id: "1"))
        repository.restoreCipherResult = .failure(BitwardenTestError.example)
        let outcome = await CipherBulkActions.archive(ids: ["1"], repository: repository, errorReporter: errorReporter)
        #expect(outcome.failedIds == ["1"])
        #expect(repository.archiveCipher.isEmpty)
        #expect(repository.softDeletedCipher.isEmpty)
        #expect(errorReporter.errors.count == 1)
    }

    /// A failed way back to the trash is logged too; the item counts as failed once and is never deleted permanently.
    @Test
    func archive_archiveAndRollbackFail() async {
        repository.fetchCipherResult = .success(.fixture(deletedDate: .now, id: "1"))
        repository.archiveCipherResult = .failure(BitwardenTestError.example)
        repository.softDeleteCipherResult = .failure(BitwardenTestError.example)
        let outcome = await CipherBulkActions.archive(ids: ["1"], repository: repository, errorReporter: errorReporter)
        #expect(outcome == CipherBulkOutcome(succeededIds: [], failedIds: ["1"], leftTrashIds: ["1"]))
        #expect(errorReporter.errors.count == 2)
        #expect(repository.deletedCipher.isEmpty)
    }

    /// Without the delete permission a recovered item whose archive step fails is never sent to the trash again; the
    /// outcome says that it is in the vault.
    @Test
    func archive_archiveFails_noDeletePermission() async {
        repository.fetchCipherResult = .success(.fixture(
            deletedDate: .now,
            id: "1",
            organizationId: "org",
            permissions: CipherPermissions(delete: false, restore: true),
        ))
        repository.archiveCipherResult = .failure(BitwardenTestError.example)
        let outcome = await CipherBulkActions.archive(ids: ["1"], repository: repository, errorReporter: errorReporter)
        #expect(outcome == CipherBulkOutcome(succeededIds: [], failedIds: ["1"], leftTrashIds: ["1"]))
        #expect(repository.restoredCipher.count == 1)
        #expect(repository.softDeletedCipher.isEmpty)
        #expect(errorReporter.errors.count == 1)
    }

    /// Every item is tried on its own; an item that cannot be fetched is failed.
    @Test
    func restore_partialFailure() async {
        repository.fetchCipherResult = .success(.fixture(deletedDate: .now, id: "x"))
        repository.fetchCipherResultsById["2"] = .success(nil)
        let outcome = await CipherBulkActions.restore(
            ids: ["1", "2", "3"], repository: repository, errorReporter: errorReporter,
        )
        #expect(outcome == CipherBulkOutcome(succeededIds: ["1", "3"], failedIds: ["2"]))
        #expect(repository.restoredCipher.count == 2)
    }
}
