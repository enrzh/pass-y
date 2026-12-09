import BitwardenKit
import BitwardenResources
import SwiftUI

// MARK: - PassYPullToSync

/// Drag down to sync, on every page that shows vault data.
///
/// The system spinner stays for as long as the refresh action runs, and a sync can take minutes on a bad connection
/// (that is why the vault home once lost its refresh control). The action therefore waits only briefly and leaves the
/// sync running, which also keeps the sync alive when a list is rebuilt while new rows arrive. A sync with nothing to
/// fetch ends at once, so the spinner also stays for a minimum time to show that the pull was taken.
///
@MainActor
enum PassYPullToSync {
    /// The shortest time the spinner stays.
    static let minimumSpinnerTime: Duration = .seconds(1)

    /// The longest time the spinner stays.
    static let maximumSpinnerTime: Duration = .seconds(4)

    /// Starts a sync and returns when it finished or after `limit`, whichever comes first, but not before `minimum`
    /// has passed.
    ///
    /// - Parameters:
    ///   - minimum: The shortest time to wait, counted from the start. A shorter `limit` wins.
    ///   - limit: The longest time to wait for the sync.
    ///   - sync: The sync to run. It is not cancelled when this method returns.
    ///
    static func run(
        minimum: Duration = minimumSpinnerTime,
        limit: Duration = maximumSpinnerTime,
        _ sync: @escaping @MainActor @Sendable () async -> Void,
    ) async {
        await run(clock: ContinuousClock(), minimum: minimum, limit: limit, sync)
    }

    /// `run(minimum:limit:_:)` on a given clock (tests pass a manual clock, so the timing rules are checked without
    /// waiting).
    ///
    /// - Parameters:
    ///   - clock: The clock that measures `minimum` and `limit`.
    ///   - minimum: The shortest time to wait, counted from the start. A shorter `limit` wins.
    ///   - limit: The longest time to wait for the sync.
    ///   - sync: The sync to run. It is not cancelled when this method returns.
    ///
    static func run<C: Clock>(
        clock: C,
        minimum: Duration,
        limit: Duration,
        _ sync: @escaping @MainActor @Sendable () async -> Void,
    ) async where C.Duration == Duration {
        let earliestEnd = clock.now.advanced(by: min(minimum, limit))
        let (finished, continuation) = AsyncStream<Void>.makeStream()
        Task {
            await sync()
            continuation.finish()
        }
        let timer = Task {
            try? await clock.sleep(for: limit)
            continuation.finish()
        }
        for await _ in finished {}
        timer.cancel()
        // Returns at once when the time has already passed or the refresh was cancelled.
        try? await clock.sleep(until: earliestEnd, tolerance: nil)
    }

    /// Syncs for a page that keeps showing the saved items: a cancelled sync is silent, a missing session or an
    /// unreachable server is a short note, and anything else is reported as an error.
    ///
    /// - Parameters:
    ///   - errorReporter: Logs the failure.
    ///   - stateService: Tells whether the account has a session.
    ///   - fetch: The sync request.
    ///   - showNote: Shows a short note.
    ///   - showError: Shows an error dialog.
    ///
    static func sync(
        errorReporter: ErrorReporter,
        stateService: StateService,
        fetch: () async throws -> Void,
        showNote: (Toast) -> Void,
        showError: (Error) async -> Void,
    ) async {
        do {
            try await fetch()
        } catch is CancellationError {
            // No-op: nothing to report.
        } catch URLError.cancelled {
            // No-op: nothing to report.
        } catch {
            errorReporter.log(error: error)
            if await (try? stateService.isAuthenticated()) == false {
                showNote(Toast(title: Localizations.notLoggedInShowingOfflineCopy))
            } else if error.isServerUnreachable {
                showNote(Toast(title: Localizations.serverNotReachableShowingSavedItems))
            } else {
                await showError(error)
            }
        }
    }
}

// MARK: - View

extension View {
    /// Drag down to sync, for a `List`, `Form` or `ScrollView`.
    ///
    /// - Parameter sync: The sync to run.
    ///
    func passYPullToSync(_ sync: @escaping @MainActor @Sendable () async -> Void) -> some View {
        refreshable { await PassYPullToSync.run(sync) }
    }

    /// Drag down to sync, for content that does not scroll by itself (empty states): it is put into a scroll view of
    /// the same height.
    ///
    /// - Parameter sync: The sync to run.
    ///
    func passYScrollingPullToSync(_ sync: @escaping @MainActor @Sendable () async -> Void) -> some View {
        GeometryReader { proxy in
            ScrollView {
                frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .passYPullToSync(sync)
        }
    }
}
