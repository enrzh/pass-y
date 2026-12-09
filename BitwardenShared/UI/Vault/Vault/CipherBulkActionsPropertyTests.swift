import BitwardenKit
import BitwardenKitMocks
import BitwardenResources
import BitwardenSdk
import Foundation
import TestHelpers
import Testing

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - CipherBulkActionsPropertyTests

/// Model-based property tests of Select mode with delete and move in the list processors (the group list and the home
/// search results), and of `CipherBulkActions` itself.
///
/// Guards the ui-r7 fixes: `d78424547` (bulk delete and move with failure handling: every item is tried on its own, a
/// failure is reported and never toasted as deleted, failed items stay selected and Select mode stays on) and
/// `1ba3e244f` (deleting rows without a cipher shows no "deleted" toast). The crash fix `ec9418e9c` (deleting selected
/// rows in the SwiftUI list) is in the view, not the processor: not checkable here (see `Docs/Invariants.md`, R4).
@MainActor
struct CipherBulkActionsPropertyTests {
    // MARK: Types

    /// What happens to one item of the pool when a bulk action touches it.
    enum Mode: Int, CustomStringConvertible {
        case ok
        /// The cipher cannot be fetched (the repository returns nothing): a failure, but no thrown error.
        case fetchNil
        /// Fetching throws.
        case fetchThrows
        /// A permanent delete throws (a soft delete or a move is fine).
        case deleteThrows

        var description: String {
            switch self {
            case .ok: "ok"
            case .fetchNil: "fetchNil"
            case .fetchThrows: "fetchThrows"
            case .deleteThrows: "deleteThrows"
            }
        }
    }

    /// The first difference between the processor and the model (thrown, so the property failure message shows it).
    struct PropertyMismatch: Error, CustomStringConvertible {
        let message: String
        var description: String { message }
    }

    enum Operation: CustomStringConvertible {
        case setSelecting(Bool)
        case select([Int])
        case endSearch
        case delete(items: [Int], confirm: Bool)
        case move(items: [Int], folder: String?)

        var description: String {
            switch self {
            case let .setSelecting(value): "setSelecting(\(value))"
            case let .select(items): "select(\(items))"
            case .endSearch: "endSearch"
            case let .delete(items, confirm): "delete(\(items), \(confirm ? "confirm" : "cancel"))"
            case let .move(items, folder): "move(\(items), \(folder ?? "no folder"))"
            }
        }
    }

    /// A processor with its mocks, behind the same few handles whatever the list.
    @MainActor
    struct Harness {
        let repository = MockVaultRepository()
        let errorReporter = MockErrorReporter()
        let coordinator = MockCoordinator<VaultRoute, AuthAction>()
        var permanentDelete = false
        var isSelecting: () -> Bool = { false }
        var selection: () -> Set<String> = { [] }
        var toast: () -> String? = { nil }
        var clearToast: () -> Void = {}
        var setSelecting: (Bool) -> Void = { _ in }
        var select: (Set<String>) -> Void = { _ in }
        var endSearch: (() -> Void)?
        var delete: ([VaultListItem]) async -> Void = { _ in }
        var move: ([VaultListItem], String?) async -> Void = { _, _ in }
    }

    static let pool = (0 ..< 6).map { "c\($0)" }

    static let groupRow = VaultListItem(id: "g", itemType: .group(.login, 3))

    // MARK: Harnesses

    /// The home search results (`VaultListProcessor`).
    static func homeHarness() -> Harness {
        var harness = Harness()
        let subject = VaultListProcessor(
            coordinator: harness.coordinator.asAnyCoordinator(),
            masterPasswordRepromptHelper: MockMasterPasswordRepromptHelper(),
            services: ServiceContainer.withMocks(
                errorReporter: harness.errorReporter,
                stateService: MockStateService(),
                vaultRepository: harness.repository,
            ),
            state: VaultListState(),
            vaultItemMoreOptionsHelper: MockVaultItemMoreOptionsHelper(),
        )
        harness.isSelecting = { subject.state.isSelecting }
        harness.selection = { subject.state.selection }
        harness.toast = { subject.state.toast?.title }
        harness.clearToast = { subject.state.toast = nil }
        harness.setSelecting = { subject.receive(.setSelecting($0)) }
        harness.select = { subject.receive(.selectionChanged($0)) }
        harness.endSearch = { subject.receive(.searchStateChanged(isSearching: false)) }
        harness.delete = { items in
            await subject.perform(.deleteItems(items))
        }
        harness.move = { items, folder in
            await subject.perform(.moveItems(items, folderId: folder))
        }
        return harness
    }

    /// A group list (`VaultGroupProcessor`), the trash with permanent deletes or a normal group.
    static func groupHarness(permanentDelete: Bool) -> Harness {
        var harness = Harness()
        harness.permanentDelete = permanentDelete
        let subject = VaultGroupProcessor(
            coordinator: harness.coordinator.asAnyCoordinator(),
            masterPasswordRepromptHelper: MockMasterPasswordRepromptHelper(),
            services: ServiceContainer.withMocks(
                errorReporter: harness.errorReporter,
                stateService: MockStateService(),
                vaultRepository: harness.repository,
            ),
            state: VaultGroupState(
                group: permanentDelete ? .trash : .login,
                searchVaultFilterType: .allVaults,
                vaultFilterType: .allVaults,
            ),
            vaultItemMoreOptionsHelper: MockVaultItemMoreOptionsHelper(),
        )
        harness.isSelecting = { subject.state.isSelecting }
        harness.selection = { subject.state.selection }
        harness.toast = { subject.state.toast?.title }
        harness.clearToast = { subject.state.toast = nil }
        harness.setSelecting = { subject.receive(.setSelecting($0)) }
        harness.select = { subject.receive(.selectionChanged($0)) }
        harness.delete = { items in
            await subject.perform(.deleteItems(items))
        }
        harness.move = { items, folder in
            await subject.perform(.moveItems(items, folderId: folder))
        }
        return harness
    }

    // MARK: Generators

    static func generateModes(_ rng: inout SplitMix64) -> [Mode] {
        pool.map { _ in
            rng.bool(chance: 0.55) ? .ok : (rng.pick([.fetchNil, .fetchThrows, .deleteThrows]) as Mode)
        }
    }

    static func generateItems(_ rng: inout SplitMix64) -> [Int] {
        let indices = rng.subset(of: Array(pool.indices), chance: 0.45)
        // Sometimes a row that is no cipher (a group row), marked -1.
        return rng.bool(chance: 0.15) ? (indices + [-1]) : indices
    }

    static func generateOperation(_ rng: inout SplitMix64) -> Operation {
        switch rng.int(0 ... 9) {
        case 0, 1: .setSelecting(rng.bool(chance: 0.7))
        case 2, 3: .select(rng.subset(of: Array(pool.indices), chance: 0.5))
        case 4: .endSearch
        case 5, 6, 7: .delete(items: generateItems(&rng), confirm: rng.bool(chance: 0.8))
        default: .move(items: generateItems(&rng), folder: rng.optional { $0.pick(["f1", "f2"]) })
        }
    }

    static func item(_ index: Int) -> VaultListItem {
        index < 0 ? groupRow : VaultListItem.fixture(cipherListView: .fixture(id: pool[index], name: pool[index]))
    }

    // MARK: Run

    /// Runs the operations on a processor and compares it with the model after each one; returns the first mismatch.
    static func check(harness: Harness, modes: [Mode], operations: [Operation]) async throws -> String? {
        let repository = harness.repository
        repository.fetchCipherResult = .success(CipherView.fixture(id: "x", name: "x"))
        for (index, mode) in modes.enumerated() {
            switch mode {
            case .ok: break
            case .fetchNil: repository.fetchCipherResultsById[pool[index]] = .success(nil)
            case .fetchThrows: repository.fetchCipherResultsById[pool[index]] = .failure(BitwardenTestError.example)
            case .deleteThrows: repository.deleteCipherFailingIds.insert(pool[index])
            }
        }
        let permanent = harness.permanentDelete

        // The model.
        var isSelecting = false
        var selection = Set<String>()

        for (step, operation) in operations.enumerated() {
            let context = "step \(step) \(operation)"
            harness.clearToast()
            let alertsBefore = harness.coordinator.alertShown.count
            let softDeletedBefore = repository.softDeletedCipher.count
            let deletedBefore = repository.deletedCipher.count
            let updatedBefore = repository.updateCipherCiphers.count
            let errorsBefore = harness.errorReporter.errors.count

            var expectedToast: String?
            var expectedAlerts = 0
            var expectedErrorMessage: String?
            var expectedSoftDeleted = [String]()
            var expectedDeleted = [String]()
            var expectedUpdated = [String]()
            var expectedFolder: String??
            var expectedErrors = 0

            /// The ids processed by a bulk action and how it ends, applied to the model.
            func bulk(_ indices: [Int], fails: (Mode) -> Bool, throwing: (Mode) -> Bool) -> (ids: [String], failed: Int) {
                let ids = indices.filter { $0 >= 0 }.map { pool[$0] }
                var failed = 0
                for id in ids {
                    let mode = modes[pool.firstIndex(of: id)!]
                    if fails(mode) {
                        failed += 1
                    } else {
                        selection.remove(id)
                    }
                    if throwing(mode) { expectedErrors += 1 }
                }
                if failed == 0, selection.isEmpty { isSelecting = false }
                return (ids, failed)
            }

            switch operation {
            case let .setSelecting(value):
                isSelecting = value
                selection = []
                harness.setSelecting(value)
            case let .select(indices):
                selection = Set(indices.map { pool[$0] })
                harness.select(selection)
            case .endSearch:
                guard let endSearch = harness.endSearch else { continue }
                isSelecting = false
                selection = []
                endSearch()
            case let .delete(indices, confirm):
                await harness.delete(indices.map(item))
                let confirmation = harness.coordinator.alertShown.last
                if let confirmation, harness.coordinator.alertShown.count == alertsBefore + 1 {
                    try await confirmation.tapAction(title: confirm ? Localizations.yes : Localizations.cancel)
                } else {
                    return "\(context): no confirmation alert"
                }
                expectedAlerts = 1
                guard confirm else { break }
                // Only rows without a cipher: nothing happens, in particular no "deleted" toast and no change of
                // Select mode (the fix of 1ba3e244f).
                guard indices.contains(where: { $0 >= 0 }) else { break }
                let result = bulk(
                    indices,
                    fails: { permanent ? $0 == .deleteThrows : ($0 == .fetchNil || $0 == .fetchThrows) },
                    throwing: { permanent ? $0 == .deleteThrows : $0 == .fetchThrows },
                )
                if permanent { expectedDeleted = result.ids } else {
                    expectedSoftDeleted = result.ids.filter {
                        let mode = modes[pool.firstIndex(of: $0)!]
                        return mode != .fetchNil && mode != .fetchThrows
                    }
                }
                if result.failed == 0 {
                    expectedToast = permanent ? Localizations.itemDeleted : Localizations.itemSoftDeleted
                } else {
                    expectedAlerts += 1
                    expectedErrorMessage = Localizations.someItemsCouldNotBeDeleted(result.failed, result.ids.count)
                }
            case let .move(indices, folder):
                await harness.move(indices.map(item), folder)
                let result = bulk(
                    indices,
                    fails: { $0 == .fetchNil || $0 == .fetchThrows },
                    throwing: { $0 == .fetchThrows },
                )
                expectedUpdated = result.ids.filter {
                    let mode = modes[pool.firstIndex(of: $0)!]
                    return mode != .fetchNil && mode != .fetchThrows
                }
                expectedFolder = .some(folder)
                if result.failed > 0 {
                    expectedAlerts = 1
                    expectedErrorMessage = Localizations.someItemsCouldNotBeMoved(result.failed, result.ids.count)
                }
            }

            // Compare.
            if harness.isSelecting() != isSelecting { return "\(context): isSelecting \(harness.isSelecting()), expected \(isSelecting)" }
            if harness.selection() != selection {
                return "\(context): selection \(harness.selection().sorted()), expected \(selection.sorted())"
            }
            if harness.toast() != expectedToast { return "\(context): toast \(String(describing: harness.toast())), expected \(String(describing: expectedToast))" }
            let alerts = harness.coordinator.alertShown.count - alertsBefore
            if alerts != expectedAlerts { return "\(context): \(alerts) alerts, expected \(expectedAlerts)" }
            if let expectedErrorMessage, harness.coordinator.alertShown.last?.message != expectedErrorMessage {
                return "\(context): error message \(String(describing: harness.coordinator.alertShown.last?.message)), expected \(expectedErrorMessage)"
            }
            if repository.softDeletedCipher.count - softDeletedBefore != expectedSoftDeleted.count
                || Array(repository.softDeletedCipher.dropFirst(softDeletedBefore)).compactMap(\.id) != expectedSoftDeleted.map({ _ in "x" }) {
                return "\(context): soft deleted \(repository.softDeletedCipher.count - softDeletedBefore), expected \(expectedSoftDeleted.count)"
            }
            if Array(repository.deletedCipher.dropFirst(deletedBefore)) != expectedDeleted {
                return "\(context): permanently deleted \(Array(repository.deletedCipher.dropFirst(deletedBefore))), expected \(expectedDeleted)"
            }
            let updated = Array(repository.updateCipherCiphers.dropFirst(updatedBefore))
            if updated.count != expectedUpdated.count || !updated.allSatisfy({ $0.folderId == expectedFolder ?? nil }) {
                return "\(context): updated \(updated.count) (folders \(updated.map(\.folderId))), expected \(expectedUpdated.count) in \(String(describing: expectedFolder))"
            }
            let errors = harness.errorReporter.errors.count - errorsBefore
            if errors != expectedErrors { return "\(context): \(errors) logged errors, expected \(expectedErrors)" }
        }
        return nil
    }

    // MARK: Tests

    /// Select mode, delete and move on the home search results: selection, mode, toast, alerts, repository calls and
    /// logged errors follow the model for any sequence of operations and any mix of failing items.
    @Test
    func homeSearchResultsFollowTheBulkModel() async {
        await forAll(
            "d78424547, 1ba3e244f: home search Select mode, bulk delete/move follow the model (failures, cancel, no cipher rows)",
            cases: 200,
            generate: { rng in (Self.generateModes(&rng), rng.array(length: 1 ... 10, Self.generateOperation)) },
            shrink: { input in Shrink.array(input.1).map { (input.0, $0) } },
            holds: { input in
                let message = try await Self.check(harness: Self.homeHarness(), modes: input.0, operations: input.1)
                if let message { throw PropertyMismatch(message: message) }
                return true
            },
        )
    }

    /// The same for the group list.
    @Test
    func groupListFollowsTheBulkModel() async {
        await forAll(
            "d78424547, 1ba3e244f: group list Select mode, bulk delete/move follow the model",
            cases: 200,
            generate: { rng in (Self.generateModes(&rng), rng.array(length: 1 ... 10, Self.generateOperation)) },
            shrink: { input in Shrink.array(input.1).map { (input.0, $0) } },
            holds: { input in
                let message = try await Self.check(
                    harness: Self.groupHarness(permanentDelete: false),
                    modes: input.0,
                    operations: input.1,
                )
                if let message { throw PropertyMismatch(message: message) }
                return true
            },
        )
    }

    /// The same inside the trash, where a delete is permanent.
    @Test
    func trashListFollowsTheBulkModel() async {
        await forAll(
            "d78424547: trash Select mode, permanent bulk delete follows the model",
            cases: 200,
            generate: { rng in (Self.generateModes(&rng), rng.array(length: 1 ... 10, Self.generateOperation)) },
            shrink: { input in Shrink.array(input.1).map { (input.0, $0) } },
            holds: { input in
                let message = try await Self.check(
                    harness: Self.groupHarness(permanentDelete: true),
                    modes: input.0,
                    operations: input.1,
                )
                if let message { throw PropertyMismatch(message: message) }
                return true
            },
        )
    }

    /// `CipherBulkActions` itself: ids are processed once, in order, split exactly into succeeded and failed; a cipher
    /// that cannot be fetched is failed and never deleted or moved; a throw is logged once and the rest still runs.
    @Test
    func bulkActionsPartitionTheIds() async {
        await forAll(
            "d78424547: CipherBulkActions partitions the ids into succeeded and failed in order",
            cases: 300,
            generate: { rng in
                (Self.generateModes(&rng), rng.subset(of: Array(Self.pool.indices), chance: 0.5), rng.int(0 ... 2))
            },
            holds: { input in
                let (modes, indices, kind) = input
                let repository = MockVaultRepository()
                let errorReporter = MockErrorReporter()
                repository.fetchCipherResult = .success(CipherView.fixture(id: "x", name: "x"))
                for (index, mode) in modes.enumerated() {
                    switch mode {
                    case .ok: break
                    case .fetchNil: repository.fetchCipherResultsById[Self.pool[index]] = .success(nil)
                    case .fetchThrows:
                        repository.fetchCipherResultsById[Self.pool[index]] = .failure(BitwardenTestError.example)
                    case .deleteThrows: repository.deleteCipherFailingIds.insert(Self.pool[index])
                    }
                }
                let ids = indices.map { Self.pool[$0] }
                let permanent = kind == 2
                let outcome: CipherBulkOutcome = kind == 0
                    ? await CipherBulkActions.move(
                        ids: ids, folderId: "f", repository: repository, errorReporter: errorReporter,
                    )
                    : await CipherBulkActions.delete(
                        ids: ids, permanent: permanent, repository: repository, errorReporter: errorReporter,
                    )
                let failsFetch: (Mode) -> Bool = { $0 == .fetchNil || $0 == .fetchThrows }
                let fails: (Mode) -> Bool = { permanent ? $0 == .deleteThrows : failsFetch($0) }
                let expectedFailed = indices.filter { fails(modes[$0]) }.map { Self.pool[$0] }
                let expectedSucceeded = indices.filter { !fails(modes[$0]) }.map { Self.pool[$0] }
                let expectedErrors = indices.filter { permanent ? modes[$0] == .deleteThrows : modes[$0] == .fetchThrows }
                    .count
                return outcome.succeededIds == expectedSucceeded
                    && outcome.failedIds == expectedFailed
                    && outcome.isComplete == expectedFailed.isEmpty
                    && errorReporter.errors.count == expectedErrors
                    && (permanent ? repository.deletedCipher == ids : repository.deletedCipher.isEmpty)
                    && repository.softDeletedCipher.count == (kind == 1 ? expectedSucceeded.count : 0)
                    && repository.updateCipherCiphers.count == (kind == 0 ? expectedSucceeded.count : 0)
            },
        )
    }
}
