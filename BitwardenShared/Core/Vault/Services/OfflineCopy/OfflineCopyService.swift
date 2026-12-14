import BitwardenKit
@preconcurrency import Combine
import CryptoKit
import Foundation

// MARK: - OfflineCopyService

/// The iCloud offline copy of Pass-Y (Settings > Vault > iCloud offline copy): mirrors the account's encrypted vault (the
/// ciphertext the server already holds, see `OfflineVaultCopy`) into the app's iCloud container and a local cache. When
/// a login cannot reach the server (after a logout, a reinstall or on a new device), the master password restores the
/// vault from it, into the normal vault of the app.
///
/// - Only the main app writes, only for the active account, after a successful sync (delayed, coalesced) and when
///   switched on, only when the content changed.
/// - Off for accounts without a master password and while the organization policy that disables the personal vault
///   export applies (an existing copy is deleted then).
/// - Switching off and deleting the account delete the copy in both places; a logout keeps it.
///
protocol OfflineCopyService: AnyObject {
    /// The copies on this device and in iCloud (starts downloading those that are not downloaded yet). Empty in an
    /// app extension.
    func copies() async -> OfflineCopyList

    /// Deletes the copy of an account in both places and switches it off for that account.
    ///
    /// - Parameter userId: The account.
    /// - Throws: `OfflineCopyError.iCloudCopyNotDeleted` when iCloud could not be reached (the local copy and the
    ///   configuration are gone, the iCloud copy may remain).
    ///
    func deleteCopy(userId: String) async throws

    /// Puts the account of a copy on this device, with the copy's items and folders and without any session (it counts
    /// as logged out of the server, a later login replaces it). An account that already has items here is only made
    /// active; one with a session is left alone.
    ///
    /// - Parameters:
    ///   - email: The e-mail address entered at the login.
    ///   - password: The master password; nothing is written unless it opens the copy.
    /// - Returns: The copy used, `nil` when there is none for this account and server.
    /// - Throws: `OfflineCopyError` (`wrongPassword`, `stillDownloading`, `unreadable`, `unsupportedVersion`).
    ///
    func restoreAccount(email: String, password: String) async throws -> OfflineCopySummary?

    /// Whether a locked account without a server session may be unlocked on this device (Face ID, PIN or master
    /// password) instead of being sent to the login screen: it was opened from the offline copy and the server still
    /// cannot be reached. Once the server answers, the login screen is the way back to a normal session.
    ///
    /// - Parameter userId: The account.
    /// - Returns: `true` when the vault unlock screen should be shown.
    ///
    func canUnlockWithoutServer(userId: String) async -> Bool

    /// Schedules `updateIfNeeded()` after a short delay, off the main path (coalesced; main app only). Called after a
    /// successful sync.
    ///
    func scheduleUpdate()

    /// Switches the copy on (writes it right away from the local data) or off (deletes it).
    ///
    /// - Parameters:
    ///   - isEnabled: Whether the copy is on.
    ///   - userId: The account (must be the active one).
    ///
    func setEnabled(_ isEnabled: Bool, userId: String) async throws

    /// The status of an account.
    ///
    /// - Parameter userId: The account.
    /// - Returns: The status.
    ///
    func status(userId: String) async -> OfflineCopyStatus

    /// Publishes the user ID whose status changed.
    ///
    func statusChangesPublisher() -> AnyPublisher<String, Never>

    /// Writes the copy of the active account if it is on and the content changed. Errors end up in the status.
    ///
    func updateIfNeeded() async
}

// MARK: - DefaultOfflineCopyService

/// The default implementation of `OfflineCopyService`.
///
actor DefaultOfflineCopyService: OfflineCopyService {
    // MARK: Properties

    /// The app context (the copy is written and listed in the main app only).
    private nonisolated let appContextHelper: AppContextHelper

    /// The settings store holding the configuration.
    private let appSettingsStore: AppSettingsStore

    /// The delay of a scheduled update.
    private let updateDelay: TimeInterval

    /// The service writing a restored account's items.
    private let cipherService: CipherService

    /// Asks the server for its configuration, to see whether it can be reached.
    private let configAPIService: ConfigAPIService

    /// The environment of the app.
    private let environmentService: EnvironmentService

    /// The error reporter.
    private let errorReporter: ErrorReporter

    /// Opens a copy to check the master password.
    private let verifier: OfflineCopyPasswordVerifier

    /// The service with the export's item filter.
    private let exportVaultService: ExportVaultService

    /// The queue running the blocking file operations.
    private let fileQueue = DispatchQueue(label: "com.passy.offlineCopy.files", qos: .utility)

    /// The folder service.
    private let folderService: FolderService

    /// The policy service.
    private let policyService: PolicyService

    /// The pending scheduled update.
    private var scheduledUpdate: Task<Void, Never>?

    /// The state service.
    private let stateService: StateService

    /// Publishes the user ID whose status changed.
    private nonisolated let statusSubject = PassthroughSubject<String, Never>()

    /// The file operations.
    private let store: OfflineCopyStore

    /// How long the server gets to answer before it counts as not reachable.
    private let reachabilityTimeout: TimeInterval

    /// The clock.
    private let timeProvider: TimeProvider

    // MARK: Initialization

    /// Creates the service.
    ///
    /// - Parameters:
    ///   - appContextHelper: The app context.
    ///   - appSettingsStore: The settings store holding the configuration.
    ///   - cipherService: Writes a restored account's items.
    ///   - configAPIService: Asks the server for its configuration, to see whether it can be reached.
    ///   - environmentService: The environment of the app.
    ///   - errorReporter: The error reporter.
    ///   - exportVaultService: The service with the export's item filter.
    ///   - folderService: The folder service.
    ///   - policyService: The policy service.
    ///   - reachabilityTimeout: How long the server gets to answer before it counts as not reachable.
    ///   - stateService: The state service.
    ///   - store: The file operations.
    ///   - timeProvider: The clock.
    ///   - updateDelay: The delay of a scheduled update.
    ///   - verifier: Opens a copy to check the master password.
    ///
    init(
        appContextHelper: AppContextHelper,
        appSettingsStore: AppSettingsStore,
        cipherService: CipherService,
        configAPIService: ConfigAPIService,
        environmentService: EnvironmentService,
        errorReporter: ErrorReporter,
        exportVaultService: ExportVaultService,
        folderService: FolderService,
        policyService: PolicyService,
        reachabilityTimeout: TimeInterval = 2,
        stateService: StateService,
        store: OfflineCopyStore,
        timeProvider: TimeProvider,
        updateDelay: TimeInterval = 5,
        verifier: OfflineCopyPasswordVerifier = DefaultOfflineCopyPasswordVerifier(),
    ) {
        self.cipherService = cipherService
        self.configAPIService = configAPIService
        self.environmentService = environmentService
        self.verifier = verifier
        self.appContextHelper = appContextHelper
        self.appSettingsStore = appSettingsStore
        self.errorReporter = errorReporter
        self.exportVaultService = exportVaultService
        self.folderService = folderService
        self.policyService = policyService
        self.reachabilityTimeout = reachabilityTimeout
        self.stateService = stateService
        self.store = store
        self.timeProvider = timeProvider
        self.updateDelay = updateDelay
    }

    // MARK: Status

    func status(userId: String) async -> OfflineCopyStatus {
        let availability = await onFileQueue { [store] in store.availability() }
        guard let settings = appSettingsStore.offlineCopySettings(userId: userId) else {
            return OfflineCopyStatus(
                ineligibility: await ineligibility(userId: userId),
                availability: availability,
            )
        }
        return OfflineCopyStatus(
            isEnabled: true,
            ineligibility: await ineligibility(userId: userId),
            availability: availability,
            lastCloudWriteDate: settings.lastCloudWriteDate,
            lastCheckDate: settings.lastCheckDate,
            lastFailure: settings.lastFailure,
        )
    }

    nonisolated func statusChangesPublisher() -> AnyPublisher<String, Never> {
        statusSubject.eraseToAnyPublisher()
    }

    // MARK: Configuration

    func setEnabled(_ isEnabled: Bool, userId: String) async throws {
        guard isEnabled else {
            try await deleteCopy(userId: userId)
            return
        }
        if let ineligibility = await ineligibility(userId: userId) {
            throw OfflineCopyError.ineligible(ineligibility)
        }
        if appSettingsStore.offlineCopySettings(userId: userId) == nil {
            appSettingsStore.setOfflineCopySettings(OfflineCopySettings(), userId: userId)
        }
        statusSubject.send(userId)
        await update(userId: userId, force: true)
    }

    func deleteCopy(userId: String) async throws {
        let fileName = Self.fileName(userId: userId)
        let cloudRemoved = try await onFileQueue { [store] in try store.remove(fileName: fileName) }
        appSettingsStore.setOfflineCopySettings(nil, userId: userId)
        statusSubject.send(userId)
        if !cloudRemoved {
            throw OfflineCopyError.iCloudCopyNotDeleted
        }
    }

    // MARK: Reading

    func copies() async -> OfflineCopyList {
        guard appContextHelper.appContext == .mainApp else { return OfflineCopyList() }
        let (files, availability) = await onFileQueue { [store] in (store.files(), store.availability()) }
        var list = OfflineCopyList(availability: availability)
        for file in files {
            guard let copy = await newestCopy(of: file) else {
                if file.isCloudPending { list.pendingDownloads += 1 }
                continue
            }
            list.copies.append(OfflineCopySummary(
                fileName: file.fileName,
                userId: copy.userId,
                email: copy.email,
                serverURL: copy.serverURL,
                environmentURLs: copy.environmentURLs,
                createdDate: copy.createdDate,
                itemCount: copy.items.count,
            ))
        }
        list.copies.sort { $0.createdDate > $1.createdDate }
        return list
    }

    func canUnlockWithoutServer(userId: String) async -> Bool {
        guard await stateService.isOfflineCopySession(userId: userId) else { return false }
        return await !isServerReachable()
    }

    func restoreAccount(email: String, password: String) async throws -> OfflineCopySummary? {
        let list = await copies()
        let urls = await stateService.getPreAuthEnvironmentURLs()
        let wanted = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let summary = list.copies.first(where: { copy in
            copy.email.lowercased() == wanted && Self.isSameServer(copy.environmentURLs, copy.serverURL, urls)
        }) else {
            if list.pendingDownloads > 0 { throw OfflineCopyError.stillDownloading }
            return nil
        }
        let copy = try await loadCopy(summary)
        try await verifier.verify(copy, password: password)

        let userId = copy.userId
        let existing = try? await stateService.getAccount(userId: userId)
        if existing != nil {
            // A signed-in account keeps its own data: the copy lacks organization items, attachments and Sends.
            guard try await !stateService.isAuthenticated(userId: userId) else { return nil }
            try await stateService.setActiveAccount(userId: userId)
            if try await cipherService.cipherCount() > 0 {
                // A timeout logout removed the account keys; the unlock needs them again.
                try await stateService.setAccountCryptographicState(copy.accountCryptographicState)
                await environmentService.loadURLsForActiveAccount()
                return summary
            }
        }

        await stateService.addAccount(Self.account(
            from: copy,
            environmentURLs: copy.environmentURLs ?? urls,
        ))
        try await stateService.setAccountCryptographicState(copy.accountCryptographicState)
        try await folderService.replaceFolders(copy.folders, userId: userId)
        try await cipherService.replaceCiphers(copy.items, userId: userId)
        // The switch stays on (it deletes the copy when turned off).
        if appSettingsStore.offlineCopySettings(userId: userId) == nil {
            appSettingsStore.setOfflineCopySettings(
                OfflineCopySettings(lastCloudWriteDate: copy.createdDate),
                userId: userId,
            )
        }
        await environmentService.loadURLsForActiveAccount()
        return summary
    }

    /// Reads a copy.
    private func loadCopy(_ summary: OfflineCopySummary) async throws -> OfflineVaultCopy {
        let files = await onFileQueue { [store] in store.files() }
        guard let file = files.first(where: { $0.fileName == summary.fileName }) else {
            throw OfflineCopyError.unreadable
        }
        for data in [file.cloud, file.local].compactMap({ $0 }) {
            if let version = try? Self.decoder.decode(FormatVersion.self, from: data).formatVersion,
               version > OfflineVaultCopy.currentFormatVersion {
                throw OfflineCopyError.unsupportedVersion
            }
        }
        guard let copy = await newestCopy(of: file) else { throw OfflineCopyError.unreadable }
        return copy
    }

    /// Whether the server answers within `reachabilityTimeout` (any answer counts, also a refusal).
    ///
    private func isServerReachable() async -> Bool {
        await withTaskGroup(of: Bool?.self) { group in
            group.addTask { [configAPIService] in
                do {
                    _ = try await configAPIService.getConfig()
                    return true
                } catch {
                    return !error.isServerUnreachable
                }
            }
            group.addTask { [reachabilityTimeout] in
                try? await Task.sleep(nanoseconds: UInt64(reachabilityTimeout * 1_000_000_000))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first ?? false
        }
    }

    // MARK: Writing

    nonisolated func scheduleUpdate() {
        guard appContextHelper.appContext == .mainApp else { return }
        Task(priority: .utility) { await self.enqueueUpdate() }
    }

    func updateIfNeeded() async {
        guard let userId = try? await stateService.getActiveAccountId() else { return }
        await update(userId: userId, force: false)
    }

    /// Starts the delayed update unless one is pending.
    private func enqueueUpdate() {
        guard scheduledUpdate == nil else { return }
        let delay = updateDelay
        scheduledUpdate = Task.detached(priority: .utility) { [weak self] in
            if delay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
            await self?.runScheduled()
        }
    }

    /// The body of a scheduled update.
    private func runScheduled() async {
        scheduledUpdate = nil
        await updateIfNeeded()
    }

    /// Writes the copy of an account.
    ///
    /// - Parameters:
    ///   - userId: The account (must be the active one).
    ///   - force: `true` to write even without changes (switching on).
    ///
    private func update(userId: String, force: Bool) async {
        guard appContextHelper.appContext == .mainApp,
              let settings = appSettingsStore.offlineCopySettings(userId: userId),
              (try? await stateService.getActiveAccountId()) == userId
        else { return }

        if await ineligibility(userId: userId) != nil {
            // The policy now applies (or the master password is gone): the copy must not stay.
            do {
                try await deleteCopy(userId: userId)
            } catch {
                errorReporter.log(error: error)
            }
            return
        }

        let copy: OfflineVaultCopy
        let data: Data
        let fingerprint: String
        do {
            copy = try await buildCopy(userId: userId)
            (data, fingerprint) = try Self.encode(copy)
        } catch {
            errorReporter.log(error: error)
            record(.buildFailed, userId: userId)
            return
        }
        let needsCloudWrite = settings.lastFailure != nil || settings.lastCloudWriteDate == nil
        if !force, fingerprint == settings.lastFingerprint, !needsCloudWrite {
            updateSettings(userId: userId) { $0.lastCheckDate = timeProvider.presentTime }
            return
        }

        // The account may have been switched or the copy switched off meanwhile.
        guard (try? await stateService.getActiveAccountId()) == userId,
              appSettingsStore.offlineCopySettings(userId: userId) != nil
        else { return }

        let fileName = Self.fileName(userId: userId)
        let result: Result<OfflineCopyCloudAvailability, Error> = await onFileQueue { [store] in
            Result {
                try store.writeLocal(data, fileName: fileName)
                let availability = store.availability()
                if availability == .available {
                    try store.writeCloud(data, fileName: fileName)
                }
                return availability
            }
        }
        let now = timeProvider.presentTime
        updateSettings(userId: userId) { settings in
            switch result {
            case let .success(availability):
                settings.lastCheckDate = now
                settings.lastLocalWriteDate = now
                settings.lastFingerprint = fingerprint
                switch availability {
                case .available:
                    settings.lastCloudWriteDate = now
                    settings.lastFailure = nil
                case .signedOut:
                    settings.lastFailure = .iCloudSignedOut
                case .unavailable:
                    settings.lastFailure = .iCloudUnavailable
                }
            case let .failure(error):
                settings.lastFailure = .writeFailed((error as NSError).localizedDescription)
            }
        }
    }

    /// Builds the copy of the active account from the local (synced) data.
    private func buildCopy(userId: String) async throws -> OfflineVaultCopy {
        let account = try await stateService.getActiveAccount()
        guard account.profile.userId == userId,
              let unlock = account.profile.userDecryptionOptions?.masterPasswordUnlock
        else { throw OfflineCopyFailure.buildFailed }
        let cryptographicState = try await stateService.getAccountCryptographicState(userId: userId)
        // Items not sent to the server yet are left out: they exist on this device only.
        let unsent = Set(
            (appSettingsStore.pendingCipherChanges(userId: userId) ?? [])
                .filter { $0.kind == .add }
                .map(\.cipherId),
        )
        let ciphers = try await exportVaultService.fetchAllCiphersToExport(includeArchivedItems: true)
            .filter { !unsent.contains($0.id ?? "") }
        let items = try ciphers.map { cipher in
            var item = try OfflineVaultCopy.Item(cipher: cipher)
            item.attachments = nil
            return item
        }
        let folders = try await folderService.fetchAllFolders().compactMap { folder -> FolderResponseModel? in
            guard let id = folder.id else { return nil }
            return FolderResponseModel(id: id, name: folder.name, revisionDate: folder.revisionDate)
        }
        return OfflineVaultCopy(
            createdDate: timeProvider.presentTime,
            userId: userId,
            email: account.profile.email,
            serverURL: account.settings.environmentUrls?.base?.absoluteString
                ?? account.settings.environmentUrls?.webVault?.absoluteString,
            environmentURLs: account.settings.environmentUrls,
            masterPasswordUnlock: unlock,
            accountCryptographicState: cryptographicState,
            items: items.sorted { $0.id < $1.id },
            folders: folders.sorted { $0.id < $1.id },
        )
    }

    // MARK: Private

    /// The account of a copy as it is stored on this device (no session).
    static func account(from copy: OfflineVaultCopy, environmentURLs: EnvironmentURLData?) -> Account {
        let kdf = copy.masterPasswordUnlock.kdf
        return Account(
            profile: Account.AccountProfile(
                email: copy.email,
                kdfIterations: kdf.iterations,
                kdfMemory: kdf.memory,
                kdfParallelism: kdf.parallelism,
                kdfType: kdf.kdfType,
                orgIdentifier: nil,
                userDecryptionOptions: UserDecryptionOptions(
                    hasMasterPassword: true,
                    masterPasswordUnlock: copy.masterPasswordUnlock,
                    keyConnectorOption: nil,
                    trustedDeviceOption: nil,
                ),
                userId: copy.userId,
            ),
            settings: Account.AccountSettings(environmentUrls: environmentURLs),
        )
    }

    /// Whether a copy belongs to the server chosen for the login (`true` when either side does not say).
    static func isSameServer(_ copyURLs: EnvironmentURLData?, _ copyServer: String?, _ chosen: EnvironmentURLData?) -> Bool {
        func key(_ url: URL?) -> String? {
            url.flatMap { url in
                url.host.map { host in
                    // The default port of the scheme is the same server as no port.
                    let defaultPort = ["https": 443, "http": 80][url.scheme?.lowercased() ?? ""]
                    let port = url.port == defaultPort ? 0 : (url.port ?? 0)
                    return "\(host.lowercased()):\(port)\(url.path.trimmingCharacters(in: ["/"]))"
                }
            }
        }
        let copyKey = key(copyURLs?.base ?? copyURLs?.webVault ?? copyServer.flatMap(URL.init(string:)))
        let chosenKey = key(chosen?.base ?? chosen?.webVault)
        guard let copyKey, let chosenKey else { return true }
        return copyKey == chosenKey
    }

    /// Why the account cannot use the copy, `nil` when it can.
    private func ineligibility(userId: String) async -> OfflineCopyIneligibility? {
        if await policyService.policyAppliesToUser(.disablePersonalVaultExport, userId: userId) {
            return .disabledByPolicy
        }
        guard let account = try? await stateService.getAccount(userId: userId) else { return nil }
        let options = account.profile.userDecryptionOptions
        if options?.hasMasterPassword == false || (options != nil && options?.masterPasswordUnlock == nil) {
            return .noMasterPassword
        }
        return nil
    }

    /// The newer readable copy of a file (local cache or iCloud); refreshes the local cache from a newer iCloud copy.
    private func newestCopy(of file: OfflineCopyStoredFile) async -> OfflineVaultCopy? {
        let local = file.local.flatMap(Self.decode)
        let cloud = file.cloud.flatMap(Self.decode)
        guard let cloud, let cloudData = file.cloud else { return local }
        if let local, local.createdDate >= cloud.createdDate { return local }
        let fileName = file.fileName
        await onFileQueue { [store, errorReporter] in
            do {
                try store.writeLocal(cloudData, fileName: fileName)
            } catch {
                errorReporter.log(error: error)
            }
        }
        return cloud
    }

    /// Records a failure unless the copy was switched off meanwhile.
    private func record(_ failure: OfflineCopyFailure, userId: String) {
        updateSettings(userId: userId) { $0.lastFailure = failure }
    }

    /// Changes the stored configuration unless the copy was switched off meanwhile.
    private func updateSettings(userId: String, _ change: (inout OfflineCopySettings) -> Void) {
        guard var settings = appSettingsStore.offlineCopySettings(userId: userId) else { return }
        change(&settings)
        appSettingsStore.setOfflineCopySettings(settings, userId: userId)
        statusSubject.send(userId)
    }

    /// Runs blocking file work on the file queue.
    private func onFileQueue<T>(_ work: @escaping () -> T) async -> T {
        await withCheckedContinuation { continuation in
            fileQueue.async { continuation.resume(returning: work()) }
        }
    }

    /// Runs throwing blocking file work on the file queue.
    private func onFileQueue<T>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            fileQueue.async { continuation.resume(with: Result { try work() }) }
        }
    }
}

// MARK: - Encoding

extension DefaultOfflineCopyService {
    /// The format version alone (to reject files of a newer app).
    private struct FormatVersion: Decodable {
        let formatVersion: Int
    }

    /// The encoder of the copy files (the app's date format, sorted keys so the fingerprint is stable).
    static let encoder: JSONEncoder = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(formatter.string(from: date))
        }
        return encoder
    }()

    /// The decoder of the copy files.
    static var decoder: JSONDecoder { .defaultDecoder }

    /// The file name of an account's copy: `vault-<16 hex of SHA-256(user id)>.passycopy` (one per account, no e-mail
    /// address in the name).
    static func fileName(userId: String) -> String {
        let tag = SHA256.hash(data: Data(userId.utf8)).map { String(format: "%02x", $0) }.joined().prefix(16)
        return "vault-\(tag).\(DefaultOfflineCopyStore.fileExtension)"
    }

    /// Encodes a copy.
    ///
    /// - Returns: The file content and the fingerprint of everything but the date.
    ///
    static func encode(_ copy: OfflineVaultCopy) throws -> (data: Data, fingerprint: String) {
        var undated = copy
        undated.createdDate = Date(timeIntervalSince1970: 0)
        let fingerprint = SHA256.hash(data: try encoder.encode(undated)).map { String(format: "%02x", $0) }.joined()
        return (try encoder.encode(copy), fingerprint)
    }

    /// Decodes a copy, `nil` for an unreadable file or a newer format.
    static func decode(_ data: Data) -> OfflineVaultCopy? {
        guard let copy = try? decoder.decode(OfflineVaultCopy.self, from: data),
              copy.formatVersion <= OfflineVaultCopy.currentFormatVersion
        else { return nil }
        return copy
    }
}

// MARK: - StateService

extension StateService {
    /// Whether the account is open from the iCloud offline copy: it has its keys on this device but no server session
    /// (a logged-out account has neither: every logout removes the keys).
    ///
    /// - Parameter userId: The account, `nil` for the active one.
    /// - Returns: `true` for an account opened from the offline copy.
    ///
    func isOfflineCopySession(userId: String?) async -> Bool {
        guard await (try? isAuthenticated(userId: userId)) == false else { return false }
        return await (try? getAccountCryptographicState(userId: userId)) != nil
    }
}
