# Changelog

Condensed history, newest first. Versions are git tags (`git tag -l 'v1.*'`); each round was checked by an independent
validator whose verdict is linked (all in [Docs/verdicts](Docs/verdicts/README.md)). Screenshots of older rounds are no longer
in the working tree; they stay in git history (`git log --stat -- Docs/screenshots`).

## v1.33.5 (build 31) - manage several trash items at once

- Trash: Select mode has Select All / Deselect All and recovers, archives or permanently deletes the selected items. Archive is also in Select mode of the other item pages (not in the archive itself).
- Trash: the long-press menu (and the More swipe menu) of an item has Restore, Archive and Delete permanently. Archive recovers the item into the archive.
- Organization items: Delete, Restore and Archive follow your permissions everywhere (menus, swipe actions, Select mode). Items you may not change are left alone and reported.
- Home: Archive and Trash stay visible when they are empty, also with "Hide empty cards" on.

## v1.33.4 (build 30) - edit folders from the vault

- Vault: the long-press menu of a folder you created (row or card on the home, nested folder on a folder page) has Edit folder (rename, delete). "No folder", types and collections have no such entry.

## v1.33.3 (build 29) - select parts of the notes

- Item view: long-press a word to select and copy part of a note. "Copy note" copies the whole note. Both use the vault's clipboard settings.

## v1.33.2 (build 28) - correct 10-digit verification codes

- Bitwarden SDK updated to 4.0.0-11011-bd006d0 (upstream `8f611b1a7`, `00bd5a904`; #63). Verification codes with 10 digits are right now: before, about a third of them were cut off by an overflow in the SDK (sdk-internal#1474). Codes with 6 and 8 digits were not affected.

## v1.33.1 (build 27) - new accounts on Vaultwarden 1.38.0

- Vaultwarden 1.38.0: accounts with the new V2 encryption can log in. New accounts made in its web vault use V2, and the server refuses clients that report a version below 2026.10.1 ("Please update your app"); Pass-Y reported 2026.9.1 and now reports 2026.10.1. Existing accounts were not affected.

## v1.33.0 (build 26) - small redesign, better on large and small displays

- Home: new section "Recently used" with the last items opened in the app (up to 5). Only item ids are kept, per account on the device; they are not sent to the server, not part of the iCloud layout and removed on logout. Hide, collapse or move it in Customize › Sections.
- Home: section headers show a chevron in a round field; a collapsed section is a white card row, so it reads as a control.
- Customize: the preview is about a third of the screen (one row of cards, one folder row, one item row).
- Item view and Send view: every row shows its label small above the value, the value is the prominent part. Long user names and addresses fit.
- Item view: "Check password for data breaches" has its own card below the credentials and is in the password row's long-press menu.
- Item view: compact header, icon beside name and folder (before: centered under a large icon).
- Edit login: "Check password for data breaches" has its own card below the verification code too (as in the item view).
- iPad and other wide windows: the home and the list pages use the full width with the system margins (like Settings), so the large title lines up with the content; from 1032 pt on (iPad landscape) the page stays that wide and is centred, title, buttons and content together, so a name and its count are not a whole screen apart; the cards share the width instead of leaving empty columns. Item view, add and edit open as page-sized sheets (before: a short form sheet that showed about three fields).
- Large text: user names, addresses and URLs wrap without an added hyphen ("octo@exam-ple.test" looked like a part of the address); the symbols of the home cards stay inside their tiles.
- The eye and the other symbol buttons in rows have a larger touch area (40 by 44 pt, before 28 by 28).
- iPhone Duo: the account button, and with it the way to Settings, is in the bar at the side. It was hidden behind the search bar.
- Unlock: after a wrong password the field reliably gets the focus and the keyboard back when the alert closes.
- Item view: the hidden password's mask stays on one line (an accessibility audit reported it as possibly clipped at large text sizes).

## v1.32.8 (build 25) - AutoFill suggestions for the whole website

- AutoFill: logins with the default, domain or host match are registered with iOS as a domain (`github.com`) instead of the full address. iOS suggests them above the keyboard on every page of that site, whatever the path, port or scheme (upstream PM-47259). Tested on an iPhone Air: a login for `https://github.com/enterprise/plans` is suggested on `github.com/login`.
- Exact, starts-with and regular-expression matches, IP addresses and dotless names (`localhost`) still register the full address.

## v1.32.7 (build 24) - offline copy: the vault locks and Face ID unlocks it

- Vault opened from the iCloud offline copy (server not reachable): it now locks with the session timeout. Before, such an account counted as logged out (no server session) and the timeout check skipped it, so the vault stayed open until the app was closed.
- The same vault is unlocked on the device (Face ID / Touch ID, PIN or master password) after a lock and after an app restart, as long as the server does not answer (2 s). Once the server answers, the login screen appears and a normal login brings the session back. A logged-out account is not affected.
- Build 23 (1.32.6) was uploaded but not released; 1.32.6 build 22 went live without these two fixes.

## v1.32.6 (build 22) - simpler Customize, reliable iCloud copy

- iCloud offline copy: updated as soon as a sync stored the vault, no longer only at the very end of the sync (a later check that failed, e.g. a policy or migration check, skipped the copy for good; the copy of one device stayed at 9 Dec although the vault changed). Also updated when the app goes to the background and when Settings › Vault opens. The status line now also says when the copy was last checked ("Aktuell, geprüft: …") if nothing changed since the last write.
- After opening the offline copy at login (server not reachable), Face ID / Touch ID unlocks the vault from then on, as after a normal login.
- Customize is one screen: preview, card colours (segmented), hide empty cards, and three pages for the long lists: Cards (card or folder row, order), Sections (shown, collapsed when opened via the chevron, order) and Rows (display and badges). Each page has Reorder in the navigation bar. Smaller preview (4 cards, 1 folder row).
- Customize: "Sections" has its own Reorder button like "Show as card"; rows of both lists can only be dragged while their Reorder mode is on (before, a long press could move them at any time).
- Customize: the "Group digits" switch is gone; verification codes are always grouped ("123 456"), also where it was turned off.

## v1.32.5 (build 18) - upstream fixes, newer SDK

- PIN entry keeps only digits when a PIN is pasted; the PIN length message now says digits (upstream `c8caa789d`, PR #39).
- Registration trims and lowercases the email used as salt for the master password, so mixed-case or padded emails derive the same key as on other clients (upstream `e1c61d6e4`, PR #39).
- Bitwarden SDK updated to 4.0.0-10167-569e775 (upstream `f94be13a9`; crypto fixes). One Swift adaptation for Key Connector registration; no change to server request formats (upstream PM-32848 not taken, PR #40).
- Test fix: race in the credential identity store mock that failed the nightly run (PR #38).

## v1.32.4 (build 17) - quicker list updates

- The vault list updates about 3x faster after an item is added, edited or deleted (5,000 items: about 21 ms instead of 63 ms per update): stored items are decoded again only when their stored data changed (PR #30, invariant H1 in Docs/Invariants.md).
- Watch app: 508 lines of unused code removed, no change in behaviour (PR #31).
- Launch time investigated, no app change (PR #32, Docs/Performance.md).

## v1.32.3 (build 16) - faster search and list, four fixes

- Hardening rounds (PRs #22-#28): property tests and an invariant catalogue (Docs/Invariants.md), dead code removed, test suite stable and run in full on CI.
- Vault list builds only the visible rows; search filters cached decrypted items instead of decrypting the whole vault on every keystroke (about 11x less work per keystroke at 5,000 items, Docs/Performance.md).
- Fixes found by property tests: keyboard suggestions for bare hosts with `://` in path or query; offline copy treats `https://host` and `https://host:443` as the same server; code countdown ring stays in step with the code for periods such as 7, 11 or 13 s; iCloud layout sync converges when two devices change at the same instant.

## v1.32.2 (build 15) - security keys over NFC

- No code change from build 14. Release to point out that two-step login with a FIDO2/WebAuthn security key (for example a YubiKey held to the iPhone over NFC) works: Pass-Y opens the server's WebAuthn connector page and iOS reads the key. The server's web vault must be enabled for this.

## v1.32.1 (build 14) - calmer home, keyboard suggestions, offline note

- The home leaves out type cards without items (count 0), so it only shows what is in use; a card comes back with its first item. Folder cards always stay. Switch: Customize > Hide empty cards (on by default, also for existing layouts).
- The keyboard (QuickType bar) now suggests a login on every web address saved in it, not only the first; a bare host such as `example.com` counts as `https://example.com`. App links (`androidapp://`, `iosapp://`) and regular expressions are skipped, since iOS cannot match them. Same for one-time codes.
- A two-step code filled from the keyboard that would run out in less than five seconds is replaced by the next code (Pass-Y waits for it), so the site does not get an already expired code.
- The NFC reader and the YubiKey screen are back in the source but off: `PassYNFC.isEnabled` is `false`, the YubiKey method is not listed, and the NFC entitlement and usage text stay out of the app, so builds still contain no NFC (as in build 12). How to turn it on again: comment on `PassYNFC` in `NFCReaderService.swift`.

## Unreleased - v1.32.0 (build 12) - no NFC, drag-down spinner

- The drag-down spinner now stays for at least one second (still at most four), also on Send; before, it vanished at once when there was nothing new on the server.

- Removed NFC and the YubiKey two-step login: the NFC entitlement and permission text, the NFC reader, the YubiKey screen and its strings and illustration. Apple's review asked for an NFC hardware demo, and Pass-Y only had NFC for reading a YubiKey. An account whose only two-step method is YubiKey can no longer sign in to Pass-Y (use another method on the server first); YubiKey is no longer listed among the two-step methods.

## Unreleased - v1.32.0 (build 11) - drag down to sync

- Drag down to sync on the vault home (back, with a spinner that leaves after at most 4 seconds while the sync goes on), type, folder, code and trash pages, search results, empty pages, the item page, My folders, the AutoFill lists (passwords, passkeys, codes, insert text) and the list for adding a code to a login. Send already had it.
- A drag-down sync that cannot reach the server shows a short note instead of an error dialog.

## Unreleased - v1.32.0 (build 10) - slimmer app

- Languages reduced to 14 (English, German, Spanish, French, Portuguese incl. Brazil, Russian, Indonesian, Japanese, Chinese simplified/traditional, Hindi, Bengali, Arabic); a saved language that no longer ships falls back to the system language.
- Removed the in-app Premium purchase, upgrade and plan-management flow (Billing screens, services, API requests, deep link constants, the `pm-31697-premium-upgrade-path` flag and its forced-off override, the three Premium illustrations); a Premium push now just triggers a full sync, and "Premium required" alerts stay informational.
- Removed unused assets: 67 image, icon and colour sets (about 590 KB of source), the unused Inter font files (`UIAppFonts`, SwiftGen fonts, third-party notice entry) and the unused Fonts.swift generation step.
- Removed the dead "sync TOTP codes to the Bitwarden Authenticator app" feature (it could not work with Pass-Y's own app group): the `AuthenticatorSyncService` that started at every launch, the `AuthenticatorBridgeKit` framework, the shared-timeout writes, the hidden Account security row and its per-account setting; `bitwarden://authenticator/newItem` links are now ignored.
- Removed 178 orphaned localization keys (Premium purchase, Authenticator sync, onboarding and other dead screens) from all 14 languages plus the plural file (about 270 KB of source strings).
- Further clean-up: removed the dead `upgradeToPremiumURL` and `learnMoreAboutPremium` links, the unused Settings URL-opening state, the unused `logoBitwarden`, splash colour, TouchBarBezel assets and the empty Illustrations catalog, the stale `XSAppIconAssets` plist keys and the test-only packages from the in-app acknowledgements (LicensePlist now excludes them).

## Unreleased - v1.31.0 (build 9) - push for login requests

- Shown only for accounts on https://vault.aiity.de, the one server wired to the push relay.
- Settings > Account security > "Notify about login requests", off by default, per account: Pass-Y asks for
  notification permission, registers with Apple and sends the push token to your server; switching it off removes
  the token there. Only works with a server wired to the Pass-Y push relay. Nobody else is asked or registered.
  Adds the push entitlement; no background mode and no notification service extension.

## v1.30.0 (2026-11-29) - Offline copy and offline saving, Bitwarden cloud sign-in
Version 1.30.0 (build 6), tag `v1.30.0`, submitted to App Review on 2026-11-29 in place of 1.29.0, which was removed
from review and never released; no validator verdict yet.

- Login screen: the "App settings" gear is no longer cut off at the bottom.
- AutoFill "insert text": a type or folder page shows one search field instead of two.
- Sign in to Bitwarden's cloud: the first screen offers bitwarden.com, bitwarden.eu or a self-hosted server (no
  default). Cloud regions use the `bitwarden://` callback and the web WebAuthn connector (no associated domain), show
  no "Create account", and keep Premium purchases off. Not tested with a real cloud account.
- Settings > Vault > iCloud offline copy, off by default, per account, no extra password and no folder to pick: Pass-Y
  keeps the vault as the ciphertext the server already holds (personal items and folders without attachments, the
  master-password-wrapped user key, KDF settings and account key state, e-mail, server URL, date) in the app's own
  iCloud Documents container `iCloud.de.aiity.passy` (not visible in Files) and in a local cache. Written right away
  when switched on and after each successful sync when something changed (main app only).
- No separate offline screen: when a login cannot reach the server (transport error or HTTP 502/503/504) and a copy
  exists for that e-mail address and server, the master password restores the vault from it into the normal vault
  (lists, search, item pages, codes), also after logout, a reinstall or on a new device. A wrong password writes
  nothing; a signed-in account is never overwritten. The restored account has no session: after a lock the normal login
  appears again and uses the server when it is back. AutoFill needs a normal login.
- Save while the server is down: new and edited personal items are kept on the device (apart from the synced data, so
  a sync or logout keeps them), marked "Not sent to the server yet" and sent with the next sync. An item changed on
  the server meanwhile is kept as a separate "(offline change)" item. Deleting, attachments, folders, organization
  items and saving from AutoFill still need the server. Unsent items are not in the iCloud copy.
- With saved items on screen, an unreachable server shows a short note instead of an error dialog.
- A server that answers nothing counts as unreachable after 20 s (was 60 s); the login page no longer waits for the
  "known device" check before the password can be typed.
- Logout keeps the copy; switching off and deleting the account delete it in iCloud and on
  the device. Not available without a master password or when the organization policy disables the personal export
  (an existing copy is deleted then). Organization items are not included.
- iCloud signed out or unavailable: the copy stays on the device and the status under the switch says so; deleting
  then removes the local copy and says that the copy in iCloud may remain.
- PRIVACY.md and SUPPORT.md describe the copy (they no longer say that no vault data goes to iCloud). DEBUG only:
  `-PassYOfflineCopyDirectory <path>` for Simulator tests.
- End to end in the Simulator against a local Vaultwarden: `PassYUITests/Manual/OfflineCopyTests` (outside the UI
  chain).

## v1.29.0 (2026-11-27) - Encrypted backup
Version 1.29.0 (build 5), tag `v1.29.0`, submitted to App Review on 2026-11-28 in place of 1.28.0; no validator verdict
yet.

- Settings > Vault > Encrypted backup, off by default, per account: an automatic password-protected copy of the vault
  in a folder you pick with the system document picker (iCloud Drive or any Files provider). The file is the encrypted
  JSON export of Export vault (Bitwarden SDK, "Bitwarden (json)" with a file password), so any Vaultwarden/Bitwarden
  web vault can import it; nothing unencrypted is ever written.
- Turning it on, changing the password and changing the folder ask for the master password (or a verification code)
  like the export; the backup password needs at least 12 characters, is entered twice with the strength indicator and
  is kept only in the keychain (this device, while unlocked). Logout, timeout logout and account deletion remove the
  password, folder and status; the files stay.
- Runs off the main path 20 s after a successful sync or the return to the foreground, only while the vault is
  unlocked, at most once a day and only when items or folders changed; "Back up now" any time. Keeps the newest 5 files
  of its own name pattern (`passy-backup-<account tag>-<UTC time>.json`); other files in the folder are never touched.
- Errors (folder gone, no access, no space, provider error, missing password, export policy) are shown on the page with
  what to do, and as a badge on the Vault row; a failed run never deletes older backups.
- Not included (as in Export vault): attachments, Sends, the trash and organization items. An organization policy that
  disables the personal export disables the backup. Restore: SUPPORT.md, "Restore from a backup".

## v1.28.0 (2026-11-27) - Apple polish round, App Review preparation
Version 1.28.0 (build 4), tag `v1.28.0`, first App Review submission, withdrawn on 2026-11-28 for 1.29.0 and never
released; no validator verdict.

- Servers get the upstream compatibility version (2026.9.1) as the client version instead of 1.28.0: Vaultwarden
  withheld SSH keys from the app. "Select" is localized.
- Generator: the value card keeps its shape, "Use this password" / "New login" sit below it, the length slider has
  no tick line.
- AutoFill lists (including "insert text") and the add-key item picker are native card lists with a "+" in the bar
  instead of the floating button; the account switcher button and card, the no-results page and the search field follow
  the app's design.
- Watch: item list and search are native rows, no old search bar or placeholder artwork; setup logo without a tile.
- Share sheet: "Autofill with Pass-Y" shows the shield as a plain template glyph instead of the app icon.
- App Review preparation: About opens Pass-Y's privacy policy (PRIVACY.md) directly; help and every "learn more",
  terms and help link open SUPPORT.md; new rows Contact support (support@aiity.de, copies the address without a mail
  app), Source code and Licenses (GPLv3 notice, "Based on Bitwarden iOS", full GPL text, notices of the Bitwarden SDK,
  its 410 Rust crates, SwiftUI-Introspect and the Inter font). "Learn about organizations" and the "Submit crash
  logs" switch (nothing was ever sent) are gone. Copyright "Pass-Y © 2026 aiity" plus the upstream notice.
- Removed the legacy App extension screen; the Password AutoFill page (settings, onboarding) shows numbered steps
  instead of GIFs with the Bitwarden logo. No Bitwarden logo or wordmark is left in the bundled images.
- Strings: no bitwarden.com, no Pass-Y web/browser/desktop apps, no customer success team (en, de reworded; other
  locales fall back to English for those keys). Alerts for features an account cannot use say "Not available for
  this account" and offer no upgrade.
- Release hygiene: no `remote-notification` background mode, the notification service extension is not embedded,
  permission prompts in English and German, the watch's template notification scene is gone; earlier today the Share
  extension class name, the upstream export compliance code and the privacy manifests were fixed.
- Settings, under "Anpassen": "Layout in iCloud sichern" (Sync layout with iCloud), off by default. Mirrors only the
  Customize settings (home, rows, codes and the website icons switch shown on Customize; no passwords, vault items or
  account data) into the user's iCloud key-value store. A payload of an earlier build without the website icons value
  leaves the local switch alone. Switching it on applies a layout already in iCloud,
  otherwise uploads this device's; afterwards the newer change wins. The app needs the iCloud key-value storage
  capability on its App ID (main app only). Not yet verified on a device or between two devices.
- Lists as cards: vault home, group pages, search results, Send and folders are native inset-grouped lists (rounded
  cards on the grouped page colour, system separators aligned to the item name); group pages open fully formed (no
  spinner, the title and "N Items" subtitle are there from the first frame, no title jump).
- Native menus: row options, the swipe "More" action and the bar's "+" are pull-down menus with SF Symbols (no centered
  action sheet); icon-only swipe actions Delete and More on item rows.
- Vault home: tinted rounded-square category tiles with rounded tabular counts and a press state; avatar toolbar
  button 44 pt like the neighbouring glass buttons.
- Toasts: Liquid Glass capsule with an SF Symbol (copied / success / failure), snappy transition, haptic feedback,
  dismiss after about 3 s.
- Customize ("Anpassen", from Settings): per device (optionally mirrored to iCloud, see above). Home: cards and folder rows (see round 2 below);
  show/hide, order and "collapsed when opened" of the sections; rows of hidden sections stay reachable under "More" at
  the end of the home. Rows: user names, icons (website icons: the existing switch), favourite / shared / attachment
  marks. Verification codes: digit grouping. Live preview and Reset to defaults; the defaults are the previous look.
- Customize, home round 2: long press on a home card opens its native menu from the card (Move to Front /
  Earlier / Later / to End, Show as Folder Row, Customize…); type and folder rows offer Show as Card and Customize…;
  the avatar menu has no Customize entry any more and Settings lists "Anpassen" first, above Kontosicherheit. Nothing
  disappears: every type and folder is a card or a folder row (types switched off are rows of a "Types" section,
  folders switched on are cards that open the folder, ordered with the other cards). Cards only (tile layouts
  removed), comfortable rows only (density removed), card colours "Bunt" or "Vollfarbig" (the whole card in a deep
  type colour, white content at 4.5:1 or more; monochrome removed). The countdown ring / seconds switches left
  Customize; digit grouping explains itself (123 456 / 123456). Preferences version 2: hidden tiles of version 1
  become rows, removed options are ignored, the countdown is switched back on.
- Verification codes: one shared countdown ring for the page (beside the large title, in the bar once the title has
  collapsed) instead of a ring per row; rows get that width back; codes with another period (e.g. 60 s) keep a small
  ring of their own. VoiceOver reads "noch N Sekunden".
- "In Ordner verschieben" (Move to folder) in every item menu (long press, swipe "More", the item view's "…"): "Kein
  Ordner", the folders with a checkmark on the current one, "Neuer Ordner…"; not offered for items in the trash, items
  the user may not edit or that failed to decrypt, and in the autofill/extension lists.
- Website icons that are a dark logo on transparency (e.g. chatgpt.com) sit on a white tile, so they stay visible in
  dark mode.
- New logo (solid shield with a Y knocked out) and an Icon Composer app icon (`PassY.icon`, light / dark / tinted).
- Minimum iOS 26 (deployment target and Info.plist).
- Unlock: the vault list is warmed up (decrypted off the main actor) while the shell is built, and the unlock waits up
  to 0.3 s for it; no privacy cover (splash) over the unlock page while the Face ID prompt is up, the app switcher
  snapshot stays covered.
- Empty group / folder pages show the same page colour above the bottom bar as every other page.
- Toasts on the vault, group and Send pages sit just above the bottom bar (they floated about 80 pt higher, over the
  list, because the bar's height was added twice).
- Code (no visible change): pre-iOS 26 checks and fallbacks removed, list pages share one set of helpers, all DEBUG
  diagnostics in one folder (none in Release builds).
- Open issues: the XCUITest idle stall after unlock has no known root cause; the Face ID splash change is verified only
  by unit tests (the simulator unlocks without a prompt); the reported back-navigation delay was not reproducible in
  the simulator; an item opened from the home search results shows its sheet with the search keyboard still up (seen
  in the simulator, not changed).

## v1.27.0 (2026-11-24) - Watch back, preload security fix, cleanup
Verdicts: four validator runs, all FAIL, each on a different single UI test:
[v1.27](Docs/verdicts/2026-11-24-v1.27.md), [recheck](Docs/verdicts/2026-11-24-v1.27-recheck.md),
[idle-fix](Docs/verdicts/2026-11-24-v1.27-idle-fix.md), [hardening](Docs/verdicts/2026-11-24-v1.27-hardening.md).
Released without a PASS on the maintainer's judgment: every unit plan is green (6608 / 597 / 654 / 67 tests), Release
builds carry no diagnostics, and no red test was traced to a product defect. Open: the XCUITest idle stall after unlock
(cause not found, seen in 3 of 11 full-phone runs) and the Send text typing reorder (1 run) below.

- Known issue (UI tests, not reproduced): one validator run reordered the first typing into the Send text field
  (a lost capital and a caret jump); 0 of 30 in a loop, product code unchanged since v1.26. The typing helper's clear
  no longer leaves text after a mid-text caret (see [Docs/Testing.md](Docs/Testing.md)).
- Hardening (not a proven fix): unlocking with the master password or PIN releases the field's focus before the vault
  appears; a rejected attempt focuses it again. Against an XCUITest "App animations complete notification not
  received" stall right after unlock whose cause was not reproduced (0 stalls in 6 later full-phone runs).
- Keystroke loss in the masked add/edit fields diagnosed as an XCUITest `typeText` artifact with two masked fields (not
  field re-creation; software keyboard taps and a real iPhone Air keep every character); product and test helpers
  unchanged, finding and probes in [Docs/Testing.md](Docs/Testing.md) / `KeystrokeProbeTests`.
- iPad: the landing's "Server: Not set" row (and the registration's server row) is tappable on its whole width; after
  cancelling the first server sheet a tap in the middle of the wide row did nothing.
- Swipe Delete in item lists no longer uses a destructive-role button: it removed the row before the confirmation (gone
  after Cancel) and the later real removal could crash the list diff ("Invalid number of items in section").
- Settings > Account security: no "Authenticator sync" row; the sync with Bitwarden's Authenticator app is always off
  (a stored "on" is ignored), since Pass-Y's own bundle IDs/app group/team cannot reach it.
- Tests: Pass-Y unit/ViewInspector tests named by feature instead of round (`PassYAppHygieneTests`, `PassYIdleTests`,
  `PassYVaultNoRefreshControlTests`, `PassYItemPreloadTests`, `PassYAvatarMenuViewInspectorTests`); new UI tests
  `IPadLandingTests.test_serverSheetReopensAfterCancel`, `ItemListActionsTests.test_swipeDeleteKeepsRowUntilConfirmed`.
- Security: the item preload drops results that arrive after the 1 s timeout or after lock, logout or account switch, cancels running fetches, wipes untaken entries by timer, and no item opens after a lock.
- Apple Watch app, widget and the Connect to Watch setting restored (removed in v1.26); Mac and visionOS stay off.
- Versioning: one scheme `MAJOR.MINOR.PATCH`, next release 1.27.0 (was 2026.4.0 upstream scheme); tags `vX.Y.Z`, see [Docs/Releasing.md](Docs/Releasing.md).
- Removed unused Authenticator test plans/xcconfigs and the dead `TwoStepLoginService`; the Premium web-upgrade fallback and the archive "Restart Premium" card no longer open the server's upgrade page.
- CI workflow (`.github/workflows/ci.yml`): build and a small unit-test subset, no secrets or signing (unverified until it runs on GitHub).
- README reduced to one page, history moved here, one current screenshot set.

## v1.26-ui-r9 (2026-11-22) - Apple-style rework, iOS/iPadOS only
Verdict: [2026-11-22 FAIL](Docs/verdicts/2026-11-22-ui-r9.md), then [2026-11-23 final PASS](Docs/verdicts/2026-11-23-ui-r9-final.md).
- No splash/launch page, soft top and bottom fades instead of blur blocks, no loading flicker after opening a page
  (item view preloaded, group lists start streaming first, spinner delayed 0.4 s).
- Avatar menu shows the server URL and has Sync now and Pending login requests; no "web vault" links anywhere.
- Pull-to-refresh on the vault home removed on purpose (its refresh control stalled XCUITest idle); Sync now is in the avatar menu.
- Watch app, widget and WatchConnectivity removed (restoration is on another branch); Mac and visionOS off.
- Idle stall traced to the interactive glass of the "+" menu and fixed with a plain glass background (108 loop rounds, 0 stalls).
- Hardening: preload cache timeout (1 s), double-tap guard, cache cleared on lock. `ui_chain.sh` takes the port from `VW_PORT`.
- Open: swipe-delete SIGABRT not reproduced, lost keystrokes in the master password field, VoiceOver and real-device checks.

## v1.25-ui-r8 (2026-11-21) - Tap responsiveness
Verdicts: [2026-11-19 FAIL](Docs/verdicts/2026-11-19-ui-r8.md), [2026-11-20 recheck FAIL](Docs/verdicts/2026-11-20-ui-r8-recheck.md),
[2026-11-21 final PASS](Docs/verdicts/2026-11-21-ui-r8-final.md).
- Whole row is tappable (row accessibility and hit area; blank part of a row opened the item 0/10 on v1.24, 10/10 now).
- Bottom bar with a Vault button, native large titles, system typography, no shadow behind the bar.
- Strict UI test chain (`ui_chain.sh`, load gate, own simulators and Vaultwarden, retry rules). The chain log of the last fix
  rounds (diag, flow 28/28, rest 15/15, auth/2FA/device, iPad, perf, audit) is not kept; its results are in the verdicts.
- Open then: an intermittent XCUITest "App animations complete" stall (observation O1), solved in ui-r9.

## v1.24-ui-r7 (2026-11-18) - Inline Apple form rows
Verdicts: [2026-11-16 FAIL](Docs/verdicts/2026-11-16-ui-r7.md), [2026-11-18 recheck PASS](Docs/verdicts/2026-11-18-ui-r7-recheck.md).
- Add/edit forms use Apple rows (grey label left, value right); home search got Delete, swipe actions and Select with bulk
  Move/Delete; bulk actions report failures honestly.
- Renders of all item-type forms (light/dark), accessibility audit before/after, test scripts moved out of `/tmp` into `Scripts-passy`.
- Simulator finding: the secure field of the add form keeps only the last typed character; UI test works around it.

## v1.23-ui-r6 (2026-11-16) - Chevron rows, context menus
Verdict: [2026-11-16 PASS](Docs/verdicts/2026-11-16-ui-r6.md).
- List rows with a disclosure chevron, long-press context menu and swipe actions, "N Items" subtitle and Select mode.
- Native item detail (tap row to copy, favorite star in the toolbar), letter icons for logins without a favicon.
- Real auth screens reached in the app (password hint, SSO, 2FA incl. methods and recovery) with a 2FA test account; iPad landscape shots.

## v1.22-ui-r5 (2026-11-16) - Apple Passwords polish
Verdicts: [2026-11-16 FAIL](Docs/verdicts/2026-11-16-ui-r5.md), [recheck PASS](Docs/verdicts/2026-11-16-ui-r5-recheck.md).
- Compared against the real Apple Passwords app in the simulator: left-aligned large titles, tile and header restyling, iPad width cap.
- Add menu reordered so Login stays reachable at AX-XXXL (fixed a real `test_largeText` failure); previously unreachable new item types tested.

## v1.21-ui-r4 (2026-11-16) - Native forms
Verdicts: [2026-11-15 PASS with conditions](Docs/verdicts/2026-11-15-ui-r4.md), [recheck PASS](Docs/verdicts/2026-11-15-ui-r4-recheck.md).
- Item, Send and rare auth pages as native `Form`/`List`; equal-height tiles; fixture seeding (GitHub with TOTP, Netflix).

## v1.20-ui-r3 (2026-11-15) - Shell, avatar menu
Verdict: [2026-11-15 PASS](Docs/verdicts/2026-11-15-ui-r3.md).
- No tab bar: Vault, Send, Generator and Settings through the avatar menu; persistent bottom search bar with `+` menu.
- Native onboarding, settings, generator and Send; edit as toolbar button. Lists kept the "..." button until ui-r6.

## v1.19-forms-complete (2026-11-14) and v1.1 to v1.18
Verdicts: [v1.19 final PASS with caveats](Docs/verdicts/2026-11-14-v1.19-final.md),
[send/folders](Docs/verdicts/2026-11-14-send-folders.md) (+ [unlock reruns](Docs/verdicts/2026-11-14-send-folders-unlock-reruns.md)),
[import/registration](Docs/verdicts/2026-11-14-importreg.md), [settings sub-screens](Docs/verdicts/settings-de-validator.md).
Earlier validator files were lost in a local cleanup and are not available.
- v1.19: forms, Send and Folders completed; search keyboard fix; known `test_largeText` flake documented.
- v1.18 forms/send, v1.17 search hardening, v1.16 iPad add-menu fix, v1.15 item view polish (large title, tap to copy).
- v1.14 settings account row, v1.13 native segmented generator, v1.12 "P" logo, v1.11 avatar menu with bottom search/add bar.
- v1.10/v1.9 settings root and icons, v1.8 generator as `Form`, v1.7 sidebar step, v1.6/v1.5 vault list and search as real `List`.
- v1.4 audit of remaining screens (no code change), v1.3 rows, v1.2 native unlock, v1.1 native login.

## v1.0-round5 (2026-11-12) - Fork baseline
Server-first onboarding, no telemetry, no upsells, own identity and icon. Round 5 added iPad Air screenshots, perf measurement
(2000-item vault: unlock to list 2.7 s, no gain from the one change tried) and the result that a Mac "Designed for iPad" run is
not possible for UI tests.
