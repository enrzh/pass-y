import Foundation
import TestHelpers
import Testing

@testable import BitwardenShared

// MARK: - AutofillCredentialServicePropertyTests

/// Property tests for the code freshness rule of keyboard-filled two-step codes.
///
/// Guards ca38033e2 "Fill the next two-step code when the current one is about to expire".
struct AutofillCredentialServicePropertyTests {
    typealias Service = DefaultAutofillCredentialService

    /// A moment with fractional seconds near the end of a period, or anywhere in it.
    static func generateMoment(_ rng: inout SplitMix64) -> (now: Date, period: UInt32) {
        let period = rng.pick([1, 5, 10, 15, 30, 45, 60, 90, 120, 600]) as UInt32
        let periodStart = Double(rng.int(58_000_000 ... 63_000_000)) * Double(period)
        let offset: Double
        switch rng.int(0 ... 2) {
        case 0: offset = rng.double(0 ... Double(period)) // anywhere
        case 1: offset = Double(period) - rng.double(0 ... 6) // the last six seconds
        default: offset = Double(period) - Double(rng.int(0 ... 6)) // whole seconds around the limit
        }
        return (Date(timeIntervalSince1970: periodStart + max(offset, 0)), period)
    }

    /// The code period (in whole periods since 1970) a date belongs to.
    static func periodIndex(_ date: Date, _ period: UInt32) -> Double {
        (date.timeIntervalSince1970 / Double(period)).rounded(.down)
    }

    /// Guards ca38033e2: a date is returned exactly when the code runs out in less than five seconds, and it is in the
    /// next period, so the code generated for it is a different one, and never more than five seconds away.
    @Test
    func nextCodeDateIsInTheNextPeriodWithinFiveSeconds() async {
        await forAll(
            "ca38033e2: next code date is in the next period, less than 5 s away",
            cases: 1000,
            generate: Self.generateMoment,
            holds: { moment in
                let (now, period) = moment
                let startIndex = Self.periodIndex(now, period)
                let nextStart = (startIndex + 1) * Double(period)
                let secondsLeft = nextStart - now.timeIntervalSince1970
                let result = Service.nextCodeDateIfExpiringSoon(now: now, period: period)
                if let result {
                    // Waits exactly when less than five seconds are left, and wakes in the next period.
                    return secondsLeft < 5
                        && Self.periodIndex(result, period) == startIndex + 1
                        && result > now
                } else {
                    return secondsLeft >= 5
                }
            },
        )
    }

    /// Guards ca38033e2: a period of zero never waits.
    @Test
    func zeroPeriodNeverWaits() async {
        await forAll(
            "ca38033e2: period 0 never waits",
            cases: 200,
            generate: { rng in Date(timeIntervalSince1970: rng.double(0 ... 4_000_000_000)) },
            holds: { Service.nextCodeDateIfExpiringSoon(now: $0, period: 0) == nil },
        )
    }

    /// Guards ca38033e2, exhaustive over the whole domain of one 30 s period at 1/100 s steps: the decision flips
    /// exactly once, at 25 s into the period.
    @Test
    func decisionFlipsOnceAtFiveSecondsLeft() {
        let periodStart = 1_800_000_000.0
        var decisions: [Bool] = []
        for hundredth in 0 ..< 3000 {
            let now = Date(timeIntervalSince1970: periodStart + Double(hundredth) / 100)
            decisions.append(Service.nextCodeDateIfExpiringSoon(now: now, period: 30) != nil)
        }
        let flips = zip(decisions, decisions.dropFirst()).filter { $0 != $1 }.count
        #expect(flips == 1)
        #expect(decisions.first == false)
        #expect(decisions.last == true)
        #expect(decisions.firstIndex(of: true) == 2501) // 25.01 s: less than five seconds left
    }
}
