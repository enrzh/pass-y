# Invariants of Pass-Y's own code

Scope: the code Pass-Y added to or changed in upstream `bitwarden/ios` (`git diff 86f0995a20..main`), not upstream's own
logic. Written for the hardening push (see [Hardening-Plan.md](Hardening-Plan.md)).

## How to read the status

| Status | Meaning |
|---|---|
| **property-tested** | A seeded property test (`*PropertyTests.swift`, helper `TestHelpers/Support/PropertyTesting.swift`) generates 200-1000 inputs per run from a fixed seed. A green run means "no counterexample among these inputs", not "proved". A failure prints the seed, the case number, the shrunk minimal input and the original input. |
| **exhaustive** | Every value of a stated finite domain is checked. This is a proof for exactly that domain and nothing beyond it. |
| **counterexample found** | The property failed; the bug was fixed in its own commit and the property stays as regression test. |
| **not checkable** | Cannot be checked in a unit test; the reason is given. |

There is no formal proof tooling for Swift in this repository (no SMT solver, no Lean/Coq/Dafny extraction), so no
invariant is claimed "formally proven" beyond the exhaustive ones above.

Run: `Bitwarden-Unit` test plan; each property prints `[property] <name>: <n> cases` to the test log. Replay another
sample with `TEST_RUNNER_PASSY_PROPERTY_SEED=<hex>`.

## Catalogue

### Keyboard (QuickType) suggestions and codes (`ca38033e2`)

| # | Invariant | Status | Test |
|---|---|---|---|
| K1 | One password identity per web URI of a login, in URI order, trimmed, no duplicates; bare hosts get `https://`; `androidapp://`, `iosapp://`, a malformed scheme (`my_app://`, `://x`), regular-expression, "never" and empty URIs get none | **counterexample found, fixed** (`38a41a755`): a bare host with `://` later in its path or query (`example.com/redirect?u=https://other`) was taken for a URI with scheme `example.com/redirect?u=https` and dropped | `CredentialIdentityFactoryPropertyTests.passwordIdentitiesCoverEveryWebUriInOrder` (1000 cases) |
| K2 | One-time code identities have the same addresses in the same order as the password identities, and exist only with Premium (or organization TOTP) and a TOTP key | property-tested | `oneTimeCodeIdentitiesMirrorPasswordIdentities` (500) |
| K3 | Every identifier is an `http(s)` URL with a host that iOS can read; nothing is created without a user name | property-tested | `identifiersAreReadableWebAddresses` (1000) |
| K4 | A keyboard-filled code is replaced by the next one exactly when less than 5 s are left; the wake-up date is in the next code period and at most 5 s away; a period of 0 never waits | property-tested (fractional dates, periods 1 to 600) | `AutofillCredentialServicePropertyTests` (1000 + 200) |
| K5 | The wait decision flips exactly once per period, at 25.01 s of a 30 s period | **exhaustive** over one 30 s period in 1/100 s steps (3000 points) | `decisionFlipsOnceAtFiveSecondsLeft` |

### Layout preferences ("Customize", `80b453414`, `d579bc951`, `6487cdace`)

| # | Invariant | Status | Test |
|---|---|---|---|
| L1 | `decode(encode(p)) == p` for every preferences value with unique orders | property-tested (1000) | `PassYLayoutPreferencesPropertyTests.encodeDecodeRoundTrip` |
| L2 | Decoding is idempotent and only drops repeats from orders (no identifier lost) | property-tested (500) | `decodingIsIdempotentAndDropsRepeats` |
| L3 | A version 1 payload migrates without loss: hidden tiles become rows, order and flags stay, the countdown switches are switched back on, the version is current | property-tested (500) | `versionOneMigrationKeepsAllFields` |
| L4 | Missing, mistyped or unknown (newer) fields fall back to their default and never discard the valid fields | property-tested (500) | `lenientDecodingKeepsValidFields` |
| L5 | `ordered(items, by: order)` is a permutation, items outside the order keep their position, listed ones follow the order, empty order is identity | property-tested (1000) | `orderedIsAStablePermutation` |
| L6 | The home split is lossless: cards + rows = input, each in the user's order | property-tested (1000) | `partitionCardsLosesNothing` |
| L7 | The section split is lossless; hidden = exactly the hidden set | property-tested (1000) | `partitionSectionsLosesNothing` |
| L8 | Whatever the stored order holds, every known tile and section comes back exactly once | property-tested (500) | `knownTilesAndSectionsAlwaysComplete` |
| L9 | `passYMove` is SwiftUI's `move(fromOffsets:toOffset:)` | property-tested against SwiftUI as oracle (1000) | `passYMoveMatchesSwiftUI` |
| L10 | Moving elements or sections keeps every stored identifier (also those of deleted folders and sections of a newer app version) without repeats; the visible order is the SwiftUI move of the visible order | property-tested (1000); **gap found in review, fixed** (home redesign): `moveSections` was not covered and rewrote the order with the known sections only and dropped the identifiers of a newer version | `moveElementsKeepsEveryIdentifier` |
| L11 | Card moves (to front, earlier, later, to end): the result is the expected neighbour move, `canMove` is false exactly when nothing changes, identifiers not shown stay stored | **exhaustive** for 0 to 6 cards x every card x 4 moves x 2 stored-order states (224 checks) | `cardMovesExhaustiveForUpToSixCards` |
| L12 | `setCard`/`setSection` are exact inverses and change nothing else | property-tested (1000) | `switchesAreExactInverses` |
| L13 | Every type tile has a home element identifier Customize knows (`knownTiles`), none looks like a folder element | **exhaustive** over the 11 type tiles | `homeElementIdentifiersAreKnown` |
| L14 | "Hide empty cards" drops exactly the item type tiles with count 0, never a folder card, never the built-in folders Archive and Trash (they stay visible when empty), never a tile with items | property-tested (500) | `emptyTypeCardFilterDropsOnlyEmptyTiles` |
| L15 | A layout stored or synced by 1.32.8 (version 2, its five sections in any order, repeats, unknown ids, hidden and collapsed sets) decodes and shows the section added later ("Recently used") exactly once, first, shown and expanded, the old sections in their stored relative order; an app that knows only the 1.32.8 sections ignores the new id in an order written by this version | property-tested (500) | `newSectionAppearsExactlyOnceInOldLayouts` |

A section added later is added to `knownSections` only, without a version bump: a higher `version` makes 1.32.8 treat a
synced layout as "newer" (C1) and never apply it. Known limit (not checkable here, by design): a 1.32.8 device that
reorders sections writes an order without the new id; this version then shows the new section at its natural place
(first) again, still exactly once.

### iCloud layout sync (`0f2113e65`, `294fa812d`)

| # | Invariant | Status | Test |
|---|---|---|---|
| C1 | A payload round-trips; a newer schema or layout version is "newer" (never applied), a payload without schema, layout sections or a valid date is "broken" | property-tested (1000) | `PassYLayoutCloudSyncPropertyTests.payloadRoundTripAndClassification` |
| C2 | No byte string from iCloud is ever read as a payload (and parsing never crashes) | property-tested (1000 random byte strings; not a proof for all inputs) | `garbageNeverParsesAsPayload` |
| C3 | Two devices with the same iCloud account end on the same layout once iCloud delivered everything, for any interleaving of edits, waits, pushes, pulls and foreground events, with agreeing and with skewed clocks | **counterexample found, fixed** (`523b9fb09`): two devices that changed the layout at the same instant (same `modifiedAt`) kept their own layouts forever | `devicesConverge` (500 operation sequences, 2 devices) |
| C4 | An edit on one device reaches the other | property-tested (500) | `lastEditWins` |

The model of iCloud in C3 is the app's own fake (one server value, a replica per device, a device only pushes what it
changed, a replica with an unsent change is not overwritten). The real `NSUbiquitousKeyValueStore` timing and its merge
rules are **not checkable** here.

### Recently used (home redesign)

| # | Invariant | Status | Test |
|---|---|---|---|
| R1 | Opening an item puts its id first; the stored list has no repeats, no empty ids, at most 8 ids, the others keep their order (the oldest drop out) | property-tested (1000) | `PassYRecentlyUsedPropertyTests.recordingPutsTheItemFirstAndKeepsTheRest` |
| R2 | Any sequence of opens gives the last 8 distinct ids, newest first; opening the newest item again changes nothing | property-tested (500) | `repeatedRecordingStaysBounded` |
| R3 | The section shows only items the vault list passes (existing, not in the trash, not archived), in the stored order, each once, at most 5 | property-tested (1000) | `shownItemsExistInStoredOrderAtMostFive` |

Only cipher ids are stored, per user in the app settings of the device (`passYRecentlyUsedCipherIds_<userId>`), never in
the layout preferences that iCloud mirrors; they are removed on every logout and account deletion
(`StateServiceTests.test_logoutAccount_recentlyUsed`). Opening an item records it, an app extension (AutoFill opens
items through the same coordinator) never does (`VaultCoordinatorTests.test_navigateTo_viewItem_recordsRecentlyUsed`,
`..._inExtension_doesNotRecordRecentlyUsed`); the real extension process is **not checked** (unit tests use a mock
`isInAppExtension`).

### Offline copy (`cafc2097b`, `a901c2ac0`)

| # | Invariant | Status | Test |
|---|---|---|---|
| O1 | `decode(encode(copy)) == copy` | property-tested (500, dates with whole milliseconds) | `OfflineCopyPropertyTests.encodeDecodeRoundTrip` |
| O2 | Dates finer than a millisecond come back within 1 ms (the file format keeps milliseconds; nothing compares writes that close) | property-tested (500); a documented limit, not a bug | `subMillisecondDatesRoundTripWithinOneMillisecond` |
| O3 | The fingerprint ignores only `createdDate` (an unchanged vault is not rewritten after every sync) and changes with any content change (e-mail, items, folders, user, server) | property-tested (500) | `fingerprintIgnoresOnlyTheDate` |
| O4 | A file of a newer format and any unreadable file are rejected (never half read); older formats are accepted | property-tested (300) | `decodeRejectsNewerFormatsAndGarbage` |
| O5 | One stable file name per account (`vault-<16 hex>.passycopy`), no user id or e-mail in it, different for different users (over the sample) | property-tested (1000) | `fileNameIsStableOpaqueAndDistinct` |
| O6 | `.name.icloud` placeholders map back to `name`, other names are unchanged | property-tested (1000) + 2 fixed edge cases | `realNameStripsOnlyPlaceholders` |
| O7 | Server match is reflexive and symmetric; a side that says nothing matches everything | property-tested (1000) | `isSameServerIsAnEquivalenceWhereBothSidesSpeak` |
| O8 | Notation does not change the server: host case, trailing slash, the default port of the scheme | **counterexample found, fixed** (`a1f7cf591`): `https://a.b` and `https://a.b:443` were different servers | `OfflineCopyServerMatchPropertyTests` (500) |
| O9 | The account made from a copy keeps user id, e-mail and key derivation settings | property-tested (300) | `accountFromCopyKeepsIdentity` |
| O10 | The copy is restored only with the right master password and a wrong password writes nothing | **not checkable**: needs the Bitwarden SDK key derivation, unit tests only use a mock verifier | covered by example tests in `OfflineCopyServiceTests` against the mock |
| O11 | The iCloud container and the local cache hold the same copy | **not checkable**: needs a real iCloud container and file coordination; the unit tests use `FakeOfflineCopyStore` | - |

### Offline saving (`a901c2ac0`)

| # | Invariant | Status | Test |
|---|---|---|---|
| P1 | At most one pending change per item; the queue equals the model (new while down: add; edit while down: update, an unsent item stays "add"; edit with the server up: sent and cleared, except an unsent item) after every operation of random sequences | property-tested (300 sequences of up to 14 operations, real `DefaultCipherService`, canned HTTP) | `CipherServicePendingChangesPropertyTests` |
| P2 | Every kept edit gets a new version (an edit during a send is noticed by it) | property-tested within P1 | same |
| P3 | With the server back, a send sends every pending change and empties the queue | property-tested within P1 | same |
| P4 | Exactly the transport errors (except cancelled) and the gateway answers 502/503/504 mean "server unreachable" | **exhaustive** over HTTP 100-599 and 14 `URLError` codes | `PassYMiscPropertyTests.serverUnreachableIsExactlyTransportAndGatewayErrors` |
| P5 | `Cipher.copy(id:revisionDate:)` changes those two fields and nothing else; copying back restores the original | property-tested (500) | `cipherCopyChangesOnlyIdAndRevisionDate` |
| P6 | A pending change survives the settings store unchanged, version included | property-tested (300) | `pendingChangeCodableRoundTrip` |
| P7 | Conflicts (an item changed on the server meanwhile is kept as a separate item), deleting offline, attachments | **not checkable** here: the server side is a canned response, no server model; example tests only | `CipherServicePendingChangesTests` |

### Encrypted backup (`ded5aa21b`)

| # | Invariant | Status | Test |
|---|---|---|---|
| B1 | `isOwnBackup(fileName(u, d), u)` and no other account's backup is recognized as own | property-tested (1000) | `EncryptedBackupPropertyTests.fileNameRoundTripsThroughIsOwnBackup` |
| B2 | File names sort like their dates (the rotation removes the lexicographically oldest) | property-tested (1000) | `fileNamesSortChronologically` |
| B3 | Any damaged name (dropped or added character, wrong extension, prefix, separator, letter in the date) is not an own backup, so a foreign file is never rotated away | property-tested (1000) | `isOwnBackupRejectsMutatedNames` |
| B4 | The account tag is 8 lowercase hex digits and deterministic | property-tested (500) | `accountTagIsStableAndDistinct` |
| B5 | Rotation keeps the new file and the newest 4 older own backups (5 in total), never touches other accounts' backups or other files | property-tested (500 random folders) | `writeRotatesOnlyOwnBackups` |
| B6 | A failed write throws and removes nothing | property-tested (200) | `failedWriteRemovesNothing` |
| B7 | Write errors map to out of space, no access, folder missing or "write failed" (with the system text), also when wrapped as an underlying error, and a foreign error domain is never a disk error | **exhaustive** over 8 POSIX and 7 Cocoa codes, direct and wrapped | `failureMappingExhaustive` |
| B8 | Only a password-protected encrypted export (encrypted, passwordProtected, non-empty data and salt) is ever written | property-tested (1000) + 3 fixed edge cases | `passwordProtectedExportNeedsEveryMarker` |
| B9 | What is written decrypts with the stored password and contains the vault (encrypt/decrypt round trip) | **not checkable**: the export is made and read by the Bitwarden SDK (Rust); the service tests use a mock export | - |
| B10 | The automatic run is due after 24 h (1 h after a failure) | **not checkable** as a property without a clock seam: `isAutomaticRunDue` is private; covered by example tests of the service | `EncryptedBackupServiceTests` |

### Verification code countdown (`08552227b`)

| # | Invariant | Status | Test |
|---|---|---|---|
| T1 | Tone: critical for 2 s or less, warning for 3 to 5 s, normal above | **exhaustive** over -5...600 s | `PassYCountdownPropertyTests.toneStepsExhaustive` |
| T2 | The ring shows 1...period seconds (never 0 for a live code) and a fraction in 0...1; the tone matches the seconds | property-tested (1000, periods 1 to 120) | `countdownStaysInRange` |
| T3 | The ring and `PassYCodeExpiry.isExpired` change at the same moment, for every period | **counterexample found, fixed** (`203aae9ac`): for a period that does not divide 978 307 200 s (7, 11, 13 ...) the ring counted from the reference date 2001-01-01 and the codes from 1970 | `ringAndExpiryAgreeOnPeriodBoundaries` (1000) |
| T4 | A code is expired exactly when `now` is in a later period than its generation | property-tested (1000) | `codeExpiryFollowsPeriods` |

### Drag-down sync (`f25669573`, `a901c2ac0`)

| # | Invariant | Status | Test |
|---|---|---|---|
| S1 | A failed sync is reported once and correctly: cancelled is silent and not logged; no session shows the "offline copy" note; an unreachable server shows the "saved items" note; anything else is an error dialog; a success reports nothing | **exhaustive** over 11 error classes x 2 session states x success/failure (44 combinations) | `PassYPullToSyncPropertyTests.failureReportingExhaustive` |
| S2 | The spinner leaves exactly at `max(min(minimum, limit), min(sync time, limit))` (never before `min(minimum, limit)`, also for an instant sync), the sync runs exactly once, is never cancelled and ends at its own time | property-tested on a manual clock (500 cases, all durations exact, instant, deterministic) | `spinnerTimingIsExact` |
| S3 | A sync slower than the limit does not hold the spinner (it leaves at the limit) and keeps running to its end | property-tested on a manual clock (300 cases) | `spinnerLeavesAtTheLimitWhileSyncGoesOn` |
| S4 | The real clock (what the app uses) keeps the lower bound of S2 and runs the sync once | property-tested (10 short cases, lower bound only, so load cannot fail it) | `realClockSpinnerStaysAtLeastTheMinimum` |

`PassYPullToSync.run(clock:minimum:limit:_:)` takes the clock (the app passes the real one); the properties pass
`ManualClock` (`TestHelpers/Support/ManualClock.swift`), which only moves when the test advances it.

### List processors: Select mode, bulk delete and move (`d78424547`, `1ba3e244f`)

| # | Invariant | Status | Test |
|---|---|---|---|
| R1 | Home search results (`VaultListProcessor`): for any sequence of select, Select mode on/off, end of search, delete (confirmed or cancelled) and move over items that succeed or fail in each of the four ways (fetch returns nothing, fetch throws, permanent delete throws, ok): selection, Select mode, toast, alerts, repository calls and logged errors equal a model; a failed item is never toasted as deleted and stays selected, Select mode ends only when nothing failed and nothing is selected, a cancelled confirmation changes nothing, rows without a cipher change nothing and show no toast | property-tested (200 sequences of up to 10 operations) | `CipherBulkActionsPropertyTests.homeSearchResultsFollowTheBulkModel` |
| R2 | The same for the group list (`VaultGroupProcessor`) | property-tested (200) | `groupListFollowsTheBulkModel` |
| R3 | The same inside the trash, where a delete is permanent | property-tested (200) | `trashListFollowsTheBulkModel` |
| R4 | The crash when deleting selected rows in the SwiftUI list (`ec9418e9c`: the list is rebuilt when the result changes, edit mode ends late) | **not checkable** here: it is the behaviour of `List` in a window (view code), not of the processor; covered by the UI chain of ui-r7/ui-r8 only | - |
| R5 | `CipherBulkActions`: ids are processed once and in order, split exactly into succeeded and failed; a cipher that cannot be fetched is failed and never deleted or moved; a throw is logged once and the rest still runs | property-tested (300) | `bulkActionsPartitionTheIds` |
| R6 | Archiving an item of the trash recovers it first (an item with a deleted date is shown only in the trash); if the archive step fails it goes back to the trash, or, without the delete permission, stays in the vault and is reported as such; an item archived before it was deleted is only recovered; nothing is ever deleted permanently on the way | example tests against `MockVaultRepository` | `CipherBulkActionsTests`, `VaultGroupProcessorTests.test_perform_archiveItems_*` |
| R7 | An item the user lacks the permission for (delete, restore, edit of an organization item) is never sent to the repository by a menu, a swipe action or Select mode; in a mixed selection the others run and it is reported and stays selected | example tests | `VaultGroupProcessorTests.test_perform_*_permissions`, `VaultTrashActionTests`, `VaultGroupViewTests.test_swipeActions_permissions` |
| R8 | A list refresh between the recovery and the rollback of a failed archive, or after it, does not deselect the item | example tests with a refresh inside the mocked requests | `VaultGroupProcessorTests.test_perform_archiveItems_trash_refreshDuringRollbackKeepsSelection`, `..._lateRefreshAfterRollbackKeepsSelection` |

### Other

| # | Invariant | Status | Test |
|---|---|---|---|
| M1 | `EnvironmentURLData.isUnconfigured` is exactly "no base URL or the placeholder host"; only a configured server has a display name (host and port) (`ff61e139b`) | property-tested (500) | `PassYMiscPropertyTests.unconfiguredEnvironmentRules` |
| M2 | A saved language that is not shipped falls back to the system default; every shipped one round-trips through its id (`6fa6279d9`) | **exhaustive** over the shipped languages + property-tested for unknown codes (500) | `languageFallback` |
| M3 | The client version sent to the server is a calendar version not older than 2026.10.1 (Vaultwarden 1.38 refuses the login of V2 encryption accounts below, and withholds SSH keys below 2024.12.0) and is not Pass-Y's own version (`a22ec290d`) | checked on the one value | `serverCompatibilityVersionIsRecentCalendarVersion` |
| H1 | The cipher store publisher (`cipherPublisher(userId:)`, decoded cipher cache `CipherDecodeCache`) emits exactly what an uncached full read of the same rows gives, in the same order, after every upsert, delete, replace, delete-all and other-user change. A cached cipher is used only when the row's stored JSON bytes are equal to the bytes it was decoded from (no invalidation signal that could be missed); entries of vanished rows are dropped each pass; a failed decode throws as before and is never cached; one cache per publisher, so users never share one | property-tested (H1a 200 sequences, deterministic; H1b 25 sequences through the real publisher) + unit tests for the edge cases | `CipherDecodeCachePropertyTests.cacheEqualsFreshConversion`, `.publisherEqualsFreshRead`; `CipherDecodeCacheTests` |

## Not checkable (summary)

- Anything the Bitwarden SDK does (encryption, key derivation, export, the master-password check of the offline copy).
- iCloud (key-value store delivery and merge, the ubiquity container, file coordination, quota), the keychain and
  bookmark-scoped folder access: only the app's fakes are exercised.
- Layout, colour, animation and hit areas (UI): snapshot, ViewInspector and UI tests.
- Real timing under load (the drag-down timing rules are checked on a manual clock; only the real-clock lower bound runs against the system clock).

## Fix inventory

Commits `86f0995a20..main` examined: 107 (the 70 whose subject says "fix" plus the 37 more that changed logic files
under `Core/` or the layout classes without the word "fix", for example `ca38033e2`, which changed the keyboard rule and
has no "fix" in its subject). Decision per group:

| Group | Commits | Decision |
|---|---|---|
| Keyboard suggestions for every address, fresh two-step codes | `ca38033e2` | **logic**: K1 to K5 (a counterexample found) |
| Home hides empty type cards | `6487cdace` | **logic**: L14 |
| Layout model, lenient decoding, moves, cards or rows | `80b453414`, `d579bc951`, `3bd634d54` | **logic**: L1 to L13 (`3bd634d54` only re-applies the SwiftUI environment: UI) |
| Layout and website-icons switch over iCloud | `0f2113e65`, `294fa812d` | **logic**: C1 to C4 (a counterexample found) |
| iCloud offline copy | `cafc2097b`, `1a1778b63`, `a901c2ac0` | **logic**: O1 to O9; O10, O11 not checkable |
| Offline saving, sync error notes | `a901c2ac0`, `f25669573` | **logic**: P1 to P6, S1 to S3 |
| Encrypted backup | `ded5aa21b`, `8a9a196d2` | **logic**: B1 to B8; B9, B10 not checkable |
| Code countdown ring | `08552227b` | **logic**: T1 to T4 (a counterexample found) |
| Unconfigured server, languages, client version | `ff61e139b`, `6fa6279d9`, `a22ec290d` | **logic**: M1 to M3 |
| Login push storage key | `0d11bccec`, `2ced4cf18` | config: a settings key and wiring; push is off by default and needs a real server (not checkable) |
| Slim, dead code, assets, strings, plist keys, NFC / YubiKey / Authenticator sync / Premium removal | `0cdb82454`, `edd844c9a`, `c155166f7`, `a032876f9`, `c33d56fab`, `8a46b1f4e`, `e4204c9e9`, `ba67500a8`, `a477432ea` | removal: Track B (dead code) |
| UI rounds ui-r3 to ui-r9 (layout, contrast, hit areas, animation idle stall, keyboard focus, hero symbol, gear clipping, large titles, search bars, native forms, empty states) | the "fix" commits of those rounds | UI: snapshot, ViewInspector and UI tests, not a property |
| Crash and failure handling in list processors (delete of selected rows, more than 12 folders, bulk delete or move with failure, empty-delete toast, free name field) | `ec9418e9c`, `e3307ef62`, `d78424547`, `1ba3e244f` | **logic**: R1 to R3 and R5 (processor harness over `MockVaultRepository`); the list crash `ec9418e9c` and the folder crash `e3307ef62` are view/UI behaviour: R4, not checkable |
| Test, doc, script and release fixes (README, verdicts, test flakes, Release export compliance, privacy manifests) | the remaining commits | tests, docs or config: skip |

Counted honestly: of 107 commits, 9 groups of logic fixes map to **55 property or exhaustive tests** (see above);
the other commits are UI, config, removals or tests and are skipped for the reason in the table. The expected 30 to 50
testable fixes were not there: most "fix" commits of Pass-Y are UI rounds.

## Counterexamples found

| Property | Counterexample (minimal input found by the runner) | Fix |
|---|---|---|
| K1 | `lvej.wwgl.com/redirect?u=https://ky9.mr88b.emb8r.io/x` | `38a41a755` |
| O8 | `https://a.b` vs `https://a.b:443` | `a1f7cf591` |
| T3 | period 7 at 2029-10-20 02:19:42 UTC | `203aae9ac` |
| C3 | `[wait(d0,3600), edit(d1,card colour), wait(d0,3600), edit(d0,subtitle)]` on two devices whose clocks agree | `523b9fb09` |

Mutation check (not committed): changing the code lifetime from 5 s to 4 s, reversing `ordered`, keeping 6 instead of 5
backups, dropping HTTP 504 from "unreachable", accepting regular-expression URIs and putting the date into the offline
copy fingerprint each turned at least one property red.
