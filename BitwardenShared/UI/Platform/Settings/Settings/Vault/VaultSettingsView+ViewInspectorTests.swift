// swiftlint:disable:this file_name
import BitwardenKit
import BitwardenKitMocks
import BitwardenResources
import XCTest

@testable import BitwardenShared

class VaultSettingsViewTests: BitwardenTestCase {
    // MARK: Properties

    var processor: MockProcessor<VaultSettingsState, VaultSettingsAction, VaultSettingsEffect>!
    var subject: VaultSettingsView!

    // MARK: Setup & Teardown

    override func setUp() {
        super.setUp()

        processor = MockProcessor(state: VaultSettingsState())
        let store = Store(processor: processor)

        subject = VaultSettingsView(store: store)
    }

    override func tearDown() {
        super.tearDown()

        processor = nil
        subject = nil
    }

    // MARK: Tests

    /// Tapping the export vault button dispatches the `.exportVaultTapped` action.
    @MainActor
    func test_exportVaultButton_tap() throws {
        let button = try subject.inspect().find(button: Localizations.exportVault)
        try button.tap()
        XCTAssertEqual(processor.dispatchedActions.last, .exportVaultTapped)
    }

    /// The encrypted backup row shows "Off" and dispatches `.encryptedBackupTapped`.
    @MainActor
    func test_encryptedBackupButton_tap() throws {
        XCTAssertNoThrow(try subject.inspect().find(text: Localizations.off))
        try subject.inspect().find(button: Localizations.encryptedBackup).tap()
        XCTAssertEqual(processor.dispatchedActions.last, .encryptedBackupTapped)
    }

    /// Tapping the folders button dispatches the `.foldersTapped` action.
    @MainActor
    func test_foldersButton_tap() throws {
        let button = try subject.inspect().find(button: Localizations.myFolders)
        try button.tap()
        XCTAssertEqual(processor.dispatchedActions.last, .foldersTapped)
    }

    /// The action card is hidden if the import logins setup progress is incomplete or complete.
    @MainActor
    func test_importLoginsActionCard_hidden() {
        processor.state.badgeState = .fixture(importLoginsSetupProgress: .incomplete)
        XCTAssertThrowsError(try subject.inspect().find(setupSection: Localizations.importSavedLogins))

        processor.state.badgeState = .fixture(importLoginsSetupProgress: .complete)
        XCTAssertThrowsError(try subject.inspect().find(setupSection: Localizations.importSavedLogins))
    }

    /// The action card is visible if the import logins setup progress is set up later.
    @MainActor
    func test_importLoginsActionCard_visible() async throws {
        processor.state.badgeState = .fixture(importLoginsSetupProgress: .setUpLater)
        let section = try subject.inspect().find(setupSection: Localizations.importSavedLogins)
        _ = try section.find(text: Localizations.importSavedLoginsDescriptionLong)
        _ = try section.find(button: Localizations.getStarted)
        _ = try section.find(button: Localizations.dismiss)
    }

    /// Tapping the dismiss button in the import logins action card sends the
    /// `.dismissImportLoginsActionCard` effect.
    @MainActor
    func test_importLoginsActionCard_visible_tapDismiss() async throws {
        processor.state.badgeState = .fixture(importLoginsSetupProgress: .setUpLater)
        let actionCard = try subject.inspect().find(setupSection: Localizations.importSavedLogins)

        let button = try actionCard.find(button: Localizations.dismiss)
        try button.tap()
        try await waitForAsync { !self.processor.effects.isEmpty }
        XCTAssertEqual(processor.effects, [.dismissImportLoginsActionCard])
    }

    /// Tapping the get started button in the import logins action card sends the
    /// `.showImportLogins` action.
    @MainActor
    func test_importLoginsActionCard_visible_tapGetStarted() async throws {
        processor.state.badgeState = .fixture(importLoginsSetupProgress: .setUpLater)
        let actionCard = try subject.inspect().find(setupSection: Localizations.importSavedLogins)

        let button = try actionCard.find(button: Localizations.getStarted)
        try button.tap()
        try await waitForAsync { !self.processor.dispatchedActions.isEmpty }
        XCTAssertEqual(processor.dispatchedActions, [.showImportLogins])
    }

    // MARK: iCloud offline copy

    /// Off: the switch with its description and the footer (what it does, logout keeps the copy).
    @MainActor
    func test_offlineCopy_off() throws {
        XCTAssertNoThrow(try subject.inspect().find(text: Localizations.iCloudOfflineCopy))
        XCTAssertNoThrow(try subject.inspect().find(text: Localizations.iCloudOfflineCopyDescription))
        XCTAssertNoThrow(try subject.inspect().find(text: Localizations.iCloudOfflineCopyFooter))
        let toggle = try subject.inspect().find(viewWithAccessibilityIdentifier: "ICloudOfflineCopyToggle").toggle()
        XCTAssertFalse(try toggle.isOn())
        XCTAssertFalse(toggle.isDisabled())
    }

    /// Turning the switch on performs `.offlineCopyToggled(true)`.
    @MainActor
    func test_offlineCopy_toggle_tap() async throws {
        try subject.inspect().find(viewWithAccessibilityIdentifier: "ICloudOfflineCopyToggle").toggle().tap()
        try await waitForAsync { !self.processor.effects.isEmpty }
        XCTAssertEqual(processor.effects.last, .offlineCopyToggled(true))
    }

    /// On: the last iCloud write in the footer.
    @MainActor
    func test_offlineCopy_on_lastSaved() throws {
        let date = Date(timeIntervalSince1970: 1_795_780_800)
        processor.state.offlineCopyStatus = OfflineCopyStatus(isEnabled: true, lastCloudWriteDate: date)

        XCTAssertTrue(try subject.inspect().find(viewWithAccessibilityIdentifier: "ICloudOfflineCopyToggle").toggle().isOn())
        XCTAssertTrue(processor.state.offlineCopyFooter.contains(
            Localizations.iCloudOfflineCopyLastSavedX(date.formatted(date: .abbreviated, time: .shortened)),
        ))
        XCTAssertNoThrow(try subject.inspect().find(text: processor.state.offlineCopyFooter))
    }

    /// Unchanged vault: the footer also says when the copy was last compared (nothing written since).
    @MainActor
    func test_offlineCopy_on_lastSaved_checkedLater() throws {
        let date = Date(timeIntervalSince1970: 1_795_780_800)
        let checked = date.addingTimeInterval(86400)
        processor.state.offlineCopyStatus = OfflineCopyStatus(
            isEnabled: true,
            lastCloudWriteDate: date,
            lastCheckDate: checked,
        )
        XCTAssertTrue(processor.state.offlineCopyFooter.contains(
            Localizations.iCloudOfflineCopyCheckedX(checked.formatted(date: .abbreviated, time: .shortened)),
        ))
        processor.state.offlineCopyStatus.lastCheckDate = date
        XCTAssertFalse(processor.state.offlineCopyFooter.contains(
            Localizations.iCloudOfflineCopyCheckedX(date.formatted(date: .abbreviated, time: .shortened)),
        ), "checked with the write: no second date")
    }

    /// iCloud signed out: the footer says the copy is on this device only.
    @MainActor
    func test_offlineCopy_signedOut() {
        processor.state.offlineCopyStatus = OfflineCopyStatus(isEnabled: true, lastFailure: .iCloudSignedOut)
        XCTAssertTrue(processor.state.offlineCopyFooter.contains(Localizations.iCloudOfflineCopySignedOut))
    }

    /// No master password: the switch is disabled with the reason.
    @MainActor
    func test_offlineCopy_noMasterPassword_disabled() throws {
        processor.state.offlineCopyStatus = OfflineCopyStatus(ineligibility: .noMasterPassword)

        XCTAssertTrue(try subject.inspect().find(viewWithAccessibilityIdentifier: "ICloudOfflineCopyToggle").isDisabled())
        XCTAssertTrue(processor.state.offlineCopyFooter.contains(Localizations.iCloudOfflineCopyNoMasterPassword))
    }
}
