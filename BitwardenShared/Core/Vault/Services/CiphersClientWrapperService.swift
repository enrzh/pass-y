import BitwardenKit
import BitwardenSdk
import Foundation

// MARK: - CiphersClientWrapperService

/// A protocol wrapping the `CiphersClient` service for extended functionality.
protocol CiphersClientWrapperService {
    /// Decrypts `ciphers` in batch and perform process on each decrypted cipher of the batch.
    /// - Parameters:
    ///   - batchSize: The size of the batch.
    ///   - ciphers: The ciphers to decrypt and process
    ///   - preFilter: A closure to filter ciphers before decryption.
    ///   - onCipher: The action to perform on each decrypted cipher.
    func decryptAndProcessCiphersInBatch(
        batchSize: Int,
        ciphers: [Cipher],
        preFilter: (Cipher) throws -> Bool,
        onCipher: (CipherListView) async throws -> Void,
    ) async
}

extension CiphersClientWrapperService {
    /// Decrypts `ciphers` in batch and perform process on each decrypted cipher of the batch.
    /// Batch size: `Constants.decryptCiphersBatchSize`.
    ///
    /// - Parameters:
    ///   - ciphers: The ciphers to decrypt and process
    ///   - preFilter: A closure to filter ciphers before decryption.
    ///   - onCipher: The action to perform on each decrypted cipher.
    func decryptAndProcessCiphersInBatch(
        ciphers: [Cipher],
        preFilter: (Cipher) throws -> Bool = { _ in true },
        onCipher: (CipherListView) async throws -> Void,
    ) async {
        await decryptAndProcessCiphersInBatch(
            batchSize: Constants.decryptCiphersBatchSize,
            ciphers: ciphers,
            preFilter: preFilter,
            onCipher: onCipher,
        )
    }
}

// MARK: - DefaultCiphersClientWrapperService

/// Default implementation of `CiphersClientWrapperService`.
///
/// When a `stateService` is provided, decrypted `CipherListView`s are cached per cipher in `cache` (see
/// `CipherListViewCache`), so a pass over an unchanged vault (a keystroke in the search, a list rebuild) does not
/// decrypt in the SDK again. Without a `stateService` nothing is cached.
struct DefaultCiphersClientWrapperService: CiphersClientWrapperService {
    // MARK: Properties

    /// The cache of decrypted list views.
    let cache: CipherListViewCache
    /// The service that handles common client functionality such as encryption and decryption.
    let clientService: ClientService
    /// The service used by the application to report non-fatal errors.
    let errorReporter: ErrorReporter
    /// The service used to resolve the active user for the cache, `nil` to not cache.
    let stateService: StateService?

    // MARK: Initialization

    /// Initialize a `DefaultCiphersClientWrapperService`.
    ///
    /// - Parameters:
    ///   - cache: The cache of decrypted list views.
    ///   - clientService: The service that handles common client functionality such as encryption and decryption.
    ///   - errorReporter: The service used by the application to report non-fatal errors.
    ///   - stateService: The service used to resolve the active user for the cache, `nil` to not cache.
    ///
    init(
        cache: CipherListViewCache = CipherListViewCache(),
        clientService: ClientService,
        errorReporter: ErrorReporter,
        stateService: StateService? = nil,
    ) {
        self.cache = cache
        self.clientService = clientService
        self.errorReporter = errorReporter
        self.stateService = stateService
    }

    // MARK: Methods

    func decryptAndProcessCiphersInBatch(
        batchSize: Int,
        ciphers: [Cipher],
        preFilter: (Cipher) throws -> Bool = { _ in true },
        onCipher: (CipherListView) async throws -> Void,
    ) async {
        #if PASSY_BENCH
        let benchPassStart = DispatchTime.now().uptimeNanoseconds
        defer { PassYBench.add("wrapperPassMs", since: benchPassStart) }
        #endif
        let userId = try? await stateService?.getActiveAccountId()
        let token = userId.map { cache.beginPass(userId: $0, ciphers: ciphers) }

        for start in stride(from: 0, to: ciphers.count, by: batchSize) {
            let end = min(start + batchSize, ciphers.count)

            do {
                let batch = try ciphers[start ..< end].filter(preFilter)

                // Split into ciphers with a cached view and ciphers the SDK has to decrypt.
                var cachedViews = [String: CipherListView]()
                var toDecrypt = [Cipher]()
                if let token {
                    #if PASSY_BENCH
                    let benchLookupStart = DispatchTime.now().uptimeNanoseconds
                    #endif
                    let lookups = cache.views(for: batch, token: token)
                    #if PASSY_BENCH
                    PassYBench.add("cacheLookupMs", since: benchLookupStart)
                    #endif
                    for (cipher, cached) in zip(batch, lookups) {
                        if let id = cipher.id, let cached {
                            cachedViews[id] = cached
                        } else {
                            toDecrypt.append(cipher)
                        }
                    }
                } else {
                    toDecrypt = batch
                }

                let decryptResult: DecryptCipherListResult
                if token != nil, toDecrypt.isEmpty {
                    // Everything of this batch is cached, no SDK call needed.
                    decryptResult = DecryptCipherListResult(successes: [], failures: [])
                } else {
                    #if PASSY_BENCH
                    let benchSdkStart = DispatchTime.now().uptimeNanoseconds
                    defer { PassYBench.add("sdkDecryptMs", since: benchSdkStart) }
                    #endif
                    decryptResult = try await clientService.vault(for: userId).ciphers()
                        .decryptListWithFailures(ciphers: toDecrypt)
                }

                if let token {
                    let ciphersById = Dictionary(toDecrypt.compactMap { cipher in cipher.id.map { ($0, cipher) } },
                                                 uniquingKeysWith: { first, _ in first })
                    cache.store(
                        decryptResult.successes.compactMap { view in
                            view.id.flatMap { ciphersById[$0] }.map { (cipher: $0, view: view) }
                        },
                        token: token,
                    )
                }

                if cachedViews.isEmpty {
                    for decryptedCipher in decryptResult.successes {
                        try await onCipher(decryptedCipher)
                    }
                } else {
                    // Keep the order of the vault: merge the cached views and the decrypted ones.
                    var decryptedById = [String: CipherListView]()
                    var decryptedWithoutId = [CipherListView]()
                    for view in decryptResult.successes {
                        if let id = view.id { decryptedById[id] = view } else { decryptedWithoutId.append(view) }
                    }
                    for cipher in batch {
                        if let id = cipher.id, let view = cachedViews[id] ?? decryptedById[id] {
                            try await onCipher(view)
                        }
                    }
                    for view in decryptedWithoutId {
                        try await onCipher(view)
                    }
                }

                for cipherDecryptFailure in decryptResult.failures {
                    let cipherListView = CipherListView(cipherDecryptFailure: cipherDecryptFailure)
                    try await onCipher(cipherListView)
                }
            } catch {
                errorReporter.log(error: error)
            }
        }
    }
}
