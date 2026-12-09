# Hardening plan

The hardening push has four goals. Three agents work on it in parallel on separate branches (small commits, no
sweeping refactors, so merges stay easy).

| # | Goal | What is realistic | Track | Status |
|---|------|-------------------|-------|--------|
| 1 | Every bug fixed so far is guarded by a test | Logic fixes become property tests (seeded, 200-1000 cases, the failing seed and a shrunk input in the failure message). UI, text and configuration fixes are not testable as a property and stay with their snapshot/UI tests. | A | see [Fix inventory](#fix-inventory-and-property-tests) below and `Docs/Invariants.md` |
| 2 | Implicit invariants are written down and checked | An invariant is either property-tested, exhaustively checked over a finite domain (that is a proof, for exactly that domain), found false (a counterexample, fixed with the failing property as regression test) or not checkable (with the reason). There is no formal proof tooling for Swift here; nothing is claimed beyond what a test run shows. | A | `Docs/Invariants.md` |
| 3 | Dead code is removed | Unused code, assets and strings, found by build and reference checks, removed in small commits. | B | tracked on the Track B branch |
| 4 | Performance does not regress and the worst paths get faster | Measured first (startup, home list, sync), then changed. | C | tracked on the Track C branch |
| 5 | The test suite is green and deterministic | Snapshot references re-recorded where the UI change was intended (and made independent of the wall clock), snapshot tests skipped on non-reference simulators, drag-down timing on a manual clock, list-processor failure handling as properties. | E | see `Docs/Testing.md` ("Snapshot reference device", "Former flakes") and `Docs/Invariants.md` (S2 to S4, R1 to R5) |

## Track A (tests and invariants)

- Property test helper: `TestHelpers/Support/PropertyTesting.swift` (SplitMix64 generator, `forAll`, shrinking). No new
  package dependency. The runner is tested in `PropertyTestingTests`.
- Tests sit next to the tests of the same type and are named `*PropertyTests.swift` (they run in the Unit plan). Each
  test names the fix commit it guards.
- A run prints `[property] <name>: <n> cases`. The seed is fixed (`PropertyTesting.defaultSeed`); a failure prints the
  seed, the case number, the minimal input found and the original input. Set `TEST_RUNNER_PASSY_PROPERTY_SEED=<hex>`
  to try other inputs.

## Fix inventory and property tests

See the table in `Docs/Invariants.md` (section "Fix inventory").

## Honest limits

- Properties sample the input space; a green run means "no counterexample in N cases", not "proved".
- "Exhaustive" means every value of a stated finite domain (for example every HTTP status 100-599) and is a proof for
  that domain only.
- Anything that goes through the Bitwarden SDK (encryption, key derivation) or the system (iCloud, keychain, file
  coordination) is exercised only through the app's own fakes, so the invariants about the real thing are not
  checkable in a unit test.
