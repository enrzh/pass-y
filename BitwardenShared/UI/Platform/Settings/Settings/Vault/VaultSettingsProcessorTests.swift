import BitwardenKitMocks
import BitwardenResources
import XCTest

@testable import BitwardenShared
@testable import BitwardenSharedMocks

class VaultSettingsProcessorTests: BitwardenTestCase {
    // MARK: Properties

    var coordinator: MockCoordinator<SettingsRoute, SettingsEvent>!
    var encryptedBackupService: MockEncryptedBackupService!
    var environmentService: MockEnvironmentService!
    var errorReporter: MockErrorReporter!
    var offlineCopyService: MockOfflineCopyService!
    var stateService: MockStateService!
    var subject: VaultSettingsProcessor!

    // MARK: Setup and Teardown

    override func setUp() {
        super.setUp()

        coordinator = MockCoordinator<SettingsRoute, SettingsEvent>()
        encryptedBackupService = MockEncryptedBackupService()
        environmentService = MockEnvironmentService()
        errorReporter = MockErrorReporter()
        offlineCopyService = MockOfflineCopyService()
        stateService = MockStateService()

        subject = VaultSettingsProcessor(
            coordinator: coordinator.asAnyCoordinator(),
            services: ServiceContainer.withMocks(
                encryptedBackupService: encryptedBackupService,
                environmentService: environmentService,
                errorReporter: errorReporter,
                offlineCopyService: offlineCopyService,
                stateService: stateService,
            ),
            state: VaultSettingsState(),
        )
    }

    override func tearDown() {
        super.tearDown()

        coordinator = nil
        encryptedBackupService = nil
        environmentService = nil
        errorReporter = nil
        stateService = nil
        subject = nil
    }

    // MARK: Tests

    /// `perform(_:)` with `.loadEncryptedBackupStatus` loads the status of the active account (row value and badge).
    @MainActor
    func test_perform_loadEncryptedBackupStatus() async {
        stateService.activeAccount = .fixture()
        encryptedBackupService.statusByUserId["1"] = EncryptedBackupStatus(
            isEnabled: true,
            folderName: "Backups",
            lastFailure: .noSpace,
        )

        await subject.perform(.loadEncryptedBackupStatus)

        XCTAssertEqual(subject.state.encryptedBackupValue, Localizations.on)
        XCTAssertEqual(subject.state.encryptedBackupBadge, "!")

        encryptedBackupService.statusByUserId["1"]?.lastFailure = nil
        await subject.perform(.loadEncryptedBackupStatus)
        XCTAssertNil(subject.state.encryptedBackupBadge)
    }

    /// `receive(_:)` with `.encryptedBackupTapped` opens the encrypted backup page.
    @MainActor
    func test_receive_encryptedBackupTapped() {
        subject.receive(.encryptedBackupTapped)

        XCTAssertEqual(coordinator.routes.last, .encryptedBackup)
    }

    /// `perform(_:)` with `.dismissImportLoginsActionCard` sets the user's import logins setup
    /// progress to complete.
    @MainActor
    func test_perform_dismissImportLoginsActionCard() async {
        stateService.activeAccount = .fixture()
        stateService.accountSetupImportLogins["1"] = .setUpLater

        await subject.perform(.dismissImportLoginsActionCard)

        XCTAssertEqual(stateService.accountSetupImportLogins["1"], .complete)
    }

    /// `perform(_:)` with `.dismissImportLoginsActionCard` logs an error and shows an alert if an
    /// error occurs.
    @MainActor
    func test_perform_dismissImportLoginsActionCard_error() async {
        await subject.perform(.dismissImportLoginsActionCard)

        XCTAssertEqual(coordinator.alertShown, [.defaultAlert(error: StateServiceError.noActiveAccount)])
        XCTAssertEqual(errorReporter.errors as? [StateServiceError], [.noActiveAccount])
    }

    /// `perform(_:)` with `.streamSettingsBadge` updates the state's badge state whenever it changes.
    @MainActor
    func test_perform_streamSettingsBadge() {
        stateService.activeAccount = .fixture()

        let task = Task {
            await subject.perform(.streamSettingsBadge)
        }
        defer { task.cancel() }

        let badgeState = SettingsBadgeState.fixture(importLoginsSetupProgress: .setUpLater)
        stateService.settingsBadgeSubject.send(badgeState)
        waitFor { subject.state.badgeState == badgeState }

        XCTAssertEqual(subject.state.badgeState, badgeState)
    }

    /// `perform(_:)` with `.streamSettingsBadge` logs an error if streaming the settings badge state fails.
    @MainActor
    func test_perform_streamSettingsBadge_error() async {
        await subject.perform(.streamSettingsBadge)

        XCTAssertEqual(errorReporter.errors as? [StateServiceError], [.noActiveAccount])
    }

    /// `receive(_:)` with `.clearUrl` clears the URL in the state.
    @MainActor
    func test_receive_clearImportItemsUrl() {
        subject.state.url = .example
        subject.receive(.clearUrl)

        XCTAssertNil(subject.state.url)
    }

    /// Receiving `.exportVaultTapped` navigates to the export vault screen.
    @MainActor
    func test_receive_exportVaultTapped() {
        subject.receive(.exportVaultTapped)

        XCTAssertEqual(coordinator.routes.last, .exportVault)
    }

    /// `receive(_:)` with  `.foldersTapped` navigates to the folders screen.
    @MainActor
    func test_receive_foldersTapped() {
        subject.receive(.foldersTapped)

        XCTAssertEqual(coordinator.routes.last, .folders)
    }

    /// `receive(_:)` with  `.showImportLogins` navigates to the import logins screen.
    @MainActor
    func test_receive_showImportLogins() {
        subject.receive(.showImportLogins)

        XCTAssertEqual(coordinator.routes.last, .importLogins)
    }

    // MARK: iCloud offline copy

    /// Sets the active account of the offline copy tests.
    func setActiveAccount() {
        stateService.activeAccount = .fixture(profile: .fixture(userId: "1"))
    }

    /// Switching on enables the copy right away (no extra password) and loads the status.
    @MainActor
    func test_perform_offlineCopyToggled_on() async {
        setActiveAccount()
        offlineCopyService.statusByUserId["1"] = OfflineCopyStatus(isEnabled: true)

        await subject.perform(.offlineCopyToggled(true))

        XCTAssertEqual(offlineCopyService.setEnabledCalls.map(\.isEnabled), [true])
        XCTAssertEqual(offlineCopyService.setEnabledCalls.map(\.userId), ["1"])
        XCTAssertTrue(subject.state.offlineCopyStatus.isEnabled)
        XCTAssertTrue(coordinator.alertShown.isEmpty)
    }

    /// Switching off asks first (the copy is deleted), then switches off.
    @MainActor
    func test_perform_offlineCopyToggled_off_confirms() async throws {
        setActiveAccount()
        subject.state.offlineCopyStatus = OfflineCopyStatus(isEnabled: true)

        await subject.perform(.offlineCopyToggled(false))
        XCTAssertTrue(offlineCopyService.setEnabledCalls.isEmpty)
        let alert = try XCTUnwrap(coordinator.alertShown.last)
        XCTAssertEqual(alert.title, Localizations.turnOffICloudOfflineCopyQuestion)

        try await alert.tapAction(title: Localizations.turnOff)
        XCTAssertEqual(offlineCopyService.setEnabledCalls.map(\.isEnabled), [false])
        XCTAssertFalse(subject.state.offlineCopyStatus.isEnabled)
    }

    /// An ineligible account gets the error and the switch stays off.
    @MainActor
    func test_perform_offlineCopyToggled_error() async {
        setActiveAccount()
        offlineCopyService.setEnabledError = OfflineCopyError.ineligible(.noMasterPassword)

        await subject.perform(.offlineCopyToggled(true))

        XCTAssertFalse(subject.state.offlineCopyStatus.isEnabled)
        XCTAssertEqual(errorReporter.errors.count, 1)
    }

    /// Switching off without iCloud shows that the iCloud copy may remain.
    @MainActor
    func test_perform_offlineCopyToggled_off_iCloudNotDeleted() async throws {
        setActiveAccount()
        offlineCopyService.setEnabledError = OfflineCopyError.iCloudCopyNotDeleted
        await subject.perform(.offlineCopyToggled(false))
        try await XCTUnwrap(coordinator.alertShown.last).tapAction(title: Localizations.turnOff)

        XCTAssertEqual(coordinator.alertShown.last?.message, Localizations.offlineCopyICloudNotDeleted)
        XCTAssertTrue(errorReporter.errors.isEmpty)
    }

    /// The status follows the service's changes.
    @MainActor
    func test_perform_streamOfflineCopyStatus() async throws {
        setActiveAccount()
        let task = Task { await subject.perform(.streamOfflineCopyStatus) }
        defer { task.cancel() }
        offlineCopyService.statusByUserId["1"] = OfflineCopyStatus(isEnabled: true, lastFailure: .iCloudSignedOut)
        try await waitForAsync {
            self.offlineCopyService.statusSubject.send("1")
            return self.subject.state.offlineCopyStatus.lastFailure == .iCloudSignedOut
        }
    }
}
