# Upstream updates

Pass-Y is based on `bitwarden/ios` commit `86f0995a20` (2026-11-11) and has diverged far from it (about 2,400 files
changed, large parts removed), so upstream is never merged as a whole. Changes are taken one by one.

## Watch

`.github/workflows/upstream-watch.yml` runs `Scripts-passy/upstream_watch.py` every day (and on demand: Actions >
Upstream watch > Run workflow). It checks:

- new commits on `bitwarden/ios` main,
- `bitwarden/ios` password manager releases (`v*-bwpm`),
- Vaultwarden releases (`dani-garcia/vaultwarden`),
- published security advisories of both.

Items are rated by keywords. **Important**: security, crypto, keys, KDF, unlock, PIN, biometrics, crash, data loss,
an SDK bump (`sdk-swift` revision change), any Vaultwarden or bitwarden/ios release, any advisory. **Notable**:
AutoFill, passkeys, sync, two-step login, login, attachments and similar. For commits the report says how many of the
changed Swift files still exist in Pass-Y (0 of N usually means the code was removed here).

When at least one important item is new, the workflow opens an issue labelled `upstream-watch` that mentions the
repository owner, so GitHub notifies them. Nothing important: no issue. The watermark and the items already reported
are kept in the closed issue "Upstream watch state" (label `upstream-watch-state`). To start over, delete that issue.

Local dry run (prints the report, changes nothing):

```bash
GITHUB_TOKEN=$(gh auth token) DRY_RUN=1 python3 -I Scripts-passy/upstream_watch.py
```

## Taking a change

1. Decide per item: take, not relevant (touches code Pass-Y removed, Premium, Authenticator ...), or later.
2. Take it in its own PR with `git cherry-pick -x <sha>` (the source commit stays in the message), resolve conflicts
   against the Pass-Y code, then the usual CI and independent validation.
3. Security fixes and SDK bumps that a new Vaultwarden needs go first and may justify a release on their own.
4. Note the decision below and close the issue.

## Decisions

| Date | Upstream | Decision |
|---|---|---|
| 2026-12-13 | c8caa789d PIN only digits when pasting (PM-13087) | Taken. Key renamed to `YourPINMustBeAtLeastXDigitsDescriptionLong` in all languages (German: "Ziffern"); the Premium grace period string of the same commit left out. |
| 2026-12-13 | e1c61d6e4 normalized master password salt on registration (PM-47568) | Taken. Matches Vaultwarden, which lowercases emails. |
| 2026-12-13 | 8f8afbaae split master password authentication/unlock data in requests (PM-32848) | Not taken: the request bodies drop the old fields (`key`, `masterPasswordHash`, KDF) for a new format Vaultwarden 1.37.5 does not read; set/change master password would break. Recheck when Vaultwarden supports it. |
| 2026-12-13 | release v2026.12.0-bwpm ("Improved account security") | Not taken as a whole; the security item is PM-32848 above. |
| 2026-12-13 | PM-45494 account setup / biometric onboarding steps, PM-44123 AutoFill-off banner, PM-45250 Premium alerts, PM-44228 Premium refresh, PM-23636 Authenticator sync, PM-38996 desktop pairings | Not relevant: Pass-Y has no such onboarding, removed Premium and the Authenticator bridge, no desktop pairing. |
| 2026-12-13 | PM-45789/45790/45791/45792 cipher operations via the SDK, PM-48424 ES384 passkeys | Later, after the SDK bump. |
| 2026-12-13 | `f94be13a9` Update SDK to a1344e3 (4.0.0-10167-569e775), incl. intermediate bumps `0b295fd96` (aea0d09), `1eaf766cf` (d9afe6f), `7dbeaa74b` (774d1d1) | taken. `sdk-swift` revision `a1344e32c2b8937bfb05c27a549b87f025a02eba`; one Swift change (`acceptOrganizationInvite: nil` for Key Connector registration, as in `0b295fd96`). Not taken: PM-32848 (`8f8afbaae`, split master password authentication/unlock data), Vaultwarden does not accept it. |
| 2026-12-17 | `962fc7239` keep keys in sync after a key rotation without logout (PM-37901) | Not relevant for now: Vaultwarden 1.37.5 sends no logout reason and changes the security stamp on a key rotation, so Pass-Y logs out and the stored unlock keys are not reused. Recheck when Vaultwarden supports rotation without logout (logout reason `1`, V2 upgrade token). |
| 2026-12-17 | `65cd871d6` AutoFill suggestions for every address of a login (PM-47259) | Core already in Pass-Y (`CredentialIdentityFactory.serviceIdentifiers`). Adopted 2026-12-20 (#55): default, domain and host matches register as `.domain` with the host, so scheme, port and path do not matter. Unlike upstream, IP addresses and dotless names keep `.URL`. Tested on an iPhone Air: a login for `https://github.com/enterprise/plans` is suggested on `github.com/login`. |
| 2026-12-20 | `8f611b1a7` Update SDK to 3af1c87 (4.0.0-10889-33338f4) | Later. About 720 SDK builds after Pass-Y's `a1344e3`; the only app-side change is the device-login unlock (`authRequest(protectedUserKey:)` instead of `method: .userKey(...)`, `newAuthRequest` now `async`). No Vaultwarden 1.37.5 need. Take it together with the SDK-based cipher operations (PM-45789 ff.) and a live test against Vaultwarden (login, unlock, device login, sync, passkeys). |
| 2026-12-22 | Vaultwarden 1.38.0 (#59) | Client version raised to `2026.10.1`: 1.38.0 creates new accounts with V2 encryption and refuses their login below that version (`invalid_client_version`). Code and SDK already read V2 keys and blob-encrypted items (base `86f0995a20` is newer than v2026.10.1). Tested against a local 1.38.0: login, unlock, create, edit and delete with a V2 account, an item written by web vault 2026.11.5, and the core UI tests with a V1 account. |
| 2026-12-22 | GHSA-x9cq-f669-vrr4 (icon cookie jar), GHSA-9pjj-f9g5-3x4c (emergency access wait time) | Server only, no change in Pass-Y. Fixed since Vaultwarden 1.37.5. |
| 2026-12-22 | `962fc7239` keep keys in sync after a key rotation without logout (PM-37901), recheck | Now needed, open: Vaultwarden 1.38.0 keeps the sessions when a client upgrades an account from V1 to V2 (`v2_upgrade_token`), so a logged in Pass-Y would hold the old user key. Not tested. No client upgrades accounts by default yet; until then the way out is to log out and in again. |
| 2026-12-22 | `8f8afbaae` split master password data (PM-32848), recheck | Later: 1.38.0 reads the new format and still accepts the old fields, 1.37.5 only the old ones. Take it when support for 1.37.x ends. |
| 2026-12-25 | `8f611b1a7` Update SDK to 3af1c87 (4.0.0-10889-33338f4), `00bd5a904` Update SDK to 052e185 (4.0.0-11011-bd006d0) | taken (#63). `sdk-swift` revision `052e1852d186e5d6ac810e52eb9254938c331f1b`. App side as upstream: `authRequest(requestPrivateKey:protectedUserKey:)`, `newAuthRequest` is `async`. Reason: 10-digit verification codes were wrong in about a third of the cases (sdk-internal#1474), covered by `TOTPRealSdkTests`. Taken without the SDK-based cipher operations (PM-45789 ff.), which the 2026-12-20 row wanted to combine with it: the bump does not need them. |
