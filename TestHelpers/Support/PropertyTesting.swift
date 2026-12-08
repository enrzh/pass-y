// swiftlint:disable:this file_name

import Foundation
import Testing

// MARK: - SplitMix64

/// A tiny deterministic pseudo random number generator (SplitMix64) for property tests. The same seed always gives the
/// same sequence on every machine, so a failing case can be replayed from the seed in the failure message.
public struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    public init(seed: UInt64) {
        state = seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

// MARK: - Generators

public extension SplitMix64 {
    /// A uniformly distributed integer in the range.
    mutating func int(_ range: ClosedRange<Int>) -> Int {
        Int.random(in: range, using: &self)
    }

    /// A uniformly distributed double in the range.
    mutating func double(_ range: ClosedRange<Double>) -> Double {
        Double.random(in: range, using: &self)
    }

    /// A random boolean, `true` with the given chance (0 to 1).
    mutating func bool(chance: Double = 0.5) -> Bool {
        Double.random(in: 0 ..< 1, using: &self) < chance
    }

    /// A random element of a non-empty collection.
    mutating func pick<C: RandomAccessCollection>(_ elements: C) -> C.Element {
        elements[elements.index(elements.startIndex, offsetBy: Int.random(in: 0 ..< elements.count, using: &self))]
    }

    /// A random element or `nil` (with the given chance of `nil`).
    mutating func optional<T>(nilChance: Double = 0.25, _ make: (inout SplitMix64) -> T) -> T? {
        bool(chance: nilChance) ? nil : make(&self)
    }

    /// An array with a random length in the range.
    mutating func array<T>(length: ClosedRange<Int>, _ make: (inout SplitMix64) -> T) -> [T] {
        (0 ..< int(length)).map { _ in make(&self) }
    }

    /// A string of characters of the alphabet with a random length in the range.
    mutating func string(from alphabet: [Character], length: ClosedRange<Int>) -> String {
        String((0 ..< int(length)).map { _ in pick(alphabet) })
    }

    /// A random subset (each element is in with the given chance).
    mutating func subset<T>(of elements: [T], chance: Double = 0.5) -> [T] {
        elements.filter { _ in bool(chance: chance) }
    }

    /// A random permutation (Fisher-Yates).
    mutating func shuffled<T>(_ elements: [T]) -> [T] {
        var result = elements
        guard result.count > 1 else { return result }
        for index in stride(from: result.count - 1, to: 0, by: -1) {
            result.swapAt(index, Int.random(in: 0 ... index, using: &self))
        }
        return result
    }

    /// A date with whole milliseconds between 2000 and 2100 (what JSON date formats of the app keep).
    mutating func millisecondDate() -> Date {
        Date(timeIntervalSince1970: Double(int(946_684_800_000 ... 4_102_444_800_000)) / 1000)
    }

    /// A random hex string of the length.
    mutating func hex(length: Int) -> String {
        string(from: Array("0123456789abcdef"), length: length ... length)
    }
}

// MARK: - Shrink

/// Candidate simplifications of a failing input (simplest first); `forAll` keeps the first candidate that still fails
/// and repeats until none does.
public enum Shrink {
    /// Integers toward zero.
    public static func int(_ value: Int) -> [Int] {
        guard value != 0 else { return [] }
        return Array(Set([0, value / 2, value > 0 ? value - 1 : value + 1])).filter { $0 != value }.sorted {
            abs($0) < abs($1)
        }
    }

    /// Arrays: the empty array, each half, then every array without one element.
    public static func array<Element>(_ value: [Element]) -> [[Element]] {
        guard !value.isEmpty else { return [] }
        var result: [[Element]] = [[]]
        if value.count > 1 {
            result.append(Array(value[..<(value.count / 2)]))
            result.append(Array(value[(value.count / 2)...]))
        }
        for index in value.indices {
            var copy = value
            copy.remove(at: index)
            result.append(copy)
        }
        return result
    }

    /// Strings: like arrays of characters.
    public static func string(_ value: String) -> [String] {
        array(Array(value)).map { String($0) }
    }

    /// Shrinks an array by shrinking one element at a time after the structural candidates.
    public static func array<Element>(_ value: [Element], element: (Element) -> [Element]) -> [[Element]] {
        var result = array(value)
        for index in value.indices {
            for smaller in element(value[index]) {
                var copy = value
                copy[index] = smaller
                result.append(copy)
            }
        }
        return result
    }
}

// MARK: - PropertyTesting

/// The result of a property run.
public struct PropertyOutcome: Sendable {
    /// The name of the property.
    public let name: String

    /// The seed of the run.
    public let seed: UInt64

    /// How many cases ran (up to and including the failing one).
    public let cases: Int

    /// The description of the failure, `nil` when every case held.
    public let failure: String?
}

public enum PropertyTesting {
    /// The default seed of every property (fixed: runs are reproducible; override with the `PASSY_PROPERTY_SEED`
    /// environment variable, passed to the test runner as `TEST_RUNNER_PASSY_PROPERTY_SEED`).
    public static let defaultSeed: UInt64 = 0x5061_7373_5921_0001

    /// The seed of one case: the case index mixed into the run seed, so a single case replays on its own.
    public static func caseSeed(_ seed: UInt64, _ index: Int) -> UInt64 {
        seed &+ UInt64(index) &* 0x9E37_79B9_7F4A_7C15
    }

    /// Cases run so far in this process (for the test log).
    nonisolated(unsafe) public private(set) static var totalCases = 0
    private static let lock = NSLock()

    static func add(cases: Int) {
        lock.withLock { totalCases += cases }
    }

    /// The seed of this run.
    public static func effectiveSeed(_ seed: UInt64?) -> UInt64 {
        if let text = ProcessInfo.processInfo.environment["PASSY_PROPERTY_SEED"],
           let value = UInt64(text.replacingOccurrences(of: "0x", with: ""), radix: 16) ?? UInt64(text) {
            return value
        }
        return seed ?? defaultSeed
    }
}

/// Runs a property over generated inputs and returns the outcome (does not record an issue: use `forAll` in tests, this
/// is for testing the runner itself).
///
/// - Parameters:
///   - name: The name of the property (the invariant it guards).
///   - seed: The seed; each case derives its own generator from it.
///   - cases: How many inputs to try (200 to 1000 is typical).
///   - generate: Makes one input from the generator.
///   - shrink: Simpler candidates of a failing input.
///   - holds: The property; `false` or a thrown error is a failure.
///
public func checkProperty<Input>(
    _ name: String,
    seed: UInt64? = nil,
    cases: Int = 500,
    isolation: isolated (any Actor)? = #isolation,
    generate: (inout SplitMix64) -> Input,
    shrink: (Input) -> [Input] = { _ in [] },
    holds: (Input) async throws -> Bool,
) async -> PropertyOutcome {
    let seed = PropertyTesting.effectiveSeed(seed)

    func fails(_ input: Input) async -> String? {
        do {
            return try await holds(input) ? nil : "property returned false"
        } catch {
            return "threw \(error)"
        }
    }

    for index in 0 ..< cases {
        var generator = SplitMix64(seed: PropertyTesting.caseSeed(seed, index))
        let input = generate(&generator)
        guard let reason = await fails(input) else { continue }
        // Greedy shrinking: take the first simpler candidate that still fails, until none does.
        var minimal = input
        var minimalReason = reason
        var steps = 0
        search: while steps < 2000 {
            for candidate in shrink(minimal) {
                steps += 1
                if let candidateReason = await fails(candidate) {
                    minimal = candidate
                    minimalReason = candidateReason
                    continue search
                }
            }
            break
        }
        PropertyTesting.add(cases: index + 1)
        let description = """
        Property "\(name)" failed (\(minimalReason)).
        seed: 0x\(String(seed, radix: 16)), case \(index + 1) of \(cases) \
        (replay: PASSY_PROPERTY_SEED=\(String(seed, radix: 16)), generator seed of this case \
        0x\(String(PropertyTesting.caseSeed(seed, index), radix: 16)))
        minimal input (\(steps) shrink steps): \(String(reflecting: minimal))
        original input: \(String(reflecting: input))
        """
        return PropertyOutcome(name: name, seed: seed, cases: index + 1, failure: description)
    }
    PropertyTesting.add(cases: cases)
    return PropertyOutcome(name: name, seed: seed, cases: cases, failure: nil)
}

/// Checks a property over generated inputs and records a test issue with the seed and the minimal failing input if it
/// does not hold. Prints `[property] <name>: <n> cases` to the test log.
public func forAll<Input>(
    _ name: String,
    seed: UInt64? = nil,
    cases: Int = 500,
    isolation: isolated (any Actor)? = #isolation,
    sourceLocation: SourceLocation = #_sourceLocation,
    generate: (inout SplitMix64) -> Input,
    shrink: (Input) -> [Input] = { _ in [] },
    holds: (Input) async throws -> Bool,
) async {
    let outcome = await checkProperty(
        name,
        seed: seed,
        cases: cases,
        isolation: isolation,
        generate: generate,
        shrink: shrink,
        holds: holds,
    )
    print("[property] \(name): \(outcome.cases) cases\(outcome.failure == nil ? "" : " FAILED")")
    if let failure = outcome.failure {
        Issue.record(Comment(rawValue: failure), sourceLocation: sourceLocation)
    }
}
