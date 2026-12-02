import BitwardenKit
import BitwardenKitMocks
import BitwardenResources
import TestHelpers
import XCTest

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - PassYPullToSyncTests

class PassYPullToSyncTests: BitwardenTestCase {
    // MARK: Properties

    var errorReporter: MockErrorReporter!
    var stateService: MockStateService!

    // MARK: Setup and Teardown

    override func setUp() {
        super.setUp()
        errorReporter = MockErrorReporter()
        stateService = MockStateService()
        stateService.activeAccount = .fixture()
        stateService.isAuthenticated["1"] = true
    }

    override func tearDown() {
        super.tearDown()
        errorReporter = nil
        stateService = nil
    }

    // MARK: Tests

    /// `run(limit:_:)` returns as soon as a quick sync finished.
    @MainActor
    func test_run_returnsWhenFinished() async {
        var finished = false

        await PassYPullToSync.run(minimum: .zero, limit: .seconds(60)) { finished = true }

        XCTAssertTrue(finished)
    }

    /// `run(limit:_:)` returns after the limit while a slow sync goes on, and the sync still finishes.
    @MainActor
    func test_run_returnsAfterLimitAndKeepsSyncing() async {
        let (gate, release) = AsyncStream<Void>.makeStream()
        let done = expectation(description: "sync finished")
        var finished = false
        var wasCancelled = false

        await PassYPullToSync.run(minimum: .zero, limit: .milliseconds(50)) {
            for await _ in gate {}
            wasCancelled = Task.isCancelled
            finished = true
            done.fulfill()
        }
        XCTAssertFalse(finished)

        release.finish()
        await fulfillment(of: [done], timeout: 10)
        XCTAssertFalse(wasCancelled)
    }

    /// `run(minimum:limit:_:)` keeps waiting for the minimum time after a sync that ended at once.
    @MainActor
    func test_run_waitsForMinimum() async {
        let clock = ContinuousClock()
        let start = clock.now

        await PassYPullToSync.run(minimum: .milliseconds(300), limit: .seconds(60)) {}

        XCTAssertGreaterThanOrEqual(start.duration(to: clock.now), .milliseconds(300))
    }

    /// `run(minimum:limit:_:)` never waits longer for the minimum than for the limit.
    @MainActor
    func test_run_limitWinsOverMinimum() async {
        let clock = ContinuousClock()
        let start = clock.now

        await PassYPullToSync.run(minimum: .seconds(60), limit: .milliseconds(50)) {}

        XCTAssertLessThan(start.duration(to: clock.now), .seconds(30))
    }

    /// A cancelled sync is silent.
    @MainActor
    func test_sync_cancelled() async {
        for error in [CancellationError(), URLError(.cancelled)] as [Error] {
            let result = await sync(throwing: error)

            XCTAssertNil(result.note)
            XCTAssertNil(result.error)
        }
        XCTAssertTrue(errorReporter.errors.isEmpty)
    }

    /// An unreachable server is a short note.
    @MainActor
    func test_sync_serverUnreachable() async {
        let result = await sync(throwing: URLError(.cannotConnectToHost))

        XCTAssertEqual(result.note, Toast(title: Localizations.serverNotReachableShowingSavedItems))
        XCTAssertNil(result.error)
    }

    /// An account without a session is a short note.
    @MainActor
    func test_sync_notSignedIn() async {
        stateService.isAuthenticated["1"] = false

        let result = await sync(throwing: BitwardenTestError.example)

        XCTAssertEqual(result.note, Toast(title: Localizations.notLoggedInShowingOfflineCopy))
        XCTAssertNil(result.error)
    }

    /// Other failures are reported as errors.
    @MainActor
    func test_sync_otherError() async {
        let result = await sync(throwing: BitwardenTestError.example)

        XCTAssertNil(result.note)
        XCTAssertEqual(result.error as? BitwardenTestError, .example)
        XCTAssertEqual(errorReporter.errors.last as? BitwardenTestError, .example)
    }

    // MARK: Private

    /// Runs a sync that fails with `error` and returns what would be shown.
    @MainActor
    private func sync(throwing error: Error) async -> (note: Toast?, error: Error?) {
        var note: Toast?
        var shown: Error?
        await PassYPullToSync.sync(
            errorReporter: errorReporter,
            stateService: stateService,
            fetch: { throw error },
            showNote: { note = $0 },
            showError: { shown = $0 },
        )
        return (note, shown)
    }
}
