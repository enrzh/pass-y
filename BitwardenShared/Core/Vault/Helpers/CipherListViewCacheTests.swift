import BitwardenKit
import BitwardenKitMocks
import BitwardenSdk
import BitwardenSdkMocks
import TestHelpers
import XCTest

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - CipherListViewCacheTests

/// Tests of `CipherListViewCache` and of the decrypt cache in `DefaultCiphersClientWrapperService`: what is reused
/// and, above all, every case that must invalidate it (sync, edit, delete, lock, logout, account switch).
class CipherListViewCacheTests: BitwardenTestCase {
    // MARK: Properties

    var cache: CipherListViewCache!
    var clientService: MockClientService!
    /// The ciphers the SDK was asked to decrypt, one array per call.
    var decryptInvocations: [[Cipher]] = []
    var errorReporter: MockErrorReporter!
    /// Stands for the keys of the active user: it is part of every decrypted name, so a view served from the wrong
    /// user or from before a key change is recognisable.
    var keyTag = "key1"
    /// Ids the fake SDK fails to decrypt.
    var failingIds: Set<String> = []
    var stateService: MockStateService!
    var subject: DefaultCiphersClientWrapperService!

    var decryptedCount: Int { decryptInvocations.reduce(0) { $0 + $1.count } }

    // MARK: Setup & Teardown

    override func setUp() {
        super.setUp()

        cache = CipherListViewCache()
        clientService = MockClientService()
        errorReporter = MockErrorReporter()
        stateService = MockStateService()
        stateService.activeAccount = .fixture(profile: .fixture(userId: "1"))

        clientService.mockVault.clientCiphers.decryptListWithFailuresClosure = { [weak self] ciphers in
            guard let self else { return DecryptCipherListResult(successes: [], failures: []) }
            decryptInvocations.append(ciphers)
            let tag = keyTag
            return DecryptCipherListResult(
                successes: ciphers.filter { !self.failingIds.contains($0.id ?? "") }.map {
                    var view = CipherListView(cipher: $0)
                    view = CipherListView.fixture(id: view.id, name: "\(tag):\($0.name ?? "")")
                    return view
                },
                failures: ciphers.filter { self.failingIds.contains($0.id ?? "") },
            )
        }

        subject = DefaultCiphersClientWrapperService(
            cache: cache,
            clientService: clientService,
            errorReporter: errorReporter,
            stateService: stateService,
        )
    }

    override func tearDown() {
        super.tearDown()

        cache = nil
        clientService = nil
        decryptInvocations = []
        errorReporter = nil
        failingIds = []
        stateService = nil
        subject = nil
    }

    // MARK: Helpers

    func vault(_ count: Int = 5) -> [Cipher] {
        (0 ..< count).map { Cipher.fixture(id: "id-\($0)", name: "enc-\($0)") }
    }

    /// Runs one pass (what a list build or a keystroke does) and returns the names it saw, in order.
    @discardableResult
    func pass(_ ciphers: [Cipher], preFilter: (Cipher) throws -> Bool = { _ in true }) async -> [String] {
        var names: [String] = []
        await subject.decryptAndProcessCiphersInBatch(
            batchSize: 3,
            ciphers: ciphers,
            preFilter: preFilter,
            onCipher: { names.append($0.name) },
        )
        return names
    }

    // MARK: Reuse

    /// An unchanged vault is decrypted once, then served from the cache, in the same order.
    func test_unchangedVault_decryptsOnce() async {
        let ciphers = vault(7)
        let first = await pass(ciphers)
        XCTAssertEqual(decryptedCount, 7)

        for _ in 0 ..< 10 {
            let again = await pass(ciphers)
            XCTAssertEqual(again, first, "same views, same order")
        }
        XCTAssertEqual(decryptedCount, 7, "ten more keystrokes, no further decryption")
        XCTAssertEqual(first, (0 ..< 7).map { "key1:enc-\($0)" })
    }

    /// The pre-filter still applies to cached ciphers.
    func test_preFilter_appliesToCachedCiphers() async {
        let ciphers = vault(6)
        await pass(ciphers)
        let names = await pass(ciphers) { $0.id != "id-2" }
        XCTAssertEqual(names, ["key1:enc-0", "key1:enc-1", "key1:enc-3", "key1:enc-4", "key1:enc-5"])
        XCTAssertEqual(decryptedCount, 6)
    }

    /// Without a state service nothing is cached (the previous behaviour).
    func test_withoutStateService_doesNotCache() async {
        subject = DefaultCiphersClientWrapperService(cache: cache, clientService: clientService, errorReporter: errorReporter)
        let ciphers = vault(4)
        await pass(ciphers)
        await pass(ciphers)
        XCTAssertEqual(decryptedCount, 8)
        XCTAssertEqual(cache.count, 0)
    }

    /// Decryption failures are never cached: they are retried, and a later success is served.
    func test_failures_areNotCached() async {
        let ciphers = vault(4)
        failingIds = ["id-1"]
        let first = await pass(ciphers)
        XCTAssertEqual(first.count, 4)
        XCTAssertEqual(cache.count, 3)

        failingIds = []
        let second = await pass(ciphers)
        XCTAssertEqual(decryptedCount, 4 + 1, "only the failed cipher is decrypted again")
        XCTAssertTrue(second.contains("key1:enc-1"))
    }

    // MARK: Invalidation: edit

    /// An edited cipher is decrypted again, all others come from the cache.
    func test_edit_invalidatesOnlyTheEditedCipher() async {
        var ciphers = vault(5)
        await pass(ciphers)
        decryptInvocations = []

        ciphers[2] = Cipher.fixture(id: "id-2", name: "enc-2-edited")
        let names = await pass(ciphers)

        XCTAssertEqual(decryptInvocations.flatMap { $0 }.map(\.id), ["id-2"])
        XCTAssertEqual(names[2], "key1:enc-2-edited")
        XCTAssertEqual(names[1], "key1:enc-1")
    }

    /// An edit that keeps the revision date (a local edit before the next sync) is still seen: ciphers are compared
    /// in full, not by revision date.
    func test_edit_withSameRevisionDate_isStillDetected() async {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        var ciphers = (0 ..< 3).map { Cipher.fixture(id: "id-\($0)", name: "enc-\($0)", revisionDate: date) }
        await pass(ciphers)
        ciphers[0] = Cipher.fixture(id: "id-0", name: "enc-0-local-edit", revisionDate: date)
        let names = await pass(ciphers)
        XCTAssertEqual(names[0], "key1:enc-0-local-edit")
    }

    // MARK: Invalidation: delete

    /// A deleted cipher is gone from the result and from the cache.
    func test_delete_removesTheCipher() async {
        var ciphers = vault(5)
        await pass(ciphers)
        ciphers.remove(at: 1)
        let names = await pass(ciphers)

        XCTAssertEqual(names, ["key1:enc-0", "key1:enc-2", "key1:enc-3", "key1:enc-4"])
        XCTAssertEqual(decryptedCount, 5, "nothing is decrypted again")
    }

    /// A pass over a subset of the vault (a group list, a pre-filtered list) must not evict the entries of the
    /// ciphers it did not see: the next full pass (home list, search) is served from the cache without the SDK.
    func test_subsetPass_doesNotEvictOtherEntries() async {
        let ciphers = vault(10)
        await pass(ciphers)
        XCTAssertEqual(decryptedCount, 10)
        XCTAssertEqual(cache.count, 10)

        let subset = Array(ciphers[2 ..< 5])
        let names = await pass(subset)
        XCTAssertEqual(names, ["key1:enc-2", "key1:enc-3", "key1:enc-4"])
        XCTAssertEqual(cache.count, 10, "the subset pass keeps the 7 entries it did not see")
        XCTAssertEqual(decryptedCount, 10, "the subset pass was served from the cache")

        // Pass over a single cipher and over an empty subset: same.
        await pass([ciphers[9]])
        await pass([])
        XCTAssertEqual(cache.count, 10)

        let full = await pass(ciphers)
        XCTAssertEqual(full.count, 10)
        XCTAssertEqual(decryptedCount, 10, "the full pass after the subset passes decrypts nothing")
    }

    /// Entries of deleted ciphers are bounded: a cache that grew past `maxEntries` is emptied, never served stale.
    func test_entriesBeyondMaxEntries_areDropped() async {
        let big = (0 ..< CipherListViewCache.maxEntries + 5).map { Cipher.fixture(id: "id-\($0)", name: "enc-\($0)") }
        let token = cache.beginPass(userId: "1", ciphers: big)
        cache.store(big.map { (cipher: $0, view: CipherListView.fixture(id: $0.id, name: "v")) }, token: token)
        XCTAssertEqual(cache.count, big.count)
        _ = cache.beginPass(userId: "1", ciphers: [big[0]])
        XCTAssertEqual(cache.count, 0)
    }

    /// A cipher that is deleted and added again (restore, or same id) is not served from the old entry.
    func test_deleteThenAddSameId_decryptsAgain() async {
        var ciphers = vault(3)
        await pass(ciphers)
        let removed = ciphers.removeLast()
        await pass(ciphers)
        decryptInvocations = []
        ciphers.append(Cipher.fixture(id: removed.id, name: "enc-2-new"))
        let names = await pass(ciphers)
        XCTAssertEqual(names.last, "key1:enc-2-new")
        XCTAssertEqual(decryptedCount, 1)
    }

    // MARK: Invalidation: sync

    /// A sync that fetched the vault drops everything, even for byte-identical ciphers, because organization keys
    /// and collection permissions can change what a decryption yields.
    func test_sync_invalidatesEverything() async {
        let ciphers = vault(5)
        await pass(ciphers)
        keyTag = "key2" // what the SDK yields after the sync
        cache.invalidate() // DefaultSyncService.fetchSync

        let names = await pass(ciphers)
        XCTAssertEqual(names.first, "key2:enc-0")
        XCTAssertEqual(decryptedCount, 10)
    }

    /// `DefaultSyncService.fetchSync` invalidates the cache.
    @MainActor
    func test_syncService_fetchSync_invalidatesCache() async throws {
        let client = MockHTTPClient()
        let syncService = DefaultSyncService(
            accountAPIService: APIService(client: client),
            appContextHelper: MockAppContextHelper(),
            cipherListViewCache: cache,
            cipherService: MockCipherService(),
            clientService: clientService,
            collectionService: MockCollectionService(),
            configService: MockConfigService(),
            fillAssistRepository: MockFillAssistRepository(),
            flightRecorder: MockFlightRecorder(),
            folderService: MockFolderService(),
            keyConnectorService: MockKeyConnectorService(),
            organizationService: MockOrganizationService(),
            policyService: MockPolicyService(),
            sendService: MockSendService(),
            settingsService: MockSettingsService(),
            stateService: stateService,
            syncAPIService: APIService(client: client),
            timeProvider: MockTimeProvider(.currentTime),
            userSessionStateService: MockUserSessionStateService(),
            vaultTimeoutService: MockVaultTimeoutService(),
        )
        await pass(vault(3))
        XCTAssertEqual(cache.count, 3)

        client.result = .httpSuccess(testData: .syncWithCiphers)
        try await syncService.fetchSync(forceSync: true)

        XCTAssertEqual(cache.count, 0)
    }

    // MARK: Invalidation: lock, logout, account switch

    /// Locking (or logging out) removes the user's SDK client, which drops the cache.
    func test_lockAndLogout_dropTheCache() async throws {
        let stateService = MockStateService()
        stateService.activeAccount = .fixture(profile: .fixture(userId: "1"))
        let clientService = DefaultClientService(
            cipherListViewCache: cache,
            clientBuilder: MockClientBuilder(),
            configService: MockConfigService(),
            errorReporter: errorReporter,
            sdkRepositoryFactory: MockSdkRepositoryFactory(),
            sdkStateBridgeStateService: MockSdkStateBridgeStateService(),
            stateService: stateService,
        )

        await pass(vault(4))
        XCTAssertEqual(cache.count, 4)
        try await clientService.removeClient(for: "1") // VaultTimeoutService.lockVault / remove
        XCTAssertEqual(cache.count, 0)
        XCTAssertNil(cache.cachedUserId)

        // Also when the account can't be resolved any more (it is gone already on logout).
        await pass(vault(4))
        XCTAssertEqual(cache.count, 4)
        stateService.activeAccount = nil
        stateService.accounts = []
        _ = try? await clientService.removeClient(for: "gone")
        XCTAssertEqual(cache.count, 0)
    }

    /// The real lock and logout paths: `DefaultVaultTimeoutService.lockVault` and `.remove` (used by the logout, the
    /// account removal and the timeout) remove the SDK client through `DefaultClientService`, which drops the cache.
    @MainActor
    func test_vaultTimeoutService_lockAndRemove_dropTheCache() async {
        let realClientService = DefaultClientService(
            cipherListViewCache: cache,
            clientBuilder: MockClientBuilder(),
            configService: MockConfigService(),
            errorReporter: errorReporter,
            sdkRepositoryFactory: MockSdkRepositoryFactory(),
            sdkStateBridgeStateService: MockSdkStateBridgeStateService(),
            stateService: stateService,
        )
        let biometricsRepository = MockBiometricsRepository()
        biometricsRepository.getBiometricUnlockStatusReturnValue = .notAvailable
        let userSessionStateService = MockUserSessionStateService()
        userSessionStateService.getVaultTimeoutReturnValue = .fifteenMinutes
        userSessionStateService.getUnsuccessfulUnlockAttemptsReturnValue = 0
        let timeoutService = DefaultVaultTimeoutService(
            biometricsRepository: biometricsRepository,
            clientService: realClientService,
            configService: MockConfigService(),
            errorReporter: errorReporter,
            flightRecorder: MockFlightRecorder(),
            policyService: MockPolicyService(),
            stateService: stateService,
            timeProvider: MockTimeProvider(.currentTime),
            userSessionStateService: userSessionStateService,
        )

        await pass(vault(4))
        XCTAssertEqual(cache.count, 4)
        await timeoutService.lockVault(userId: "1")
        XCTAssertEqual(cache.count, 0, "locking drops the decrypted list views")

        await pass(vault(4))
        XCTAssertEqual(cache.count, 4)
        await timeoutService.remove(userId: "1")
        XCTAssertEqual(cache.count, 0, "logging out drops the decrypted list views")
        XCTAssertNil(cache.cachedUserId)
    }

    /// A decryption that was in flight while the vault was locked must not fill the cache afterwards.
    func test_lockDuringDecrypt_dropsLateResult() async {
        let ciphers = vault(3)
        clientService.mockVault.clientCiphers.decryptListWithFailuresClosure = { [weak self] ciphers in
            self?.cache.invalidate() // the vault is locked while the SDK decrypts
            return DecryptCipherListResult(successes: ciphers.map { CipherListView(cipher: $0) }, failures: [])
        }
        await pass(ciphers)
        XCTAssertEqual(cache.count, 0)
    }

    /// After an account switch another user never gets the first user's views, even for ciphers with the same
    /// id and bytes, and the first user's entries are dropped.
    func test_accountSwitch_doesNotLeakAcrossUsers() async {
        let ciphers = vault(4)
        let user1 = await pass(ciphers)
        XCTAssertEqual(user1.first, "key1:enc-0")

        stateService.activeAccount = .fixture(profile: .fixture(userId: "2"))
        keyTag = "key-user2"
        let user2 = await pass(ciphers)
        XCTAssertEqual(user2.first, "key-user2:enc-0", "decrypted with the second user's keys")
        XCTAssertEqual(cache.cachedUserId, "2")
        XCTAssertEqual(decryptedCount, 8)

        stateService.activeAccount = .fixture(profile: .fixture(userId: "1"))
        keyTag = "key1"
        let back = await pass(ciphers)
        XCTAssertEqual(back, user1)
        XCTAssertEqual(decryptedCount, 12, "the cache holds one user: switching back decrypts again")
    }

    // MARK: Cache unit tests

    func test_cache_invalidateForOtherUser_keepsEntries() async {
        await pass(vault(2))
        cache.invalidate(userId: "2")
        XCTAssertEqual(cache.count, 2)
        cache.invalidate(userId: "1")
        XCTAssertEqual(cache.count, 0)
    }

    func test_cache_staleTokenIsRejected() {
        let cipher = Cipher.fixture(id: "a")
        let token = cache.beginPass(userId: "1", ciphers: [cipher])
        cache.invalidate()
        cache.store([(cipher: cipher, view: CipherListView(cipher: cipher))], token: token)
        XCTAssertEqual(cache.count, 0)
        XCTAssertNil(cache.view(for: cipher, token: token))
    }

    func test_cache_ciphersWithoutIdAreNotCached() {
        let cipher = Cipher.fixture(id: nil)
        let token = cache.beginPass(userId: "1", ciphers: [cipher])
        cache.store([(cipher: cipher, view: CipherListView(cipher: cipher))], token: token)
        XCTAssertEqual(cache.count, 0)
    }

    // MARK: Property test

    /// Random sequences of edit, delete, add, sync, lock, account switch and key change: a pass through the cached
    /// wrapper always equals a fresh, uncached decryption of the current vault.
    func test_property_cachedPassEqualsFreshDecryption() async {
        for seed in 1 ... 40 as ClosedRange<UInt64> {
            var rng = SplitMix64(seed: seed)
            cache.invalidate()
            keyTag = "key1"
            stateService.activeAccount = .fixture(profile: .fixture(userId: "1"))
            var ciphers = vault(rng.int(0 ... 8))
            var nextId = 100
            var user = "1"

            for step in 0 ..< 40 {
                var operation = "pass"
                switch rng.int(0 ... 7) {
                case 0 where !ciphers.isEmpty:
                    let index = rng.int(0 ... ciphers.count - 1)
                    ciphers[index] = Cipher.fixture(id: ciphers[index].id, name: "edit-\(step)")
                    operation = "edit"
                case 1 where !ciphers.isEmpty:
                    ciphers.remove(at: rng.int(0 ... ciphers.count - 1))
                    operation = "delete"
                case 2:
                    ciphers.insert(Cipher.fixture(id: "id-\(nextId)", name: "new-\(nextId)"), at: rng.int(0 ... ciphers.count))
                    nextId += 1
                    operation = "add"
                case 3:
                    keyTag = "key-\(step)" // org keys changed by the sync
                    cache.invalidate()
                    operation = "sync"
                case 4:
                    cache.invalidate(userId: user)
                    operation = "lock"
                case 5:
                    user = user == "1" ? "2" : "1"
                    stateService.activeAccount = .fixture(profile: .fixture(userId: user))
                    keyTag = "key-\(user)-\(step)"
                    operation = "switch"
                default:
                    break
                }

                let cached = await pass(ciphers)
                // Ground truth: a wrapper without cache.
                let fresh = DefaultCiphersClientWrapperService(clientService: clientService, errorReporter: errorReporter)
                var expected: [String] = []
                await fresh.decryptAndProcessCiphersInBatch(
                    batchSize: 3,
                    ciphers: ciphers,
                    preFilter: { _ in true },
                    onCipher: { expected.append($0.name) },
                )
                XCTAssertEqual(cached, expected, "seed \(seed), step \(step) after \(operation)")
            }
        }
    }
}
