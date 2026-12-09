import BitwardenKit
import BitwardenKitMocks
import BitwardenSdk
import SwiftUI
import XCTest

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - VaultListPerfTests

/// Unit-level responsiveness measurements of the vault home with a 2000 item vault (the real UI numbers come from
/// `PassYPerfTests` in the UI test target). The view is hosted in a hostWindow; every measurement forces layout, so the
/// SwiftUI bodies really run. The printed `PERF unit ...` lines are the before/after record in the README.
///
/// The counters are deterministic (row bodies evaluated, child stores created), the milliseconds are not.
final class VaultListPerfTests: BitwardenTestCase {
    // MARK: Properties

    var processor: MockProcessor<VaultListState, VaultListAction, VaultListEffect>!
    var hostWindow: UIWindow!

    // MARK: Setup & Teardown

    @MainActor
    override func setUp() async throws {
        try await super.setUp()
        processor = MockProcessor(state: VaultListState(itemTypesUserCanCreate: CipherType.canCreateCases))
        let view = VaultListView(
            store: Store(processor: processor),
            timeProvider: MockTimeProvider(.mockTime(Date(year: 2023, month: 12, day: 31))),
        )
        let navigation = UINavigationController(rootViewController: UIHostingController(rootView: view))
        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            hostWindow = UIWindow(windowScene: scene)
            hostWindow.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        } else {
            hostWindow = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        }
        hostWindow.rootViewController = navigation
        hostWindow.makeKeyAndVisible()
        settle()
    }

    @MainActor
    override func tearDown() async throws {
        try await super.tearDown()
        hostWindow.isHidden = true
        hostWindow = nil
        processor = nil
    }

    // MARK: Helpers

    /// A vault with category tiles, a few folders and `count` logins in "No folder".
    @MainActor
    func sections(count: Int) -> [VaultListSection] {
        let tiles = [
            VaultListItem.fixtureGroup(id: "tile-login", group: .login, count: count),
            VaultListItem.fixtureGroup(id: "tile-card", group: .card, count: 0),
            VaultListItem.fixtureGroup(id: "tile-trash", group: .trash, count: 0),
        ]
        let folders = (0 ..< 5).map {
            VaultListItem.fixtureGroup(id: "folder-\($0)", group: .folder(id: "f\($0)", name: "Folder \($0)"), count: 10)
        }
        let items = (0 ..< count).map { index in
            VaultListItem.fixture(cipherListView: .fixture(
                id: "id-\(index)",
                name: "Perf Item \(String(format: "%04d", index))",
                subtitle: "user\(index)@example.test",
            ))
        }
        return [
            VaultListSection(id: "Types", items: tiles, name: "Types"),
            VaultListSection(id: "Folders", items: folders, name: "Folders"),
            VaultListSection(id: "NoFolder", items: items, name: "No Folder"),
        ]
    }

    /// Lets SwiftUI commit and forces layout so that all pending bodies are evaluated.
    @MainActor
    func settle() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        hostWindow.layoutIfNeeded()
        // Drawing the hierarchy makes SwiftUI realize the visible rows (a hosted window is not rendered otherwise).
        _ = UIGraphicsImageRenderer(bounds: hostWindow.bounds).image { _ in
            hostWindow.drawHierarchy(in: hostWindow.bounds, afterScreenUpdates: true)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        hostWindow.layoutIfNeeded()
    }

    /// Runs `block`, then returns the elapsed milliseconds and the counter deltas. `rowBodies` counts cell bodies,
    /// `rowBuilds` the rows the list builders created (before ui-r8 each of them also created a child store).
    @MainActor
    func measureBlock(_ block: () -> Void) -> Result {
        let bodiesBefore = PassYPerf.cellBodyCount + PassYPerf.rowBodyCount
        let buildsBefore = PassYPerf.rowBuildCount
        let storesBefore = StorePerfCounters.childStores
        let start = CFAbsoluteTimeGetCurrent()
        let cpuStart = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        block()
        settle()
        let elapsed = (CFAbsoluteTimeGetCurrent() - start) * 1000
        let cpu = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - cpuStart) / 1_000_000
        return Result(
            milliseconds: elapsed,
            mainThreadCPUMilliseconds: cpu,
            rowBodies: PassYPerf.cellBodyCount + PassYPerf.rowBodyCount - bodiesBefore,
            rowBuilds: PassYPerf.rowBuildCount - buildsBefore,
            childStores: StorePerfCounters.childStores - storesBefore,
        )
    }

    struct Result {
        let milliseconds: Double
        /// CPU time of the main thread (stable under machine load; the wall clock is not).
        let mainThreadCPUMilliseconds: Double
        let rowBodies: Int
        let rowBuilds: Int
        let childStores: Int
    }

    func report(_ name: String, _ result: Result) {
        print("PERF unit \(name) ms=\(String(format: "%.1f", result.milliseconds)) cpuMs=\(String(format: "%.1f", result.mainThreadCPUMilliseconds)) "
            + "rowBodies=\(result.rowBodies) rowBuilds=\(result.rowBuilds) childStores=\(result.childStores)")
    }

    /// The visible cells of the hosted list (proves that rows really render).
    @MainActor
    var visibleCellCount: Int {
        func find(_ view: UIView) -> UICollectionView? {
            if let collection = view as? UICollectionView { return collection }
            for sub in view.subviews { if let found = find(sub) { return found } }
            return nil
        }
        func findTable(_ view: UIView) -> UITableView? {
            if let table = view as? UITableView { return table }
            for sub in view.subviews { if let found = findTable(sub) { return found } }
            return nil
        }
        if let collection = find(hostWindow) { return collection.visibleCells.count }
        if let table = findTable(hostWindow) { return table.visibleCells.count }
        return -1
    }

    /// Prints the view tree (class names) for diagnosis.
    @MainActor
    func dumpTree(_ view: UIView, _ depth: Int = 0, _ lines: inout [String]) {
        guard depth < 9 else { return }
        lines.append(String(repeating: " ", count: depth) + String(describing: type(of: view)))
        for sub in view.subviews { dumpTree(sub, depth + 1, &lines) }
    }

    // MARK: Tests

    /// First layout after the 2000 item list arrived.
    @MainActor
    func test_perf_listLoad_2000() throws {
        let data = sections(count: 2000)
        let result = measureBlock { processor.state.loadingState = .data(data) }
        report("listLoad2000", result)
        print("PERF unit listLoad2000 visibleCells=\(visibleCellCount)")
        var lines: [String] = []
        dumpTree(hostWindow, 0, &lines)
        print("PERF tree " + lines.prefix(60).joined(separator: " | "))
        try XCTSkipIf(visibleCellCount < 0, "the host has no window scene: the list is not rendered, nothing to measure")
        XCTAssertGreaterThan(visibleCellCount, 3, "the list renders rows")
    }

    /// The rows are built lazily: the number of row builds follows the visible cells, not the number of items (before
    /// the fix every row was built twice, 4,010 builds for 2,000 items, because the `ForEach` closure of the home list
    /// returned conditional content).
    @MainActor
    func test_listLoad_buildsFollowVisibleRows() throws {
        let small = measureBlock { processor.state.loadingState = .data(sections(count: 200)) }
        try XCTSkipIf(visibleCellCount < 0, "the host has no window scene: the list is not rendered, nothing to measure")
        XCTAssertGreaterThan(small.rowBuilds, 0, "the list renders rows")
        let large = measureBlock { processor.state.loadingState = .data(sections(count: 2000)) }
        report("listBuilds200", small)
        report("listBuilds2000", large)

        XCTAssertLessThan(small.rowBuilds, 150, "200 items: only about the visible rows are built")
        XCTAssertLessThan(large.rowBuilds, 150, "2000 items: still only about the visible rows")
        XCTAssertLessThan(large.rowBuilds - small.rowBuilds, 60, "ten times the items, no more row builds")
    }

    /// Same for a group page (a folder, a type): the rows are built for the visible cells only.
    @MainActor
    func test_groupListLoad_buildsFollowVisibleRows() throws {
        let groupProcessor = MockProcessor<VaultGroupState, VaultGroupAction, VaultGroupEffect>(
            state: VaultGroupState(loadingState: .loading(nil), searchVaultFilterType: .allVaults, vaultFilterType: .allVaults),
        )
        let view = VaultGroupView(
            store: Store(processor: groupProcessor),
            timeProvider: MockTimeProvider(.mockTime(Date(year: 2023, month: 12, day: 31))),
        )
        hostWindow.isHidden = true
        hostWindow.rootViewController = UINavigationController(rootViewController: UIHostingController(rootView: view))
        hostWindow.makeKeyAndVisible()
        settle()

        func items(_ count: Int) -> [VaultListSection] {
            [VaultListSection(
                id: "items",
                items: (0 ..< count).map { index in
                    VaultListItem.fixture(cipherListView: .fixture(
                        id: "id-\(index)",
                        name: "Perf Item \(String(format: "%04d", index))",
                        subtitle: "user\(index)@example.test",
                    ))
                },
                name: "",
            )]
        }

        let small = measureBlock { groupProcessor.state.loadingState = .data(items(200)) }
        try XCTSkipIf(visibleCellCount < 0, "the host has no window scene: the list is not rendered, nothing to measure")
        XCTAssertGreaterThan(small.rowBuilds, 0, "the list renders rows")
        let large = measureBlock { groupProcessor.state.loadingState = .data(items(2000)) }
        report("groupBuilds200", small)
        report("groupBuilds2000", large)

        XCTAssertLessThan(small.rowBuilds, 150)
        XCTAssertLessThan(large.rowBuilds, 150)
        XCTAssertLessThan(large.rowBuilds - small.rowBuilds, 60)
    }

    /// Control: 30 settle passes without any state change (the fixed cost of the harness itself).
    @MainActor
    func test_perf_control_noChange_2000() {
        processor.state.loadingState = .data(sections(count: 2000))
        // Warm-up: environment values (safe area, text size) are still settling right after the first layout and
        // re-evaluate the list once; the churn below must not.
        for _ in 0 ..< 6 { settle() }
        let result = measureBlock {
            for _ in 0 ..< 30 { settle() }
        }
        report("controlNoChange30x2000", result)
    }

    /// 30 changes of state that has nothing to do with the rows (toast on/off): the rows must not be rebuilt.
    @MainActor
    func test_perf_unrelatedStateChurn_2000() {
        processor.state.loadingState = .data(sections(count: 2000))
        // Warm-up: environment values (safe area, text size) are still settling right after the first layout and
        // re-evaluate the list once; the churn below must not.
        for _ in 0 ..< 6 { settle() }
        let result = measureBlock {
            for index in 0 ..< 30 {
                processor.state.toast = index.isMultiple(of: 2) ? Toast(title: "T\(index)") : nil
                settle()
            }
        }
        report("unrelatedChurn30x2000", result)
    }

    /// Typing 14 characters: every keystroke changes the search text in the state.
    @MainActor
    func test_perf_searchTextChurn_2000() {
        processor.state.loadingState = .data(sections(count: 2000))
        // Warm-up: environment values (safe area, text size) are still settling right after the first layout and
        // re-evaluate the list once; the churn below must not.
        for _ in 0 ..< 6 { settle() }
        let text = Array("Perf Item 1999")
        let result = measureBlock {
            for index in 1 ... text.count {
                processor.state.searchText = String(text[0 ..< index])
                settle()
            }
        }
        report("searchTextChurn14x2000", result)
    }

    /// ui-r8 invariants (counters, no time thresholds): unrelated state changes neither build rows again nor create
    /// child stores; typing builds rows only for the search results.
    ///
    /// The bounds follow the number of rows on screen, never the number of items. An unrelated change may evaluate
    /// the rows on screen again (whether SwiftUI does depends on its layout state in the process: 10 changes cost
    /// 100 row builds and 200 row bodies in a fresh process, 0 and 0 after other tests had run), but never one more
    /// than the visible ones. A list that is not lazy builds every row of the 2,000 item vault on every change
    /// (20,050 row builds for 10 changes), which no bound that follows the screen allows.
    @MainActor
    func test_unrelatedChanges_doNotRebuildRows() throws {
        processor.state.loadingState = .data(sections(count: 2000))
        // The list must be on screen before anything is counted, or a list that never rendered passes this test
        // with 0 builds (a rendered list is what the display link of a busy simulator does not always give in time).
        try XCTSkipIf(UIApplication.shared.connectedScenes.isEmpty, "the host has no window scene: the list is not rendered, nothing to measure")
        guard waitForRender(of: hostWindow, failureMessage: "the vault list did not render", until: { visibleCellCount > 3 })
        else { return }
        // Warm-up: environment values (safe area, text size) are still settling right after the first layout and
        // re-evaluate the list once; the churn below must not.
        for _ in 0 ..< 6 { settle() }
        let visibleRows = visibleCellCount
        let changes = 10
        let result = measureBlock {
            for index in 0 ..< changes {
                processor.state.toast = index.isMultiple(of: 2) ? Toast(title: "T\(index)") : nil
                settle()
            }
        }
        // The rows on screen, plus the two just outside of them that a list keeps ready.
        let rowsPerChange = visibleRows + 2
        XCTAssertLessThanOrEqual(result.childStores, changes, "at most the filter row's store per change, none per row")
        XCTAssertLessThanOrEqual(result.rowBuilds, changes * rowsPerChange, "only the visible rows are built per change")
        XCTAssertLessThanOrEqual(result.rowBodies, changes * 2 * rowsPerChange, "row and cell body of a visible row at most")
    }
}
