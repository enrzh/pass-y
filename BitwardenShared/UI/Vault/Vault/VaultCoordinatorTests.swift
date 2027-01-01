import BitwardenKit
import BitwardenKitMocks
import BitwardenSdk
import SwiftUI
import TestHelpers
import XCTest

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - VaultCoordinatorTests

class VaultCoordinatorTests: BitwardenTestCase { // swiftlint:disable:this type_body_length
    // MARK: Properties

    var delegate: MockVaultCoordinatorDelegate!
    var errorReporter: MockErrorReporter!
    var masterPasswordRepromptHelper: MockMasterPasswordRepromptHelper!
    var module: MockAppModule!
    var stackNavigator: MockStackNavigator!
    var subject: VaultCoordinator!
    var vaultRepository: MockVaultRepository!

    // MARK: Setup & Teardown

    override func setUp() {
        super.setUp()

        errorReporter = MockErrorReporter()
        delegate = MockVaultCoordinatorDelegate()
        masterPasswordRepromptHelper = MockMasterPasswordRepromptHelper()
        module = MockAppModule()
        stackNavigator = MockStackNavigator()
        vaultRepository = MockVaultRepository()
        subject = VaultCoordinator(
            appExtensionDelegate: MockAppExtensionDelegate(),
            delegate: delegate,
            masterPasswordRepromptHelper: masterPasswordRepromptHelper,
            module: module,
            services: ServiceContainer.withMocks(
                errorReporter: errorReporter,
                vaultRepository: vaultRepository,
            ),
            stackNavigator: stackNavigator,
        )
    }

    override func tearDown() {
        super.tearDown()

        delegate = nil
        errorReporter = nil
        masterPasswordRepromptHelper = nil
        module = nil
        stackNavigator = nil
        subject = nil
        vaultRepository = nil
    }

    // MARK: Tests

    /// `didCompleteLoginsImport()` dismisses the import logins flow.
    @MainActor
    func test_didCompleteLoginsImport() throws {
        subject.didCompleteLoginsImport()

        let action = try XCTUnwrap(stackNavigator.actions.last)
        XCTAssertEqual(action.type, .dismissedWithCompletionHandler)
    }

    /// `handleEvent(_:context:)` with `.switchAccount` notifies the delegate to switch to the
    /// specified account.
    @MainActor
    func test_handleEvent_switchAccount() async {
        let route = AppRoute.tab(.vault(.vaultItemSelection(.fixtureExample)))
        await subject.handleEvent(.switchAccount(
            isAutomatic: true,
            userId: "1",
            authCompletionRoute: route,
        ))

        XCTAssertTrue(delegate.switchedAccounts)
        XCTAssertEqual(delegate.switchAccountAuthCompletionRoute, route)
        XCTAssertTrue(delegate.switchAccountIsAutomatic)
        XCTAssertEqual(delegate.switchAccountUserId, "1")
    }

    /// `navigate(to:)` with `.addFolder` starts the add/edit folder coordinator and navigates
    /// to the add/edit folder view.
    @MainActor
    func test_navigateTo_addFolder() throws {
        subject.navigate(to: .addFolder)

        XCTAssertTrue(module.addEditFolderCoordinator.isStarted)
        XCTAssertEqual(module.addEditFolderCoordinator.routes, [.addEditFolder(folder: nil)])
        XCTAssertNil(module.addEditFolderCoordinator.contexts.last as? AddEditFolderDelegate)
    }

    /// `navigate(to:)` with `.addFolder` and a context passes the context along to the add/edit
    /// folder coordinator as the delegate.
    @MainActor
    func test_navigateTo_addFolder_withDelegate() throws {
        let delegate = MockAddEditFolderDelegate()
        subject.navigate(to: .addFolder, context: delegate)

        XCTAssertTrue(module.addEditFolderCoordinator.isStarted)
        XCTAssertEqual(module.addEditFolderCoordinator.routes, [.addEditFolder(folder: nil)])
        XCTAssertIdentical(
            module.addEditFolderCoordinator.contexts.last as? AddEditFolderDelegate,
            delegate,
        )
    }

    /// `navigate(to:)` with `.autofillList` replaces the stack navigator's stack with the autofill list.
    @MainActor
    func test_navigateTo_autofillList() throws {
        subject.navigate(to: .autofillList)

        let action = try XCTUnwrap(stackNavigator.actions.last)
        XCTAssertEqual(action.type, .replaced)
        XCTAssertTrue(action.view is VaultAutofillListView)
    }

    /// `navigate(to:)` with `. addAccount ` informs the delegate that the user wants to add an account.
    @MainActor
    func test_navigateTo_addAccount() throws {
        subject.navigate(to: .addAccount)

        XCTAssertTrue(delegate.addAccountTapped)
    }

    /// `navigate(to:)` with `.addItem` presents the add item view onto the stack navigator.
    @MainActor
    func test_navigateTo_addItem() throws {
        let coordinator = MockCoordinator<VaultItemRoute, VaultItemEvent>()
        module.vaultItemCoordinator = coordinator
        subject.navigate(to: .addItem(type: .login))

        waitFor(!stackNavigator.actions.isEmpty)

        let action = try XCTUnwrap(stackNavigator.actions.last)
        XCTAssertEqual(action.type, .presented)
        XCTAssertTrue(module.vaultItemCoordinator.isStarted)
        XCTAssertEqual(module.vaultItemCoordinator.routes.last, .addItem(hasPremium: true, type: .login))
    }

    /// `.navigate(to:)` with `.editItem` presents the edit item screen.
    @MainActor
    func test_navigateTo_editItem() throws {
        subject.navigate(to: .editItem(.fixture()))

        waitFor(!stackNavigator.actions.isEmpty)

        let action = try XCTUnwrap(stackNavigator.actions.last)
        XCTAssertEqual(action.type, .presented)
        XCTAssertTrue(module.vaultItemCoordinator.isStarted)
        XCTAssertEqual(module.vaultItemCoordinator.routes.last, .editItem(.fixture(), true))
    }

    /// `navigate(to:)` with `.editFolder` loads the folder and opens it for editing with its full name (a nested
    /// folder keeps its parent) and the context as the delegate.
    @MainActor
    func test_navigateTo_editFolder() throws {
        let folder = FolderView.fixture(id: "folder-1", name: "Test Parent/Test Child")
        let delegate = MockAddEditFolderDelegate()
        vaultRepository.fetchFolderResult = .success(folder)

        subject.navigate(to: .editFolder(id: "folder-1"), context: delegate)
        waitFor(!stackNavigator.actions.isEmpty)

        XCTAssertEqual(stackNavigator.actions.last?.type, .presented)
        XCTAssertTrue(module.addEditFolderCoordinator.isStarted)
        XCTAssertEqual(module.addEditFolderCoordinator.routes, [.addEditFolder(folder: folder)])
        XCTAssertIdentical(
            module.addEditFolderCoordinator.contexts.last as? AddEditFolderDelegate,
            delegate,
        )
    }

    /// `navigate(to:)` with `.editFolder` logs an error and opens nothing if the folder doesn't exist any more
    /// (never the add screen).
    @MainActor
    func test_navigateTo_editFolder_notFound() {
        vaultRepository.fetchFolderResult = .success(nil)

        subject.navigate(to: .editFolder(id: "folder-1"))
        waitFor(!errorReporter.errors.isEmpty)

        XCTAssertFalse(module.addEditFolderCoordinator.isStarted)
        XCTAssertTrue(module.addEditFolderCoordinator.routes.isEmpty)
    }

    /// `navigate(to:)` with `.editFolder` logs the error if the folder can't be loaded.
    @MainActor
    func test_navigateTo_editFolder_error() {
        vaultRepository.fetchFolderResult = .failure(BitwardenTestError.example)

        subject.navigate(to: .editFolder(id: "folder-1"))
        waitFor(!errorReporter.errors.isEmpty)

        XCTAssertEqual(errorReporter.errors as? [BitwardenTestError], [.example])
        XCTAssertFalse(module.addEditFolderCoordinator.isStarted)
    }

    /// `.navigate(to:)` with `.editItemFrom` presents the edit item screen.
    @MainActor
    func test_navigateTo_editItemFrom() throws {
        vaultRepository.fetchCipherResult = .success(.fixture())
        subject.navigate(to: .editItemFrom(id: "1"))

        waitFor(!stackNavigator.actions.isEmpty)

        let action = try XCTUnwrap(stackNavigator.actions.last)
        XCTAssertEqual(action.type, .presented)
        XCTAssertTrue(module.vaultItemCoordinator.isStarted)
        XCTAssertEqual(module.vaultItemCoordinator.routes.last, .editItem(.fixture(), true))
    }

    /// `.navigate(to:)` with `.editItemFrom` doesn't find the cipher id so it doesn't navigate there.
    @MainActor
    func test_navigateTo_editItemFromNotFound() throws {
        vaultRepository.fetchCipherResult = .success(nil)
        subject.navigate(to: .editItemFrom(id: "1"))

        XCTAssertTrue(stackNavigator.actions.isEmpty)
        XCTAssertTrue(!module.vaultItemCoordinator.isStarted)
    }

    /// `.navigate(to:)` with `.editItemFrom` throws fetching the cipher and it gets logged.
    @MainActor
    func test_navigateTo_editItemFromThrowsInternallyAndLogs() throws {
        vaultRepository.fetchCipherResult = .failure(BitwardenTestError.example)
        subject.navigate(to: .editItemFrom(id: "1"))

        waitFor(!errorReporter.errors.isEmpty)

        XCTAssertTrue(stackNavigator.actions.isEmpty)
        XCTAssertTrue(!module.vaultItemCoordinator.isStarted)
        XCTAssertEqual(errorReporter.errors as? [BitwardenTestError], [.example])
    }

    /// `navigate(to:)` with `.dismiss` dismisses the top most view presented by the stack
    /// navigator.
    @MainActor
    func test_navigate_dismiss() throws {
        subject.navigate(to: .dismiss())
        let action = try XCTUnwrap(stackNavigator.actions.last)
        XCTAssertEqual(action.type, .dismissedWithCompletionHandler)
    }

    /// `navigate(to:)` with `.dismiss` and a `DismissAction` passes the completion to
    /// the underlying dismiss call and invokes it when dismissal completes.
    @MainActor
    func test_navigate_dismiss_withDismissAction() throws {
        var completionCalled = false

        subject.navigate(to: .dismiss(DismissAction { completionCalled = true }))

        // MockStackNavigator calls the completion immediately.
        XCTAssertTrue(completionCalled)
        let action = try XCTUnwrap(stackNavigator.actions.last)
        XCTAssertEqual(action.type, .dismissedWithCompletionHandler)
    }

    /// `navigate(to:)` with `.dismiss` and a `DismissAction` passes the completion to
    /// the presented view controller's dismiss call when one is present.
    @MainActor
    func test_navigate_dismiss_withDismissAction_andPresentedViewController() {
        let mockNavController = MockUINavigationController()
        let presentedVC = MockUIViewController()
        mockNavController.presentedView = presentedVC
        subject = VaultCoordinator(
            appExtensionDelegate: MockAppExtensionDelegate(),
            delegate: delegate,
            masterPasswordRepromptHelper: masterPasswordRepromptHelper,
            module: module,
            services: ServiceContainer.withMocks(
                errorReporter: errorReporter,
                vaultRepository: vaultRepository,
            ),
            stackNavigator: mockNavController,
        )
        var completionCalled = false

        subject.navigate(to: .dismiss(DismissAction { completionCalled = true }))

        XCTAssertTrue(presentedVC.dismissCalled)
        XCTAssertNotNil(presentedVC.dismissCompletion)

        // Simulate UIKit calling the completion after animation.
        presentedVC.dismissCompletion?()
        XCTAssertTrue(completionCalled)
    }

    /// `navigate(to:)` with `.dismiss` dismisses only the presented view controller when the stack
    /// navigator has a presented view controller (e.g. a profile switcher sheet stacked on a modal).
    @MainActor
    func test_navigate_dismiss_withPresentedViewController() {
        let mockNavController = MockUINavigationController()
        let presentedVC = MockUIViewController()
        mockNavController.presentedView = presentedVC
        subject = VaultCoordinator(
            appExtensionDelegate: MockAppExtensionDelegate(),
            delegate: delegate,
            masterPasswordRepromptHelper: masterPasswordRepromptHelper,
            module: module,
            services: ServiceContainer.withMocks(
                errorReporter: errorReporter,
                vaultRepository: vaultRepository,
            ),
            stackNavigator: mockNavController,
        )

        subject.navigate(to: .dismiss())

        XCTAssertTrue(presentedVC.dismissCalled)
        XCTAssertFalse(mockNavController.dismissCalled)
    }

    /// `navigate(to:)` with `.pendingLoginRequests` (profile menu) shows the pending login requests.
    @MainActor
    func test_navigateTo_pendingLoginRequests() throws {
        subject.navigate(to: .pendingLoginRequests)
        XCTAssertEqual(delegate.switchToSettingsTabRoute, .pendingLoginRequests)
    }

    /// `navigate(to:)` with `.autofillListForGroup` pushes the vault autofill list view
    /// onto the stack navigator filtered by a group.
    @MainActor
    func test_navigateTo_autofillListForGroup() throws {
        subject.navigate(to: .autofillListForGroup(.identity))

        let action = try XCTUnwrap(stackNavigator.actions.last)
        XCTAssertEqual(action.type, .pushed)

        let view = try XCTUnwrap((action.view as? UIHostingController<VaultAutofillListView>)?.rootView)
        XCTAssertEqual(view.store.state.group, .identity)
    }

    /// `navigate(to:)` with `.flightRecorderSettings` notifies the delegate to switch to the about
    /// screen in the settings tab.
    @MainActor
    func test_navigateTo_flightRecorderSettings() throws {
        subject.navigate(to: .flightRecorderSettings)
        XCTAssertEqual(delegate.switchToSettingsTabRoute, .about)
    }

    /// `navigate(to:)` with `.group` pushes the vault group view onto the stack navigator.
    @MainActor
    func test_navigateTo_group() throws {
        subject.navigate(to: .group(.identity, filter: .allVaults))

        let action = try XCTUnwrap(stackNavigator.actions.last)
        XCTAssertEqual(action.type, .pushed)

        let view = try XCTUnwrap((action.view as? UIHostingController<VaultGroupView>)?.rootView)
        XCTAssertEqual(view.store.state.group, .identity)
        XCTAssertEqual(view.store.state.vaultFilterType, .allVaults)
    }

    /// `navigate(to:)` with `.group` and a count opens the page with that count (no cached list yet), and a repeat visit
    /// opens with the list the previous page last showed.
    @MainActor
    func test_navigateTo_group_seededFromCountThenCache() async throws {
        subject.navigate(to: .group(.login, filter: .allVaults, count: 7))
        var view = try XCTUnwrap(
            (stackNavigator.actions.last?.view as? UIHostingController<VaultGroupView>)?.rootView,
        )
        XCTAssertEqual(view.store.state.expectedItemCount, 7)
        XCTAssertEqual(view.store.state.loadingState, .loading(nil))
        XCTAssertTrue(subject.groupSectionsCache.isEmpty)

        let sections = [VaultListSection(id: "Items", items: [.fixture()], name: "Items")]
        vaultRepository.vaultListSubject.send(VaultListData(sections: sections))
        let task = Task { await view.store.perform(.appeared) }
        // An async test holds the main actor: wait by suspending, not by spinning the run loop.
        for _ in 0 ..< 500 where subject.groupSectionsCache.isEmpty {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        task.cancel()
        XCTAssertEqual(subject.groupSectionsCache[VaultGroupCacheKey(group: .login, filter: .allVaults)], sections)

        subject.navigate(to: .group(.login, filter: .allVaults))
        view = try XCTUnwrap((stackNavigator.actions.last?.view as? UIHostingController<VaultGroupView>)?.rootView)
        XCTAssertEqual(view.store.state.expectedItemCount, 1, "the count of the cached list")
        // The cached rows come with the appearance (not in the initial state: see `initialSections`).
        XCTAssertEqual(view.store.state.loadingState, .loading(nil))
        vaultRepository.vaultListSubject.send(completion: .finished)
        await view.store.perform(.appeared)
        XCTAssertEqual(view.store.state.loadingState, .data(sections))

        // Showing the vault home again (unlock, account switch) empties the cache.
        subject.navigate(to: .list)
        XCTAssertTrue(subject.groupSectionsCache.isEmpty)

        // Another filter is another page.
        subject.navigate(to: .group(.login, filter: .myVault))
        view = try XCTUnwrap((stackNavigator.actions.last?.view as? UIHostingController<VaultGroupView>)?.rootView)
        XCTAssertEqual(view.store.state.loadingState, .loading(nil))
    }

    /// `navigate(to:)` with `.importLogins` presents the import logins view onto the stack navigator.
    @MainActor
    func test_navigateTo_importLogins() throws {
        subject.navigate(to: .importLogins)

        let action = try XCTUnwrap(stackNavigator.actions.last)
        XCTAssertEqual(action.type, .presented)
        XCTAssertTrue(action.view is UINavigationController)
        XCTAssertTrue(module.importLoginsCoordinator.isStarted)
        XCTAssertEqual(module.importLoginsCoordinator.routes.last, .importLogins(.vault))
    }

    /// `navigate(to:)` with `.importCXF` presents the import view for Credential Exchange onto the stack navigator.
    @MainActor
    func test_navigateTo_importCXF() throws {
        subject.navigate(
            to: .importCXF(
                .importCredentials(
                    credentialImportToken: UUID(
                        uuidString: "e8f3b381-aac2-4379-87fe-14fac61079ec",
                    )!,
                ),
            ),
        )

        let action = try XCTUnwrap(stackNavigator.actions.last)
        XCTAssertEqual(action.type, .presented)
        XCTAssertTrue(action.view is UINavigationController)
        XCTAssertTrue(module.importCXFCoordinator.isStarted)
        XCTAssertEqual(
            module.importCXFCoordinator.routes.last,
            .importCredentials(
                credentialImportToken: UUID(
                    uuidString: "e8f3b381-aac2-4379-87fe-14fac61079ec",
                )!,
            ),
        )
    }

    /// `navigate(to:)` with `.list` pushes the vault list view onto the stack navigator.
    @MainActor
    func test_navigateTo_list_withoutPresented() throws {
        XCTAssertFalse(stackNavigator.isPresenting)
        subject.navigate(to: .list)

        let action = try XCTUnwrap(stackNavigator.actions.last)
        XCTAssertEqual(action.type, .replaced)
        XCTAssertTrue(action.view is VaultListView)
        XCTAssertEqual(errorReporter.errors.last as? WindowSceneError, WindowSceneError.nullWindowScene)
    }

    /// `navigate(to:)` with `.lockVault` navigates the user to the login view.
    @MainActor
    func test_navigateTo_lockVault() throws {
        let task = Task {
            await subject.handleEvent(.lockVault(userId: "123"))
        }
        waitFor(delegate.lockVaultId == "123")
        task.cancel()
        XCTAssertFalse(delegate.hasManuallyLocked)
    }

    /// `navigate(to:)` with `.lockVault` calls the delegate to handle locking the vault manually.
    @MainActor
    func test_navigateTo_lockVaultManually() throws {
        let task = Task {
            await subject.handleEvent(.lockVault(userId: "123", isManuallyLocking: true))
        }
        waitFor(delegate.lockVaultId == "123")
        task.cancel()
        XCTAssertTrue(delegate.hasManuallyLocked)
    }

    /// `navigate(to:)` with `.loginRequest` calls the delegate method.
    @MainActor
    func test_navigateTo_loginRequest() {
        subject.navigate(to: .loginRequest(.fixture()))
        XCTAssertEqual(delegate.presentLoginRequestRequest, .fixture())
    }

    /// `navigate(to:)` with `.logout` informs the delegate that the user logged out.
    @MainActor
    func test_navigateTo_logout() throws {
        let task = Task {
            await subject.handleEvent(.logout(userId: "123", userInitiated: true))
        }

        waitFor(delegate.logoutTapped)
        task.cancel()
        let userInitiated = try XCTUnwrap(delegate.userInitiated)
        XCTAssertTrue(userInitiated)
    }

    /// `navigate(to:)` with `.logout` informs the delegate that the user logged out.
    @MainActor
    func test_navigateTo_logout_systemInitiated() throws {
        let task = Task {
            await subject.handleEvent(.logout(userId: "123", userInitiated: false))
        }

        waitFor(delegate.logoutTapped)
        task.cancel()
        let userInitiated = try XCTUnwrap(delegate.userInitiated)
        XCTAssertFalse(userInitiated)
    }

    /// `navigate(to:)` with `.switchAccount(userId:, isUnlocked: isUnlocked)`calls the associated delegate method.
    @MainActor
    func test_navigateTo_switchAccount() throws {
        subject.navigate(to: .switchAccount(userId: "123"))

        XCTAssertEqual(delegate.accountTapped, ["123"])
    }

    /// `.navigate(to:)` with `.vaultItemSelection` presents the vault item selection screen.
    @MainActor
    func test_navigateTo_vaultItemSelection() throws {
        subject.navigate(to: .vaultItemSelection(.fixtureExample))

        let action = try XCTUnwrap(stackNavigator.actions.first(where: { $0.type == .presented }))
        XCTAssertTrue(action.view is VaultItemSelectionView)
        XCTAssertEqual(action.embedInNavigationController, true)
    }

    /// `.navigate(to:)` with `.viewItem` presents the view item screen.
    @MainActor
    func test_navigateTo_viewItem() throws {
        subject.navigate(to: .viewItem(id: "id"))

        waitFor { !stackNavigator.actions.isEmpty }

        let action = try XCTUnwrap(stackNavigator.actions.last)
        XCTAssertEqual(action.type, .presented)
        XCTAssertTrue(module.vaultItemCoordinator.isStarted)
        XCTAssertEqual(module.vaultItemCoordinator.routes.last, .viewItem(id: "id"))

        XCTAssertEqual(masterPasswordRepromptHelper.repromptForMasterPasswordCipherId, "id")
    }

    /// `.navigate(to:)` with `.viewItem` presents the view item screen.
    @MainActor
    func test_navigateTo_viewItem_masterPasswordRepromptCheckCompleted() throws {
        subject.navigate(to: .viewItem(id: "id", masterPasswordRepromptCheckCompleted: true))

        waitFor { !stackNavigator.actions.isEmpty }

        let action = try XCTUnwrap(stackNavigator.actions.last)
        XCTAssertEqual(action.type, .presented)
        XCTAssertTrue(module.vaultItemCoordinator.isStarted)
        XCTAssertEqual(module.vaultItemCoordinator.routes.last, .viewItem(id: "id"))

        // If the reprompt check has already been done before navigating, it doesn't need to be done again.
        XCTAssertNil(masterPasswordRepromptHelper.repromptForMasterPasswordCipherId)
    }

    /// Opening an item records it as "Recently used" of the active account once its screen is shown.
    @MainActor
    func test_navigateTo_viewItem_recordsRecentlyUsed() async throws {
        let stateService = MockStateService()
        stateService.activeAccount = .fixture(profile: .fixture(userId: "1"))
        stateService.recentlyUsedCipherIdsByUserId["1"] = ["older"]
        subject = VaultCoordinator(
            appExtensionDelegate: MockAppExtensionDelegate(),
            delegate: delegate,
            masterPasswordRepromptHelper: masterPasswordRepromptHelper,
            module: module,
            services: ServiceContainer.withMocks(
                errorReporter: errorReporter,
                stateService: stateService,
                vaultRepository: vaultRepository,
            ),
            stackNavigator: stackNavigator,
        )

        subject.navigate(to: .viewItem(id: "id", masterPasswordRepromptCheckCompleted: true))

        try await waitForAsync { stateService.recentlyUsedCipherIdsByUserId["1"] == ["id", "older"] }
        XCTAssertEqual(stackNavigator.actions.last?.type, .presented)
    }

    /// An item opened in an app extension (AutoFill) is not recorded as "Recently used".
    @MainActor
    func test_navigateTo_viewItem_inExtension_doesNotRecordRecentlyUsed() async throws {
        let stateService = MockStateService()
        stateService.activeAccount = .fixture(profile: .fixture(userId: "1"))
        let appExtensionDelegate = MockAppExtensionDelegate()
        appExtensionDelegate.isInAppExtension = true
        subject = VaultCoordinator(
            appExtensionDelegate: appExtensionDelegate,
            delegate: delegate,
            masterPasswordRepromptHelper: masterPasswordRepromptHelper,
            module: module,
            services: ServiceContainer.withMocks(
                errorReporter: errorReporter,
                stateService: stateService,
                vaultRepository: vaultRepository,
            ),
            stackNavigator: stackNavigator,
        )

        subject.navigate(to: .viewItem(id: "id", masterPasswordRepromptCheckCompleted: true))

        try await waitForAsync { !self.stackNavigator.actions.isEmpty }
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertNil(stateService.recentlyUsedCipherIdsByUserId["1"])
    }

    /// A lock (cache cleared) while the item is being preloaded: the item is not opened afterwards.
    @MainActor
    func test_navigateTo_viewItem_clearedDuringPreload_doesNotPresent() async throws {
        ViewItemPreloadCache.clear()
        vaultRepository.fetchCipherResult = .success(.fixture(id: "id"))
        vaultRepository.fetchCipherDelay = 3
        subject.navigate(to: .viewItem(id: "id", masterPasswordRepromptCheckCompleted: true))
        try await waitForAsync { ViewItemPreloadCache.inFlightCount == 1 }
        ViewItemPreloadCache.clear()
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertTrue(stackNavigator.actions.isEmpty, "no item sheet after the lock")
        XCTAssertFalse(module.vaultItemCoordinator.isStarted)
        XCTAssertNil(ViewItemPreloadCache.take(id: "id"))
    }

    /// `navigate(to:)` with `.viewProfileSwitcher` opens the profile switcher.
    @MainActor
    func test_navigate_viewProfileSwitcher() throws {
        let handler = MockProfileSwitcherHandler()
        subject.navigate(to: .viewProfileSwitcher, context: handler)

        XCTAssertEqual(stackNavigator.actions.last?.type, .presented)
        XCTAssertTrue(stackNavigator.actions.last?.view is UINavigationController)
    }

    /// `navigate(to:)` with `.viewProfileSwitcher` does not open the profile switcher if there isn't a handler.
    @MainActor
    func test_navigate_viewProfileSwitcher_noHandler() throws {
        subject.navigate(to: .viewProfileSwitcher, context: nil)

        XCTAssertTrue(stackNavigator.actions.isEmpty)
    }

    /// `showLoadingOverlay()` and `hideLoadingOverlay()` can be used to show and hide the loading overlay.
    @MainActor
    func test_show_hide_loadingOverlay() throws {
        stackNavigator.rootViewController = UIViewController()
        try setKeyWindowRoot(viewController: XCTUnwrap(stackNavigator.rootViewController))

        XCTAssertNil(window.viewWithTag(LoadingOverlayDisplayHelper.overlayViewTag))

        subject.showLoadingOverlay(LoadingOverlayState(title: "Loading..."))
        XCTAssertNotNil(window.viewWithTag(LoadingOverlayDisplayHelper.overlayViewTag))

        subject.hideLoadingOverlay()
        waitFor { window.viewWithTag(LoadingOverlayDisplayHelper.overlayViewTag) == nil }
        XCTAssertNil(window.viewWithTag(LoadingOverlayDisplayHelper.overlayViewTag))
    }

    /// `start()` has no effect.
    @MainActor
    func test_start() {
        subject.start()

        XCTAssertTrue(stackNavigator.actions.isEmpty)
    }
} // swiftlint:disable:this file_length
