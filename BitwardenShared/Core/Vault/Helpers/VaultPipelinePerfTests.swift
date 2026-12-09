import BitwardenKitMocks
import BitwardenSdk
import Combine
import XCTest

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - VaultPipelinePerfTests

/// Benchmarks of Pass-Y's own vault list pipeline (prepare data, build sections, search) with a 5,000 item vault.
///
/// The SDK decryption is replaced by `PrebuiltCiphersClientWrapperService`, which hands out already built
/// `CipherListView`s, so the numbers contain only the Swift code that Pass-Y owns (the Rust SDK is not measured).
/// The printed `PERF pipeline ...` lines are the before/after record in `Docs/Performance.md`. The milliseconds are
/// not deterministic: every benchmark reports the minimum of several runs, which is the most stable under load.
final class VaultPipelinePerfTests: BitwardenTestCase {
    // MARK: Properties

    let itemCount = 5000

    var cipherService: MockCipherService!
    var clientService: MockClientService!
    var configService: MockConfigService!
    var errorReporter: MockErrorReporter!
    var organizationService: MockOrganizationService!
    var policyService: MockPolicyService!
    var stateService: MockStateService!
    var timeProvider: MockTimeProvider!
    var totpService: MockTOTPService!

    // MARK: Setup & Teardown

    override func setUp() {
        super.setUp()
        cipherService = MockCipherService()
        clientService = MockClientService()
        configService = MockConfigService()
        errorReporter = MockErrorReporter()
        organizationService = MockOrganizationService()
        policyService = MockPolicyService()
        stateService = MockStateService()
        timeProvider = MockTimeProvider(.currentTime)
        totpService = MockTOTPService()
    }

    override func tearDown() {
        super.tearDown()
        cipherService = nil
        clientService = nil
        configService = nil
        errorReporter = nil
        organizationService = nil
        policyService = nil
        stateService = nil
        timeProvider = nil
        totpService = nil
    }

    // MARK: Helpers

    /// A mixed vault: 70 % logins, the rest cards, notes and identities, 20 folders, some favorites. One name in ten
    /// has diacritics (the rest is plain ASCII, like most real vaults).
    func listViews() -> [CipherListView] {
        (0 ..< itemCount).map { index in
            let type: CipherListViewType = switch index % 10 {
            case 7: .card(.init(brand: "Visa"))
            case 8: .secureNote
            case 9: .identity
            default: .login(.fixture(uris: [.fixture(uri: "https://site\(index).example.test/login")]))
            }
            return CipherListView.fixture(
                id: String(format: "00000000-0000-0000-0000-%012d", index),
                folderId: index % 4 == 0 ? "folder-\(index % 20)" : nil,
                name: index % 10 == 3
                    ? "Réunion Item \(String(format: "%04d", index)) Ünïcode"
                    : "Reunion Item \(String(format: "%04d", index)) GitHub",
                subtitle: "user\(index)@example.test",
                type: type,
                favorite: index % 25 == 0,
            )
        }
    }

    func makeDataPreparator(_ views: [CipherListView]) -> DefaultVaultListDataPreparator {
        makeDataPreparator(wrapper: PrebuiltCiphersClientWrapperService(views: views))
    }

    func makeDataPreparator(wrapper: CiphersClientWrapperService) -> DefaultVaultListDataPreparator {
        DefaultVaultListDataPreparator(
            cipherMatchingHelperFactory: MockCipherMatchingHelperFactory(),
            ciphersClientWrapperService: wrapper,
            clientService: clientService,
            configService: configService,
            errorReporter: errorReporter,
            policyService: policyService,
            stateService: stateService,
            vaultListPreparedDataBuilderFactory: DefaultVaultListPreparedDataBuilderFactory(
                cipherService: cipherService,
                clientService: clientService,
                errorReporter: errorReporter,
                stateService: stateService,
                timeProvider: timeProvider,
                totpService: totpService,
            ),
        )
    }

    var sectionsBuilderFactory: DefaultVaultListSectionsBuilderFactory {
        DefaultVaultListSectionsBuilderFactory(
            clientService: clientService,
            collectionHelper: DefaultCollectionHelper(organizationService: organizationService),
            errorReporter: errorReporter,
            stateService: stateService,
        )
    }

    /// Runs `block` `runs` times and prints the minimum and the median in milliseconds.
    func bench(_ name: String, runs: Int = 7, _ block: () async throws -> Void) async rethrows {
        var samples = [Double]()
        for _ in 0 ..< runs {
            let start = DispatchTime.now().uptimeNanoseconds
            try await block()
            samples.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
        }
        samples.sort()
        print("PERF pipeline \(name) items=\(itemCount) minMs=\(String(format: "%.2f", samples[0])) "
            + "medianMs=\(String(format: "%.2f", samples[samples.count / 2]))")
    }

    // MARK: Tests

    /// The main vault list (home screen): prepare data and build the sections for 5,000 ciphers.
    func test_perf_mainVaultList_5000() async throws {
        let views = listViews()
        let ciphers = [Cipher](repeating: .fixture(), count: itemCount)
        let strategy = MainVaultListDirectorStrategy(
            builderFactory: sectionsBuilderFactory,
            cipherService: cipherService,
            collectionService: MockCollectionService(),
            folderService: MockFolderService(),
            vaultListDataPreparator: makeDataPreparator(views),
        )
        var result = VaultListData()
        try await bench("mainVaultList") {
            result = try await strategy.build(from: ciphers, collections: [], folders: [], filter: VaultListFilter())
        }
        XCTAssertFalse(result.sections.isEmpty)
    }

    /// One keystroke of the search: filter 5,000 decrypted items by the query (hits and misses).
    func test_perf_search_5000() async throws {
        let views = listViews()
        let ciphers = [Cipher](repeating: .fixture(), count: itemCount)
        let strategy = SearchVaultListDirectorStrategy(
            builderFactory: sectionsBuilderFactory,
            cipherService: cipherService,
            vaultListDataPreparator: makeDataPreparator(views),
        )
        for query in ["reunion item 1", "zzz-no-match", "user42@"] {
            var result = VaultListData()
            try await bench("search[\(query)]") {
                result = try await strategy.build(
                    from: ciphers,
                    filter: VaultListFilter(searchText: query),
                )
            }
            print("PERF pipeline search[\(query)] sections=\(result.sections.count) "
                + "items=\(result.sections.map(\.items.count).reduce(0, +))")
        }
    }


    /// Typing a 14 character query through the real `DefaultCiphersClientWrapperService` (the SDK decryption is a fake
    /// that returns prebuilt views and counts the ciphers it was asked to decrypt): without the decrypt cache every
    /// keystroke asks the SDK to decrypt all 5,000 ciphers, with it only the first pass does. The count is exact; the
    /// milliseconds contain only Pass-Y's Swift code and a fake SDK, the real SDK cost is on top of the uncached ones.
    func test_perf_searchKeystrokes_decryptCache_5000() async throws {
        let views = listViews()
        let ciphers = views.enumerated().map { Cipher.fixture(id: $1.id, name: "enc-\($0)") }
        let viewsById = Dictionary(uniqueKeysWithValues: views.map { ($0.id ?? "", $0) })
        var sdkDecrypts = 0
        clientService.mockVault.clientCiphers.decryptListWithFailuresClosure = { batch in
            sdkDecrypts += batch.count
            return DecryptCipherListResult(successes: batch.compactMap { viewsById[$0.id ?? ""] }, failures: [])
        }
        stateService.activeAccount = .fixture(profile: .fixture(userId: "1"))

        let query = Array("reunion item 1999")
        var hitCounts = [String: [Int]]()
        for label in ["uncached", "cached"] {
            var bestMedian = Double.infinity
            var bestTotal = Double.infinity
            var bestFirst = Double.infinity
            for _ in 0 ..< 5 {
                let wrapper = DefaultCiphersClientWrapperService(
                    cache: CipherListViewCache(),
                    clientService: clientService,
                    errorReporter: errorReporter,
                    stateService: label == "cached" ? stateService : nil,
                )
                let strategy = SearchVaultListDirectorStrategy(
                    builderFactory: sectionsBuilderFactory,
                    cipherService: cipherService,
                    vaultListDataPreparator: makeDataPreparator(wrapper: wrapper),
                )
                sdkDecrypts = 0
                var perKeystroke = [Double]()
                var hits = [Int]()
                for length in 1 ... query.count {
                    let start = DispatchTime.now().uptimeNanoseconds
                    let result = try await strategy.build(
                        from: ciphers,
                        filter: VaultListFilter(searchText: String(query[0 ..< length])),
                    )
                    perKeystroke.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
                    hits.append(result.sections.map(\.items.count).reduce(0, +))
                }
                hitCounts[label] = hits
                if label == "uncached" {
                    XCTAssertEqual(sdkDecrypts, itemCount * query.count)
                } else {
                    XCTAssertEqual(sdkDecrypts, itemCount, "the cache decrypts the vault once for the whole query")
                }
                // The median of the keystrokes after the first (the first one fills the cache).
                let later = perKeystroke.dropFirst().sorted()
                bestMedian = min(bestMedian, later[later.count / 2])
                bestTotal = min(bestTotal, perKeystroke.reduce(0, +))
                bestFirst = min(bestFirst, perKeystroke[0])
            }
            print("PERF pipeline keystrokes[\(label)] keystrokes=\(query.count) items=\(itemCount) "
                + "sdkDecryptsPerQuery=\(label == "cached" ? itemCount : itemCount * query.count) "
                + "firstMs=\(String(format: "%.1f", bestFirst)) laterMedianMs=\(String(format: "%.1f", bestMedian)) "
                + "totalMs=\(String(format: "%.1f", bestTotal)) (min of 5 runs)")
        }
        XCTAssertEqual(hitCounts["cached"], hitCounts["uncached"], "the cache never changes the results")
    }

    /// Sync processing and store reads: replace 5,000 stored ciphers (what a full sync does), read them all back, and
    /// the re-emission of the cipher publisher after one cipher changed (what feeds every list rebuild).
    func test_perf_cipherStore_5000() async throws {
        let store = DataStore(errorReporter: MockErrorReporter(), storeType: .memory)
        let ciphers = (0 ..< itemCount).map { index in
            Cipher.fixture(id: "id-\(index)", name: "Item \(index)", revisionDate: Date(timeIntervalSince1970: 1_700_000_000))
        }
        try await bench("store.replaceCiphers", runs: 5) {
            try await store.replaceCiphers(ciphers, userId: "1")
        }
        var fetched = [Cipher]()
        try await bench("store.fetchAllCiphers", runs: 5) {
            fetched = try await store.fetchAllCiphers(userId: "1")
        }
        XCTAssertEqual(fetched.count, itemCount)

        var emissions = [Date]()
        let first = expectation(description: "first emission")
        let cancellable = store.cipherPublisher(userId: "1").sink(receiveCompletion: { _ in }) { _ in
            emissions.append(Date())
            if emissions.count == 1 { first.fulfill() }
        }
        await fulfillment(of: [first], timeout: 30)
        try await bench("store.publisherReEmission(upsert)", runs: 5) {
            let before = emissions.count
            try await store.upsertCipher(Cipher.fixture(id: "id-0", name: "Changed \(UUID())"), userId: "1")
            while emissions.count == before { try await Task.sleep(nanoseconds: 100_000) }
        }
        cancellable.cancel()
    }

    /// The matcher as it was before the ASCII fast path (reference for the before/after comparison).
    func oldMatchesSearchQuery(_ view: CipherListView, _ query: String) -> CipherMatchResult {
        if view.name.lowercased().folding(options: .diacriticInsensitive, locale: .current).contains(query) {
            return .exact
        }
        if query.count >= 8, view.id?.starts(with: query) == true { return .fuzzy }
        if view.subtitle.lowercased().folding(options: .diacriticInsensitive, locale: .current).contains(query) {
            return .fuzzy
        }
        if view.type.loginListView?.uris?.contains(where: { $0.uri?.lowercased().contains(query) == true }) == true {
            return .fuzzy
        }
        return .none
    }

    /// The matcher alone: 5,000 items against a query that matches nothing (the worst case: every field is checked).
    func test_perf_matchesSearchQuery_5000() async throws {
        let views = listViews()
        var count = 0
        try await bench("matchesSearchQuery[miss]", runs: 15) {
            count = 0
            for view in views where view.matchesSearchQuery("zzz-no-match") != .none { count += 1 }
        }
        XCTAssertEqual(count, 0)
        try await bench("matchesSearchQuery[miss,old]", runs: 15) {
            count = 0
            for view in views where oldMatchesSearchQuery(view, "zzz-no-match") != .none { count += 1 }
        }
        XCTAssertEqual(count, 0)
        try await bench("matchesSearchQuery[hitName]", runs: 15) {
            count = 0
            for view in views where view.matchesSearchQuery("reunion item 1") != .none { count += 1 }
        }
        var oldCount = 0
        try await bench("matchesSearchQuery[hitName,old]", runs: 15) {
            oldCount = 0
            for view in views where oldMatchesSearchQuery(view, "reunion item 1") != .none { oldCount += 1 }
        }
        XCTAssertEqual(count, oldCount, "the fast path finds exactly what the reference finds")
    }
}

// MARK: - PrebuiltCiphersClientWrapperService

/// A `CiphersClientWrapperService` that hands out prebuilt `CipherListView`s instead of decrypting (benchmark only).
struct PrebuiltCiphersClientWrapperService: CiphersClientWrapperService {
    let views: [CipherListView]

    func decryptAndProcessCiphersInBatch(
        batchSize: Int,
        ciphers: [Cipher],
        preFilter: (Cipher) throws -> Bool,
        onCipher: (CipherListView) async throws -> Void,
    ) async {
        for (cipher, view) in zip(ciphers, views) where (try? preFilter(cipher)) ?? false {
            try? await onCipher(view)
        }
    }
}
