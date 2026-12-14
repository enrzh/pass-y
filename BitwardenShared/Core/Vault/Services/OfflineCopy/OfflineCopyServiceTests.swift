import BitwardenKit
import BitwardenKitMocks
import BitwardenSdk
import TestHelpers
import XCTest

@testable import BitwardenShared
@testable import BitwardenSharedMocks

class OfflineCopyServiceTests: BitwardenTestCase {
    // MARK: Properties

    var appContextHelper: MockAppContextHelper!
    var appSettingsStore: MockAppSettingsStore!
    var cipherService: MockCipherService!
    var configAPIService: MockConfigAPIService!
    var environmentService: MockEnvironmentService!
    var errorReporter: MockErrorReporter!
    var exportVaultService: MockExportVaultService!
    var folderService: MockFolderService!
    var policyService: MockPolicyService!
    var stateService: MockStateService!
    var store: FakeOfflineCopyStore!
    var subject: DefaultOfflineCopyService!
    var timeProvider: MockTimeProvider!
    var verifier: MockOfflineCopyPasswordVerifier!

    /// The current time of the tests.
    let now = Date(timeIntervalSince1970: 1_795_780_800) // 2026-11-27 12:00:00 UTC

    /// The file name of user 1's copy.
    var fileName: String { DefaultOfflineCopyService.fileName(userId: "1") }

    // MARK: Setup & Teardown

    override func setUp() {
        super.setUp()

        appContextHelper = MockAppContextHelper()
        appSettingsStore = MockAppSettingsStore()
        cipherService = MockCipherService()
        configAPIService = MockConfigAPIService()
        environmentService = MockEnvironmentService()
        errorReporter = MockErrorReporter()
        verifier = MockOfflineCopyPasswordVerifier()
        exportVaultService = MockExportVaultService()
        folderService = MockFolderService()
        policyService = MockPolicyService()
        stateService = MockStateService()
        store = FakeOfflineCopyStore()
        timeProvider = MockTimeProvider(.mockTime(now))

        stateService.activeAccount = .fixtureWithMasterPasswordUnlock()
        stateService.accountCryptographicStates["1"] = .fixtureV2()
        exportVaultService.fetchAllCiphersToExportResult = .success([
            .fixture(attachments: [.fixture()], id: "c2", name: "2.cipher|two"),
            .fixture(id: "c1", name: "2.cipher|one"),
        ])
        folderService.fetchAllFoldersResult = .success([.fixture(id: "f1", name: "2.folder|one", revisionDate: now)])

        subject = DefaultOfflineCopyService(
            appContextHelper: appContextHelper,
            appSettingsStore: appSettingsStore,
            cipherService: cipherService,
            configAPIService: configAPIService,
            environmentService: environmentService,
            errorReporter: errorReporter,
            exportVaultService: exportVaultService,
            folderService: folderService,
            policyService: policyService,
            reachabilityTimeout: 0.3,
            stateService: stateService,
            store: store,
            timeProvider: timeProvider,
            updateDelay: 0,
            verifier: verifier,
        )
    }

    override func tearDown() {
        super.tearDown()

        appContextHelper = nil
        appSettingsStore = nil
        cipherService = nil
        configAPIService = nil
        environmentService = nil
        errorReporter = nil
        verifier = nil
        exportVaultService = nil
        folderService = nil
        policyService = nil
        stateService = nil
        store = nil
        subject = nil
        timeProvider = nil
    }

    // MARK: Helpers

    /// The copy written to iCloud.
    func cloudCopy() throws -> OfflineVaultCopy {
        try DefaultOfflineCopyService.decoder.decode(OfflineVaultCopy.self, from: XCTUnwrap(store.cloud[fileName]))
    }

    // MARK: Tests: switching

    /// `canUnlockWithoutServer(userId:)` is true only for an account opened from the copy (keys on the device, no
    /// session) while the server does not answer.
    func test_canUnlockWithoutServer() async {
        // Signed in: never (the normal unlock applies).
        stateService.isAuthenticated["1"] = true
        configAPIService.clientResult = .failure(URLError(.cannotConnectToHost))
        var result = await subject.canUnlockWithoutServer(userId: "1")
        XCTAssertFalse(result)
        XCTAssertEqual(configAPIService.clientRequestCount, 0)

        // Opened from the copy, server down: unlock on the device.
        stateService.isAuthenticated["1"] = false
        result = await subject.canUnlockWithoutServer(userId: "1")
        XCTAssertTrue(result)

        // Opened from the copy, server answers again: back to the login.
        configAPIService.clientResult = .httpSuccess(testData: .validServerConfig)
        result = await subject.canUnlockWithoutServer(userId: "1")
        XCTAssertFalse(result)

        // Logged out (a logout removes the keys): the login, also with the server down. Face ID must not open it.
        stateService.accountCryptographicStates = [:]
        configAPIService.clientResult = .failure(URLError(.cannotConnectToHost))
        result = await subject.canUnlockWithoutServer(userId: "1")
        XCTAssertFalse(result)
    }

    /// Switching on writes the copy right away to iCloud and the local cache, with only ciphertext and unlock data.
    func test_setEnabled_on_writesCopy() async throws {
        try await subject.setEnabled(true, userId: "1")

        XCTAssertEqual(store.cloudWriteCount, 1)
        XCTAssertEqual(store.localWriteCount, 1)
        XCTAssertEqual(store.local[fileName], store.cloud[fileName])
        let copy = try cloudCopy()
        XCTAssertEqual(copy.formatVersion, 1)
        XCTAssertEqual(copy.userId, "1")
        XCTAssertEqual(copy.email, "user@bitwarden.com")
        XCTAssertEqual(copy.createdDate, now)
        XCTAssertEqual(copy.masterPasswordUnlock, .fixture())
        XCTAssertEqual(copy.accountCryptographicState, .fixtureV2())
        XCTAssertEqual(copy.items.map(\.id), ["c1", "c2"])
        XCTAssertEqual(copy.items.map(\.name), ["2.cipher|one", "2.cipher|two"])
        XCTAssertTrue(copy.items.allSatisfy { $0.attachments == nil }, "no attachments")
        XCTAssertEqual(copy.folders, [FolderResponseModel(id: "f1", name: "2.folder|one", revisionDate: now)])

        let settings = try XCTUnwrap(appSettingsStore.offlineCopySettingsByUserId["1"])
        XCTAssertEqual(settings.lastCloudWriteDate, now)
        XCTAssertNil(settings.lastFailure)
        let status = await subject.status(userId: "1")
        XCTAssertTrue(status.isEnabled)
        XCTAssertEqual(status.lastCloudWriteDate, now)
    }

    /// The file holds exactly the allowed top-level keys: no token, no PIN, no password hash, no plaintext export.
    func test_copyFile_topLevelKeys_allowlist() async throws {
        try await subject.setEnabled(true, userId: "1")

        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: XCTUnwrap(store.cloud[fileName])) as? [String: Any],
        )
        XCTAssertEqual(Set(object.keys), [
            "accountCryptographicState", "createdDate", "email", "folders", "formatVersion", "items",
            "environmentURLs", "masterPasswordUnlock", "serverURL", "userId",
        ])
        let text = String(decoding: try XCTUnwrap(store.cloud[fileName]), as: UTF8.self)
        XCTAssertFalse(text.contains("accessToken"))
        XCTAssertFalse(text.contains("refreshToken"))
        XCTAssertFalse(text.contains("encryptedPin"))
        XCTAssertFalse(text.contains("pinProtected"))
        XCTAssertFalse(text.contains("masterPasswordHash"))
    }

    /// Switching off deletes the copy in both places and the configuration.
    func test_setEnabled_off_deletesCopy() async throws {
        try await subject.setEnabled(true, userId: "1")
        try await subject.setEnabled(false, userId: "1")

        XCTAssertTrue(store.cloud.isEmpty)
        XCTAssertTrue(store.local.isEmpty)
        XCTAssertNil(appSettingsStore.offlineCopySettingsByUserId["1"])
        let status = await subject.status(userId: "1")
        XCTAssertFalse(status.isEnabled)
    }

    /// An account without a master password cannot switch the copy on.
    func test_setEnabled_noMasterPassword_throws() async throws {
        stateService.activeAccount = .fixtureWithTdeNoPassword()

        await assertAsyncThrows(error: OfflineCopyError.ineligible(.noMasterPassword)) {
            try await subject.setEnabled(true, userId: "1")
        }
        XCTAssertTrue(store.cloud.isEmpty)
        XCTAssertNil(appSettingsStore.offlineCopySettingsByUserId["1"])
        let status = await subject.status(userId: "1")
        XCTAssertEqual(status.ineligibility, .noMasterPassword)
    }

    /// The export policy blocks switching on.
    func test_setEnabled_policy_throws() async throws {
        policyService.policyAppliesToUserResult[.disablePersonalVaultExport] = true

        await assertAsyncThrows(error: OfflineCopyError.ineligible(.disabledByPolicy)) {
            try await subject.setEnabled(true, userId: "1")
        }
        XCTAssertTrue(store.cloud.isEmpty)
    }

    /// When the policy starts to apply, the next update deletes the existing copy and switches it off.
    func test_update_policyApplies_deletesCopy() async throws {
        try await subject.setEnabled(true, userId: "1")
        policyService.policyAppliesToUserResult[.disablePersonalVaultExport] = true

        await subject.updateIfNeeded()

        XCTAssertTrue(store.cloud.isEmpty)
        XCTAssertTrue(store.local.isEmpty)
        XCTAssertNil(appSettingsStore.offlineCopySettingsByUserId["1"])
    }

    // MARK: Tests: updates

    /// An update without changes writes nothing; a change (here a new item) writes again.
    func test_update_onlyWhenChanged() async throws {
        try await subject.setEnabled(true, userId: "1")
        timeProvider.timeConfig = .mockTime(now.addingTimeInterval(60))

        await subject.updateIfNeeded()
        XCTAssertEqual(store.cloudWriteCount, 1, "no change, no write")
        let checked = await subject.status(userId: "1")
        XCTAssertEqual(checked.lastCloudWriteDate, now, "saved date stays")
        XCTAssertEqual(checked.lastCheckDate, now.addingTimeInterval(60), "but the check is recorded")

        exportVaultService.fetchAllCiphersToExportResult = .success([.fixture(id: "c3")])
        await subject.updateIfNeeded()
        XCTAssertEqual(store.cloudWriteCount, 2)
        XCTAssertEqual(try cloudCopy().items.map(\.id), ["c3"])
    }

    /// A changed master password (new wrapped user key, same items) writes a new copy.
    func test_update_unlockDataChanged_writes() async throws {
        try await subject.setEnabled(true, userId: "1")

        stateService.activeAccount = .fixtureWithMasterPasswordUnlock(
            masterPasswordUnlock: .fixture(masterKeyEncryptedUserKey: "NEW_WRAPPED_KEY"),
        )
        await subject.updateIfNeeded()

        XCTAssertEqual(store.cloudWriteCount, 2)
        XCTAssertEqual(try cloudCopy().masterPasswordUnlock.masterKeyEncryptedUserKey, "NEW_WRAPPED_KEY")
    }

    /// Without iCloud the copy is kept locally and the status says so; once iCloud is back, it is written there.
    func test_update_iCloudSignedOut_keepsLocal_thenRetries() async throws {
        store.cloudAvailability = .signedOut
        try await subject.setEnabled(true, userId: "1")

        XCTAssertNotNil(store.local[fileName])
        XCTAssertNil(store.cloud[fileName])
        var status = await subject.status(userId: "1")
        XCTAssertEqual(status.lastFailure, .iCloudSignedOut)
        XCTAssertEqual(status.availability, .signedOut)

        store.cloudAvailability = .available
        await subject.updateIfNeeded()

        XCTAssertNotNil(store.cloud[fileName])
        status = await subject.status(userId: "1")
        XCTAssertNil(status.lastFailure)
        XCTAssertEqual(status.lastCloudWriteDate, now)
    }

    /// A failed write ends up in the status.
    func test_update_writeFails_recordsFailure() async throws {
        store.writeCloudError = NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "disk"])
        try await subject.setEnabled(true, userId: "1")

        let status = await subject.status(userId: "1")
        XCTAssertEqual(status.lastFailure, .writeFailed("disk"))
        XCTAssertNil(status.lastCloudWriteDate)
    }

    /// No synced vault data (no crypto state yet): the status shows the build failure.
    func test_update_buildFails_recordsFailure() async throws {
        stateService.accountCryptographicStates = [:]
        try await subject.setEnabled(true, userId: "1")

        XCTAssertTrue(store.cloud.isEmpty)
        let status = await subject.status(userId: "1")
        XCTAssertEqual(status.lastFailure, .buildFailed)
    }

    /// Extensions never write.
    func test_update_extension_noWrite() async throws {
        appContextHelper.appContext = .appExtension
        try await subject.setEnabled(true, userId: "1")

        XCTAssertTrue(store.cloud.isEmpty)
        let copies = await subject.copies()
        XCTAssertEqual(copies, OfflineCopyList())
    }

    /// Nothing is written while the copy is off.
    func test_update_off_noWrite() async {
        await subject.updateIfNeeded()
        XCTAssertTrue(store.cloud.isEmpty)
        XCTAssertTrue(store.local.isEmpty)
    }

    // MARK: Tests: reading

    /// The copies are listed with their summary; a logout does not remove them.
    func test_copies_listsSummaries() async throws {
        try await subject.setEnabled(true, userId: "1")
        stateService.activeAccount = nil

        let list = await subject.copies()

        XCTAssertEqual(list.availability, .available)
        XCTAssertEqual(list.copies, [OfflineCopySummary(
            fileName: fileName,
            userId: "1",
            email: "user@bitwarden.com",
            serverURL: list.copies.first?.serverURL,
            environmentURLs: list.copies.first?.environmentURLs,
            createdDate: now,
            itemCount: 2,
        )])
    }

    /// A newer iCloud copy (written by another device) wins and refreshes the local cache.
    func test_copies_newerCloudCopy_refreshesLocal() async throws {
        try await subject.setEnabled(true, userId: "1")
        var newer = try cloudCopy()
        newer.createdDate = now.addingTimeInterval(3600)
        newer.items = []
        store.cloud[fileName] = try DefaultOfflineCopyService.encode(newer).data

        let list = await subject.copies()

        XCTAssertEqual(list.copies.first?.itemCount, 0)
        XCTAssertEqual(store.local[fileName], store.cloud[fileName])
    }

    /// An iCloud copy that is not downloaded yet is counted as pending; the local cache still opens.
    func test_copies_pendingDownload() async throws {
        store.cloud["vault-other.passycopy"] = Data()
        store.pendingCloud = ["vault-other.passycopy"]

        let list = await subject.copies()

        XCTAssertTrue(list.copies.isEmpty)
        XCTAssertEqual(list.pendingDownloads, 1)
    }

    /// A copy of a newer format is not opened.
    func test_restoreAccount_newerFormat_throws() async throws {
        try await subject.setEnabled(true, userId: "1")
        var future = try cloudCopy()
        future.formatVersion = 99
        let data = try DefaultOfflineCopyService.encode(future).data
        store.cloud[fileName] = data
        store.local[fileName] = data

        let restored = try? await subject.restoreAccount(email: "user@bitwarden.com", password: "pw")

        XCTAssertNil(restored)
        XCTAssertTrue(stateService.accountsAdded.isEmpty)
    }

    // MARK: Tests: restoring

    /// After a logout the account, its cryptographic state, items and folders are written, without a session.
    func test_restoreAccount_writesAccount() async throws {
        try await subject.setEnabled(true, userId: "1")
        stateService.activeAccount = nil
        stateService.accountCryptographicStates = [:]
        appSettingsStore.offlineCopySettingsByUserId = [:]

        let restored = try await subject.restoreAccount(email: " User@Bitwarden.com ", password: "pw")

        XCTAssertEqual(restored?.userId, "1")
        XCTAssertEqual(verifier.passwords, ["pw"])
        XCTAssertEqual(stateService.accountsAdded.map(\.profile.userId), ["1"])
        XCTAssertEqual(
            stateService.accountsAdded.first?.profile.userDecryptionOptions?.masterPasswordUnlock,
            .fixture(),
        )
        XCTAssertEqual(stateService.accountCryptographicStates["1"], .fixtureV2())
        XCTAssertEqual(cipherService.replaceCiphersCiphers?.map(\.id), ["c1", "c2"])
        XCTAssertEqual(folderService.replaceFoldersFolders?.map(\.id), ["f1"])
        XCTAssertNotNil(appSettingsStore.offlineCopySettingsByUserId["1"], "the switch stays on")
    }

    /// A wrong master password writes nothing.
    func test_restoreAccount_wrongPassword_writesNothing() async throws {
        try await subject.setEnabled(true, userId: "1")
        stateService.activeAccount = nil
        verifier.error = OfflineCopyError.wrongPassword

        await assertAsyncThrows(error: OfflineCopyError.wrongPassword) {
            _ = try await subject.restoreAccount(email: "user@bitwarden.com", password: "no")
        }

        XCTAssertTrue(stateService.accountsAdded.isEmpty)
        XCTAssertNil(cipherService.replaceCiphersCiphers)
        XCTAssertNil(folderService.replaceFoldersFolders)
    }

    /// An account with a session keeps its data (the copy lacks organization items, attachments and Sends).
    func test_restoreAccount_signedIn_untouched() async throws {
        try await subject.setEnabled(true, userId: "1")
        stateService.isAuthenticated["1"] = true

        let restored = try await subject.restoreAccount(email: "user@bitwarden.com", password: "pw")

        XCTAssertNil(restored)
        XCTAssertTrue(stateService.accountsAdded.isEmpty)
        XCTAssertNil(cipherService.replaceCiphersCiphers)
    }

    /// An already restored account (with items) is not written again.
    func test_restoreAccount_alreadyRestored_notRewritten() async throws {
        try await subject.setEnabled(true, userId: "1")
        stateService.accounts = [stateService.activeAccount!]
        cipherService.cipherCountResult = .success(2)

        let restored = try await subject.restoreAccount(email: "user@bitwarden.com", password: "pw")

        XCTAssertEqual(restored?.userId, "1")
        XCTAssertTrue(stateService.accountsAdded.isEmpty)
        XCTAssertNil(cipherService.replaceCiphersCiphers)
    }

    /// No copy for the e-mail address: nothing happens; a copy still downloading says so.
    func test_restoreAccount_noCopy() async throws {
        let none = try await subject.restoreAccount(email: "other@example.com", password: "pw")
        XCTAssertNil(none)

        store.cloud["vault-other.passycopy"] = Data()
        store.pendingCloud = ["vault-other.passycopy"]
        await assertAsyncThrows(error: OfflineCopyError.stillDownloading) {
            _ = try await subject.restoreAccount(email: "other@example.com", password: "pw")
        }
    }

    /// Copies are matched to the server chosen at the login.
    func test_isSameServer() {
        let urls = EnvironmentURLData(base: URL(string: "https://vault.example.com")!)
        XCTAssertTrue(DefaultOfflineCopyService.isSameServer(urls, nil, urls))
        XCTAssertTrue(DefaultOfflineCopyService.isSameServer(nil, "https://vault.example.com/", urls))
        XCTAssertFalse(DefaultOfflineCopyService.isSameServer(nil, "https://other.example.com", urls))
        XCTAssertFalse(DefaultOfflineCopyService.isSameServer(.defaultEU, nil, .defaultUS))
    }

    /// Items not sent to the server yet are not in the copy.
    func test_setEnabled_unsentItemLeftOut() async throws {
        appSettingsStore.pendingCipherChangesByUserId["1"] = [try PendingCipherChange(
            kind: .add,
            item: CipherDetailsResponseModel(cipher: .fixture(id: "c2")),
            encryptedFor: "1",
        )]

        try await subject.setEnabled(true, userId: "1")

        XCTAssertEqual(try cloudCopy().items.map(\.id), ["c1"])
    }

    /// Deleting a copy (viewer, account deletion) removes both files and the configuration.
    func test_deleteCopy() async throws {
        try await subject.setEnabled(true, userId: "1")

        try await subject.deleteCopy(userId: "1")

        XCTAssertTrue(store.cloud.isEmpty)
        XCTAssertTrue(store.local.isEmpty)
        XCTAssertNil(appSettingsStore.offlineCopySettingsByUserId["1"])
    }

    /// Without iCloud, deleting removes the local copy and the configuration but says that the iCloud copy may remain.
    func test_deleteCopy_iCloudUnavailable_throws() async throws {
        try await subject.setEnabled(true, userId: "1")
        store.cloudAvailability = .signedOut

        await assertAsyncThrows(error: OfflineCopyError.iCloudCopyNotDeleted) {
            try await subject.setEnabled(false, userId: "1")
        }
        XCTAssertTrue(store.local.isEmpty)
        XCTAssertNotNil(store.cloud[fileName], "still in iCloud")
        XCTAssertNil(appSettingsStore.offlineCopySettingsByUserId["1"])
    }

    /// The file name is per account and does not contain the e-mail address.
    func test_fileName() {
        XCTAssertEqual(DefaultOfflineCopyService.fileName(userId: "1"), "vault-6b86b273ff34fce1.passycopy")
        XCTAssertNotEqual(DefaultOfflineCopyService.fileName(userId: "2"), DefaultOfflineCopyService.fileName(userId: "1"))
    }

    /// The scheduled update runs after the delay in the main app.
    func test_scheduleUpdate() async throws {
        appSettingsStore.offlineCopySettingsByUserId["1"] = OfflineCopySettings()

        subject.scheduleUpdate()

        try await waitForAsync { self.store.cloud[self.fileName] != nil }
    }
}
