import BitwardenKit
import BitwardenKitMocks
import BitwardenResources
import Foundation
import Networking
import TestHelpers
import Testing

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - PassYPullToSyncPropertyTests

/// Property tests for drag-down sync: how a failed sync is reported and how long the spinner stays.
///
/// Guards f25669573 "Keep the drag-down spinner for at least a second", the build 11 note "A drag-down sync that cannot
/// reach the server shows a short note instead of an error dialog" and the offline copy round (a signed-out account
/// gets the "showing the offline copy" note).
@MainActor
struct PassYPullToSyncPropertyTests {
    // MARK: Error reporting

    enum Outcome: Equatable {
        case silent
        case note(String)
        case error
    }

    static let errors: [(name: String, error: Error, isCancellation: Bool, isUnreachable: Bool)] = [
        ("CancellationError", CancellationError(), true, false),
        ("URLError.cancelled", URLError(.cancelled), true, false),
        ("URLError.timedOut", URLError(.timedOut), false, true),
        ("URLError.cannotConnectToHost", URLError(.cannotConnectToHost), false, true),
        ("URLError.notConnectedToInternet", URLError(.notConnectedToInternet), false, true),
        ("HTTP 502", ResponseValidationError(response: .failure(statusCode: 502)), false, true),
        ("HTTP 503", ResponseValidationError(response: .failure(statusCode: 503)), false, true),
        ("HTTP 504", ResponseValidationError(response: .failure(statusCode: 504)), false, true),
        ("HTTP 500", ResponseValidationError(response: .failure(statusCode: 500)), false, false),
        ("HTTP 401", ResponseValidationError(response: .failure(statusCode: 401)), false, false),
        ("CocoaError", CocoaError(.fileNoSuchFile), false, false),
    ]

    /// Exhaustive over every error class listed x every session state (a proof for that domain): a cancelled sync is
    /// silent and not logged, a missing session or an unreachable server is one note, anything else is an error dialog;
    /// every failure but a cancellation is logged, a success reports nothing.
    @Test
    func failureReportingExhaustive() async {
        for failing in [true, false] {
            for authenticated in [true, false] {
                for entry in Self.errors {
                    let stateService = MockStateService()
                    stateService.activeAccount = .fixtureAccountLogin()
                    stateService.isAuthenticated[Account.fixtureAccountLogin().profile.userId] = authenticated
                    let errorReporter = MockErrorReporter()
                    var notes: [String] = []
                    var errors = 0
                    await PassYPullToSync.sync(
                        errorReporter: errorReporter,
                        stateService: stateService,
                        fetch: { if failing { throw entry.error } },
                        showNote: { notes.append($0.title) },
                        showError: { _ in errors += 1 },
                    )
                    let label = "\(entry.name), authenticated \(authenticated), failing \(failing)"
                    if !failing || entry.isCancellation {
                        #expect(notes.isEmpty && errors == 0 && errorReporter.errors.isEmpty, "silent: \(label)")
                    } else if !authenticated {
                        #expect(notes == [Localizations.notLoggedInShowingOfflineCopy] && errors == 0, "no session: \(label)")
                        #expect(errorReporter.errors.count == 1, Comment(rawValue: label))
                    } else if entry.isUnreachable {
                        #expect(notes == [Localizations.serverNotReachableShowingSavedItems] && errors == 0, "unreachable: \(label)")
                        #expect(errorReporter.errors.count == 1, Comment(rawValue: label))
                    } else {
                        #expect(notes.isEmpty && errors == 1, "error dialog: \(label)")
                        #expect(errorReporter.errors.count == 1, Comment(rawValue: label))
                    }
                }
            }
        }
    }

    // MARK: Spinner time

    /// What one run of `PassYPullToSync.run` did on a manual clock.
    struct Run: Equatable {
        /// When `run` returned, counted from the start.
        var returnedAt: Duration
        /// How often the sync started.
        var starts: Int
        /// Whether the sync was cancelled.
        var cancelled: Bool
        /// When the sync finished, counted from the start (`nil` if it never did).
        var syncFinishedAt: Duration?
    }

    /// Runs `PassYPullToSync.run` on a manual clock with a sync that takes `syncTime`, then lets the clock run on until
    /// the sync is over. Instant: nothing waits for real time.
    static func simulate(minimum: Duration, limit: Duration, syncTime: Duration) async -> Run? {
        let clock = ManualClock()
        let box = SyncBox()
        let start = clock.now
        let task = Task { @MainActor in
            await PassYPullToSync.run(clock: clock, minimum: minimum, limit: limit, {
                box.starts += 1
                do {
                    try await clock.sleep(for: syncTime)
                    box.finishedAt = start.duration(to: clock.now)
                } catch {
                    box.cancelled = true
                }
            })
            box.returnedAt = start.duration(to: clock.now)
        }
        guard await clock.runUntil({ box.returnedAt != nil }) else {
            task.cancel()
            return nil
        }
        // The sync keeps going after the spinner left: let the clock run until it is over.
        await clock.runUntil { box.finishedAt != nil || box.cancelled }
        return Run(
            returnedAt: box.returnedAt ?? .zero,
            starts: box.starts,
            cancelled: box.cancelled,
            syncFinishedAt: box.finishedAt,
        )
    }

    /// The spinner never leaves before `min(minimum, limit)`, also when the sync is instant, and it leaves exactly at
    /// the later of that and `min(sync time, limit)`. The sync runs exactly once, is never cancelled and ends at its
    /// own time. Deterministic: a manual clock, so hundreds of cases run in a moment and cannot flake under load.
    @Test
    func spinnerTimingIsExact() async {
        await forAll(
            "f25669573: pull to sync returns at max(min(minimum, limit), min(sync, limit)); sync runs once, uncancelled",
            cases: 500,
            generate: { rng in
                // Milliseconds; zero and equal values are generated on purpose (instant sync, minimum == limit).
                let minimum = rng.bool(chance: 0.15) ? 0 : rng.int(0 ... 6000)
                let limit = rng.bool(chance: 0.15) ? minimum : rng.int(0 ... 6000)
                let sync = rng.bool(chance: 0.15) ? 0 : (rng.bool(chance: 0.15) ? limit : rng.int(0 ... 30000))
                return [minimum, limit, sync]
            },
            shrink: { Shrink.array($0, element: Shrink.int).filter { $0.count == 3 && $0.allSatisfy { $0 >= 0 } } },
            holds: { input in
                let (minimum, limit, sync) = (input[0], input[1], input[2])
                guard let run = await Self.simulate(
                    minimum: .milliseconds(minimum),
                    limit: .milliseconds(limit),
                    syncTime: .milliseconds(sync),
                ) else { return false }
                let expectedReturn = max(min(minimum, limit), min(sync, limit))
                return run.returnedAt == .milliseconds(expectedReturn)
                    && run.starts == 1
                    && !run.cancelled
                    && run.syncFinishedAt == .milliseconds(sync)
            },
        )
    }

    /// A sync that takes longer than the limit does not hold the spinner (it leaves at the limit, or at the minimum
    /// if that is later) and keeps running to its end.
    @Test
    func spinnerLeavesAtTheLimitWhileSyncGoesOn() async {
        await forAll(
            "f25669573: pull to sync leaves at the limit and does not cancel a slower sync",
            cases: 300,
            generate: { rng in
                let limit = rng.int(1 ... 5000)
                return [rng.int(0 ... limit), limit, limit + rng.int(1 ... 20000)]
            },
            shrink: { Shrink.array($0, element: Shrink.int).filter { $0.count == 3 && $0.allSatisfy { $0 >= 0 } } },
            holds: { input in
                let (minimum, limit, sync) = (input[0], input[1], input[2])
                guard let run = await Self.simulate(
                    minimum: .milliseconds(minimum),
                    limit: .milliseconds(limit),
                    syncTime: .milliseconds(sync),
                ) else { return false }
                return run.returnedAt == .milliseconds(limit)
                    && run.returnedAt < .milliseconds(sync)
                    && !run.cancelled
                    && run.syncFinishedAt == .milliseconds(sync)
            },
        )
    }

    /// The real clock (what the app uses) keeps the same lower bound: never before `min(minimum, limit)`, the sync
    /// runs once. Lower bound only, so load cannot make it fail; a few short cases.
    @Test
    func realClockSpinnerStaysAtLeastTheMinimum() async {
        await forAll(
            "f25669573: pull to sync on the real clock waits at least min(minimum, limit)",
            cases: 10,
            generate: { rng in (rng.int(0 ... 30), rng.int(5 ... 40), rng.int(0 ... 20)) },
            holds: { input in
                let (minimumMs, limitMs, syncMs) = input
                let clock = ContinuousClock()
                let box = SyncBox()
                let start = clock.now
                await PassYPullToSync.run(
                    minimum: .milliseconds(minimumMs),
                    limit: .milliseconds(limitMs),
                    {
                        box.starts += 1
                        try? await Task.sleep(for: .milliseconds(syncMs))
                    },
                )
                return start.duration(to: clock.now) >= .milliseconds(min(minimumMs, limitMs)) && box.starts == 1
            },
        )
    }
}

@MainActor
private final class SyncBox {
    var starts = 0
    var cancelled = false
    var returnedAt: Duration?
    var finishedAt: Duration?
}
