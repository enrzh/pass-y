import Foundation
import TestHelpers
import Testing

@testable import BitwardenShared

// MARK: - PassYCountdownPropertyTests

/// Property tests for the code countdown ring and the code expiry of the verification code rows.
struct PassYCountdownPropertyTests {
    /// The tone steps are monotone and cover every second count exactly once (exhaustive over -5...600): critical for
    /// 2 or less, warning for 3 to 5, normal above (guards "orange in the last 5 seconds, red in the last 2").
    @Test
    func toneStepsExhaustive() {
        for seconds in -5 ... 600 {
            let expected: PassYCountdown.Tone = seconds <= 2 ? .critical : (seconds <= 5 ? .warning : .normal)
            #expect(PassYCountdown.tone(secondsRemaining: seconds) == expected, "\(seconds) s")
        }
    }

    /// For every date and period the countdown shows between 1 and `period` seconds and a fraction in 0...1, never
    /// 0 seconds for a live code, and the tone matches the seconds.
    @Test
    func countdownStaysInRange() async {
        await forAll(
            "08552227b: countdown: 1...period seconds, fraction 0...1",
            cases: 1000,
            generate: { rng in
                (Date(timeIntervalSince1970: rng.double(1_700_000_000 ... 2_100_000_000)), rng.pick([1, 7, 10, 13, 15, 30, 45, 60, 90, 120]))
            },
            holds: { input in
                let (date, period) = input
                let countdown = PassYCountdown(period: period, date: date)
                return (1 ... period).contains(countdown.secondsRemaining)
                    && (0 ... 1).contains(countdown.fractionRemaining)
                    && countdown.tone == PassYCountdown.tone(secondsRemaining: countdown.secondsRemaining)
            },
        )
    }

    /// The ring (`PassYCountdown`) and the expiry (`PassYCodeExpiry`) agree on when a code changes: at the moment the
    /// ring has `secondsRemaining == period` again, `isExpired` has just flipped for a code generated before.
    /// Periods that divide a day (30, 60 ...) and others (7, 11, 13, 25, 33: RFC 6238 allows any period) are generated.
    /// Counterexample found by this property (period 7): the ring counted from the reference date 2001-01-01 while
    /// codes (and `isExpired`) change at multiples of the period since 1970.
    @Test
    func ringAndExpiryAgreeOnPeriodBoundaries() async {
        await forAll(
            "08552227b: countdown: ring boundary == expiry boundary",
            cases: 1000,
            generate: { rng in (Date(timeIntervalSince1970: rng.double(1_700_000_000 ... 2_100_000_000)), rng.pick([7, 10, 11, 13, 15, 20, 25, 30, 33, 45, 60, 90, 120])) },
            holds: { input in
                let (generated, period) = input
                let secondsLeft = PassYCountdown(period: period, date: generated).fractionRemaining * Double(period)
                let justAfter = generated.addingTimeInterval(secondsLeft + 0.01)
                let justBefore = generated.addingTimeInterval(max(secondsLeft - 0.01, 0))
                return PassYCodeExpiry.isExpired(generatedAt: generated, now: justAfter, period: period)
                    && !PassYCodeExpiry.isExpired(generatedAt: generated, now: justBefore, period: period)
            },
        )
    }

    /// A code is never expired earlier than its own period (same period: not expired; later period: expired; earlier
    /// clock: not expired), over generated dates.
    @Test
    func codeExpiryFollowsPeriods() async {
        await forAll(
            "08552227b: countdown: isExpired iff a later period",
            cases: 1000,
            generate: { rng in
                let period = rng.pick([1, 15, 30, 60, 120])
                return (period, rng.int(0 ... 1_000_000_000), rng.double(0 ... 1), rng.int(-3 ... 3), rng.double(0 ... 1))
            },
            holds: { input in
                let (period, index, fraction, delta, otherFraction) = input
                let generated = Date(timeIntervalSince1970: (Double(index) + min(fraction, 0.999)) * Double(period))
                let now = Date(timeIntervalSince1970: (Double(index + delta) + min(otherFraction, 0.999)) * Double(period))
                return PassYCodeExpiry.isExpired(generatedAt: generated, now: now, period: period) == (delta > 0)
            },
        )
    }
}
