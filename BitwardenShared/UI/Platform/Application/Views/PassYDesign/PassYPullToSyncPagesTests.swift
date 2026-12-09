import BitwardenKit
import BitwardenKitMocks
import BitwardenResources
import BitwardenSdk
import SwiftUI
import TestHelpers
import XCTest

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - PassYPullToSyncPagesTests

/// Every page that shows vault data has a refresh control that asks its processor to sync, and none starts by itself.
class PassYPullToSyncPagesTests: BitwardenTestCase {
    // MARK: Properties

    /// A window of the app's scene: SwiftUI lays out lists only there.
    private var hostWindow: UIWindow?

    // MARK: Setup and Teardown

    @MainActor
    override func tearDown() async throws {
        try await super.tearDown()
        hostWindow?.isHidden = true
        hostWindow = nil
    }

    // MARK: Tests

    @MainActor
    func test_vaultHome() throws {
        for sections in [[], items()] {
            let processor = MockProcessor<VaultListState, VaultListAction, VaultListEffect>(
                state: VaultListState(loadingState: .data(sections)),
            )
            try assertPullToSync(
                VaultListView(store: Store(processor: processor), timeProvider: MockTimeProvider(.mockTime(Date()))),
                processor: processor,
                isSync: { if case .refreshVault = $0 { true } else { false } },
            )
        }
    }

    /// The home page goes from loading to its items, as after unlocking, without a refresh control starting.
    @MainActor
    func test_vaultHome_doesNotRefreshByItselfWhileLoading() throws {
        let processor = MockProcessor<VaultListState, VaultListAction, VaultListEffect>(
            state: VaultListState(loadingState: .loading(nil)),
        )
        let view = VaultListView(store: Store(processor: processor), timeProvider: MockTimeProvider(.mockTime(Date())))
        let controller = UINavigationController(rootViewController: UIHostingController(rootView: view))
        try host(controller)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))

        processor.state.loadingState = .data(items())
        eventually { !self.refreshControls(in: controller.view).isEmpty }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 2))

        XCTAssertFalse(refreshControls(in: controller.view).contains(where: \.isRefreshing))
        XCTAssertFalse(processor.effects.contains { if case .refreshVault = $0 { true } else { false } })
    }

    /// A pull whose sync ends at once still shows the spinner for the minimum time.
    @MainActor
    func test_spinnerStaysAfterAQuickSync() throws {
        let processor = MockProcessor<VaultListState, VaultListAction, VaultListEffect>(
            state: VaultListState(loadingState: .data(items())),
        )
        let view = VaultListView(store: Store(processor: processor), timeProvider: MockTimeProvider(.mockTime(Date())))
        let controller = UIHostingController(rootView: NavigationStack { view })
        try host(controller)
        eventually { !self.refreshControls(in: controller.view).isEmpty }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
        let control = try XCTUnwrap(refreshControls(in: controller.view).first)

        control.beginRefreshing()
        control.sendActions(for: .valueChanged)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))

        XCTAssertTrue(processor.effects.contains { if case .refreshVault = $0 { true } else { false } })
        XCTAssertTrue(control.isRefreshing)
        eventually { !control.isRefreshing }
    }

    @MainActor
    func test_vaultGroup() throws {
        for sections in [[], items()] {
            let processor = MockProcessor<VaultGroupState, VaultGroupAction, VaultGroupEffect>(
                state: VaultGroupState(
                    loadingState: .data(sections),
                    searchVaultFilterType: .allVaults,
                    vaultFilterType: .allVaults,
                ),
            )
            try assertPullToSync(
                VaultGroupView(store: Store(processor: processor), timeProvider: MockTimeProvider(.mockTime(Date()))),
                processor: processor,
                isSync: { if case .refresh = $0 { true } else { false } },
            )
        }
    }

    @MainActor
    func test_autofillList() throws {
        for sections in [[], items()] {
            for isInsertingText in [false, true] {
                let processor = MockProcessor<VaultAutofillListState, VaultAutofillListAction, VaultAutofillListEffect>(
                    state: VaultAutofillListState(
                        isAutofillingTextToInsertList: isInsertingText,
                        loadingState: .data(sections),
                    ),
                )
                try assertPullToSync(
                    VaultAutofillListView(
                        store: Store(processor: processor),
                        timeProvider: MockTimeProvider(.mockTime(Date())),
                    ),
                    processor: processor,
                    isSync: { $0 == .refresh },
                )
            }
        }
    }

    @MainActor
    func test_itemSelection() throws {
        for sections in [[], items()] {
            var state = VaultItemSelectionState(
                iconBaseURL: nil,
                totpKeyModel: .fixtureExample,
            )
            state.vaultListSections = sections
            let processor = MockProcessor<VaultItemSelectionState, VaultItemSelectionAction, VaultItemSelectionEffect>(
                state: state,
            )
            try assertPullToSync(
                VaultItemSelectionView(store: Store(processor: processor)),
                processor: processor,
                isSync: { $0 == .refresh },
            )
        }
    }

    @MainActor
    func test_viewItem() throws {
        let state = try XCTUnwrap(ViewItemState(cipherView: .loginFixture(), hasPremium: true, iconBaseURL: nil))
        let processor = MockProcessor<ViewItemState, ViewItemAction, ViewItemEffect>(state: state)
        try assertPullToSync(
            ViewItemView(store: Store(processor: processor), timeProvider: MockTimeProvider(.mockTime(Date()))),
            processor: processor,
            isSync: { $0 == .refresh },
        )
    }

    @MainActor
    func test_folders() throws {
        for folders in [[], [FolderView.fixture()]] {
            let processor = MockProcessor<FoldersState, FoldersAction, FoldersEffect>(
                state: FoldersState(folders: folders),
            )
            try assertPullToSync(
                FoldersView(store: Store(processor: processor)),
                processor: processor,
                isSync: { if case .refresh = $0 { true } else { false } },
            )
        }
    }

    // MARK: Private

    private func items() -> [VaultListSection] {
        [VaultListSection(
            id: "Items",
            items: [VaultListItem(cipherListView: .fixture(id: "1", login: .fixture(), name: "Example"))!],
            name: "Items",
        )]
    }

    /// Hosts the view, checks that nothing syncs by itself, then triggers each refresh control.
    @MainActor
    private func assertPullToSync<State, Action, Effect>(
        _ view: some View,
        processor: MockProcessor<State, Action, Effect>,
        isSync: @escaping (Effect) -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line,
    ) throws {
        let controller = UIHostingController(rootView: NavigationStack { view })
        try host(controller)
        eventually { !self.refreshControls(in: controller.view).isEmpty }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))

        let controls = refreshControls(in: controller.view)
        XCTAssertFalse(controls.isEmpty, "no refresh control", file: file, line: line)
        XCTAssertFalse(controls.contains(where: \.isRefreshing), "refreshing by itself", file: file, line: line)
        XCTAssertFalse(processor.effects.contains(where: isSync), "synced by itself", file: file, line: line)

        for (index, control) in controls.enumerated() {
            let before = processor.effects.filter(isSync).count
            control.sendActions(for: .valueChanged)
            eventually { processor.effects.filter(isSync).count > before }
            let after = processor.effects.filter(isSync).count
            XCTAssertGreaterThan(after, before, "control \(index) does not sync", file: file, line: line)
        }
    }

    /// Waits for a condition with a generous limit: the default 10 s ran out once on a loaded machine (hosting a
    /// SwiftUI list in a window and the refresh control's first layout are slow when many simulators run).
    @MainActor
    private func eventually(
        _ condition: () -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line,
    ) {
        waitFor(condition, timeout: 60, file: file, line: line)
    }

    /// Shows the controller in a window of the app's scene.
    @MainActor
    private func host(_ controller: UIViewController) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        hostWindow?.isHidden = true
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        hostWindow = window
    }

    @MainActor
    private func refreshControls(in view: UIView) -> [UIRefreshControl] {
        let own = (view as? UIScrollView)?.refreshControl.map { [$0] } ?? []
        return own + view.subviews.flatMap { refreshControls(in: $0) }
    }
}
