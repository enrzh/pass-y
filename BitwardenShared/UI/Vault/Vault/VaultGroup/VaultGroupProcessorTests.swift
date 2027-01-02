import BitwardenKit
import BitwardenKitMocks
import BitwardenResources
import BitwardenSdk
import Combine
import InlineSnapshotTesting
import TestHelpers
import XCTest

// swiftlint:disable file_length

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - VaultGroupProcessorTests

class VaultGroupProcessorTests: BitwardenTestCase { // swiftlint:disable:this type_body_length
    // MARK: Properties

    var authRepository: MockAuthRepository!
    var coordinator: MockCoordinator<VaultRoute, AuthAction>!
    var errorReporter: MockErrorReporter!
    let fixedDate = Date(year: 2023, month: 12, day: 31, minute: 0, second: 31)
    var masterPasswordRepromptHelper: MockMasterPasswordRepromptHelper!
    var pasteboardService: MockPasteboardService!
    var policyService: MockPolicyService!
    var searchProcessorMediator: MockSearchProcessorMediator!
    var searchProcessorMediatorFactory: MockSearchProcessorMediatorFactory!
    var stateService: MockStateService!
    var subject: VaultGroupProcessor!
    var syncService: MockSyncService!
    var timeProvider: MockTimeProvider!
    var vaultItemMoreOptionsHelper: MockVaultItemMoreOptionsHelper!
    var vaultRepository: MockVaultRepository!

    // MARK: Setup & Teardown

    override func setUp() {
        super.setUp()

        authRepository = MockAuthRepository()
        coordinator = MockCoordinator()
        errorReporter = MockErrorReporter()
        masterPasswordRepromptHelper = MockMasterPasswordRepromptHelper()
        pasteboardService = MockPasteboardService()
        policyService = MockPolicyService()

        searchProcessorMediator = MockSearchProcessorMediator()
        searchProcessorMediatorFactory = MockSearchProcessorMediatorFactory()
        searchProcessorMediatorFactory.makeReturnValue = searchProcessorMediator

        stateService = MockStateService()
        syncService = MockSyncService()
        timeProvider = MockTimeProvider(.mockTime(fixedDate))
        vaultItemMoreOptionsHelper = MockVaultItemMoreOptionsHelper()
        vaultRepository = MockVaultRepository()
        vaultRepository.timeProvider = timeProvider

        subject = VaultGroupProcessor(
            coordinator: coordinator.asAnyCoordinator(),
            masterPasswordRepromptHelper: masterPasswordRepromptHelper,
            services: ServiceContainer.withMocks(
                authRepository: authRepository,
                errorReporter: errorReporter,
                pasteboardService: pasteboardService,
                policyService: policyService,
                searchProcessorMediatorFactory: searchProcessorMediatorFactory,
                stateService: stateService,
                syncService: syncService,
                timeProvider: timeProvider,
                vaultRepository: vaultRepository,
            ),
            state: VaultGroupState(
                searchVaultFilterType: .allVaults,
                vaultFilterType: .allVaults,
            ),
            vaultItemMoreOptionsHelper: vaultItemMoreOptionsHelper,
        )
    }

    override func tearDown() {
        super.tearDown()

        authRepository = nil
        coordinator = nil
        errorReporter = nil
        masterPasswordRepromptHelper = nil
        pasteboardService = nil
        policyService = nil
        searchProcessorMediator = nil
        searchProcessorMediatorFactory = nil
        stateService = nil
        subject = nil
        syncService = nil
        timeProvider = nil
        vaultItemMoreOptionsHelper = nil
        vaultRepository = nil
    }

    // MARK: Tests

    /// `folderDeleted()` delegate method shows the expected toast.
    @MainActor
    func test_delegate_folderDeleted() {
        subject.folderDeleted()

        XCTAssertEqual(subject.state.toast, Toast(title: Localizations.folderDeleted))
    }

    /// `folderEdited()` delegate method shows the expected toast.
    @MainActor
    func test_delegate_folderEdited() {
        subject.folderEdited()

        XCTAssertEqual(subject.state.toast, Toast(title: Localizations.folderUpdated))
    }

    /// `receive(_:)` with `.editFolder` opens a folder the user created with the processor as the delegate.
    @MainActor
    func test_receive_editFolder_userFolder() {
        let item = VaultListItem(
            id: "folder-1",
            itemType: .group(.folder(id: "folder-1", name: "Test Folder"), 3),
        )

        subject.receive(.editFolder(item))

        XCTAssertEqual(coordinator.routes, [.editFolder(id: "folder-1")])
        XCTAssertIdentical(coordinator.contexts.last as? AddEditFolderDelegate, subject)
    }

    /// `receive(_:)` with `.editFolder` does nothing for the fixed "No folder" and type rows.
    @MainActor
    func test_receive_editFolder_fixedGroups() {
        for group in [VaultListGroup.noFolder, .login, .trash] {
            subject.receive(.editFolder(VaultListItem(id: "fixed", itemType: .group(group, 1))))
        }

        XCTAssertTrue(coordinator.routes.isEmpty)
    }

    /// `itemArchived()` delegate method shows the expected toast.
    @MainActor
    func test_delegate_itemArchived() {
        XCTAssertNil(subject.state.toast)

        subject.itemArchived()
        XCTAssertEqual(subject.state.toast, Toast(title: Localizations.itemMovedToArchive))
        waitFor(vaultRepository.fetchSyncCalled)
    }

    /// `itemDeleted()` delegate method shows the expected toast.
    @MainActor
    func test_delegate_itemDeleted() {
        XCTAssertNil(subject.state.toast)

        subject.itemDeleted()
        XCTAssertEqual(subject.state.toast, Toast(title: Localizations.itemDeleted))
        waitFor(vaultRepository.fetchSyncCalled)
    }

    /// `didFinishAddingItem(id:type:)` delegate method navigates to the added item's detail view
    /// with a confirmation toast, skipping the master password reprompt check since the user just
    /// created the item.
    @MainActor
    func test_delegate_didFinishAddingItem() {
        subject.didFinishAddingItem(id: "1", type: .driversLicense)

        XCTAssertEqual(
            coordinator.routes.last,
            .viewItem(
                id: "1",
                masterPasswordRepromptCheckCompleted: true,
                toastTitle: Localizations.licenseSaved,
            ),
        )
        XCTAssertTrue(coordinator.contexts.last is VaultGroupProcessor)
    }

    /// `itemUpdated(type:)` delegate method shows the toast for the updated item's type, which
    /// covers saving an edit started from the item's more options menu.
    @MainActor
    func test_delegate_itemUpdated() {
        XCTAssertNil(subject.state.toast)

        let shouldDismiss = subject.itemUpdated(type: .driversLicense)
        XCTAssertTrue(shouldDismiss)
        XCTAssertEqual(subject.state.toast, Toast(title: Localizations.licenseSaved))
        waitFor(vaultRepository.fetchSyncCalled)
    }

    /// `itemDismissed()` delegate method doesn't show a toast when the editor is dismissed
    /// without saving.
    @MainActor
    func test_delegate_itemDismissed() {
        let shouldDismiss = subject.itemDismissed()

        XCTAssertTrue(shouldDismiss)
        XCTAssertNil(subject.state.toast)
    }

    /// `itemSoftDeleted()` delegate method shows the expected toast.
    @MainActor
    func test_delegate_itemSoftDeleted() {
        XCTAssertNil(subject.state.toast)

        subject.itemSoftDeleted()
        XCTAssertEqual(subject.state.toast, Toast(title: Localizations.itemSoftDeleted))
        waitFor(vaultRepository.fetchSyncCalled)
    }

    /// `itemRestored()` delegate method shows the expected toast.
    @MainActor
    func test_delegate_itemRestored() {
        XCTAssertNil(subject.state.toast)

        subject.itemRestored()
        XCTAssertEqual(subject.state.toast, Toast(title: Localizations.itemRestored))
        waitFor(vaultRepository.fetchSyncCalled)
    }

    /// `itemUnarchived()` delegate method shows the expected toast.
    @MainActor
    func test_delegate_itemUnarchived() {
        XCTAssertNil(subject.state.toast)

        subject.itemUnarchived()
        XCTAssertEqual(subject.state.toast, Toast(title: Localizations.itemMovedToVault))
        waitFor(vaultRepository.fetchSyncCalled)
    }

    /// `init(coordinator:masterPasswordRepromptHelper:services:state:vaultItemMoreOptionsHelper:)` initializes
    /// the search process mediator.
    func test_init() {
        XCTAssertTrue(searchProcessorMediatorFactory.makeCalled)
    }

    /// `perform(_:)` with `.appeared` starts streaming vault items.
    @MainActor
    func test_perform_appeared() {
        let vaultListItem = VaultListItem.fixture()
        let vaultListSection = VaultListSection(id: "", items: [vaultListItem], name: "Items")
        vaultRepository.vaultListSubject.send(VaultListData(sections: [vaultListSection]))

        let task = Task {
            await subject.perform(.appeared)
        }

        waitFor(subject.state.loadingState != .loading(nil))
        task.cancel()

        XCTAssertEqual(subject.state.loadingState, .data([vaultListSection]))
        XCTAssertFalse(vaultRepository.fetchSyncCalled)
    }

    /// `perform(_:)` with `.appeared` hands every streamed list to `onSectionsLoaded` (the coordinator's cache for a
    /// repeat visit) and keeps a seeded, unchanged list as it is.
    @MainActor
    func test_perform_appeared_reportsSectionsAndKeepsSeededList() {
        let vaultListSection = VaultListSection(id: "", items: [VaultListItem.fixture()], name: "Items")
        var reported = [[VaultListSection]]()
        subject = VaultGroupProcessor(
            coordinator: coordinator.asAnyCoordinator(),
            masterPasswordRepromptHelper: masterPasswordRepromptHelper,
            services: ServiceContainer.withMocks(
                authRepository: authRepository,
                errorReporter: errorReporter,
                pasteboardService: pasteboardService,
                policyService: policyService,
                searchProcessorMediatorFactory: searchProcessorMediatorFactory,
                stateService: stateService,
                syncService: syncService,
                timeProvider: timeProvider,
                vaultRepository: vaultRepository,
            ),
            state: VaultGroupState(
                loadingState: .data([vaultListSection]),
                vaultFilterType: .allVaults,
            ),
            vaultItemMoreOptionsHelper: vaultItemMoreOptionsHelper,
            onSectionsLoaded: { reported.append($0) },
        )
        vaultRepository.vaultListSubject.send(VaultListData(sections: [vaultListSection]))

        let task = Task {
            await subject.perform(.appeared)
        }
        waitFor(!reported.isEmpty)
        task.cancel()

        XCTAssertEqual(reported, [[vaultListSection]])
        XCTAssertEqual(subject.state.loadingState, .data([vaultListSection]))
    }

    /// `perform(_:)` with `.appeared` records any errors.
    func test_perform_appeared_error_vaultListSubjectFail() {
        vaultRepository.vaultListSubject.send(completion: .failure(BitwardenTestError.example))

        let task = Task {
            await subject.perform(.appeared)
        }

        waitFor(!errorReporter.errors.isEmpty)
        task.cancel()

        XCTAssertEqual(errorReporter.errors.last as? BitwardenTestError, .example)
    }

    /// `perform(_:)` with `.appeared` updates the state depending on if the user has Premium account.
    @MainActor
    func test_perform_appeared_hasPremiumAccount() {
        stateService.doesActiveAccountHavePremiumResult = true

        let task = Task {
            await subject.perform(.appeared)
        }
        defer { task.cancel() }

        waitFor(subject.state.hasPremium)
    }

    /// `perform(_:)` with `.appeared` updates the state depending on if the
    /// personal ownership policy is enabled.
    @MainActor
    func test_perform_appeared_personalOwnershipPolicy() {
        policyService.policyAppliesToUserResult[.personalOwnership] = true

        let task = Task {
            await subject.perform(.appeared)
        }
        waitFor(subject.state.isPersonalOwnershipDisabled)
        task.cancel()

        XCTAssertTrue(subject.state.isPersonalOwnershipDisabled)
    }

    /// `perform(_:)` with `.appeared` updates the state with new values
    @MainActor
    func test_perform_appeared_itemTypesUserCanCreate() {
        vaultRepository.getItemTypesUserCanCreateResult = [.card]
        let task = Task {
            await subject.perform(.appeared)
        }

        waitFor(subject.state.itemTypesUserCanCreate == [.card])
        task.cancel()
    }

    /// `perform(_:)` with `.streamSyncComplete` reloads the item types the user can create
    /// whenever a sync completes, so feature-flag or policy changes picked up by the sync are
    /// reflected without needing the screen to reappear.
    @MainActor
    func test_perform_streamSyncComplete_reloadsItemTypesUserCanCreate() {
        let task = Task {
            await subject.perform(.streamSyncComplete)
        }
        defer { task.cancel() }

        vaultRepository.getItemTypesUserCanCreateResult = [.card]
        syncService.syncCompleteSubject.send(())

        waitFor(subject.state.itemTypesUserCanCreate == [.card])
        XCTAssertEqual(subject.state.itemTypesUserCanCreate, [.card])
    }

    /// Loading the item types the user can create discards a stale result from an older,
    /// slower-resolving call when a newer, overlapping call has already updated the state.
    @MainActor
    func test_loadItemTypesUserCanCreate_discardsStaleResults_fromOverlappingCalls() {
        vaultRepository.getItemTypesUserCanCreateGated = true

        let firstTask = Task { await subject.perform(.appeared) }
        defer { firstTask.cancel() }
        waitFor(vaultRepository.getItemTypesUserCanCreateContinuations.count == 1)

        let secondTask = Task { await subject.perform(.appeared) }
        defer { secondTask.cancel() }
        waitFor(vaultRepository.getItemTypesUserCanCreateContinuations.count == 2)

        // The newer, second call resolves first.
        vaultRepository.getItemTypesUserCanCreateContinuations[1].resume(returning: [.card])
        waitFor(subject.state.itemTypesUserCanCreate == [.card])

        // The older, first call resolving afterwards must not overwrite the newer result.
        vaultRepository.getItemTypesUserCanCreateContinuations[0].resume(returning: [.login])

        // Give the stale result a chance to (wrongly) apply, then confirm it didn't.
        let deadline = Date(timeIntervalSinceNow: 0.25)
        while Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05))
        }

        XCTAssertEqual(subject.state.itemTypesUserCanCreate, [.card])
    }

    /// `perform(_:)` with `appeared` determines whether the vault filter can be shown based on
    /// policy settings.
    @MainActor
    func test_perform_appeared_policyCanShowVaultFilterDisabled() {
        vaultRepository.canShowVaultFilter = false
        subject.state.organizations = [.fixture()]

        let task = Task {
            await subject.perform(.appeared)
        }
        // The list stream and the policy check run side by side now (ui-r9): wait for both.
        waitFor(subject.state.loadingState == .data([]) && !subject.state.canShowVaultFilter)
        task.cancel()

        XCTAssertFalse(subject.state.canShowVaultFilter)
        XCTAssertFalse(subject.state.vaultFilterState.canShowVaultFilter)
        XCTAssertEqual(subject.state.vaultFilterState.vaultFilterOptions, [])
    }

    /// `perform(_:)` with `appeared` determines whether the vault filter can be shown based on
    /// policy settings.
    @MainActor
    func test_perform_appeared_policyCanShowVaultFilterEnabled() {
        vaultRepository.canShowVaultFilter = true
        subject.state.organizations = [.fixture()]

        let task = Task {
            await subject.perform(.appeared)
        }
        waitFor(subject.state.loadingState == .data([]))
        task.cancel()

        XCTAssertTrue(subject.state.canShowVaultFilter)
        XCTAssertTrue(subject.state.vaultFilterState.canShowVaultFilter)
        XCTAssertEqual(
            subject.state.vaultFilterState.vaultFilterOptions,
            [.allVaults, .myVault, .organization(.fixture())],
        )
    }

    /// `perform(_:)` with `.accessibilityMoreOptionsActionPressed` has the vault item more options
    /// helper perform the action directly.
    @MainActor
    func test_perform_accessibilityMoreOptionsActionPressed() async throws {
        let item = VaultListItem.fixture()
        await subject.perform(.accessibilityMoreOptionsActionPressed(item, .copyUsername))

        XCTAssertTrue(vaultItemMoreOptionsHelper.performActionCalled)
        XCTAssertEqual(vaultItemMoreOptionsHelper.performActionKind, .copyUsername)
        XCTAssertEqual(vaultItemMoreOptionsHelper.performActionItem, item)
        XCTAssertIdentical(vaultItemMoreOptionsHelper.performActionDelegate as AnyObject, subject)
        XCTAssertNotNil(vaultItemMoreOptionsHelper.performActionHandleDisplayToast)
        XCTAssertNotNil(vaultItemMoreOptionsHelper.performActionHandleOpenURL)

        let toast = Toast(title: Localizations.valueHasBeenCopied(Localizations.username))
        vaultItemMoreOptionsHelper.performActionHandleDisplayToast?(toast)
        XCTAssertEqual(subject.state.toast, toast)

        let url = URL.example
        vaultItemMoreOptionsHelper.performActionHandleOpenURL?(url)
        XCTAssertEqual(subject.state.url, url)
    }

    /// `perform(_:)` with `.refreshed` requests a fetch sync update with the vault repository.
    func test_perform_refreshed() async {
        await subject.perform(.refresh)
        XCTAssertTrue(vaultRepository.fetchSyncCalled)
        XCTAssertFalse(try XCTUnwrap(vaultRepository.fetchSyncIsPeriodic))
    }

    /// `perform(_:)` with `.refreshed` records an error if applicable.
    @MainActor
    func test_perform_refreshed_error() async {
        vaultRepository.fetchSyncResult = .failure(BitwardenTestError.example)

        await subject.perform(.refresh)

        XCTAssertTrue(vaultRepository.fetchSyncCalled)
        XCTAssertEqual(coordinator.errorAlertsShown as? [BitwardenTestError], [.example])
        XCTAssertEqual(errorReporter.errors.last as? BitwardenTestError, .example)
    }

    /// `perform(.search)` with a keyword should indicate the search processor mediator that the filter changed.
    @MainActor
    func test_perform_search() async throws {
        subject.state.searchVaultFilterType = .organization(.fixture(id: "id1"))

        await subject.perform(.search("example"))

        XCTAssertEqual(
            searchProcessorMediator.updateFilterReceivedFilter,
            VaultListFilter(
                filterType: .organization(.fixture(id: "id1")),
                group: .login,
                searchText: "example",
            ),
        )
    }

    /// `perform(.search)` with a empty keyword should get empty search result.
    @MainActor
    func test_perform_search_emptyString() async {
        subject.state.searchResults = [.fixture(), .fixture()]

        await subject.perform(.search("   "))
        XCTAssertEqual(
            subject.state.searchResults,
            [],
        )
        XCTAssertFalse(searchProcessorMediator.updateFilterCalled)

        subject.state.searchResults = [.fixture(), .fixture()]

        await subject.perform(.search(""))
        XCTAssertEqual(
            subject.state.searchResults,
            [],
        )
        XCTAssertFalse(searchProcessorMediator.updateFilterCalled)
    }

    /// `perform(_:)` with `.streamOrganizations` updates the state's organizations whenever it changes.
    @MainActor
    func test_perform_streamOrganizations() {
        let task = Task {
            await subject.perform(.streamOrganizations)
        }

        let organizations = [
            Organization.fixture(id: "1", name: "Organization1"),
            Organization.fixture(id: "2", name: "Organization2"),
        ]

        vaultRepository.organizationsSubject.value = organizations

        waitFor { !subject.state.organizations.isEmpty }
        task.cancel()

        XCTAssertEqual(subject.state.organizations, organizations)
    }

    /// `perform(_:)` with `.streamOrganizations` records any errors.
    @MainActor
    func test_perform_streamOrganizations_error() {
        let task = Task {
            await subject.perform(.streamOrganizations)
        }

        vaultRepository.organizationsSubject.send(completion: .failure(BitwardenTestError.example))

        waitFor(!errorReporter.errors.isEmpty)
        task.cancel()

        XCTAssertEqual(errorReporter.errors.last as? BitwardenTestError, .example)
    }

    /// `perform(_:)` with `.streamShowWebIcons` requests the value of the show
    /// web icons parameter from the state service.
    @MainActor
    func test_perform_streamShowWebIcons() {
        let task = Task {
            await subject.perform(.streamShowWebIcons)
        }

        stateService.showWebIconsSubject.send(false)
        waitFor(subject.state.showWebIcons == false)

        task.cancel()
    }

    /// `perform(_:)` with `.itemPressed` on a cipher navigates to the `.viewItem` route.
    @MainActor
    func test_perform_itemPressed_cipher() async throws {
        let cipherListView = CipherListView.fixture(id: "id")

        await subject.perform(.itemPressed(.fixture(cipherListView: cipherListView)))
        try await waitForAsync { !self.coordinator.routes.isEmpty }

        XCTAssertEqual(coordinator.routes.last, .viewItem(id: "id", masterPasswordRepromptCheckCompleted: true))
        XCTAssertTrue(coordinator.contexts.last is VaultGroupProcessor)
        XCTAssertEqual(masterPasswordRepromptHelper.repromptForMasterPasswordCipherListView, cipherListView)
    }

    /// `perform(_:)` with `.itemPressed` shows an alert when tapping on a cipher which failed to decrypt.
    @MainActor
    func test_perform_itemPressed_cipherDecryptionFailure() async throws {
        let cipherListView = CipherListView.fixture(name: Localizations.errorCannotDecrypt)
        let item = VaultListItem.fixture(cipherListView: cipherListView)

        await subject.perform(.itemPressed(item))

        let alert = try XCTUnwrap(coordinator.alertShown.last)
        XCTAssertEqual(alert, .cipherDecryptionFailure(cipherIds: ["1"]) { _ in })

        try await alert.tapAction(title: Localizations.copyErrorReport)
        XCTAssertEqual(
            pasteboardService.copyReceivedString,
            """
            \(Localizations.decryptionError)
            \(Localizations.bitwardenCouldNotDecryptThisVaultItemDescriptionLong)

            1
            """,
        )
    }

    /// `perform(_:)` with `.itemPressed` on a group navigates to the `.group` route.
    @MainActor
    func test_perform_itemPressed_group() async {
        await subject.perform(.itemPressed(VaultListItem(id: "1", itemType: .group(.card, 2))))
        XCTAssertEqual(coordinator.routes.last, .group(.card, filter: .allVaults, count: 2))
    }

    /// `perform(_:)` with `.itemPressed` navigates to the `.viewItem` route.
    @MainActor
    func test_perform_itemPressed_totp() async throws {
        let cipherListView = CipherListView.fixture()
        let totpItem = VaultListItem.fixtureTOTP(totp: .fixture(cipherListView: cipherListView))

        await subject.perform(.itemPressed(totpItem))
        try await waitForAsync { !self.coordinator.routes.isEmpty }

        XCTAssertEqual(coordinator.routes.last, .viewItem(id: totpItem.id, masterPasswordRepromptCheckCompleted: true))
        XCTAssertTrue(coordinator.contexts.last is VaultGroupProcessor)
        XCTAssertEqual(masterPasswordRepromptHelper.repromptForMasterPasswordCipherListView, cipherListView)
    }

    /// `onNewSearchResults(data:)` closure from search mediator should update search results in state.
    @MainActor
    func test_onNewSearchResults_updatesState() async {
        subject.receive(.searchStateChanged(isSearching: true))

        await searchProcessorMediator.startSearchingReceivedArguments?.onNewSearchResults(
            VaultListData(
                sections: [
                    VaultListSection(
                        id: "SearchResults",
                        items: [
                            VaultListItem(cipherListView: .fixture(name: "Result 1")),
                            VaultListItem(cipherListView: .fixture(name: "Result 2")),
                            VaultListItem(cipherListView: .fixture(name: "Result 3")),
                        ].compactMap(\.self),
                        name: "Search Results",
                    ),
                ],
            ),
        )

        assertInlineSnapshot(of: subject.state.searchResults.dump(), as: .lines) {
            """
            - Cipher: Result 1
            - Cipher: Result 2
            - Cipher: Result 3
            """
        }
    }

    /// `onNewSearchResults(data:)` closure from search mediator updates the state's search to empty
    /// when there are no sections in the data.
    @MainActor
    func test_onNewSearchResults_noSections() async {
        subject.receive(.searchStateChanged(isSearching: true))

        await searchProcessorMediator.startSearchingReceivedArguments?.onNewSearchResults(
            VaultListData(
                sections: [],
            ),
        )

        assertInlineSnapshot(of: subject.state.searchResults.dump(), as: .lines) {
            """
            (empty)
            """
        }
    }

    /// `onNewSearchResults(data:)` closure from search mediator should update search results in state
    /// when TOTP expired.
    @MainActor
    func test_onNewSearchResults_expiredTOTP() async throws { // swiftlint:disable:this function_body_length
        let loginListView = LoginListView.fixture(totp: .standardTotpKey)
        let refreshed = VaultListItem(
            id: "1",
            itemType: .totp(
                name: "refreshed totp",
                totpModel: .init(
                    id: "1",
                    cipherListView: .fixture(type: .login(loginListView)),
                    requiresMasterPassword: false,
                    totpCode: .init(
                        code: "654321",
                        codeGenerationDate: timeProvider.presentTime,
                        period: 30,
                    ),
                ),
            ),
        )
        vaultRepository.refreshTOTPCodesResult = .success(
            [
                refreshed,
            ],
        )

        let expired = VaultListItem(
            id: "1",
            itemType: .totp(
                name: "expiredTOTP",
                totpModel: .init(
                    id: "1",
                    cipherListView: .fixture(type: .login(loginListView)),
                    requiresMasterPassword: false,
                    totpCode: .init(
                        code: "098765",
                        codeGenerationDate: timeProvider.presentTime
                            .addingTimeInterval(-1.5),
                        period: 30,
                    ),
                ),
            ),
        )
        let stable = VaultListItem(
            id: "2",
            itemType: .totp(
                name: "stableTOTP",
                totpModel: .init(
                    id: "1",
                    cipherListView: .fixture(type: .login(loginListView)),
                    requiresMasterPassword: false,
                    totpCode: .init(
                        code: "111222",
                        codeGenerationDate: timeProvider.presentTime,
                        period: 30,
                    ),
                ),
            ),
        )

        subject.receive(.searchStateChanged(isSearching: true))

        await searchProcessorMediator.startSearchingReceivedArguments?.onNewSearchResults(
            VaultListData(
                sections: [
                    VaultListSection(
                        id: "",
                        items: [expired, stable],
                        name: "",
                    ),
                ],
            ),
        )

        try await waitForAsync {
            !self.vaultRepository.refreshedTOTPCodes.isEmpty
        }
        XCTAssertEqual(
            vaultRepository.refreshedTOTPCodes,
            [expired],
        )
        let expectedRefresh = [
            refreshed,
            stable,
        ]
        try await waitForAsync {
            self.subject.state.searchResults == expectedRefresh
        }
    }

    /// `onNewSearchResults(data:)` closure from search mediator should update search results in state
    /// but refreshing TOTP throws.
    @MainActor
    func test_onNewSearchResults_expiredTOTP_error() async throws { // swiftlint:disable:this function_body_length
        let loginListView = LoginListView.fixture(totp: .standardTotpKey)
        vaultRepository.refreshTOTPCodesResult = .failure(BitwardenTestError.example)

        let expired = VaultListItem(
            id: "1",
            itemType: .totp(
                name: "expiredTOTP",
                totpModel: .init(
                    id: "1",
                    cipherListView: .fixture(type: .login(loginListView)),
                    requiresMasterPassword: false,
                    totpCode: .init(
                        code: "098765",
                        codeGenerationDate: timeProvider.presentTime
                            .addingTimeInterval(-1.5),
                        period: 30,
                    ),
                ),
            ),
        )
        let stable = VaultListItem(
            id: "2",
            itemType: .totp(
                name: "stableTOTP",
                totpModel: .init(
                    id: "1",
                    cipherListView: .fixture(type: .login(loginListView)),
                    requiresMasterPassword: false,
                    totpCode: .init(
                        code: "111222",
                        codeGenerationDate: timeProvider.presentTime,
                        period: 30,
                    ),
                ),
            ),
        )

        subject.receive(.searchStateChanged(isSearching: true))

        await searchProcessorMediator.startSearchingReceivedArguments?.onNewSearchResults(
            VaultListData(
                sections: [
                    VaultListSection(
                        id: "",
                        items: [expired, stable],
                        name: "",
                    ),
                ],
            ),
        )

        try await waitForAsync {
            !self.vaultRepository.refreshedTOTPCodes.isEmpty
        }
        XCTAssertEqual(
            vaultRepository.refreshedTOTPCodes,
            [expired],
        )

        // Ensure that even after a delay, the searchResults are not refreshed,
        //  given the error.
        var didWait = false
        let delay = Task {
            try await Task.sleep(nanoseconds: (1 * NSEC_PER_SEC) / 4)
            didWait = true
        }
        try await waitForAsync { didWait }
        delay.cancel()

        XCTAssertEqual(
            subject.state.searchResults,
            [
                expired,
                stable,
            ],
        )
    }

    /// `receive(_:)` with `.addItemPressed` navigates to the `.addItem` route with the correct group.
    @MainActor
    func test_receive_addItemPressed() {
        subject.state.group = .card
        subject.receive(.addItemPressed(.card))
        XCTAssertEqual(coordinator.routes.last, .addItem(group: .card, type: .card))
        XCTAssertTrue(coordinator.contexts.last is VaultGroupProcessor)
    }

    /// `receive(_:)` with `.addItemPressed` navigates to the `.addItem` route with the correct group.
    @MainActor
    func test_receive_addItemPressed_default() {
        let group = VaultListGroup.folder(id: "1", name: "Folder")
        subject.state.group = group
        subject.receive(.addItemPressed(nil))
        XCTAssertEqual(coordinator.routes.last, .addItem(group: group, type: .login))
        XCTAssertTrue(coordinator.contexts.last is VaultGroupProcessor)
    }

    /// `receive(_:)` with `.addItemPressed` navigates to the `.addItem` route with an organization
    /// group.
    @MainActor
    func test_receive_addItemPressed_collection() {
        let group = VaultListGroup.collection(id: "1", name: "Team A", organizationId: "12345")
        subject.state.group = group
        subject.receive(.addItemPressed(.secureNote))
        XCTAssertEqual(coordinator.routes.last, .addItem(group: group, type: .secureNote))
        XCTAssertTrue(coordinator.contexts.last is VaultGroupProcessor)
    }

    /// TOTP Code expiration updates the state's TOTP codes.
    @MainActor
    func test_receive_appeared_totpExpired_single() throws {
        let result = VaultListItem.fixtureTOTP(
            totp: .fixture(
                totpCode: .init(
                    code: "",
                    codeGenerationDate: .init(year: 2023, month: 12, day: 31),
                    period: 30,
                ),
            ),
        )
        let resultSection = VaultListSection(id: "", items: [result], name: "Items")
        let newResult = VaultListItem.fixtureTOTP(
            totp: .fixture(
                totpCode: .init(
                    code: "345678",
                    codeGenerationDate: Date(),
                    period: 30,
                ),
            ),
        )
        let newResultSection = VaultListSection(id: "", items: [newResult], name: "Items")
        vaultRepository.refreshTOTPCodesResult = .success([newResult])
        let task = Task {
            await subject.perform(.appeared)
        }
        vaultRepository.vaultListSubject.send(VaultListData(sections: [resultSection]))
        waitFor(!vaultRepository.refreshedTOTPCodes.isEmpty)
        waitFor(subject.state.loadingState.data == [newResultSection])
        task.cancel()
        XCTAssertEqual([result], vaultRepository.refreshedTOTPCodes)
        let first = try XCTUnwrap(subject.state.loadingState.data?.first)
        XCTAssertEqual(first, newResultSection)
    }

    /// TOTP Code expiration updates the state's TOTP codes.
    @MainActor
    func test_receive_appeared_totpExpired_multi() throws { // swiftlint:disable:this function_body_length
        subject = VaultGroupProcessor(
            coordinator: coordinator.asAnyCoordinator(),
            masterPasswordRepromptHelper: masterPasswordRepromptHelper,
            services: ServiceContainer.withMocks(
                errorReporter: errorReporter,
                pasteboardService: pasteboardService,
                searchProcessorMediatorFactory: searchProcessorMediatorFactory,
                timeProvider: timeProvider,
                vaultRepository: vaultRepository,
            ),
            state: VaultGroupState(
                searchVaultFilterType: .allVaults,
                vaultFilterType: .allVaults,
            ),
            vaultItemMoreOptionsHelper: vaultItemMoreOptionsHelper,
        )
        let olderThanIntervalResult = VaultListItem.fixtureTOTP(
            totp: .fixture(
                id: "olderThanIntervalResult",
                totpCode: .init(
                    code: "olderThanIntervalResult",
                    codeGenerationDate: fixedDate.addingTimeInterval(-31.0),
                    period: 30,
                ),
            ),
        )
        let shortExpirationResult = VaultListItem.fixtureTOTP(
            totp: .fixture(
                id: "shortExpirationResult",
                totpCode: .init(
                    code: "shortExpirationResult",
                    codeGenerationDate: Date(year: 2023, month: 12, day: 31, minute: 0, second: 24),
                    period: 30,
                ),
            ),
        )
        let veryOldResult = VaultListItem.fixtureTOTP(
            totp: .fixture(
                id: "veryOldResult",
                totpCode: .init(
                    code: "veryOldResult",
                    codeGenerationDate: fixedDate.addingTimeInterval(-40.0),
                    period: 30,
                ),
            ),
        )
        let expectedUpdate1 = VaultListItem.fixtureTOTP(
            totp: .fixture(
                id: "olderThanIntervalResult",
                totpCode: .init(
                    code: "olderThanIntervalResult",
                    codeGenerationDate: fixedDate,
                    period: 30,
                ),
            ),
        )
        let expectedUpdate2 = VaultListItem.fixtureTOTP(
            totp: .fixture(
                id: "shortExpirationResult",
                totpCode: .init(
                    code: "shortExpirationResult",
                    codeGenerationDate: fixedDate,
                    period: 30,
                ),
            ),
        )
        let expectedUpdate3 = VaultListItem.fixtureTOTP(
            totp: .fixture(
                id: "veryOldResult",
                totpCode: .init(
                    code: "veryOldResult",
                    codeGenerationDate: fixedDate,
                    period: 30,
                ),
            ),
        )
        let newResults: [VaultListItem] = [
            expectedUpdate1,
            expectedUpdate2,
            expectedUpdate3,
            .fixtureTOTP(
                totp: .fixture(
                    id: "New Result",
                    totpCode: .init(
                        code: "New Result",
                        codeGenerationDate: fixedDate,
                        period: 30,
                    ),
                ),
            ),
        ]
        vaultRepository.refreshTOTPCodesResult = .success(newResults)
        let task = Task {
            await subject.perform(.appeared)
        }
        let stableResult = VaultListItem.fixtureTOTP(
            totp: .fixture(
                id: "stableResult",
                totpCode: .init(
                    code: "stableResult",
                    codeGenerationDate: fixedDate.addingTimeInterval(2.0),
                    period: 30,
                ),
            ),
        )
        let vaultListSection = VaultListSection(
            id: "",
            items: [
                olderThanIntervalResult,
                shortExpirationResult,
                veryOldResult,
                stableResult,
            ],
            name: "Items",
        )
        vaultRepository.vaultListSubject.send(VaultListData(sections: [vaultListSection]))
        waitFor(!vaultRepository.refreshedTOTPCodes.isEmpty)
        task.cancel()

        XCTAssertEqual(fixedDate, vaultRepository.refreshedTOTPTime)
        XCTAssertEqual(
            [
                olderThanIntervalResult,
                shortExpirationResult,
                veryOldResult,
            ],
            vaultRepository.refreshedTOTPCodes
                .sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending },
        )
    }

    /// `receive(_:)` with `.clearURL` clears the url in the state.
    @MainActor
    func test_receive_clearURL() {
        subject.state.url = .example
        subject.receive(.clearURL)
        XCTAssertNil(subject.state.url)
    }

    /// `receive` with `.copyTOTPCode` copies the value with the pasteboard service.
    @MainActor
    func test_receive_copyTOTPCode() {
        subject.receive(.copyTOTPCode("123456"))
        XCTAssertEqual(pasteboardService.copyReceivedString, "123456")
        XCTAssertEqual(
            subject.state.toast,
            Toast(title: Localizations.valueHasBeenCopied(Localizations.verificationCode)),
        )
    }

    /// `receive(_:)` with `.searchTextChanged` and no value sets the state correctly.
    @MainActor
    func test_receive_searchTextChanged_withoutValue() {
        subject.state.searchText = "search"
        subject.receive(.searchTextChanged(""))
        XCTAssertEqual(subject.state.searchText, "")
    }

    /// `receive(_:)` with `.searchTextChanged` and a value sets the state correctly.
    @MainActor
    func test_receive_searchTextChanged_withValue() {
        subject.state.searchText = ""
        subject.receive(.searchTextChanged("search"))
        XCTAssertEqual(subject.state.searchText, "search")
    }

    /// `receive(_:)` with `.toastShown` updates the state's toast value.
    @MainActor
    func test_receive_toastShown() {
        let toast = Toast(title: "toast!")
        subject.receive(.toastShown(toast))
        XCTAssertEqual(subject.state.toast, toast)

        subject.receive(.toastShown(nil))
        XCTAssertNil(subject.state.toast)
    }

    /// `receive(_:)` with `.searchStateChanged(isSearching: false)` hides the profile switcher
    @MainActor
    func test_receive_searchTextChanged_false_clearsSearch() {
        subject.state.isSearching = true
        subject.state.searchText = "text"
        subject.state.searchResults = [
            .fixture(),
        ]
        subject.receive(.searchStateChanged(isSearching: false))

        XCTAssertTrue(subject.state.searchText.isEmpty)
        XCTAssertFalse(subject.state.isSearching)
        XCTAssertTrue(subject.state.searchResults.isEmpty)
    }

    /// `receive(_:)` with `.searchStateChanged(isSearching: true)` hides the profile switcher
    @MainActor
    func test_receive_searchStateChanged_true_setsSearch() {
        subject.state.isSearching = false
        subject.receive(.searchStateChanged(isSearching: true))

        XCTAssertTrue(subject.state.isSearching)
    }

    /// `receive(_:)` with `.searchVaultFilterChanged` updates the state correctly.
    @MainActor
    func test_receive_searchVaultFilterChanged() {
        let organization = Organization.fixture()

        subject.state.searchVaultFilterType = .myVault
        subject.receive(.searchVaultFilterChanged(.organization(organization)))

        XCTAssertEqual(subject.state.searchVaultFilterType, .organization(organization))
    }

    /// `receive(_:)` with `.totpCodeExpired` handles errors.
    @MainActor
    func test_receive_totpExpired_error() throws {
        subject = VaultGroupProcessor(
            coordinator: coordinator.asAnyCoordinator(),
            masterPasswordRepromptHelper: MockMasterPasswordRepromptHelper(),
            services: ServiceContainer.withMocks(
                errorReporter: errorReporter,
                pasteboardService: pasteboardService,
                searchProcessorMediatorFactory: searchProcessorMediatorFactory,
                vaultRepository: vaultRepository,
            ),
            state: VaultGroupState(
                searchVaultFilterType: .allVaults,
                vaultFilterType: .allVaults,
            ),
            vaultItemMoreOptionsHelper: vaultItemMoreOptionsHelper,
        )
        struct TestError: Error, Equatable {}
        let result = VaultListItem.fixtureTOTP(
            totp: .fixture(
                totpCode: .init(
                    code: "",
                    codeGenerationDate: .distantPast,
                    period: 30,
                ),
            ),
        )
        vaultRepository.refreshTOTPCodesResult = .failure(TestError())
        let task = Task {
            await subject.perform(.appeared)
        }
        vaultRepository.vaultListSubject.send(VaultListData(
            sections: [VaultListSection(id: "1", items: [result], name: "")],
        ))
        waitFor(!vaultRepository.refreshedTOTPCodes.isEmpty)
        waitFor(!errorReporter.errors.isEmpty)
        task.cancel()
        let first = try XCTUnwrap(errorReporter.errors.first as? TestError)
        XCTAssertEqual(first, TestError())
    }

    // MARK: ui-r6: delete and move

    /// `perform(.deleteItems)` asks for confirmation and soft deletes the item after "Yes".
    @MainActor
    func test_perform_deleteItems_softDeletes() async throws {
        let cipher = CipherView.fixture(id: "1", name: "A")
        vaultRepository.fetchCipherResult = .success(cipher)
        let item = try XCTUnwrap(VaultListItem(cipherListView: .fixture(id: "1", name: "A")))
        await subject.perform(.deleteItems([item]))
        let alert = try XCTUnwrap(coordinator.alertShown.last)
        XCTAssertEqual(alert.title, Localizations.doYouReallyWantToSoftDeleteCipher)
        try await alert.tapAction(title: Localizations.yes)
        XCTAssertEqual(vaultRepository.softDeletedCipher.map(\.id), ["1"])
        XCTAssertEqual(subject.state.toast?.title, Localizations.itemSoftDeleted)
    }

    /// In the trash `perform(.deleteItems)` deletes permanently.
    @MainActor
    func test_perform_deleteItems_trashDeletesPermanently() async throws {
        subject.state.group = .trash
        let item = try XCTUnwrap(VaultListItem(cipherListView: .fixture(id: "7", name: "T")))
        await subject.perform(.deleteItems([item]))
        let alert = try XCTUnwrap(coordinator.alertShown.last)
        XCTAssertEqual(alert.title, Localizations.doYouReallyWantToPermanentlyDeleteCipher)
        try await alert.tapAction(title: Localizations.yes)
        XCTAssertEqual(vaultRepository.deletedCipher, ["7"])
        XCTAssertTrue(vaultRepository.softDeletedCipher.isEmpty)
        XCTAssertEqual(subject.state.toast?.title, Localizations.itemDeleted)
    }

    /// Cancelling the delete confirmation changes nothing: Select mode and the selection stay, nothing is deleted.
    @MainActor
    func test_perform_deleteItems_cancelKeepsSelectMode() async throws {
        let item = try XCTUnwrap(VaultListItem(cipherListView: .fixture(id: "1", name: "A")))
        subject.receive(.setSelecting(true))
        subject.receive(.selectionChanged(["1"]))
        await subject.perform(.deleteItems([item]))
        let alert = try XCTUnwrap(coordinator.alertShown.last)
        try await alert.tapAction(title: Localizations.cancel)
        XCTAssertTrue(subject.state.isSelecting)
        XCTAssertEqual(subject.state.selection, ["1"])
        XCTAssertTrue(vaultRepository.softDeletedCipher.isEmpty)
        XCTAssertTrue(vaultRepository.deletedCipher.isEmpty)
        XCTAssertNil(subject.state.toast)
    }

    /// A complete delete ends Select mode and clears the selection.
    @MainActor
    func test_perform_deleteItems_successEndsSelectMode() async throws {
        vaultRepository.fetchCipherResult = .success(CipherView.fixture(id: "1", name: "A"))
        let item = try XCTUnwrap(VaultListItem(cipherListView: .fixture(id: "1", name: "A")))
        subject.receive(.setSelecting(true))
        subject.receive(.selectionChanged(["1"]))
        await subject.perform(.deleteItems([item]))
        try await XCTUnwrap(coordinator.alertShown.last).tapAction(title: Localizations.yes)
        XCTAssertFalse(subject.state.isSelecting)
        XCTAssertTrue(subject.state.selection.isEmpty)
        XCTAssertEqual(subject.state.toast?.title, Localizations.itemSoftDeleted)
    }

    /// If the cipher cannot be fetched, nothing is soft deleted, no "deleted" toast is shown and the error alert is.
    @MainActor
    func test_perform_deleteItems_fetchReturnsNil_showsErrorNoToast() async throws {
        vaultRepository.fetchCipherResult = .success(nil)
        let item = try XCTUnwrap(VaultListItem(cipherListView: .fixture(id: "1", name: "A")))
        subject.receive(.setSelecting(true))
        subject.receive(.selectionChanged(["1"]))
        await subject.perform(.deleteItems([item]))
        try await XCTUnwrap(coordinator.alertShown.last).tapAction(title: Localizations.yes)
        XCTAssertTrue(vaultRepository.softDeletedCipher.isEmpty)
        XCTAssertNil(subject.state.toast)
        let error = try XCTUnwrap(coordinator.alertShown.last)
        XCTAssertEqual(error.title, Localizations.anErrorHasOccurred)
        XCTAssertEqual(error.message, Localizations.someItemsCouldNotBeDeleted(1, 1))
        XCTAssertTrue(subject.state.isSelecting)
        XCTAssertEqual(subject.state.selection, ["1"])
    }

    /// When the fetch throws, the same: error, no toast, item stays selected.
    @MainActor
    func test_perform_deleteItems_fetchThrows_showsErrorNoToast() async throws {
        vaultRepository.fetchCipherResult = .failure(BitwardenTestError.example)
        let item = try XCTUnwrap(VaultListItem(cipherListView: .fixture(id: "1", name: "A")))
        subject.receive(.selectionChanged(["1"]))
        await subject.perform(.deleteItems([item]))
        try await XCTUnwrap(coordinator.alertShown.last).tapAction(title: Localizations.yes)
        XCTAssertNil(subject.state.toast)
        XCTAssertEqual(coordinator.alertShown.last?.title, Localizations.anErrorHasOccurred)
        XCTAssertEqual(subject.state.selection, ["1"])
        XCTAssertEqual(errorReporter.errors.count, 1)
    }

    /// Multi-select with one failure: the others are deleted (and leave the selection), the failed one is reported
    /// and stays selected, Select mode stays active, no "deleted" toast.
    @MainActor
    func test_perform_deleteItems_partialFailure_keepsFailedSelected() async throws {
        vaultRepository.fetchCipherResult = .success(CipherView.fixture(id: "x", name: "X"))
        vaultRepository.fetchCipherResultsById["2"] = .failure(BitwardenTestError.example)
        let items = try ["1", "2", "3"].map {
            try XCTUnwrap(VaultListItem(cipherListView: .fixture(id: $0, name: $0)))
        }
        subject.receive(.setSelecting(true))
        subject.receive(.selectionChanged(["1", "2", "3"]))
        await subject.perform(.deleteItems(items))
        try await XCTUnwrap(coordinator.alertShown.last).tapAction(title: Localizations.yes)
        XCTAssertEqual(vaultRepository.softDeletedCipher.count, 2) // 1 and 3 still deleted
        XCTAssertEqual(subject.state.selection, ["2"])
        XCTAssertTrue(subject.state.isSelecting)
        XCTAssertNil(subject.state.toast)
        XCTAssertEqual(coordinator.alertShown.last?.message, Localizations.someItemsCouldNotBeDeleted(1, 3))
    }

    // MARK: Trash

    /// A trash page with the synthetic items "1", "2" and "3".
    @MainActor
    private func setUpTrash() -> [VaultListItem] {
        let items = ["1", "2", "3"].map { id in
            VaultListItem.fixture(cipherListView: .fixture(id: id, name: "Test \(id)", deletedDate: .now))
        }
        subject.state.group = .trash
        subject.state.loadingState = .data([VaultListSection(id: "Items", items: items, name: "Items")])
        for id in ["1", "2", "3"] {
            vaultRepository.fetchCipherResultsById[id] = .success(.fixture(deletedDate: .now, id: id))
        }
        subject.receive(.setSelecting(true))
        return items
    }

    /// Select All selects every item of the trash, Deselect All none; Select mode stays on.
    @MainActor
    func test_receive_setAllSelected() {
        let items = setUpTrash()
        XCTAssertFalse(subject.state.isEverythingSelected)

        subject.receive(.setAllSelected(true))
        XCTAssertEqual(subject.state.selection, Set(items.map(\.id)))
        XCTAssertTrue(subject.state.isEverythingSelected)

        subject.receive(.selectionChanged(["1", "2"]))
        XCTAssertFalse(subject.state.isEverythingSelected)

        subject.receive(.setAllSelected(true))
        subject.receive(.setAllSelected(false))
        XCTAssertTrue(subject.state.selection.isEmpty)
        XCTAssertFalse(subject.state.isEverythingSelected)
        XCTAssertTrue(subject.state.isSelecting)
    }

    /// Select All leaves out rows that are no ciphers, and nothing is "everything selected" on an empty page.
    @MainActor
    func test_receive_setAllSelected_onlyCiphers() {
        let cipher = VaultListItem.fixture(cipherListView: .fixture(id: "1"))
        subject.state.loadingState = .data([VaultListSection(
            id: "Items",
            items: [cipher, VaultListItem(id: "f1", itemType: .group(.folder(id: "f1", name: "Test"), 1))],
            name: "Items",
        )])
        subject.receive(.setAllSelected(true))
        XCTAssertEqual(subject.state.selection, ["1"])

        subject.state.loadingState = .data([])
        XCTAssertFalse(subject.state.isEverythingSelected)
    }

    /// Select All and Restore recovers every item, ends Select mode and deletes nothing.
    @MainActor
    func test_perform_restoreItems_all() async {
        let items = setUpTrash()
        subject.receive(.setAllSelected(true))

        await subject.perform(.restoreItems(items))

        XCTAssertTrue(coordinator.alertShown.isEmpty)
        XCTAssertEqual(coordinator.loadingOverlaysShown.map(\.title), [Localizations.restoring])
        XCTAssertFalse(coordinator.isLoadingOverlayShowing)
        XCTAssertEqual(vaultRepository.restoredCipher.map(\.id), ["1", "2", "3"])
        XCTAssertTrue(vaultRepository.deletedCipher.isEmpty)
        XCTAssertTrue(vaultRepository.archiveCipher.isEmpty)
        XCTAssertEqual(subject.state.toast?.title, Localizations.itemRestored)
        XCTAssertFalse(subject.state.isSelecting)
        XCTAssertTrue(subject.state.selection.isEmpty)
    }

    /// Restoring one item (long press) only recovers that item.
    @MainActor
    func test_perform_restoreItems_single() async {
        let items = setUpTrash()
        await subject.perform(.restoreItems([items[1]]))
        XCTAssertEqual(vaultRepository.restoredCipher.map(\.id), ["2"])
        XCTAssertEqual(subject.state.toast?.title, Localizations.itemRestored)
    }

    /// Items that cannot be recovered are reported and stay selected.
    @MainActor
    func test_perform_restoreItems_partialFailure() async {
        let items = setUpTrash()
        vaultRepository.fetchCipherResultsById["2"] = .failure(BitwardenTestError.example)
        subject.receive(.setAllSelected(true))

        await subject.perform(.restoreItems(items))

        XCTAssertEqual(vaultRepository.restoredCipher.map(\.id), ["1", "3"])
        XCTAssertEqual(subject.state.selection, ["2"])
        XCTAssertTrue(subject.state.isSelecting)
        XCTAssertNil(subject.state.toast)
        XCTAssertEqual(coordinator.alertShown.last?.message, Localizations.someItemsCouldNotBeRestored(1, 3))
    }

    /// Archiving the whole trash asks once, then recovers and archives every item.
    @MainActor
    func test_perform_archiveItems_trash_all() async throws {
        let items = setUpTrash()
        vaultRepository.doesActiveAccountHavePremiumResult = true
        subject.receive(.setAllSelected(true))

        await subject.perform(.archiveItems(items))
        let alert = try XCTUnwrap(coordinator.alertShown.last)
        XCTAssertEqual(alert, .confirmArchiveItems(count: 3) {})
        XCTAssertEqual(alert.title, Localizations.archiveXItems(3))
        XCTAssertTrue(vaultRepository.restoredCipher.isEmpty)

        try await alert.tapAction(title: Localizations.archive)
        XCTAssertEqual(vaultRepository.restoredCipher.map(\.id), ["1", "2", "3"])
        XCTAssertEqual(vaultRepository.archiveCipher.map(\.id), ["1", "2", "3"])
        XCTAssertTrue(vaultRepository.archiveCipher.allSatisfy { $0.deletedDate == nil })
        XCTAssertTrue(vaultRepository.deletedCipher.isEmpty)
        XCTAssertTrue(vaultRepository.softDeletedCipher.isEmpty)
        XCTAssertEqual(subject.state.toast?.title, Localizations.itemMovedToArchive)
        XCTAssertFalse(subject.state.isSelecting)
        XCTAssertFalse(coordinator.isLoadingOverlayShowing)
    }

    /// Archiving one item (long press) shows the alert of a single item; cancelling changes nothing.
    @MainActor
    func test_perform_archiveItems_single() async throws {
        let items = setUpTrash()
        vaultRepository.doesActiveAccountHavePremiumResult = true

        await subject.perform(.archiveItems([items[0]]))
        let alert = try XCTUnwrap(coordinator.alertShown.last)
        XCTAssertEqual(alert, .confirmArchiveItem {})
        try await alert.tapAction(title: Localizations.cancel)
        XCTAssertTrue(vaultRepository.restoredCipher.isEmpty)
        XCTAssertTrue(vaultRepository.archiveCipher.isEmpty)

        try await alert.tapAction(title: Localizations.archive)
        XCTAssertEqual(vaultRepository.archiveCipher.map(\.id), ["1"])
    }

    /// Without Premium nothing is recovered or archived, the alert says why.
    @MainActor
    func test_perform_archiveItems_noPremium() async {
        let items = setUpTrash()
        vaultRepository.doesActiveAccountHavePremiumResult = false
        await subject.perform(.archiveItems(items))
        XCTAssertEqual(coordinator.alertShown, [.archiveUnavailable()])
        XCTAssertTrue(vaultRepository.restoredCipher.isEmpty)
        XCTAssertTrue(vaultRepository.archiveCipher.isEmpty)
    }

    /// An item whose archive step fails goes back to the trash, is reported and stays selected.
    @MainActor
    func test_perform_archiveItems_trash_failureGoesBackToTrash() async throws {
        let items = setUpTrash()
        vaultRepository.doesActiveAccountHavePremiumResult = true
        vaultRepository.archiveCipherResult = .failure(BitwardenTestError.example)
        subject.receive(.selectionChanged(["1"]))

        await subject.perform(.archiveItems([items[0]]))
        try await XCTUnwrap(coordinator.alertShown.last).tapAction(title: Localizations.archive)

        XCTAssertEqual(vaultRepository.restoredCipher.map(\.id), ["1"])
        XCTAssertEqual(vaultRepository.softDeletedCipher.map(\.id), ["1"])
        XCTAssertEqual(subject.state.selection, ["1"])
        XCTAssertTrue(subject.state.isSelecting)
        XCTAssertNil(subject.state.toast)
        XCTAssertEqual(coordinator.alertShown.last?.message, Localizations.someItemsCouldNotBeArchived(1, 1))
    }

    /// Outside the trash archiving selected items only archives them.
    @MainActor
    func test_perform_archiveItems_login() async throws {
        vaultRepository.doesActiveAccountHavePremiumResult = true
        vaultRepository.fetchCipherResult = .success(.fixture(id: "1"))
        await subject.perform(.archiveItems([.fixture(cipherListView: .fixture(id: "1"))]))
        try await XCTUnwrap(coordinator.alertShown.last).tapAction(title: Localizations.archive)
        XCTAssertEqual(vaultRepository.archiveCipher.map(\.id), ["1"])
        XCTAssertTrue(vaultRepository.restoredCipher.isEmpty)
    }

    /// Select All and Delete deletes every item permanently after the confirmation.
    @MainActor
    func test_perform_deleteItems_trash_all() async throws {
        let items = setUpTrash()
        subject.receive(.setAllSelected(true))

        await subject.perform(.deleteItems(items))
        let alert = try XCTUnwrap(coordinator.alertShown.last)
        XCTAssertEqual(alert.title, Localizations.doYouReallyWantToPermanentlyDeleteCipher)
        XCTAssertTrue(vaultRepository.deletedCipher.isEmpty)

        try await alert.tapAction(title: Localizations.yes)
        XCTAssertEqual(vaultRepository.deletedCipher, ["1", "2", "3"])
        XCTAssertFalse(subject.state.isSelecting)
    }

    /// The list as the stream delivers it with the given items.
    @MainActor
    private func sendList(_ items: [VaultListItem]) async {
        vaultRepository.vaultListSubject.send(VaultListData(
            sections: items.isEmpty ? [] : [VaultListSection(id: "Items", items: items, name: "Items")],
        ))
        for _ in 0 ..< 500 where subject.state.loadingState.data?.flatMap(\.items) != items {
            try? await Task.sleep(nanoseconds: 2_000_000)
        }
        XCTAssertEqual(subject.state.loadingState.data?.flatMap(\.items), items)
    }

    /// The list refreshes between the recovery and the failed archive request (without the item) and after the
    /// rollback (with it): the item is still selected, an item another device deleted meanwhile is not.
    @MainActor
    func test_perform_archiveItems_trash_refreshDuringRollbackKeepsSelection() async throws {
        let items = setUpTrash()
        vaultRepository.vaultListSubject.send(VaultListData(
            sections: [VaultListSection(id: "Items", items: items, name: "Items")],
        ))
        let stream = Task { await subject.perform(.appeared) }
        defer { stream.cancel() }
        subject.receive(.selectionChanged(["1", "2"]))
        vaultRepository.archiveCipherResult = .failure(BitwardenTestError.example)
        vaultRepository.archiveCipherHandler = { await self.sendList([items[2]]) }
        vaultRepository.softDeleteCipherHandler = { await self.sendList([items[0], items[2]]) }

        await subject.perform(.archiveItems([items[0]]))
        try await XCTUnwrap(coordinator.alertShown.last).tapAction(title: Localizations.archive)

        XCTAssertEqual(vaultRepository.softDeletedCipher.map(\.id), ["1"])
        XCTAssertEqual(subject.state.selection, ["1"])
        XCTAssertTrue(subject.state.isSelecting)
        XCTAssertEqual(coordinator.alertShown.last?.message, Localizations.someItemsCouldNotBeArchived(1, 1))
    }

    /// The same when the lists of the recovery and the rollback arrive only after the action has ended; a later
    /// successful try ends Select mode.
    @MainActor
    func test_perform_archiveItems_trash_lateRefreshAfterRollbackKeepsSelection() async throws {
        let items = setUpTrash()
        vaultRepository.vaultListSubject.send(VaultListData(
            sections: [VaultListSection(id: "Items", items: items, name: "Items")],
        ))
        let stream = Task { await subject.perform(.appeared) }
        defer { stream.cancel() }
        subject.receive(.selectionChanged(["1"]))
        vaultRepository.archiveCipherResult = .failure(BitwardenTestError.example)
        await subject.perform(.archiveItems([items[0]]))
        try await XCTUnwrap(coordinator.alertShown.last).tapAction(title: Localizations.archive)

        await sendList([items[1], items[2]])
        await sendList(items)
        XCTAssertEqual(subject.state.selection, ["1"])
        XCTAssertTrue(subject.state.isSelecting)

        vaultRepository.archiveCipherResult = .success(())
        await subject.perform(.archiveItems([items[0]]))
        try await XCTUnwrap(coordinator.alertShown.last).tapAction(title: Localizations.archive)
        XCTAssertTrue(subject.state.selection.isEmpty)
        XCTAssertFalse(subject.state.isSelecting)
    }

    /// Three organization items in the trash: everything allowed ("1"), no delete ("2"), no restore ("3").
    @MainActor
    private func setUpTrashWithPermissions() -> [VaultListItem] {
        let all = setUpTrash()
        let permissions = [(true, true), (false, true), (true, false)]
        let items = zip(all, permissions).map { item, permission in
            VaultListItem.fixture(cipherListView: .fixture(
                id: item.id,
                organizationId: "org",
                edit: true,
                permissions: CipherPermissions(delete: permission.0, restore: permission.1),
                deletedDate: .now,
            ))
        }
        subject.state.loadingState = .data([VaultListSection(id: "Items", items: items, name: "Items")])
        subject.receive(.setAllSelected(true))
        return items
    }

    /// Select All and Delete deletes only what the user may delete; the rest is reported and stays selected.
    @MainActor
    func test_perform_deleteItems_trash_permissions() async throws {
        let items = setUpTrashWithPermissions()
        await subject.perform(.deleteItems(items))
        try await XCTUnwrap(coordinator.alertShown.last).tapAction(title: Localizations.yes)
        XCTAssertEqual(vaultRepository.deletedCipher, ["1", "3"])
        XCTAssertEqual(subject.state.selection, ["2"])
        XCTAssertEqual(coordinator.alertShown.last?.message, Localizations.someItemsCouldNotBeDeleted(1, 3))

        // Nothing allowed: no question, no request.
        coordinator.alertShown = []
        await subject.perform(.deleteItems([items[1]]))
        XCTAssertEqual(coordinator.alertShown.map(\.message), [Localizations.someItemsCouldNotBeDeleted(1, 1)])
        XCTAssertEqual(vaultRepository.deletedCipher, ["1", "3"])
    }

    /// A failed archive of an item without the delete permission: the alert says that it is in the vault now, it leaves
    /// the selection and Select mode ends.
    @MainActor
    func test_perform_archiveItems_trash_failureWithoutDeletePermission() async throws {
        let items = setUpTrashWithPermissions()
        vaultRepository.fetchCipherResultsById["2"] = .success(.fixture(
            deletedDate: .now,
            id: "2",
            organizationId: "org",
            permissions: CipherPermissions(delete: false, restore: true),
        ))
        vaultRepository.archiveCipherResult = .failure(BitwardenTestError.example)
        subject.receive(.selectionChanged(["2"]))

        await subject.perform(.archiveItems([items[1]]))
        try await XCTUnwrap(coordinator.alertShown.last).tapAction(title: Localizations.archive)

        XCTAssertEqual(vaultRepository.restoredCipher.map(\.id), ["2"])
        XCTAssertTrue(vaultRepository.softDeletedCipher.isEmpty)
        XCTAssertEqual(
            coordinator.alertShown.last?.message,
            Localizations.someItemsWereRestoredButNotArchived(1, 1),
        )
        XCTAssertNil(subject.state.toast)
        XCTAssertTrue(subject.state.selection.isEmpty)
        XCTAssertFalse(subject.state.isSelecting)
    }

    /// Restore skips the items the user may not recover.
    @MainActor
    func test_perform_restoreItems_permissions() async {
        let items = setUpTrashWithPermissions()
        await subject.perform(.restoreItems(items))
        XCTAssertEqual(vaultRepository.restoredCipher.map(\.id), ["1", "2"])
        XCTAssertEqual(subject.state.selection, ["3"])
        XCTAssertEqual(coordinator.alertShown.last?.message, Localizations.someItemsCouldNotBeRestored(1, 3))

        await subject.perform(.restoreItems([items[2]]))
        XCTAssertEqual(vaultRepository.restoredCipher.count, 2)
    }

    /// Archive skips the items the user may not recover from the trash.
    @MainActor
    func test_perform_archiveItems_permissions() async throws {
        let items = setUpTrashWithPermissions()
        await subject.perform(.archiveItems(items))
        let alert = try XCTUnwrap(coordinator.alertShown.last)
        XCTAssertEqual(alert, .confirmArchiveItems(count: 2) {})
        try await alert.tapAction(title: Localizations.archive)
        XCTAssertEqual(vaultRepository.archiveCipher.map(\.id), ["1", "2"])
        XCTAssertEqual(subject.state.selection, ["3"])

        await subject.perform(.archiveItems([items[2]]))
        XCTAssertEqual(vaultRepository.restoredCipher.count, 2)
        XCTAssertEqual(coordinator.alertShown.last?.message, Localizations.someItemsCouldNotBeArchived(1, 1))
    }

    /// Items that left the page (a sync) leave the selection.
    @MainActor
    func test_streamVaultList_prunesSelection() {
        let items = setUpTrash()
        subject.receive(.setAllSelected(true))
        vaultRepository.vaultListSubject.send(VaultListData(
            sections: [VaultListSection(id: "Items", items: [items[2]], name: "Items")],
        ))
        let task = Task { await subject.perform(.appeared) }
        waitFor(subject.state.loadingState.data?.first?.items.count == 1)
        task.cancel()
        XCTAssertEqual(subject.state.selection, ["3"])
        XCTAssertTrue(subject.state.isSelecting)
    }

    /// The menu actions of the trash map to the effects of the page.
    @MainActor
    func test_trashAction_effect() {
        let items = setUpTrash()
        XCTAssertEqual(VaultTrashAction.restore.effect(for: items[0]), .restoreItems([items[0]]))
        XCTAssertEqual(VaultTrashAction.archive.effect(for: items[0]), .archiveItems([items[0]]))
    }

    /// In the trash a failing permanent delete is reported and stays selected.
    @MainActor
    func test_perform_deleteItems_permanentPartialFailure() async throws {
        subject.state.group = .trash
        vaultRepository.deleteCipherFailingIds = ["8"]
        let items = try ["7", "8"].map {
            try XCTUnwrap(VaultListItem(cipherListView: .fixture(id: $0, name: $0)))
        }
        subject.receive(.selectionChanged(["7", "8"]))
        await subject.perform(.deleteItems(items))
        try await XCTUnwrap(coordinator.alertShown.last).tapAction(title: Localizations.yes)
        XCTAssertEqual(vaultRepository.deletedCipher, ["7", "8"])
        XCTAssertEqual(subject.state.selection, ["8"])
        XCTAssertNil(subject.state.toast)
        XCTAssertEqual(coordinator.alertShown.last?.title, Localizations.anErrorHasOccurred)
    }

    /// Move reports failures too (fetch returns nil) and keeps the failed item selected.
    @MainActor
    func test_perform_moveItems_failureKeepsSelected() async throws {
        vaultRepository.fetchCipherResult = .success(CipherView.fixture(id: "1", name: "A"))
        vaultRepository.fetchCipherResultsById["2"] = .success(nil)
        let items = try ["1", "2"].map {
            try XCTUnwrap(VaultListItem(cipherListView: .fixture(id: $0, name: $0)))
        }
        subject.receive(.setSelecting(true))
        subject.receive(.selectionChanged(["1", "2"]))
        await subject.perform(.moveItems(items, folderId: "f"))
        XCTAssertEqual(vaultRepository.updateCipherCiphers.count, 1)
        XCTAssertEqual(subject.state.selection, ["2"])
        XCTAssertTrue(subject.state.isSelecting)
        XCTAssertEqual(coordinator.alertShown.last?.message, Localizations.someItemsCouldNotBeMoved(1, 2))
    }

    /// Deleting only non-cipher rows (no ids) shows no success toast and touches nothing.
    @MainActor
    func test_perform_deleteItems_noCipherIds_noToast() async throws {
        let group = VaultListItem(id: "g", itemType: .group(.login, 3))
        subject.receive(.setSelecting(true))
        await subject.perform(.deleteItems([group]))
        try await XCTUnwrap(coordinator.alertShown.last).tapAction(title: Localizations.yes)
        XCTAssertNil(subject.state.toast)
        XCTAssertTrue(vaultRepository.softDeletedCipher.isEmpty)
        XCTAssertTrue(vaultRepository.deletedCipher.isEmpty)
        XCTAssertEqual(coordinator.alertShown.count, 1, "only the confirmation, no error alert")
    }

    /// `.setSelecting` toggles Select mode and clears the selection.
    @MainActor
    func test_receive_setSelecting_clearsSelection() {
        subject.receive(.setSelecting(true))
        subject.receive(.selectionChanged(["1"]))
        XCTAssertTrue(subject.state.isSelecting)
        subject.receive(.setSelecting(false))
        XCTAssertFalse(subject.state.isSelecting)
        XCTAssertTrue(subject.state.selection.isEmpty)
    }

    /// `perform(.moveItems)` updates the ciphers with the new folder id.
    @MainActor
    func test_perform_moveItems_setsFolder() async throws {
        vaultRepository.fetchCipherResult = .success(CipherView.fixture(id: "1", name: "A"))
        let item = try XCTUnwrap(VaultListItem(cipherListView: .fixture(id: "1", name: "A")))
        await subject.perform(.moveItems([item], folderId: "folder-1"))
        XCTAssertEqual(vaultRepository.updateCipherCiphers.map(\.folderId), ["folder-1"])
    }

    /// `perform(_:)` with `.moveItemToFolder` moves the item through the more-options helper; its toast is shown.
    @MainActor
    func test_perform_moveItemToFolder() async throws {
        let item = try XCTUnwrap(VaultListItem(cipherListView: .fixture(id: "1", name: "A")))
        await subject.perform(.moveItemToFolder(item, folderId: "f1"))
        XCTAssertEqual(vaultItemMoreOptionsHelper.moveToFolderItem, item)
        XCTAssertEqual(vaultItemMoreOptionsHelper.moveToFolderId, "f1")
        vaultItemMoreOptionsHelper.moveToFolderHandleDisplayToast?(Toast(title: "Moved"))
        XCTAssertEqual(subject.state.toast, Toast(title: "Moved"))
    }

    /// `perform(_:)` with `.moveItemToNewFolder` starts the new folder flow and reloads the folders once it is created.
    @MainActor
    func test_perform_moveItemToNewFolder_reloadsFolders() async throws {
        let item = try XCTUnwrap(VaultListItem(cipherListView: .fixture(id: "1", name: "A")))
        await subject.perform(.moveItemToNewFolder(item))
        XCTAssertEqual(vaultItemMoreOptionsHelper.moveToNewFolderItem, item)
        vaultRepository.fetchFoldersResult = .success([.fixture(id: "new", name: "Travel")])
        await vaultItemMoreOptionsHelper.moveToNewFolderOnFolderCreated?()
        XCTAssertEqual(subject.state.folders.map(\.id), ["new"])
    }
}
