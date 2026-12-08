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

    /// The spinner never leaves before `min(minimum, limit)`, also when the sync is instant, and the sync runs exactly
    /// once.
    @Test
    func spinnerStaysAtLeastTheMinimum() async {
        await forAll(
            "f25669573: pull to sync waits at least min(minimum, limit)",
            cases: 40,
            generate: { rng in (rng.int(0 ... 60), rng.int(5 ... 80), rng.int(0 ... 40)) },
            holds: { input in
                let (minimumMs, limitMs, syncMs) = input
                let clock = ContinuousClock()
                var runs = 0
                let start = clock.now
                await PassYPullToSync.run(
                    minimum: .milliseconds(minimumMs),
                    limit: .milliseconds(limitMs),
                    {
                        runs += 1
                        try? await Task.sleep(for: .milliseconds(syncMs))
                    },
                )
                let elapsed = start.duration(to: clock.now)
                return elapsed >= .milliseconds(min(minimumMs, limitMs)) && runs == 1
            },
        )
    }

    /// A sync that takes far longer than the limit does not hold the spinner (it returns near the limit, long before
    /// the sync ends) and keeps running.
    @Test
    func spinnerLeavesAtTheLimitWhileSyncGoesOn() async {
        await forAll(
            "f25669573: pull to sync leaves at the limit and does not cancel the sync",
            cases: 8,
            generate: { rng in (rng.int(0 ... 30), rng.int(30 ... 80)) },
            holds: { input in
                let (minimumMs, limitMs) = input
                let clock = ContinuousClock()
                let box = SyncBox()
                let start = clock.now
                await PassYPullToSync.run(minimum: .milliseconds(minimumMs), limit: .milliseconds(limitMs), {
                    try? await Task.sleep(for: .seconds(1.5))
                    box.finished = true
                })
                let elapsed = start.duration(to: clock.now)
                let leftEarly = elapsed < .milliseconds(1000) && !box.finished
                try? await Task.sleep(for: .seconds(2))
                return leftEarly && box.finished && elapsed >= .milliseconds(limitMs)
            },
        )
    }
}

@MainActor
private final class SyncBox {
    var finished = false
}
