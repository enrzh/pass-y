import BitwardenKit
import BitwardenKitMocks
import BitwardenResources
import BitwardenSdk
import TestHelpers
import XCTest

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - MockOfflineCopyVaultOpener

/// A mock `OfflineCopyVaultOpener`.
///
final class MockOfflineCopyVaultOpener: OfflineCopyVaultOpener {
    var openPasswords = [String]()
    var openResult: Result<OfflineCopyVault, Error> = .failure(OfflineCopyError.wrongPassword)

    func open(_ copy: OfflineVaultCopy, password: String) async throws -> OfflineCopyVault {
        openPasswords.append(password)
        return try openResult.get()
    }
}

// MARK: - MockOfflineCopyVault

/// A mock `OfflineCopyVault`.
///
final class MockOfflineCopyVault: OfflineCopyVault {
    var items = [CipherView]()
    var folders = [FolderView]()
    var undecryptableItemCount = 0

    func totpCode(for key: String, date: Date) throws -> TOTPCodeModel {
        TOTPCodeModel(code: "123456", codeGenerationDate: date, period: 30)
    }
}

// MARK: - OfflineCopyProcessorTests

class OfflineCopyProcessorTests: BitwardenTestCase {
    // MARK: Properties

    var coordinator: MockCoordinator<AuthRoute, AuthEvent>!
    var errorReporter: MockErrorReporter!
    var notificationCenterService: MockNotificationCenterService!
    var offlineCopyService: MockOfflineCopyService!
    var opener: MockOfflineCopyVaultOpener!
    var pasteboardService: MockPasteboardService!
    var subject: OfflineCopyProcessor!
    var timeProvider: MockTimeProvider!
    var userSessionStateService: MockUserSessionStateService!

    /// A copy.
    let summary = OfflineCopySummary(
        fileName: "vault-1.passycopy",
        userId: "1",
        email: "user@example.com",
        serverURL: "https://vault.example.com",
        createdDate: Date(timeIntervalSince1970: 1_795_780_800),
        itemCount: 1,
    )

    /// The current time of the tests.
    let now = Date(timeIntervalSince1970: 1_795_780_800)

    // MARK: Setup & Teardown

    override func setUp() {
        super.setUp()

        coordinator = MockCoordinator()
        errorReporter = MockErrorReporter()
        notificationCenterService = MockNotificationCenterService()
        offlineCopyService = MockOfflineCopyService()
        opener = MockOfflineCopyVaultOpener()
        pasteboardService = MockPasteboardService()
        timeProvider = MockTimeProvider(.mockTime(now))
        userSessionStateService = MockUserSessionStateService()

        offlineCopyService.copiesResult = OfflineCopyList(copies: [summary], availability: .available)
        offlineCopyService.loadCopyResult = .success(OfflineVaultCopy(
            createdDate: now,
            userId: "1",
            email: "user@example.com",
            masterPasswordUnlock: .fixture(),
            accountCryptographicState: .fixtureV2(),
            items: [],
            folders: [],
        ))

        subject = OfflineCopyProcessor(
            coordinator: coordinator.asAnyCoordinator(),
            opener: opener,
            services: ServiceContainer.withMocks(
                errorReporter: errorReporter,
                offlineCopyService: offlineCopyService,
                pasteboardService: pasteboardService,
                notificationCenterService: notificationCenterService,
                timeProvider: timeProvider,
                userSessionStateService: userSessionStateService,
            ),
        )
    }

    override func tearDown() {
        super.tearDown()

        coordinator = nil
        errorReporter = nil
        notificationCenterService = nil
        offlineCopyService = nil
        opener = nil
        pasteboardService = nil
        subject = nil
        timeProvider = nil
        userSessionStateService = nil
    }

    // MARK: Helpers

    /// An open vault with one login.
    func openVault() -> MockOfflineCopyVault {
        let vault = MockOfflineCopyVault()
        vault.items = [.fixture(
            folderId: "f1",
            id: "c1",
            login: .fixture(
                password: "secret-pw",
                uris: [.fixture(uri: "https://example.com")],
                username: "jane",
                totp: "JBSWY3DPEHPK3PXP",
            ),
            name: "Example",
        )]
        vault.folders = [.fixture(id: "f1", name: "Work")]
        return vault
    }

    /// Loads the single copy and opens it with a password.
    @MainActor
    func openCopy() async {
        opener.openResult = .success(openVault())
        await subject.perform(.refresh)
        subject.receive(.masterPasswordChanged("master"))
        await subject.perform(.open)
    }

    // MARK: Tests

    /// One copy: the password page of that copy.
    @MainActor
    func test_refresh_oneCopy_locked() async {
        await subject.perform(.refresh)

        XCTAssertEqual(subject.state.phase, .locked)
        XCTAssertEqual(subject.state.selectedCopy, summary)
    }

    /// Several copies: pick one first.
    @MainActor
    func test_refresh_severalCopies_choose() async {
        let other = OfflineCopySummary(
            fileName: "vault-2.passycopy", userId: "2", email: "b@example.com", serverURL: nil,
            createdDate: now, itemCount: 0,
        )
        offlineCopyService.copiesResult.copies = [summary, other]

        await subject.perform(.refresh)
        XCTAssertEqual(subject.state.phase, .choose)

        subject.receive(.selectCopy(other))
        XCTAssertEqual(subject.state.phase, .locked)
        XCTAssertEqual(subject.state.selectedCopy, other)
    }

    /// No copy: the empty page.
    @MainActor
    func test_refresh_noCopy_empty() async {
        offlineCopyService.copiesResult = OfflineCopyList(pendingDownloads: 1)

        await subject.perform(.refresh)

        XCTAssertEqual(subject.state.phase, .empty)
        XCTAssertEqual(subject.state.list.pendingDownloads, 1)
    }

    /// The right password opens the copy: items with fields, folder names, codes; the password is cleared.
    @MainActor
    func test_open_success() async throws {
        await openCopy()

        XCTAssertEqual(opener.openPasswords, ["master"])
        XCTAssertEqual(subject.state.phase, .open)
        XCTAssertEqual(subject.state.masterPassword, "")
        let item = try XCTUnwrap(subject.state.items.first)
        XCTAssertEqual(item.name, "Example")
        XCTAssertEqual(item.subtitle, "jane")
        XCTAssertEqual(item.folderName, "Work")
        XCTAssertEqual(item.fields.map(\.kind), [.text, .secret, .totp, .website])
        XCTAssertEqual(subject.state.totpCodes["JBSWY3DPEHPK3PXP"]?.code, "123456")
    }

    /// A wrong password shows the message and keeps the page.
    @MainActor
    func test_open_wrongPassword() async {
        await subject.perform(.refresh)
        subject.receive(.masterPasswordChanged("wrong"))

        await subject.perform(.open)

        XCTAssertEqual(subject.state.phase, .locked)
        XCTAssertEqual(subject.state.errorMessage, Localizations.offlineCopyWrongPassword)
        XCTAssertTrue(subject.state.items.isEmpty)

        subject.receive(.masterPasswordChanged("wrong2"))
        XCTAssertNil(subject.state.errorMessage)
    }

    /// Lock drops everything decrypted and returns to the password page.
    @MainActor
    func test_lock_clears() async {
        await openCopy()
        subject.receive(.navigationPathChanged(["c1"]))

        subject.receive(.lock)

        XCTAssertEqual(subject.state.phase, .locked)
        XCTAssertTrue(subject.state.items.isEmpty)
        XCTAssertTrue(subject.state.totpCodes.isEmpty)
        XCTAssertTrue(subject.state.navigationPath.isEmpty)
    }

    /// Close drops everything and dismisses the viewer.
    @MainActor
    func test_close() async {
        await openCopy()

        subject.receive(.close)

        XCTAssertTrue(subject.state.items.isEmpty)
        XCTAssertEqual(coordinator.routes.last, .dismissPresented)
    }

    /// Copying a field uses the pasteboard service (its clipboard settings) and shows a toast; a TOTP field copies the
    /// current code, not the key.
    @MainActor
    func test_copyField() async throws {
        await openCopy()
        let fields = try XCTUnwrap(subject.state.items.first?.fields)

        subject.receive(.copyField(fields[1]))
        XCTAssertEqual(pasteboardService.copyReceivedString, "secret-pw")
        XCTAssertEqual(subject.state.toast, Toast(title: Localizations.valueHasBeenCopied(Localizations.password)))

        subject.receive(.copyField(fields[2]))
        XCTAssertEqual(pasteboardService.copyReceivedString, "123456")
    }

    /// Search filters by name, subtitle and folder.
    @MainActor
    func test_search() async {
        await openCopy()

        subject.receive(.searchTextChanged("work"))
        XCTAssertEqual(subject.state.filteredItems.count, 1)
        subject.receive(.searchTextChanged("nothing"))
        XCTAssertTrue(subject.state.filteredItems.isEmpty)
    }

    /// After the account's timeout in the background the copy closes; a short absence keeps it open.
    @MainActor
    func test_background_timeout_locks() async throws {
        userSessionStateService.getVaultTimeoutReturnValue = .oneMinute
        await openCopy()
        let task = Task { await subject.perform(.appeared) }
        defer { task.cancel() }
        try await waitForAsync { self.subject.state.phase == .open }

        notificationCenterService.didEnterBackgroundSubject.send(())
        try await Task.sleep(nanoseconds: 100_000_000)
        timeProvider.timeConfig = .mockTime(now.addingTimeInterval(30))
        notificationCenterService.willEnterForegroundSubject.send(())
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(subject.state.phase, .open, "30 s < 1 min")

        notificationCenterService.didEnterBackgroundSubject.send(())
        try await Task.sleep(nanoseconds: 100_000_000)
        timeProvider.timeConfig = .mockTime(now.addingTimeInterval(120))
        notificationCenterService.willEnterForegroundSubject.send(())
        try await waitForAsync { self.subject.state.phase == .locked }
        XCTAssertTrue(subject.state.items.isEmpty)
    }

    /// "Delete copy" asks first, then deletes the copy of that account and looks again.
    @MainActor
    func test_deleteCopy() async throws {
        await subject.perform(.refresh)

        await subject.perform(.deleteCopyTapped)
        let alert = try XCTUnwrap(coordinator.alertShown.last)
        offlineCopyService.copiesResult = OfflineCopyList()
        try await alert.tapAction(title: Localizations.deleteCopy)

        XCTAssertEqual(offlineCopyService.deleteCopyUserIds, ["1"])
        XCTAssertEqual(subject.state.phase, .empty)
        XCTAssertEqual(subject.state.toast, Toast(title: Localizations.offlineCopyDeleted))
    }
}
