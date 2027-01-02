# Rust and optimization audit

Audited commit: `6315d9755bb5b99c4769227107b11235092973dc` (version 1.33.4 (30)). Report only: no Swift, project or
version file is changed by this audit. The audit environment was Linux without a Swift toolchain or Xcode, so a code
change could not have been compiled or tested here.

## 1. Verdict

1. **Do not add a Rust crate now.** The expensive, security-relevant work already runs in Bitwarden's Rust SDK. What is
   left in Swift is small per item, tied to Foundation/Core Data/SwiftUI, or needs data that would have to be copied
   across the FFI a second time.
2. **The best Rust win is calling the existing SDK less often.** Several paths call it once per cipher, or fully
   decrypt ciphers when the cached list view already has every field they use.
3. **The most suspicious hot path is a Swift one.** The home list does TOTP work for *every* cipher, including notes,
   cards and logins without a TOTP key (Q1). The existing benchmarks do not exercise it.
4. **Binary size argues against more Rust.** The SDK is already 58 to 59 MB of about 110 MB of frameworks.

### Top recommendations

| # | Change | Class | Effort | Risk | Basis |
|---|---|---|---|---|---|
| 1 | Skip ciphers without a TOTP key before the premium lookup and SDK call (Q1) | Quick win | S | Low | Call count from code; time not measured |
| 2 | Build AutoFill identities from cached `CipherListView`s (R1) | SDK use | M | Medium | Fields verified; time not measured |
| 3 | Pre-filter, then batch, the watch decryption (R2) | SDK use | S | Low | Call count from code |
| 4 | Look up the account/premium state once per pass (Q2) | Quick win | S/M | Medium | Call count from code |
| 5 | Share one decoded cipher stream; observe one item for details (S3) | Swift | M | Medium | Structure from code |
| 6 | Split the sync benchmark before optimizing sync (S4) | Swift | S | None | About 1.0 s total measured earlier, not broken down |

## 2. Evidence rules

Every number has one of these labels. Numbers with different labels must not be divided by each other.

| Label | Meaning |
|---|---|
| **[M-now]** | Measured in this audit: Rust microbenchmark on Linux x86-64. Not iOS, not ARM, not UniFFI (appendix A) |
| **[M-prev]** | Measured earlier, in [Performance.md](Performance.md). iOS **simulator**, shared Mac. Not re-run here |
| **[Count]** | Number of calls derived by reading the code at the audited commit |
| **[Est]** | Judgement or estimate. Needs a measurement before it is used as a result |

SDK statements:

- **Verified API**: the signature exists in the Swift bindings of the pinned revision
  `052e1852d186e5d6ac810e52eb9254938c331f1b` (`project-common.yml:17`). This proves that it can be called, not how it
  behaves or how fast it is.
- **Used**: the app calls it today (path given).
- **Unverified**: behaviour or performance that was not tested. Listed in section 7.

SDK lines are written `sdk:<file>:<line>` and refer to `Sources/BitwardenSdk/` of `bitwarden/sdk-swift` at that revision.

## 3. What is already Rust, and what is not

| Area | Today | Evidence | Verdict |
|---|---|---|---|
| Key derivation, unlock, hashing, PIN | SDK | `BitwardenShared/Core/Auth/Repositories/AuthRepository.swift:1327`, `BitwardenShared/Core/Auth/Services/AuthService.swift:600` | Done |
| Password strength policy | SDK | `BitwardenShared/Core/Auth/Services/AuthService.swift:894` | Done |
| Cipher list decryption | SDK, batched, cached in Swift | `BitwardenShared/Core/Vault/Services/CiphersClientWrapperService.swift:138` | Done; reuse it more (R1) |
| TOTP codes, app | SDK | `BitwardenKit/Core/Vault/Services/VaultClientService.swift:69`, `BitwardenKit/Core/Vault/Services/VaultClientService.swift:83` | Done; called too often (Q1) |
| TOTP codes, watch | **Duplicate in Swift** | `BitwardenWatchApp/Services/TotpService.swift:17` | Keep (S6) |
| TOTP key parsing for the UI | **Partial duplicate in Swift** | `BitwardenShared/Core/Vault/Services/TOTP/TOTPKey.swift:72` | Keep; the SDK returns code and period only |
| Password, passphrase, username, password rules | SDK | `BitwardenShared/Core/Tools/Repositories/GeneratorRepository.swift:228`, `BitwardenShared/Core/Tools/Repositories/GeneratorRepository.swift:232`, `BitwardenShared/Core/Tools/Repositories/GeneratorRepository.swift:236`, `BitwardenShared/Core/Tools/Repositories/GeneratorRepository.swift:275` | Done |
| Export JSON, CSV, encrypted JSON | SDK | `BitwardenShared/Core/Vault/Services/ExportVaultService.swift:204` | Done |
| Credential Exchange import/export | SDK, with a Swift JSON bridge to Apple's types | `BitwardenShared/Core/Tools/Repositories/ImportCiphersRepository.swift:91`, `BitwardenShared/Core/Tools/Repositories/ExportCXFCiphersRepository.swift:119` | Done; bridge is platform glue |
| Encrypted backup | SDK export, Swift files and fingerprint | `BitwardenShared/Core/Vault/Services/EncryptedBackup/EncryptedBackupService.swift:392` | Keep |
| Hashes and small crypto helpers | Swift, CryptoKit | `BitwardenShared/Core/Auth/Services/AuthService.swift:543` and section S7 | Keep (S7) |
| Policy filtering | SDK | `BitwardenShared/Core/Vault/Services/PolicyService.swift:230` | Done |
| Search matching | Swift | `BitwardenShared/Core/Vault/Extensions/CipherListView+Extensions.swift:101` | Keep (S1) |
| Sorting | Swift, locale-aware | `BitwardenShared/UI/Vault/Vault/VaultList/VaultListItem.swift:37` | Keep (S2) |
| Filtering, grouping, sections | Swift | `BitwardenShared/Core/Vault/Helpers/VaultListDataPreparator.swift:237` | Keep, fix hotspots (Q1 to Q4) |
| URI matching | Swift | `BitwardenShared/Core/Vault/Helpers/CipherMatchingHelper.swift:62` | Keep (Q5) |
| Sync decoding and storage | Swift, Core Data | `BitwardenShared/Core/Vault/Services/SyncService.swift:487`, `BitwardenShared/Core/Vault/Services/SyncService.swift:517` | Keep, measure (S4) |
| Folder/collection tree | Swift | `BitwardenShared/Core/Platform/Utilities/Tree.swift:188` | Keep (R5) |

**Verified absence:** no function in the pinned bindings has a name for vault search, sorting or login URI matching
(name search over all `func`, `class` and `protocol` declarations; the only match is `filterByType`, which filters
policies, `sdk:BitwardenSDK.swift:10120`). Moving those to Rust means writing and maintaining new code.

## 4. Class 1: Rust / SDK offload

These use the SDK that already ships, so the binary cost is approximately zero **[Est]**.

### R1. AutoFill identities: use cached list views instead of full decryption (high)

Each emission of the vault publisher replaces all identities. The emitted ciphers are discarded
(`BitwardenShared/Core/Autofill/Services/AutofillCredentialService.swift:303`), the vault is read from the store again
(`BitwardenShared/Core/Autofill/Services/AutofillCredentialService.swift:347`), and every login is fully decrypted with
its own call (`BitwardenShared/Core/Autofill/Services/AutofillCredentialService.swift:350`).
`credentialsForAutofill()` (`BitwardenShared/Core/Autofill/Services/AutofillCredentialService.swift:369`) then uses the
credential store, whose `allCredentials()` reads and decrypts the logins once more
(`BitwardenShared/Core/Vault/Services/Fido2CredentialStoreService.swift:51`). That the SDK calls it here is inferred
from the callback interface, not traced.

- **Cost:** L full-decrypt calls for L active logins **[Count]**, plus one or two full store reads.
- **Why list views suffice:** the factory reads only the username
  (`BitwardenShared/Core/Autofill/Services/CredentialIdentityFactory.swift:51`), URIs
  (`BitwardenShared/Core/Autofill/Services/CredentialIdentityFactory.swift:72`), presence of TOTP
  (`BitwardenShared/Core/Autofill/Services/CredentialIdentityFactory.swift:124`), name and ID. `LoginListView` and
  `CipherListView` contain all of them (`sdk:BitwardenVault.swift:4438`, `sdk:BitwardenVault.swift:1929`).
- **Change:** give the factory a `CipherListView` input and feed it through `CiphersClientWrapperService`. On a warm
  cache the password part needs no SDK decryption.
- **Security benefit:** passwords and notes are no longer returned to Swift for this step: the list view types have no
  field for them. Whether the SDK decrypts them internally was not checked.
- **Behaviour change to decide:** today one cipher that fails to decrypt aborts the whole replacement, because the error
  leaves `asyncMap`. The batch API reports failures separately, so the other logins would still be registered.
- **Fallback:** if the factory must keep `CipherView`, call `decryptListFullWithFailures` in batches
  (`sdk:BitwardenSDK.swift:2109`, verified API, not used by the app).
- **Tests:** property test that both inputs give equal identities; one undecryptable login; locked during the pass.

### R2. Watch sync: filter before decrypting, then batch (high, small)

`BitwardenShared/Core/Platform/Services/WatchService.swift:129` fully decrypts **every** cipher, one call each, and only
then drops deleted/archived items, other types and logins without TOTP
(`BitwardenShared/Core/Platform/Services/WatchService.swift:133`). All of these conditions can be read from the encrypted `Cipher`.

- **Change:** apply the filter first, then `decryptListFullWithFailures` in bounded batches.
- **Cost:** N decrypt calls become about T/100 for T matching logins at a batch size of 100 **[Count]**. With 5,000
  items and 200 TOTP logins: 5,000 calls become 2.
- **Check:** whether a present but empty TOTP value exists in encrypted data, and decide about the abort-on-failure
  behaviour as in R1.

### R3. Passkey lookup in extensions (medium)

`BitwardenShared/Core/Vault/Services/Fido2CredentialStoreService.swift:115` loops over every active login: one full
decrypt (`BitwardenShared/Core/Vault/Services/Fido2CredentialStoreService.swift:118`) plus one passkey call
(`BitwardenShared/Core/Vault/Services/Fido2CredentialStoreService.swift:127`), so up to 2L FFI calls **[Count]**.

- **Change:** skip ciphers whose encrypted login has no `fido2Credentials` before decrypting. With P passkey logins the
  upper bound becomes 2P.
- **Conflict to resolve first:** a comment says passkeys "can only be checked after decryption"
  (`BitwardenShared/Core/Vault/Services/Fido2CredentialStoreService.swift:181`). Another place already reads their
  *presence* from the encrypted cipher
  (`BitwardenShared/Core/Vault/Extensions/CipherListView+Extensions.swift:163`). The relying party and credential ID do need
  decryption, presence should not. Confirm with SDK-encrypted data before changing this.
- **Do not** replace this with one big batch. The loop keeps only matches on purpose (comment at
  `BitwardenShared/Core/Vault/Services/Fido2CredentialStoreService.swift:113`), which limits memory in the AutoFill extension.
- **Check:** that empty passkey arrays and the sync-and-retry branch behave the same.

### R4. Personal vault migration (low)

`BitwardenShared/Core/Vault/Repositories/VaultRepository.swift:776` decrypts each personal cipher separately. Use the
full batch call, but **keep aborting when there is any failure**: a partial migration is worse than none. This runs
rarely, so it matters little for performance.

### R5. SDK functions that exist but should not be adopted for speed

| Verified API | App use | Recommendation |
|---|---|---|
| `getCollectionTree` (`sdk:BitwardenSDK.swift:4290`) | None | No. It covers collections only, returns FFI objects, and its equivalence to the Swift tree is unverified |
| `ciphers().list()` (`sdk:BitwardenSDK.swift:2170`) | None | Not now. It reads through the Swift repository callback (`BitwardenShared/Core/Vault/Repositories/SdkCipherRepository.swift:32`), so all ciphers still cross the FFI, and it bypasses the Swift cache |
| `moveMany`, `softDeleteMany`, `restoreMany` (`sdk:BitwardenSDK.swift:2175`, `sdk:BitwardenSDK.swift:2215`, `sdk:BitwardenSDK.swift:2195`) | None | Later. Could replace sequential bulk actions (`BitwardenShared/UI/Vault/Vault/CipherBulkActions.swift:66`), but networking, offline changes and Vaultwarden behaviour must be tested |
| `importKdbx` (`sdk:BitwardenSDK.swift:7455`), `importOnepassword` (`sdk:BitwardenSDK.swift:7464`) | None | Feature option, not an optimization. Do not write a Swift or separate Rust parser if this import is wanted |

### New Rust crate through UniFFI: rejected

A candidate should only move if its data is already in Rust at that point. None passes:

| Candidate | Data at that point | Result |
|---|---|---|
| Search, grouping | Swift `CipherListView`s from the cache | All items must be copied in, results copied back |
| Sorting | Swift strings, iOS collation rules | Also needs ICU data or a changed sort order |
| URI matching | Swift list views, `URL`, app settings | Semantics risk for little work |
| Sync parsing | Network bytes, needed as Swift/Core Data models | Parsed in Rust, then copied and encoded again |
| Watch TOTP | A few keys on the watch | A new watchOS binary for one HMAC |

- The SDK bindings serialize whole records. Even one TOTP code lowers a complete `CipherListView`
  (`sdk:BitwardenSDK.swift:13678`, field list at `sdk:BitwardenVault.swift:2047`).
- A separate crate cannot share Rust types with the prebuilt SDK, so it needs its own records and conversions.
- **Size:** roughly 0.5 to 2 MB per architecture for a small UniFFI crate **[Est]**, more with ICU.
- **Maintenance:** a second Rust toolchain, xcframework build, checksums, license notices and CI **[Est]**.
- **Alternative that could work:** propose search or matching upstream *inside* the SDK, next to decryption.

**When to reconsider:** a Release profile on a device shows one pure-compute step above 16 ms at p95 for a realistic
vault, its input can stay in Rust, and a Swift fix was tried first.

## 5. Class 2: keep in Swift

### S1. Search

The ASCII matcher costs 0.11 to 0.15 ms for 5,000 names **[M-prev]**. Independently, a comparable Rust loop took
0.12 to 0.13 ms on Linux **[M-now]**. These are different machines and not a race; both show that the match is far too
small for FFI to help.

- **If non-ASCII search matters:** store the folded name, subtitle and URIs next to each cached view. In the Rust
  microbenchmark, pre-folding took the 100 % diacritics case from 1.35 to 0.02 ms (median) **[M-now]**. That shows the
  algorithmic effect, not a Swift result.
- **Limits:** the folded copy is decrypted data. It must live in `CipherListViewCache` and be wiped with it
  (`BitwardenShared/Core/Vault/Helpers/CipherListViewCache.swift:158`). Folding uses the current locale, so a locale
  change must clear it.
- **Sends:** `BitwardenShared/Core/Tools/Repositories/SendRepository.swift:242` decrypts all Sends one by one for each
  search and still uses the old folding path (`BitwardenShared/Core/Tools/Repositories/SendRepository.swift:256`). Reuse
  `searchFolded` and filter by type before decrypting. `decryptList` (`sdk:BitwardenSDK.swift:11789`) is
  **not** a replacement here: `SendListView` (`sdk:BitwardenSend.swift:1431`) has no text content or file name, and both are searched.

### S2. Sorting

Keep `localizedStandard`: it gives the order users know from iOS. Two cheap Swift changes:

- `sortValue` builds a new string on each comparison for TOTP rows
  (`BitwardenShared/UI/Vault/Vault/VaultList/VaultListItem.swift:61`). Compute the key once per item, then sort.
- A TOTP refresh sorts the refreshed items (`BitwardenShared/Core/Vault/Repositories/VaultRepository.swift:823`) and then the
  merged section again (`BitwardenShared/UI/Vault/Vault/VaultGroup/Extensions/Array+TOTPHelpers.swift:32`). The sort
  key does not contain the code, so a refresh can replace rows in place.

### S3. Publishers: one decoded stream per user

`cipherPublisher(userId:)` creates a new decode cache per subscription
(`BitwardenShared/Core/Vault/Services/Stores/CipherDataStore.swift:137`). The home list, groups, AutoFill, watch and
detail screens subscribe separately, so each one decodes the whole vault on its first emission and keeps its own copies.

- **Item details:** `BitwardenShared/Core/Vault/Repositories/VaultRepository.swift:955` observes the *whole* vault to find
  one ID, and decrypts that item again after any vault change. Use a fetch request limited to user and ID.
- **Lists:** share one stream or one decode cache per user. Preserve the guarantee that users never share entries, and
  define when the last subscriber releases it.
- **Evidence:** the decode cache improved re-emission from 48.3 to 14.9 ms (median of medians) **[M-prev]**. It does
  not help a new subscriber.

### S4. Sync

Processing 5,000 ciphers takes about 1.0 s (median 1,032 ms) **[M-prev]**. That number includes JSON decoding, model
conversion, Core Data replacement and emissions, and was **never broken down**. A Rust parser cannot be justified by it.

1. Add timers for decode, map, encode, batch insert and emission to the benchmark.
2. Then consider a **diff**: `BitwardenShared/Core/Vault/Services/Stores/CipherDataStore.swift:184` deletes and inserts
   all ciphers even if nothing changed. Comparing stored bytes per ID would let unchanged rows keep their object IDs,
   and with them their decode cache entries.
3. Encode with sorted keys first. `BitwardenKit/Core/Platform/Models/Data/CodableModelData.swift:34` uses a plain
   `JSONEncoder`, whose key order is not guaranteed, so a byte comparison could miss equal rows.
4. Keep `CipherListViewCache` invalidation on sync (`BitwardenShared/Core/Vault/Services/SyncService.swift:516`).
   Organization keys can change without the encrypted cipher changing.
5. Date parsing tries a second formatter after the first fails
   (`BitwardenKit/Core/Platform/Services/API/Extensions/JSONDecoder+Bitwarden.swift:24`). Test
   `Date.ISO8601FormatStyle` only if step 1 shows that decoding matters.

For reference, `serde_json` parsed a 5.7 MB synthetic array into simplified structs in 7.0 ms (median) **[M-now]**.
This excludes FFI, Swift models and Core Data, and must not be compared with the 1.0 s.

### S5. Platform glue

SwiftUI state, Core Data, Keychain, AutoFill APIs, Watch Connectivity and file coordination stay in Swift. Earlier work
here already paid off: building list rows lazily cut the first layout from 4,010 row builds to between 22 and 42 **[M-prev]**.

### S6. Watch TOTP

`BitwardenWatchApp/Services/TotpService.swift:17` duplicates the SDK, but CryptoKit does the HMAC and the watch has no
SDK. Keep it, and close the drift risk with shared test vectors for both implementations (RFC 6238, Steam, 10 digits,
invalid keys). Review one line: `BitwardenWatchApp/Services/TotpService.swift:86` converts a power of ten from `Float` to
`UInt32`; for 10 digits that value (10,000,000,000) does not fit in `UInt32`, and such a conversion traps in Swift.
Digits up to 10 are accepted (`BitwardenWatchApp/Services/TotpService.swift:107`). Found by reading, **not reproduced**.

### S7. Hashes and small crypto helpers

All of these use Apple's CryptoKit on small inputs and have nothing to gain from an FFI call:

| Use | Evidence |
|---|---|
| Single sign-on code challenge (SHA-256) | `BitwardenShared/Core/Auth/Services/AuthService.swift:543` |
| Breached password check (SHA-1, required by that protocol) | `BitwardenShared/Core/Auth/Services/API/Account/AccountAPIService.swift:130` |
| Placeholder icon detection | `BitwardenShared/Core/Platform/Services/CipherIconImageLoader.swift:128` |
| File names of offline copy and backup | `BitwardenShared/Core/Vault/Services/OfflineCopy/OfflineCopyService.swift:635`, `BitwardenShared/Core/Vault/Services/EncryptedBackup/EncryptedBackupService.swift:487` |
| Watch storage encryption (AES-GCM) | `BitwardenWatchApp/Services/CryptoService.swift:21` |

One larger case: the offline copy encodes the whole vault twice, once for the fingerprint
(`BitwardenShared/Core/Vault/Services/OfflineCopy/OfflineCopyService.swift:646`) and once for the file
(`BitwardenShared/Core/Vault/Services/OfflineCopy/OfflineCopyService.swift:647`). If the fingerprint is unchanged and no
cloud write is needed (`BitwardenShared/Core/Vault/Services/OfflineCopy/OfflineCopyService.swift:426`), the second encoding is
thrown away, so encode the file only after that check. This is a Swift fix, not a reason for Rust.

## 6. Class 3: quick wins

### Q1. Home list runs TOTP work for every cipher (highest priority)

The home list sets `.addTOTPGroup` (`BitwardenShared/UI/Vault/Vault/VaultList/VaultListProcessor.swift:931`), so
`BitwardenShared/Core/Vault/Helpers/VaultListDataPreparator.swift:269` calls `incrementTOTPCount` for each cipher that is
not deleted or archived. That method (`BitwardenShared/Core/Vault/Helpers/VaultListPreparedDataBuilder.swift:370`) has no check
for a TOTP key. Its steps per cipher **[Count]**:

| Step | Evidence | Work |
|---|---|---|
| Premium check, always evaluated | `BitwardenShared/Core/Vault/Services/TOTP/TOTPService.swift:81` | 2 decodes of the whole account state from `UserDefaults`; without personal Premium also a Core Data fetch of the organizations |
| Get the vault client, if authorized | `BitwardenShared/Core/Vault/Helpers/VaultListPreparedDataBuilder.swift:375` | 2 more decodes |
| Generate a code, if authorized | `BitwardenKit/Core/Vault/Services/VaultClientService.swift:83` | 1 FFI call with the full list view; the code is thrown away |

The state is not cached: the getter decodes JSON on each access
(`BitwardenShared/Core/Platform/Services/Stores/AppSettingsStore.swift:1235`,
`BitwardenShared/Core/Platform/Services/Stores/AppSettingsStore.swift:860`). The account lookup reads it once for the accounts
and once for the active ID (`BitwardenShared/Core/Platform/Services/StateService.swift:1697`,
`BitwardenShared/Core/Platform/Services/StateService.swift:1700`).

For 5,000 active items and a user with personal Premium: about **20,000 state decodes and 5,000 FFI calls per
emission**, whatever the number of TOTP logins **[Count]**. Time: **not measured**.

**Why it was missed:** the launch benchmark uses a plain `VaultListFilter()` without this option
(`BitwardenShared/UI/Platform/Application/PassYBench.swift:307`), and the pipeline benchmark uses a mock TOTP service
(`BitwardenShared/Core/Vault/Helpers/VaultPipelinePerfTests.swift:44`). So the real home list may be slower than the
published 63 to 100 ms per later emission.

**Proposed change** (not applied, not compiled):

```swift
func incrementTOTPCount(cipher: CipherListView) async -> VaultListPreparedDataBuilder {
    guard cipher.type.loginListView?.totp != nil else { return self }
    // existing code
```

`totpItem(for:)` already has the same guard
(`BitwardenShared/Core/Vault/Helpers/VaultListPreparedDataBuilder.swift:444`), so the count and the group would agree.

- **New test:** authorized user, SDK mock returns a code, cipher without TOTP. Expect count 0 and no SDK call. The current
  no-TOTP test sets authorization to `false` (`BitwardenShared/Core/Vault/Helpers/VaultListPreparedDataBuilderTests.swift:481`),
  so it passes without covering this case.
- **Check with the real SDK:** a list view without a TOTP key throws. If it did not, the guard would change the count.
- **Second step:** cache key validity per cipher next to `CipherListViewCache`, so unchanged TOTP logins are not validated
  again on every emission.

### Q2. Look up account state once per pass

After Q1, each TOTP login still causes four state decodes. Resolve Premium and the vault client once per list build and
pass them in. The same applies to `refreshTOTPCodes`
(`BitwardenShared/Core/Vault/Repositories/VaultRepository.swift:807`), which fetches the client per item.

A cache inside `AppSettingsStore.state` would help everywhere, but the app and its extensions share these defaults.
Another process can write them, so a memory cache can become stale. Prefer the per-pass value.

### Q3. Localized string lookup per cipher

`BitwardenShared/Core/Vault/Extensions/CipherListView+Extensions.swift:149` detects a failed decryption by comparing the
name with a localized text. This repeats the lookup for each cipher, and a user's item with exactly that name is
treated as broken. Carry an explicit failure flag through the prepared data instead.

### Q4. Linear folder and collection lookups

- `BitwardenShared/Core/Vault/Helpers/VaultListPreparedDataBuilder.swift:211` scans all folders for each cipher: O(N x F).
- `BitwardenShared/Core/Vault/Helpers/VaultListPreparedDataBuilder.swift:355` scans all collections for each organization cipher.

Build one dictionary per pass. Keep the first entry for duplicate IDs, as now. This matters for large organizations,
little for a private vault with 20 folders **[Est]**.

### Q5. URI matching parses the same address repeatedly

`BitwardenShared/Core/Vault/Helpers/CipherMatchingHelper.swift:78` and
`BitwardenShared/Core/Vault/Helpers/CipherMatchingHelper.swift:85` parse the *page* address again for each saved URI. Compute
`isApp` and the host once in `prepare(uri:)` (`BitwardenShared/Core/Vault/Helpers/CipherMatchingHelper.swift:114`).
No change of results is intended.

### Q6. Deleting a folder saves each item separately

`BitwardenShared/Core/Vault/Services/SyncService.swift:561` updates each affected cipher on its own. Each save can trigger a
new emission for every list subscriber. Use one Core Data transaction. The same applies to the unfinished bulk methods in
`BitwardenShared/Core/Vault/Repositories/SdkCipherRepository.swift:46` and
`BitwardenShared/Core/Vault/Repositories/SdkCipherRepository.swift:65`.

### Q7. Dead compatibility code

The minimum is iOS 26 (`project-common.yml:4`), but fallbacks for iOS 15 and 16 remain, for example
`BitwardenShared/Core/Platform/Utilities/SortDescriptorWrapper.swift:36`,
`BitwardenShared/Core/Platform/Utilities/SortDescriptorWrapper.swift:125` and
`BitwardenShared/Core/Autofill/Services/AutofillCredentialService.swift:386`. The binary gain is probably small, because the
compiler can already drop impossible branches **[Est]**. The main benefit is readability; the cost is more conflicts when
merging upstream. Remove only where Pass-Y edits the file anyway.

### Q8. Bundle size

| Item | Size | Assessment |
|---|---|---|
| App, device archive | 85,360 KB (`du`, [Performance.md](Performance.md)) **[M-prev]**, measured on 1.32.3 (16), not on the audited commit | Baseline |
| SDK framework, simulator Release build | 58 to 59 MB **[M-prev]** | Dominant; only upstream can slim it. Ask for a build without unused modules (importers, organizations) |
| `ThirdPartyNotices.json` | 384 KB source file | Legally needed. Could be stored compressed |
| `Localizable.strings`, 15 languages | about 1.2 MB source files | Small; removing languages would hurt users |

The snapshot images make the `UI` source folder large, but they are excluded from the build
(`project-common.yml:42`). They are **not** bundle bloat. Mergeable libraries were already tested and rejected because they
nearly doubled the archive **[M-prev]**.

## 7. Unverified points

| Point | How to verify |
|---|---|
| Time saved by Q1 and Q2 | Extend the benchmark: real home filter, Premium on/off, 0/10/50 % TOTP logins |
| SDK error for a list view without a TOTP key | Unit test with the real SDK client |
| `credentialsForAutofill()` calls `allCredentials()` | Count calls in a fake credential store |
| Speed and memory of `decryptListFullWithFailures` | 1,000 and 5,000 logins, batch sizes 50 to 200, peak memory |
| Presence of passkeys is reliable on encrypted ciphers (R3) | Encrypt logins with and without passkeys in a real SDK test |
| The SDK does not decrypt passwords for list views | Read the SDK source or ask upstream |
| Bulk SDK calls work with Vaultwarden and offline changes | Integration test with a synthetic server |
| The 10 digit watch case traps | Watch unit test |
| Everything on a physical iPhone | No device measurement exists yet |

## 8. Roadmap

Effort is relative: S = small, one place; M = several files and new tests.

| Phase | Work | Done when |
|---|---|---|
| **0. Measure** | Benchmark the real home filter with TOTP logins and Premium (S). Split the sync timing (S) | Baseline for Q1 and S4 is in `Performance.md` |
| **1. Quick wins** | Q1 (S), R2 (S), Q5 (S), then Q2 (S/M) | SDK call counts are asserted in tests; the count of TOTP items is unchanged |
| **2. Less decryption** | R1 (M), R3 (S/M) | Identities are equal to the old path; extension memory is not higher |
| **3. Less repeated work** | S3 single item observer, then shared stream (M); S2 (S); Q3, Q4, Q6 (S) | New subscribers do not decode an unchanged vault again |
| **4. Sync** | Diff only if phase 0 shows that storage dominates (M) | Equal store contents in property tests; cache rules unchanged |
| **5. Rust decision** | Re-profile on a device; upstream SDK proposal if needed | The criteria in section 4 are met, otherwise no crate |

## Appendix A: microbenchmark

Linux x86-64 VM (Intel Xeon), rustc 1.100.1, `serde_json` 1.0.158, `opt-level=3`, LTO, one codegen unit. Synthetic data,
5,000 items. Only the Rust side was measured; there is no Swift comparison on this machine.

| Operation **[M-now]** | Min | Median | Runs |
|---|---|---|---|
| Parse 5,697,301 bytes into simplified cipher structs | 6.61 ms | 6.96 ms | 31 |
| Compare all fields of 5,000 ciphers | 0.48 ms | 0.52 ms | 31 |
| Write 5,000 ciphers into one length-prefixed buffer, one direction | 0.42 ms | 0.45 ms | 31 |
| Search, ASCII, no match | 0.12 ms | 0.13 ms | 101 |
| Search, 10 % with diacritics, no match | 0.24 ms | 0.25 ms | 101 |
| Search, 100 % with diacritics, no match | 1.29 ms | 1.35 ms | 101 |
| Search, text folded beforehand | 0.02 ms | 0.02 ms | 101 |

The buffer test is hand-written and **not** UniFFI. It leaves out Swift encoding, decoding and allocation on the other
side, so it is a lower bound and not an FFI cost.

Complete source that produced the table (dependencies: `serde` with `derive`, `serde_json`, `unicode-normalization`):

<details>
<summary>main.rs</summary>

```rust
// Synthetic data only. Linux x86-64 host numbers, not iOS.
use serde::{Serialize,Deserialize}; use std::time::Instant; use std::hint::black_box; use unicode_normalization::UnicodeNormalization;
#[derive(Serialize,Deserialize,Clone,PartialEq)] #[serde(rename_all="camelCase")] struct Uri{uri:String,uri_checksum:String,r#match:Option<u8>}
#[derive(Serialize,Deserialize,Clone,PartialEq)] #[serde(rename_all="camelCase")] struct Login{username:String,password:String,totp:Option<String>,uris:Vec<Uri>}
#[derive(Serialize,Deserialize,Clone,PartialEq)] #[serde(rename_all="camelCase")] struct C{id:String,organization_id:Option<String>,folder_id:Option<String>,name:String,notes:Option<String>,key:Option<String>,r#type:u8,favorite:bool,edit:bool,collection_ids:Vec<String>,creation_date:String,revision_date:String,login:Option<Login>}
fn enc(i:usize,n:usize)->String{format!("2.{}",(0..n).map(|k|(b'A'+((i*31+k*7)%26) as u8) as char).collect::<String>())}
fn med(n:usize,mut f:impl FnMut())->(f64,f64){let mut v:Vec<f64>=(0..n).map(|_|{let t=Instant::now();f();t.elapsed().as_secs_f64()*1e3}).collect();v.sort_by(f64::total_cmp);(v[0],v[n/2])}
fn fold(s:&str)->String{s.to_lowercase().nfd().filter(|c|!unicode_normalization::char::is_combining_mark(*c)).collect()}
fn put(b:&mut Vec<u8>,s:&str){b.extend((s.len() as i32).to_be_bytes());b.extend(s.as_bytes())}
fn ser(b:&mut Vec<u8>,c:&C){put(b,&c.id);put(b,&c.name);if let Some(k)=&c.key{put(b,k)}if let Some(n)=&c.notes{put(b,n)}put(b,&c.creation_date);put(b,&c.revision_date);if let Some(l)=&c.login{put(b,&l.username);put(b,&l.password);for u in &l.uris{put(b,&u.uri);put(b,&u.uri_checksum)}}}
fn main(){let n=5000;
 let cs:Vec<C>=(0..n).map(|i|C{id:format!("00000000-0000-0000-0000-{i:012}"),organization_id:None,folder_id:Some(format!("f{}",i%20)),name:enc(i,90),notes:Some(enc(i,110)),key:Some(enc(i,170)),r#type:1,favorite:i%25==0,edit:true,collection_ids:vec![],creation_date:"2026-01-02T03:04:05.123Z".into(),revision_date:"2026-01-02T03:04:05.123Z".into(),login:Some(Login{username:enc(i,90),password:enc(i,90),totp:None,uris:vec![Uri{uri:enc(i,110),uri_checksum:enc(i,110),r#match:None}]})}).collect();
 let j=serde_json::to_vec(&cs).unwrap(); println!("json_bytes {}",j.len());
 println!("serde_json typed parse min/median ms {:?}",med(31,||{black_box(serde_json::from_slice::<Vec<C>>(&j).unwrap());}));
 let cl=cs.clone(); println!("field equality 5000 min/median ms {:?}",med(31,||{black_box(cs==cl);}));
 println!("uniffi-style buffer write of 5000 (one way) min/median ms {:?}",med(31,||{let mut b=Vec::new();for c in &cs{ser(&mut b,c)}black_box(b);}));
 for (l,pct) in [("ascii",0),("10% diacritics",10),("100% diacritics",100)]{
  let names:Vec<(String,String)>=(0..n).map(|i|{let d=i%100<pct;(format!("{} Account {i}",if d{"Café Zürich"}else{"Example Bank"}),format!("user{i}@example.test"))}).collect();
  println!("search {l} no match: min/median ms {:?}",med(101,||{let mut h=0;for (a,b) in &names{for s in [a,b]{let m=if s.is_ascii(){let q=b"qqqzz";s.as_bytes().windows(5).any(|w|w.eq_ignore_ascii_case(q))}else{fold(s).contains("qqqzz")};h+=m as usize}}black_box(h);}));
  let folded:Vec<(String,String)>=names.iter().map(|(a,b)|(fold(a),fold(b))).collect();
  println!("search {l} prefolded: min/median ms {:?}",med(101,||{black_box(folded.iter().filter(|(a,b)|a.contains("qqqzz")||b.contains("qqqzz")).count());}));
 }
}
```

</details>

## Appendix B: scope

Read: repository source at the audited commit, existing documentation, and the public Swift bindings of the pinned SDK
revision. Not used: vaults, Keychain, credentials, servers, devices. The Rust source of the SDK was not read.
