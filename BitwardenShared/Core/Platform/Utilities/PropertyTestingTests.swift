import TestHelpers
import Testing

@testable import BitwardenShared

// MARK: - PropertyTestingTests

/// Tests of the property test runner itself (`TestHelpers/Support/PropertyTesting.swift`): same seed, same inputs; a
/// false property is caught, shrunk and reported with the seed.
struct PropertyTestingTests {
    /// The generator is deterministic: same seed, same sequence; different seed, different sequence.
    @Test
    func generatorIsDeterministic() {
        var first = SplitMix64(seed: 42)
        var second = SplitMix64(seed: 42)
        var other = SplitMix64(seed: 43)
        let a = (0 ..< 100).map { _ in first.next() }
        let b = (0 ..< 100).map { _ in second.next() }
        let c = (0 ..< 100).map { _ in other.next() }
        #expect(a == b)
        #expect(a != c)
        // Known SplitMix64 reference values for seed 0 (from the algorithm's published test vector).
        var zero = SplitMix64(seed: 0)
        #expect(zero.next() == 0xE220_A839_7B1D_CDAF)
    }

    /// Generator helpers stay in their ranges.
    @Test
    func generatorHelpersStayInRange() {
        var rng = SplitMix64(seed: 7)
        for _ in 0 ..< 1000 {
            #expect((3 ... 9).contains(rng.int(3 ... 9)))
            #expect((0.5 ... 1.5).contains(rng.double(0.5 ... 1.5)))
            #expect((2 ... 4).contains(rng.string(from: Array("ab"), length: 2 ... 4).count))
            #expect(rng.shuffled([1, 2, 3, 4]).sorted() == [1, 2, 3, 4])
        }
    }

    /// A true property runs every case and reports no failure.
    @Test
    func trueRunsAllCases() async {
        let outcome = await checkProperty("true", cases: 300, generate: { $0.int(0 ... 10) }, holds: { $0 <= 10 })
        #expect(outcome.failure == nil)
        #expect(outcome.cases == 300)
    }

    /// A deliberately false property is caught, shrunk to the smallest counterexample and reported with the seed (so
    /// the runner does not hide failures).
    @Test
    func falsePropertyIsCaughtAndShrunk() async throws {
        let outcome = await checkProperty(
            "no list has a 7",
            seed: 99,
            cases: 500,
            generate: { rng in rng.array(length: 0 ... 12) { $0.int(0 ... 9) } },
            shrink: { Shrink.array($0) },
            holds: { !$0.contains(7) },
        )
        let failure = try #require(outcome.failure)
        #expect(failure.contains("seed: 0x63"))
        #expect(failure.contains("minimal input"))
        #expect(failure.contains("[7]"), "the shrunk counterexample is the single element [7]: \(failure)")
        #expect(outcome.cases < 500)
        // Same seed: the same case fails.
        let again = await checkProperty(
            "no list has a 7",
            seed: 99,
            cases: 500,
            generate: { rng in rng.array(length: 0 ... 12) { $0.int(0 ... 9) } },
            holds: { !$0.contains(7) },
        )
        #expect(again.cases == outcome.cases)
    }

    /// A throwing property is a failure too.
    @Test
    func throwingPropertyFails() async {
        struct Boom: Error {}
        let outcome = await checkProperty("boom", cases: 10, generate: { $0.int(0 ... 1) }, holds: { _ in throw Boom() })
        #expect(outcome.failure?.contains("threw") == true)
    }

    /// `forAll` records a test issue for a false property.
    @Test
    func forAllRecordsAnIssue() async {
        await withKnownIssue("a false property must be reported as an issue") {
            await forAll("always false", cases: 5, generate: { $0.int(0 ... 3) }, holds: { _ in false })
        }
    }
}
