import Foundation

// MARK: - ManualClock

/// A clock that only moves when a test says so: `sleep` returns once `advance` has reached its deadline, never
/// because real time passed. With it, timing rules are checked exactly and instantly, and cannot flake under load.
///
/// Typical use: start the code under test in a `Task`, `await settleTasks(self)` until it sleeps, then `advance(to:)` the
/// next deadline (see `ManualClock.runUntil`).
public final class ManualClock: Clock, @unchecked Sendable {
    // MARK: Types

    /// A point on the manual clock: the time since the clock was created.
    public struct Instant: InstantProtocol, Comparable, Hashable, CustomStringConvertible {
        public var offset: Duration

        public init(offset: Duration) {
            self.offset = offset
        }

        public func advanced(by duration: Duration) -> Instant {
            Instant(offset: offset + duration)
        }

        public func duration(to other: Instant) -> Duration {
            other.offset - offset
        }

        public static func < (lhs: Instant, rhs: Instant) -> Bool {
            lhs.offset < rhs.offset
        }

        public var description: String {
            "\(offset)"
        }
    }

    private struct Sleeper {
        let id: UInt64
        let deadline: Instant
        let continuation: CheckedContinuation<Void, Error>
    }

    // MARK: Properties

    public var minimumResolution: Duration { .nanoseconds(1) }

    private let lock = NSLock()
    private var current = Instant(offset: .zero)
    private var sleepers: [Sleeper] = []
    private var nextID: UInt64 = 0

    // MARK: Initialization

    public init() {}

    // MARK: Clock

    public var now: Instant {
        lock.withLock { current }
    }

    public func sleep(until deadline: Instant, tolerance: Duration? = nil) async throws {
        let id = lock.withLock { () -> UInt64 in
            nextID += 1
            return nextID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                lock.lock()
                if Task.isCancelled {
                    lock.unlock()
                    continuation.resume(throwing: CancellationError())
                } else if deadline <= current {
                    lock.unlock()
                    continuation.resume()
                } else {
                    sleepers.append(Sleeper(id: id, deadline: deadline, continuation: continuation))
                    lock.unlock()
                }
            }
        } onCancel: {
            let sleeper = lock.withLock { () -> Sleeper? in
                guard let index = sleepers.firstIndex(where: { $0.id == id }) else { return nil }
                return sleepers.remove(at: index)
            }
            sleeper?.continuation.resume(throwing: CancellationError())
        }
    }

    // MARK: Test control

    /// The earliest deadline of a waiting sleeper, `nil` when nothing sleeps.
    public var nextDeadline: Instant? {
        lock.withLock { sleepers.map(\.deadline).min() }
    }

    /// How many tasks wait for the clock.
    public var sleeperCount: Int {
        lock.withLock { sleepers.count }
    }

    /// Moves the clock to `instant` (never back) and wakes every sleeper whose deadline has passed.
    public func advance(to instant: Instant) {
        let due = lock.withLock { () -> [Sleeper] in
            current = max(current, instant)
            let due = sleepers.filter { $0.deadline <= current }.sorted { $0.deadline < $1.deadline }
            sleepers.removeAll { $0.deadline <= current }
            return due
        }
        due.forEach { $0.continuation.resume() }
    }

    /// Moves the clock forward by `duration`.
    public func advance(by duration: Duration) {
        advance(to: now.advanced(by: duration))
    }
}

// MARK: - Driving

/// Lets the other tasks of the current actor run until they have settled.
///
/// `Clock.sleep` is a nonisolated async call, so a task that sleeps on the clock registers its sleeper after a hop to
/// another executor: a fixed number of yields on the main actor does not guarantee that it has arrived. This waits
/// until the number of sleepers of `clock` (when given) and the main actor's queue have been quiet for `quiet` of real
/// time and for at least three rounds, each round being yields plus a round trip through the global executor.
@MainActor
public func settleTasks(_ clock: ManualClock? = nil, quiet: Duration = .milliseconds(1)) async {
    let real = ContinuousClock()
    var lastCount = -1
    var quietSince = real.now
    var rounds = 0
    while true {
        for _ in 0 ..< 20 {
            await Task.yield()
        }
        await Task.detached {}.value
        let count = clock?.sleeperCount ?? 0
        if count != lastCount {
            lastCount = count
            quietSince = real.now
            rounds = 0
        } else {
            rounds += 1
        }
        if rounds >= 3, quietSince.duration(to: real.now) >= quiet { return }
    }
}

public extension ManualClock {
    /// Lets the tasks run, then moves the clock to the next deadline, until `isDone` or nothing sleeps any more.
    ///
    /// - Returns: `true` if `isDone` became true, `false` if the clock ran out of sleepers first (a deadlock of the
    ///   code under test) or `maxSteps` was exceeded.
    ///
    @MainActor
    @discardableResult
    func runUntil(maxSteps: Int = 1000, _ isDone: () -> Bool) async -> Bool {
        for _ in 0 ..< maxSteps {
            await settleTasks(self)
            if isDone() { return true }
            guard let next = nextDeadline else {
                await settleTasks(self)
                return isDone()
            }
            advance(to: next)
        }
        return isDone()
    }
}
