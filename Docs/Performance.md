# Performance

Honest status: **no 100x was found, and none is claimed.** The measured Pass-Y-owned code was already cheap. The
vault list UI had its own optimization round earlier (ui-r8, see `VaultListPerfTests`). What this pass changed, and
measured, is a faster search matcher and a build script phase that no longer runs Sourcery when nothing changed.
Everything else is listed under "Not improved" with the reason.

## Method and device

- Mac mini, Xcode 27 (27B52), iOS Simulator SDK 27.2, simulator **iPad Pro 13-inch (M5)** (iOS 27.0), Debug configuration
  for everything that runs in the simulator.
- **The machine was shared.** Other agents built in parallel, load average 17 to 90 during the runs. Wall clock times
  are therefore noisy. Tables use the minimum of several runs, and the before/after pairs were taken back to back in
  the same process or the same minute.
- Fixtures: 5,000 ciphers (70 % logins, cards, notes, identities, 20 folders), generated in the tests. No server.
- Benchmarks: `BitwardenShared/Core/Vault/Helpers/VaultPipelinePerfTests.swift` (prints `PERF pipeline ...` lines).
  SDK decryption is replaced by prebuilt `CipherListView`s, so these numbers contain **only Pass-Y's Swift code**.
  The Rust SDK is not modified and not measured.
- The in-simulator tests are Debug (`-Onone`). An `-O` test build made `swift-frontend` crash (stack trace in the
  log) while compiling the dependency `swift-issue-reporting` (Xcode 27), so the matcher comparison below uses a standalone `swiftc -O` harness that
  compiles the real `String` extension from `CipherListView+Extensions.swift` next to the old expression.

## Test status

The Unit plan is **red on this device on main and on this branch, identically**: 33 `*SnapshotTests` (66 assertions,
`PassYScreenSnapshotTests`, `CustomizeScreenSnapshotTests`, `PassYItemFormSnapshotTests`) fail because the reference
images were recorded on another device, and nothing else fails. The failing set is byte-identical before and after.
ViewInspector: green.

## Before / after

### Search matcher (`CipherListView.matchesSearchQuery`), 5,000 names, one keystroke, `swiftc -O`, min of 21 runs

The old code lowercased and diacritic-folded (`folding(locale:)`) the name and the subtitle of every item on every
keystroke. Pure ASCII text now takes a byte-wise path (folding is the identity there). Results are identical; a
test compares both paths against the Foundation expression for ASCII, diacritics, case and CRLF.

| Vault names | Query | Before | After | Change |
|---|---|---|---|---|
| 100 % ASCII | no match | 5.70 ms | 0.11 ms | 52x |
| 100 % ASCII | 1,000 hits | 6.72 ms | 0.15 ms | 44x |
| 90 % ASCII, 10 % diacritics | no match | 4.92 ms | 1.00 ms | 4.9x |
| 90 % ASCII, 10 % diacritics | 1,000 hits | 5.78 ms | 1.21 ms | 4.8x |
| 100 % non-ASCII | no match | 8.93 ms | 9.50 ms | no gain (fallback; about 6 % slower, the extra ASCII scan) |

Caveats, stated plainly:

- This is the matcher only. A search keystroke also decrypts the whole vault in the SDK (not measured here, not
  Pass-Y code) and builds the result sections. In the Debug simulator test the whole `search` step for 5,000 items took
  27 to 42 ms across runs (the fixture changed between runs, so this is not a clean A/B); the matcher gain does not show there because Debug does not optimize the
  new byte loop (the matcher alone was 15 to 17 ms before and 17 to 28 ms after, in `-Onone`, over several runs). A Release build is
  what ships, but the end to end gain per keystroke in Release is only the few milliseconds above.
- Non-ASCII names (diacritics, CJK) still use the old Foundation path.

### Dev loop

No-op `build-for-testing` (nothing changed), A/B back to back with `SOURCERY_FORCE=1` (old behaviour) versus default,
the last three of four pairs (the first pair is a warm-up that also regenerated the stamps and is discarded), load average 15 to 19 (the load fell during the run, so the wall clock row is indicative only; the script
phase row is the clean comparison). Logs: `ab-*.log` in the build folder, summary `ab-summary.txt`.

| Metric | Before (forced) | After |
|---|---|---|
| Script phases (`PhaseScriptExecution`, 5 tasks) | 3.42, 2.96, 3.27 s | 0.28, 0.26, 0.30 s |
| No-op build wall clock | 11, 9, 7 s | 7, 5, 5 s |

An earlier forced no-op run at lighter load took 2.15 s in these phases (`noop9.log`), skipped runs 0.2 to 0.3 s; a
no-op build is dominated by these phases, so the whole build is about 2 to 4 s shorter. Load averages quoted in this
document were read from `uptime` during the runs and are not stored in the logs.

`Scripts/generate-mocks.sh` now skips Sourcery when no input of its config (the `sources:` files and directories,
the template, the config) is newer than a stamp in the target's temp dir. A clean build always runs it, a deleted
or changed source runs it, `SOURCERY_FORCE=1` forces it. Touching one `BitwardenKit` file re-ran only the
`BitwardenKit` Sourcery step (2 of 3 skipped); touching a file in the SDK checkout re-ran the two steps that read it.

## Measured, nothing worth fixing

| Area | Result |
|---|---|
| Main vault list build (prepare data and sections), 5,000 ciphers | 26 to 30 ms (Debug) |
| Cipher store, 5,000 ciphers (in-memory Core Data) | replace 199 ms, read all 40 ms, publisher re-emission after one upsert 39 ms (Debug) |
| Slow type checking (`-warn-long-function-bodies=200`, `-warn-long-expression-type-checking=200`) | 4 hits over 200 ms, all in test files, worst 334 ms. No hotspot |
| Full Unit test run | `BitwardenSharedTests`: 5,967 XCTest in 165 s on main (28 ms per test on average, load 40+), 5,972 in 140 s on this branch (lighter load, not a speedup), plus 511 Swift Testing; slowest test 9.9 s (`PassYPullToSyncPagesTests.test_autofillList`, hosts four views); no sleeps or timeouts of note |
| Clean `build-for-testing` | 708 s under load 40 to 90 (389 Swift compile tasks, 3,710 CPU seconds). Not improvable here, it is compiler time |

## Not improved, and why

- **List render with a large vault.** `VaultListPerfTests` shows `rowBuilds` equal to twice the item count while only
  12 cells are visible: the row closures run for all items (SwiftUI `List` internals). Fixing it needs Instruments on
  a real device and a UI change in a security-critical app; not attempted blind.
- **Search and list rebuild cost.** Every cipher change or keystroke decrypts all ciphers in the SDK and rebuilds the
  list; incremental updates would be a redesign, not a fix. The SDK share was not measured (no real SDK client
  without an account).
- **Parallel test execution.** It clones simulators, which this machine forbids. Not used.
- **Cold launch, unlock, AutoFill extension launch, sync with a server.** Not measured: they need a seeded Vaultwarden
  and a Release build. `xcrun xctrace record --launch` hung on the simulator, and an attach trace only captured the
  idle landing screen. The existing `PassYStartupTimeline` diagnostics are DEBUG only and were not used for numbers.
- **Sourcery and SwiftGen on a clean build.** Still run once per clean build, by design.
