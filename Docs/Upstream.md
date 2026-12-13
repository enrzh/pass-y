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
| 2026-12-13 | `f94be13a9` Update SDK to a1344e3 (4.0.0-10167-569e775), incl. intermediate bumps `0b295fd96` (aea0d09), `1eaf766cf` (d9afe6f), `7dbeaa74b` (774d1d1) | taken. `sdk-swift` revision `a1344e32c2b8937bfb05c27a549b87f025a02eba`; one Swift change (`acceptOrganizationInvite: nil` for Key Connector registration, as in `0b295fd96`). Not taken: PM-32848 (`8f8afbaae`, split master password authentication/unlock data), Vaultwarden does not accept it. |
