#if PASSY_BENCH
import BitwardenKit
import BitwardenSdk
import Darwin
import Foundation
import Networking
import OSLog

// MARK: - PassYBench

/// An in-process benchmark of cold launch, unlock and sync with a synthetic 5,000 item vault, for `Docs/Performance.md`.
///
/// **Compiled only when `PASSY_BENCH` is defined** (`SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) PASSY_BENCH'` on
/// the `xcodebuild` command line, see `Scripts-passy/bench_launch.sh`). No project configuration defines it, so Debug
/// and Release builds contain none of this. It never talks to a server: `BenchHTTPClient` answers `GET /sync` from a
/// local file and fails every other request immediately, and the account is synthetic (keys made by the SDK).
///
/// Two launches of the same build:
///   1. `-PassYBenchSeed <n>`: makes an account (SDK keys, PBKDF2 `Constants.pbkdf2Iterations`), `n` ciphers
///      encrypted by the SDK, saves the account state, the tokens and `Documents/passy-bench-sync.json` (the body that
///      `GET /sync` returns). Not measured.
///   2. `-PassYBenchRun`: a normal cold launch to the unlock screen (measured from the process start time), then the
///      driver unlocks with the master password, syncs against the stub and builds the vault list data, timing each
///      step, and writes `Documents/passy-bench-result.json`.
enum PassYBench {
    // MARK: Constants

    static let email = "bench@example.test"
    static let password = "bench-master-password"
    static let userId = "00000000-0000-0000-0000-00000000b001"
    static let logger = Logger(subsystem: "de.aiity.passy", category: "bench")

    // MARK: Launch arguments

    static var seedCount: Int {
        UserDefaults.standard.integer(forKey: "PassYBenchSeed")
    }

    static var isRun: Bool {
        UserDefaults.standard.bool(forKey: "PassYBenchRun")
    }

    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static var syncFile: URL { documents.appendingPathComponent("passy-bench-sync.json") }
    static var resultFile: URL { documents.appendingPathComponent("passy-bench-result.json") }

    // MARK: Timing

    /// Milliseconds since this process was started by the kernel (`exec`).
    static func processAgeMs() -> Double {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, UInt32(mib.count), &info, &size, nil, 0) == 0 else { return -1 }
        let start = info.kp_proc.p_un.__p_starttime
        let startSeconds = Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000
        return (Date().timeIntervalSince1970 - startSeconds) * 1000
    }

    static func ms(_ block: () async throws -> Void) async rethrows -> Double {
        let start = DispatchTime.now().uptimeNanoseconds
        try await block()
        return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
    }

    // MARK: Seed

    /// Seeds the synthetic account and the sync body (launch 1). Call before the app routes.
    static func seedIfRequested(services: ServiceContainer) async {
        let count = seedCount
        guard count > 0 else { return }
        do {
            try await seed(count: count, services: services)
            logger.notice("bench seeded items=\(count, privacy: .public)")
        } catch {
            logger.error("bench seed failed: \(String(describing: error), privacy: .public)")
        }
    }

    private static func seed(count: Int, services: ServiceContainer) async throws {
        struct NoTokens: ClientManagedTokens {
            func getAccessToken() async -> String? { nil }
        }
        let concrete = Client(
            tokenProvider: NoTokens(),
            settings: ClientSettings(
                identityUrl: "https://identity.invalid",
                apiUrl: "https://api.invalid",
                userAgent: "PassY-Bench",
                deviceType: .iOs,
                deviceIdentifier: "00000000-0000-0000-0000-00000000d002",
                bitwardenClientVersion: nil,
                bitwardenPackageType: nil,
            ),
            managedSettings: ManagedSettingsBindingClient(),
        )
        let client: BitwardenSdkClient = concrete
        let kdf = Kdf.pbkdf2(iterations: UInt32(Constants.pbkdf2Iterations))
        let keys = try client.auth().makeRegisterKeys(email: email, password: password, kdf: kdf)
        try await client.crypto().initializeUserCrypto(
            req: InitUserCryptoRequest(
                userId: userId,
                kdfParams: kdf,
                email: email,
                accountCryptographicState: .v1(privateKey: keys.keys.private),
                method: .masterPasswordUnlock(
                    password: password,
                    masterPasswordUnlock: MasterPasswordUnlockData(
                        kdf: kdf,
                        masterKeyWrappedUserKey: keys.encryptedUserKey,
                        salt: email,
                        containedKeyId: nil,
                    ),
                ),
                upgradeToken: nil,
            ),
        )

        // The ciphers: 70 % logins, the rest cards, notes and identities, 20 folders' worth of ids.
        let views: [CipherView] = (0 ..< count).map { index in
            let id = String(format: "00000000-0000-0000-0000-%012d", index)
            let name = "Reunion Item \(String(format: "%05d", index)) GitHub"
            switch index % 10 {
            case 7:
                return CipherView(
                    id: id, organizationId: nil, folderId: nil, collectionIds: [], key: nil, name: name, notes: nil,
                    type: .card, login: nil, identity: nil,
                    card: CardView(
                        cardholderName: "Bench", expMonth: "12", expYear: "2030", code: "123", brand: "Visa",
                        number: "4111111111111111",
                    ),
                    secureNote: nil, sshKey: nil, bankAccount: nil, driversLicense: nil, passport: nil,
                    favorite: false, reprompt: .none, organizationUseTotp: false, edit: true, permissions: nil,
                    viewPassword: true, localData: nil, attachments: nil, attachmentDecryptionFailures: nil,
                    fields: nil, passwordHistory: nil, creationDate: Date(), deletedDate: nil, revisionDate: Date(),
                    archivedDate: nil, partial: false,
                )
            case 8:
                return CipherView(
                    id: id, organizationId: nil, folderId: nil, collectionIds: [], key: nil, name: name,
                    notes: "note \(index)", type: .secureNote, login: nil, identity: nil, card: nil,
                    secureNote: SecureNoteView(type: .generic), sshKey: nil, bankAccount: nil, driversLicense: nil,
                    passport: nil, favorite: false, reprompt: .none, organizationUseTotp: false, edit: true,
                    permissions: nil, viewPassword: true, localData: nil, attachments: nil,
                    attachmentDecryptionFailures: nil, fields: nil, passwordHistory: nil, creationDate: Date(),
                    deletedDate: nil, revisionDate: Date(), archivedDate: nil, partial: false,
                )
            default:
                return CipherView(
                    id: id, organizationId: nil, folderId: nil, collectionIds: [], key: nil, name: name, notes: nil,
                    type: .login,
                    login: BitwardenSdk.LoginView(
                        username: "user\(index)@example.test", password: "pw-\(index)-aB3$",
                        passwordRevisionDate: nil,
                        uris: [LoginUriView(uri: "https://site\(index).example.test/login", match: nil, uriChecksum: nil)],
                        totp: nil, autofillOnPageLoad: nil, fido2Credentials: nil,
                    ),
                    identity: nil, card: nil, secureNote: nil, sshKey: nil, bankAccount: nil, driversLicense: nil,
                    passport: nil, favorite: index % 25 == 0, reprompt: .none, organizationUseTotp: false, edit: true,
                    permissions: nil, viewPassword: true, localData: nil, attachments: nil,
                    attachmentDecryptionFailures: nil, fields: nil, passwordHistory: nil, creationDate: Date(),
                    deletedDate: nil, revisionDate: Date(), archivedDate: nil, partial: false,
                )
            }
        }
        var ciphers = [Cipher]()
        for start in stride(from: 0, to: views.count, by: 500) {
            let batch = Array(views[start ..< min(start + 500, views.count)])
            ciphers += try await client.vault().ciphers().encryptList(cipherViews: batch).map(\.cipher)
        }
        let sync = try SyncResponseModel(
            ciphers: ciphers.map { try CipherDetailsResponseModel(cipher: $0) },
            collections: [],
            domains: nil,
            folders: [],
            policies: [],
            policiesNew: nil,
            profile: nil,
            sends: [],
            userDecryption: nil,
        )
        let syncBody = try JSONEncoder.defaultEncoder.encode(sync)

        // The account, as login saves it.
        let account = Account(
            profile: Account.AccountProfile(
                email: email,
                kdfIterations: Constants.pbkdf2Iterations,
                kdfMemory: nil,
                kdfParallelism: nil,
                kdfType: .pbkdf2sha256,
                orgIdentifier: nil,
                userDecryptionOptions: UserDecryptionOptions(
                    hasMasterPassword: true,
                    masterPasswordUnlock: MasterPasswordUnlockResponseModel(
                        kdf: KdfConfig(kdfType: .pbkdf2sha256, iterations: Constants.pbkdf2Iterations),
                        masterKeyEncryptedUserKey: keys.encryptedUserKey,
                        salt: email,
                    ),
                    keyConnectorOption: nil,
                    trustedDeviceOption: nil,
                ),
                userId: userId,
            ),
            settings: Account.AccountSettings(environmentUrls: nil),
        )
        await services.stateService.addAccount(account)
        try await services.stateService.setAccountCryptographicState(.v1(privateKey: keys.keys.private))
        try await services.keychainRepository.setAccessToken("bench-access-token", userId: userId)
        try await services.keychainRepository.setRefreshToken("bench-refresh-token", userId: userId)
        // Last: the script waits for this file.
        try syncBody.write(to: syncFile)
    }

    // MARK: Run

    /// Runs the unlock, sync and list steps (launch 2) and writes the result. Call after the app has routed to its
    /// first screen.
    static func runIfRequested(services: ServiceContainer, firstScreenMs: Double, startedMs: Double) async {
        guard isRun else { return }
        var result: [String: Any] = [
            "build": "PASSY_BENCH",
            "coldLaunchToFirstScreenMs": firstScreenMs,
            "processAgeAtAppProcessorStartMs": startedMs,
        ]
        do {
            guard try await services.stateService.getActiveAccount().profile.userId == userId else {
                throw NSError(domain: "bench", code: 1, userInfo: [NSLocalizedDescriptionKey: "no seeded account"])
            }
            result["unlockMs"] = try await ms {
                try await services.authRepository.unlockVaultWithPassword(password: password)
            }
            result["syncMs"] = try await ms {
                try await services.syncService.fetchSync(forceSync: true)
            }
            // The home list data (prepare data + sections) from the stored ciphers: first emission decrypts all in the
            // SDK (cache empty after the sync), later emissions hit the cache.
            var firstEmission = 0.0
            var items = 0
            let publisher = try await services.vaultRepository.vaultListPublisher(filter: VaultListFilter())
            var iterator = publisher.makeAsyncIterator()
            firstEmission = try await ms {
                if let data = try await iterator.next() { items = data.sections.map(\.items.count).reduce(0, +) }
            }
            result["homeListFirstEmissionMs"] = firstEmission
            result["homeListItems"] = items
            var again = [Double]()
            for _ in 0 ..< 3 {
                let publisher = try await services.vaultRepository.vaultListPublisher(filter: VaultListFilter())
                var iterator = publisher.makeAsyncIterator()
                again.append(try await ms { _ = try await iterator.next() })
            }
            result["homeListLaterEmissionsMs"] = again
        } catch {
            result["error"] = String(describing: error)
        }
        let data = (try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])) ?? Data()
        try? data.write(to: resultFile)
        logger.notice("bench result \(String(decoding: data, as: UTF8.self), privacy: .public)")
    }
}

// MARK: - BenchHTTPClient

/// Answers `GET /sync` from `Documents/passy-bench-sync.json` and fails every other request immediately. It never
/// reaches the network.
struct BenchHTTPClient: HTTPClient {
    func download(from urlRequest: URLRequest) async throws -> URL {
        throw URLError(.notConnectedToInternet)
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        guard request.url.path.hasSuffix("/sync"), let body = try? Data(contentsOf: PassYBench.syncFile) else {
            throw URLError(.notConnectedToInternet)
        }
        return HTTPResponse(
            url: request.url,
            statusCode: 200,
            headers: ["Content-Type": "application/json"],
            body: body,
            requestID: request.requestID,
        )
    }
}
#endif
