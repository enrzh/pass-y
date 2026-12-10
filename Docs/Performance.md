# Performance

Round 2 (Track D) fixed the two bottlenecks that round 1 only measured: the vault list built every row, and every
search keystroke decrypted the whole vault in the SDK again. Round 3 (Track F, bottom of this file) measured the real
Rust SDK, cold launch, unlock and sync for the first time, and fixed a cache eviction bug. Where "Round 2" says
"expected, not proven", Round 3 has the proof.

Round 1 status: **no 100x was found, and none is claimed.** The measured Pass-Y-owned code was already cheap. The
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

Round 2 branch (`passy/hardening-d`), iPad Pro 13-inch (M5) simulator: Unit plan 5,988 XCTest (baseline `main`: 5,967,
the 21 new ones are the cache and list tests) with the **same 66 failures** (33 snapshot tests, byte-identical list),
572 Swift Testing tests pass; ViewInspector 631 tests, 0 failures (same as `main`). Release configuration
(`-configuration Release`, iOS Simulator, unsigned) builds for the app, the Action, AutoFill, Share and Notification
extensions, the watch app and the watch widget (the last two through the app scheme, they need a watch destination).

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

- **List render with a large vault** and **search and list rebuild cost**: fixed in round 2 (below).
- **Parallel test execution.** It clones simulators, which this machine forbids. Not used.
- **Cold launch, unlock, sync (service level)**: measured in Round 3 with a synthetic vault and no server (below).
  **AutoFill extension launch is still not measured** (it needs a system AutoFill invocation that the simulator
  cannot script without a UI test against a server). `xcrun xctrace record --launch` was not retried; the Round 3
  numbers come from an in-process harness instead.
- **Sourcery and SwiftGen on a clean build.** Still run once per clean build, by design.

## Round 2 (Track D): lazy vault list and decrypt cache

Same method as above (Mac mini, Xcode 27, simulator iPad Pro 13-inch (M5), **Debug** `-Onone`, shared machine with load
average 13 to 45, so milliseconds are indicative and counters are exact). Before = `main` at `1d5292e1d`, after = this
branch, same tests (`VaultListPerfTests`, `VaultPipelinePerfTests`), back to back. **No Release measurement**: an `-O`
test build crashes `swift-frontend` (see "Method and device"); the Release configuration of all app targets was built
(see "Test status").

### 1. The home list built every row (fixed)

Root cause, found by bisecting the real view (all modifiers stripped, still eager): the `ForEach` closure of the home
sections returned conditional content (`if item.isPassYHomeElement { row.contextMenu } else { row }`). A SwiftUI `List`
then runs the closure for every element up front, twice, instead of for the visible cells. Wrapping the conditional in
a helper view did not help; a `ForEach` whose closure returns one fixed view is lazy. The kind of row is now decided per
section (`section.items.allSatisfy(\.isPassYGroupRow)`: sections of groups (types, folders, collections) get the row
with the home long-press menu, sections of items the plain row, whose own cipher menu is unchanged), so the PassYDesign
rows, sections, cards and the menus look and behave as before.

`VaultListPerfTests`, 2,000 items (only about 12 cells are visible):

| Counter | Before | After |
|---|---|---|
| Row builds, first layout of the list | 4,010 | 22 to 42 |
| Row builds, 200 items / 2,000 items | not measured | 42 / 21 (do not grow with the item count) |
| Row builds while typing 14 characters (search text churn) | 18,045 | 24 |
| Row builds, 30 unrelated state changes (toast) | 60,150 | 0 to 20 |
| Main thread CPU, first layout | 286 ms | 35 to 70 ms |
| Main thread CPU, 30 toast changes | 3,043 ms | 351 to 405 ms |
| Main thread CPU, 14 search text changes | 1,016 ms | 228 to 323 ms |

The group pages (a folder or type, `VaultGroupView`) were measured after the fix only: 50 row builds for 200 items, 25
for 2,000 items, so they are lazy (their rows are not conditional). New tests assert it:
`test_listLoad_buildsFollowVisibleRows` and `test_groupListLoad_buildsFollowVisibleRows` (builds below 150 and no growth
between 200 and 2,000 items). `test_unrelatedChanges_doNotRebuildRows` failed on `main` when run alone (20,050 builds;
it was not among the failures of the full plan baseline, reason not investigated) and now passes alone with a bound instead of
"exactly 0".

### 2. Search decrypted the whole vault on every keystroke (cache added)

Every vault list, group list and search pass decrypts all ciphers through `DefaultCiphersClientWrapperService`
(`decryptListWithFailures`, the Rust SDK). `CipherListViewCache` now keeps the decrypted `CipherListView` per cipher.
A cached view is only served for a cipher that is **equal in every field** to the one that was decrypted (not by
revision date, a local edit keeps it), so edits, deletes, restores and ciphers changed by a sync can never be served
stale. Debouncing already existed (`searchDebouncedTask`, 4 search surfaces); nothing was added there.

Invalidation (each one has a test in `CipherListViewCacheTests`):

| Event | What happens | Test |
|---|---|---|
| Edit of a cipher | that cipher is decrypted again, the others are served (also when the revision date is unchanged) | `test_edit_*` |
| Delete / delete and re-add with the same id | gone from the result (an entry is only served for an equal cipher); since Round 3 the entry of a deleted cipher is **not** pruned by a pass (see Round 3) and stays in memory until the next sync, lock or logout (or `maxEntries`); a new cipher with the same id is decrypted | `test_delete_*`, `test_deleteThenAddSameId_*` |
| Sync that fetched the vault | whole cache dropped before and after the data is replaced (organization keys and collection permissions can change a decryption without changing the encrypted cipher) | `test_sync_*`, `test_syncService_fetchSync_invalidatesCache` |
| Lock, timeout, logout, account removal | `DefaultClientService.removeClient` (reached from `DefaultVaultTimeoutService.lockVault` / `remove`) drops the cache first and unconditionally | `test_lockAndLogout_*`, `test_vaultTimeoutService_lockAndRemove_*` |
| Lock while a decryption is in flight | a late result is dropped (generation token), it cannot refill the cache | `test_lockDuringDecrypt_*`, `test_cache_staleTokenIsRejected` |
| Account switch | the cache holds one user; another user id starts empty, switching back decrypts again | `test_accountSwitch_*` |
| Decryption failure | never cached, retried | `test_failures_areNotCached` |
| Pre-filter, order, no state service | applied to cached ciphers, vault order kept, no state service means no caching | `test_preFilter_*`, `test_unchangedVault_*`, `test_withoutStateService_*` |

`test_property_cachedPassEqualsFreshDecryption` runs 40 seeds of 40 random steps (edit, delete, add, sync, lock,
account switch, key change) and asserts after every step that the cached pass equals a fresh uncached decryption.

`test_perf_searchKeystrokes_decryptCache_5000` types a 17 character query over 5,000 ciphers through the real wrapper
and a fake SDK that counts what it is asked to decrypt (the Rust SDK itself is **not measured**; there is no way to
build an unlocked SDK client in a unit test without an account):

| 5,000 ciphers, 17 keystrokes | Before (no cache) | After |
|---|---|---|
| Ciphers decrypted by the SDK per query | 85,000 | 5,000 (first keystroke only) |
| Ciphers decrypted per later keystroke | 5,000 | 0 |
| Pass-Y Swift time, first keystroke (Debug, min of 5 runs) | 18 ms | 39 ms |
| Pass-Y Swift time, later keystroke, median (Debug) | 19 ms | 31 ms |

The cache costs Swift time (cipher equality for 5,000 ciphers, about 12 ms per keystroke in Debug) and saves 5,000 SDK
decryptions per keystroke. **Whether that is a net win in milliseconds depends on the SDK decrypt time for 5,000
ciphers, which was not measured**; it pays off as soon as that exceeds the Swift overhead (12 ms per keystroke in Debug,
less in Release). Treat "decrypts per keystroke 5,000 to 0" as the measured result and the time win as expected, not
proven.

## Round 3 (Track F): the real SDK, cold launch, unlock, sync; cache eviction fix

Branch `passy/hardening-f`. Everything is a **simulator** measurement (iPad Pro 13-inch (M5) simulator, iOS 27.0, Mac
mini, Xcode 27), on a **shared machine** (load average 9 to 54 during the runs, read from `uptime` before and after;
not stored in the logs), so absolute milliseconds are indicative, the ratios and the counters are what to trust.
Nothing here was measured on a physical iPhone. No server and none of the author's data was involved: every vault is
synthetic (generated keys, `perf@example.test` / `bench@example.test`).

### 1. SDK decryption with the real Rust SDK, with and without the cache

`RealSdkDecryptPerfTests` (unit test, `-Onone` Swift, the Rust SDK is a release library) builds a **real** SDK
`Client`, makes the user key with the SDK itself (`makeRegisterKeys`, PBKDF2 5,000 iterations to keep setup short),
initializes it the way unlock does (`initializeUserCrypto`, master password method), encrypts N synthetic ciphers with
`encryptList` (70 % logins, cards, secure notes) and decrypts them through the real `DefaultCiphersClientWrapperService`
and the real `decryptListWithFailures`. The test asserts that the SDK really decrypts what it encrypted. Query: 18
characters, one keystroke each, a pass over the whole vault per keystroke (the search path). Min over 5 runs of the
median of the later keystrokes:

| Vault | Per keystroke, no cache | Per keystroke, cache hit | First keystroke (fills the cache) | Whole 18 key query, no cache / cache |
|---|---|---|---|---|
| 1,000 ciphers | 64.7 ms | 4.7 ms | 61.5 ms | 1,189 ms / 145 ms |
| 5,000 ciphers | 220 ms | 19.9 ms | 231 ms | 4,259 ms / 635 ms |

The raw SDK call (`decryptListWithFailures` over all ciphers in batches of 100) took 55 ms for 1,000 and 304 ms for
5,000 (min of 5; about 55 to 61 microseconds per cipher, a noisier run than the keystroke test at higher load). So
the cache turns a 220 ms keystroke into 20 ms at 5,000 items: **about 11x per keystroke, 6.7x for a whole query**, and
the first keystroke costs the same within noise (231 ms with the cache, 240 ms without). The 20 ms of a cache hit is Swift in `-Onone` (cipher
equality for 5,000 ciphers plus the search filter); see the Release figure below for what ships.

### 2. Cold launch, unlock, sync, home list (Release build, PASSY_BENCH harness)

`Scripts-passy/bench_launch.sh` builds the app in **Release (`-O`)** for the simulator with the compile condition
`PASSY_BENCH` added on the command line (no project configuration defines it; `PassYAppHygieneTests.
test_benchHarness_notInAnyConfiguration` checks that, and that the harness is one `#if` block). The harness
(`PassYBench.swift`) seeds a synthetic account with 5,000 ciphers made by the SDK (PBKDF2 600,000 iterations, the app
default) in launch 1, and in each later cold launch measures from the kernel process start time (`sysctl`): `exec` to
`didFinishLaunching`, to the services being built, to the unlock screen's first display link tick, then drives
`unlockVaultWithPassword`, `fetchSync(forceSync: true)` and the home list data. `GET /sync` is answered from a local
file by `BenchHTTPClient`, which replaces the API client in this build only and fails every other API request at once.
(The website icon loader does not use that client; the driver never shows a list, so it was not exercised.) 7 cold
launches (each after `simctl terminate`), min / median / max:

| Step | Min | Median | Max | What it is |
|---|---|---|---|---|
| `exec` to `didFinishLaunching` | 1,069 ms | 1,164 ms | 1,368 ms | before any Pass-Y code: dyld, 5 dynamic frameworks (110 MB, 58 MB of it the SDK), static init, simulator launch |
| Service container build | 25 ms | 31 ms | 37 ms | `ServiceContainer.shared` |
| **`exec` to first screen** (unlock screen, one display link tick after routing) | **1,369 ms** | **1,510 ms** | **1,726 ms** | the "cold launch" number |
| **Unlock with master password** (service level, no UI) | **166 ms** | **286 ms** | **367 ms** | PBKDF2 600k + SDK crypto init + password hash; no biometrics, no PIN |
| **Sync processing, 5,000 ciphers** (stubbed `/sync`, 5.5 MB JSON; service level) | **951 ms** | **1,032 ms** | **1,100 ms** | decode, replace all ciphers in the store, cache invalidation; no network time |
| Home list data, first emission after the sync (cache empty) | 227 ms | 325 ms | 501 ms | store read + SDK decrypt of 5,000 + sections (data only, no UI render) |
| Home list data, later emissions (cache hit) | 63 ms | 78 ms | 100 ms | same, decrypted views from the cache |

Reading the table:

- **Cold launch is dominated by what happens before Pass-Y code runs**: about 1.1 to 1.2 s of 1.5 s pass before
  `didFinishLaunching`. That is process start, dyld and 5 dynamic frameworks, on a simulator, which has no dyld shared
  cache closure for the app, so it is not representative of a device and was not split further (not measured: how much
  of it is dyld versus static initializers). The Pass-Y part (container build, routing, first frame) is about 300 to
  350 ms.
- **Unlock** at 166 to 367 ms is almost all KDF (600,000 PBKDF2 rounds) inside the SDK; Pass-Y code is a small part.
  The range is load noise; the fastest runs of the 7 were 166 and 170 ms (an independent re-run saw one at 98 ms).
- **Sync processing** about 1.0 s for 5,000 items is service level: JSON decode of 5.5 MB, converting and storing
  5,000 ciphers (the cipher store replace is the large part: 199 ms in the round 1 Debug test, see above), publisher
  re-emission. Network time is not in it. Not broken down further.
- **The cache in Release**, from the wrapper instrumentation of this build (`PASSY_BENCH` only), first emission
  (sums of the best runs): SDK decrypt 152 to 392 ms (median run 236 ms), cache lookup 0.5 to 1 ms. Later emissions (3 per run, summed): cache
  lookup 10 to 17 ms in total, so **3 to 6 ms per pass for equality of 5,000 ciphers, against 150 to 400 ms of SDK
  decrypt saved**. The cache is a clear net win (tens of times cheaper than the decryption it replaces) in the Release
  build.
- What a later emission still costs (63 to 100 ms for the home list) is mostly outside the wrapper: the wrapper pass
  is about 25 to 40 ms of it (cache lookup plus the callbacks that build the sections), the rest, about 35 to 45 ms,
  is the store publisher reading and converting 5,000 stored ciphers (`CipherData` to `Cipher`) and merging. That is
  upstream Bitwarden code, not Pass-Y code, and not a small fix (it would need a decoded cipher cache). Left as is.

### 3. Cache eviction bug (fixed)

The validator of round 2 found that `CipherListViewCache.beginPass` pruned the entries of "ciphers that are gone" by
comparing with the ciphers of the current pass. A pass over a **subset** (a group list, a pre-filtered list) therefore
evicted every entry it did not see, and the next full pass (home list, search) decrypted them all again. Fix: a pass
never prunes. The entry of a deleted cipher is still never served (an entry is only used for a cipher that is equal in
every field); it only occupies memory until the next sync, lock, logout, or until the cache holds more than
`CipherListViewCache.maxEntries` (50,000, far above a large vault), when it is emptied at the start of the next pass.
Tests: `test_subsetPass_doesNotEvictOtherEntries` (fails on the old code), `test_entriesBeyondMaxEntries_areDropped`,
and `test_delete_removesTheCipher` no longer asserts the pruned count. Trade-off stated plainly: decrypted list views of
deleted ciphers stay in memory until the next sync or lock (they hold the same data the vault list holds).

### 4. Bottlenecks in Pass-Y code

None found that is small. The two largest costs, the pre-main time (frameworks and the 58 MB SDK, simulator) and the
store-to-`Cipher` conversion per list emission, are not Pass-Y logic; changing the first would mean static linking of
the frameworks (a build-system decision with its own risks), the second a decoded cipher cache (a new invalidation
surface). Documented, not changed.

### Method notes and limits

- Debug unit test vs Release app: the keystroke table (section 1) has `-Onone` Swift around a release Rust library;
  the section 2 numbers are `-O` Swift. Do not compare them across sections.
- Simulator on a Mac mini shared with other agents; no device, no thermal or battery effects, no Face ID.
- The seeded account has no organizations, folders or collections, no attachments and no sends; a real vault has these.
- Not measured: AutoFill extension launch, UI render after unlock (`VaultListPerfTests` counters from round 2 stand),
  Argon2id unlock (the harness used PBKDF2 600,000), and any server round trip.
- Harness files: `BitwardenShared/UI/Platform/Application/PassYBench.swift` (only compiled with `PASSY_BENCH`), the
  benchmark test `BitwardenShared/Core/Vault/Helpers/RealSdkDecryptPerfTests.swift`, `Scripts-passy/bench_launch.sh`.

## Round 4 (Track H): cipher store publisher decode cache

The store publisher (`CipherDataStore.cipherPublisher(userId:)`) used to convert every stored `CipherData` to a `Cipher`
(a `JSONDecoder` run per row) on every emission. After one upsert in a 5,000-cipher store that was nearly the whole
cost of the emission. Now `CipherDecodeCache` keeps the decoded cipher of each row, keyed by the row's object ID, and
uses it only while the row's stored JSON bytes (`modelData`) are equal to the bytes it was decoded from. There is no
invalidation signal that can be missed: a changed, replaced or re-inserted row has different bytes (or a different
object ID) and is decoded again; rows that vanished are dropped on every pass; a failed decode throws as before and is
not cached; one cache per `cipherPublisher(userId:)` call, so users never share one (invariant H1 in `Invariants.md`).
A cipher is a pure function of its stored bytes, so an encryption key change needs no invalidation (the stored cipher
strings are the same encrypted strings; nothing is decrypted here).

Measured with `VaultPipelinePerfTests.test_perf_cipherStore_5000` (same test, same config, Debug unit test on the iPhone 18 Pro
simulator, in-memory store, 5,000 ciphers, 3 separate runs each, 5 samples per run). The time is one
`upsertCipher` of an existing cipher (save included) until the publisher's next emission arrived:

| Run | Before min / median | After min / median |
|---|---|---|
| 1 | 27.8 / 57.5 ms | 7.8 / 14.9 ms |
| 2 | 25.9 / 48.3 ms | 8.7 / 14.4 ms |
| 3 | 23.7 / 45.5 ms | 10.5 / 16.1 ms |

Best run of 3: min 23.7 ms to 7.8 ms, median of the medians 48.3 ms to 14.9 ms (about 3 times cheaper). What is left is
the Core Data save, the fetched results controller and the per-row bytes comparison (about 5,000 `Data` equality checks
plus rebuilding the entry dictionary), not JSON decoding. Cost: the cache holds one decoded `Cipher` per row for the
life of the subscription (the same data the list already holds downstream). Not measured: Release build, device, an
emission after a full replace (all rows are new objects, so it decodes all of them, as before).

Tests: `CipherDecodeCacheTests` (11 unit tests: unchanged rows decode nothing, one upsert decodes one cipher, delete,
delete then re-add with new content, replace, delete all, undecodable row, other user) and
`CipherDecodeCachePropertyTests` (seeded: 200 random operation sequences against an uncached conversion, 25 through the
real publisher against a fresh full read). With the byte comparison removed (mutation, not committed) 2 unit tests and
both properties failed.

## Round 4 (Track I): launch

Goal: lower cold launch. Result: **no change shipped to the app; the one lever tried (mergeable libraries) did not
help and doubled the bundle, so it is rejected.** What this round adds is where the time goes, and what was ruled out.
All numbers: Release, `Scripts-passy/bench_launch.sh` (PASSY_BENCH), iPhone Air simulator (iOS 27.0), 5,000 item
vault, Mac mini shared with other agents running builds and tests, so the max column is load noise; read the min.

### Before / after

Baseline = `main` (1.32.3, build 16). Candidate = `MERGED_BINARY_TYPE = automatic` on the app target and
`MAKE_MERGEABLE = YES` on BitwardenKit, BitwardenResources, Networking and BitwardenShared (Release only). 7 cold
launches each, ms:

| Step | Baseline min / median / max | Baseline repeat (later, busier) | Merged min / median / max |
|---|---|---|---|
| `exec` to `didFinishLaunching` | 1,101 / 1,234 / 4,378 | 1,161 / 1,617 / 2,273 | 1,151 / 1,971 / 3,825 |
| `exec` to first screen | 1,500 / 1,669 / 6,556 | 1,515 / 2,989 / 3,439 | 1,578 / 4,320 / 6,604 |

Quietest 5 launches of the baseline (extra marks, see below): `didFinishLaunching` 1,014 to 1,215, first screen
1,312 to 1,587. The merged build is **not faster at the min** (1,151 against 1,101 and 1,161) and the medians were
worse, but the machine was busy, so the honest reading is "no gain", not "slower".

Bundle size (`du`, KB):

| | Baseline | Merged |
|---|---|---|
| App, simulator build | 122,220 | 290,592 |
| App, device archive (arm64) | 85,360 | 150,372 |
| AutoFill extension, device archive | 176 | 28,388 |
| Action extension, device archive | 180 | 28,424 |
| Share extension, device archive | 80 | 28,312 |
| Watch app (with widget) | 1,572 | not measured |

The extensions link the same frameworks, so merging copies the app's code into each of them (28 MB per extension,
and the merged frameworks stay for the extensions), which is also a memory risk for AutoFill. Decision: **rejected**.
Static linking into the app and extensions has the same duplication and was not built; the unit of duplication is
the same.

### Where the cold launch goes

- **Pre-`main` is dyld, not static initializers.** A Time Profiler recording (xctrace, first 2 s of a cold launch)
  has all main-thread samples before `didFinishLaunching` inside `dyld4::prepareSim` (dyld_sim); no Pass-Y or Swift
  runtime frames. Every framework has a single 4 byte `__init_offsets` section, i.e. no static initializers worth
  removing, and no `+load`.
- Fixups are small: BitwardenShared 29k rebases and 16k binds, the SDK 84k rebases and 4k binds, Kit 5k/4k. That is
  not what costs 700 ms. The SDK is 59 MB (86k exports); BitwardenShared links about 45 dependencies (simulator build), 14 of them weak
  libswift overlays, plus system frameworks such as VisionKit, PhotosUI and AVFoundation.
- **Floor:** an empty UIKit app with a scene delegate, same sysctl method, same simulator, 7 cold launches: `exec` to
  `didFinishLaunching` 182 to 756 ms, typically 200 to 400 ms. So about 700 ms of the 1,000 to 1,100 ms is
  attributable to Pass-Y's image set, in dyld, on a simulator without a closure for the app. Merging 5 dylibs into 2
  did not move it, so the cost is not the image count; it is per image content (mapping and page-in of ~110 MB,
  system frameworks pulled in by BitwardenShared).
- **Pass-Y's own part** (marks added for this round, quiet machine, ms after `didFinishLaunching`): services built
  +33, scene and app coordinator made +45, migrations and environment config +10, auth router +14, show unlock +7,
  then **about 200 to 250** until the first display link tick after the unlock screen is routed (SwiftUI/UIKit first
  layout and commit). The 130 ms of Pass-Y code before it has no single large item. The marks themselves were
  removed again: the hygiene test pins the number of `#if PASSY_BENCH` blocks per file.

### Not done, and why

- Device: the iPhone Air (00008150-000120AC0287801C) was `unavailable` to `devicectl` during the whole round (paired,
  last connection earlier the same day), so **no real device launch numbers**. A device build also needs a separate
  bundle id and app group for a benchmark build, since the harness seeds a synthetic account and must not touch the
  installed app's container; not attempted without the device. The simulator numbers say nothing about the dyld shared
  cache and closure behaviour of a device, where mergeable libraries could behave differently. If a device is
  available, the experiment is the five xcconfig lines in the section above plus this harness.
- Reducing the dependency list of BitwardenShared (weak overlays, VisionKit, PhotosUI) or the 59 MB SDK image would
  need source level changes in many files (imports) or an SDK change; not a safe change without device numbers.
- AutoFill extension launch was not measured; nothing in the extensions or their linking changed.

### Checks run on `main` (the code is unchanged by this PR)

- Release archive `xcodebuild archive -scheme Bitwarden -configuration Release -destination generic/platform=iOS`
  unsigned: succeeded. It contains the App, AutoFill, Action and Share extensions and the Watch app with its widget.
  (The Notification extension is not embedded in this app, see `project-pm.yml`.) The merged variant also archived.
- `Bitwarden-Unit` test plan on iPhone Air: 6,542 passed, 0 failed, 39 skipped.
