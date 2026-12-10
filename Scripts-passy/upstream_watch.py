#!/usr/bin/env python3
"""Upstream watch: reports what in bitwarden/ios and Vaultwarden may need a Pass-Y update. See Docs/Upstream.md.

Checks, since the last run:
  - bitwarden/ios commits on main (from the watermark in the state issue, first run: the Pass-Y base commit),
  - bitwarden/ios releases (tags v*-bwpm, the password manager),
  - Vaultwarden releases (dani-garcia/vaultwarden),
  - published security advisories of both repositories.

Each item is rated "important" (security, crypto/keys/unlock, SDK bump, crash/data loss, any Vaultwarden release,
any bitwarden/ios password manager release, any advisory) or "notable" (AutoFill, passkeys, sync, two-step login ...).
When at least one important item is new, one issue labelled `upstream-watch` is opened that mentions the owner (so
GitHub notifies them) and lists the important and notable items. Without an important item nothing is posted.

State (watermark commit, keys already reported) lives in the body of one closed issue labelled `upstream-watch-state`;
editing it sends no notification.

Env: GITHUB_TOKEN (issues: write on this repository), GITHUB_REPOSITORY (owner/name), NOTIFY (login to mention),
DRY_RUN=1 prints the report and changes nothing. Standard library only.
"""

import json
import os
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path

API = "https://api.github.com"
IOS = "bitwarden/ios"
VW = "dani-garcia/vaultwarden"
BASE_COMMIT = "86f0995a20"  # The upstream commit Pass-Y is based on (Docs/Invariants.md, Docs/Upstream.md).
REPO_ROOT = Path(__file__).resolve().parent.parent
MAX_COMMITS = 150  # Per run; the watermark moves on, the rest comes next run.
MAX_SEEN = 1000

IMPORTANT = re.compile(
    r"\b(security|vulnerab\w*|cve-\d+|ghsa-|xss|injection|leak\w*|exposure|crypto\w*|encrypt\w*|decrypt\w*|kdf|"
    r"argon2?\w*|pbkdf2?|master ?password|key ?rotation|rotate\w* (the )?keys?|user ?key|private ?key|"
    r"key ?connector|biometric\w*|unlock\w*|pin|data ?loss|crash\w*|minimum (server|version)|server version|"
    r"api version|breaking)\b",
    re.I,
)
NOTABLE = re.compile(
    r"\b(autofill|auto-fill|passkeys?|fido2?|webauthn|sync\w*|totp|sso|2fa|two-?step|two-?factor|duo|yubikey|"
    r"attachments?|vault timeout|logout|log out|login|sign[- ]in|account switch\w*|ssh key\w*|cipher\w*)\b",
    re.I,
)
SKIP = re.compile(r"^(chore|build|ci|docs|test|style)(\(.*?\))?!?:|\b(renovate|lint|swiftlint|typo|readme)\b", re.I)


def call(method, path, body=None, ok_missing=False):
    url = path if path.startswith("http") else API + path
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Accept", "application/vnd.github+json")
    req.add_header("X-GitHub-Api-Version", "2022-11-28")
    token = os.environ.get("GITHUB_TOKEN")
    if token:
        req.add_header("Authorization", f"Bearer {token}")
    if data:
        req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            raw = resp.read()
            return json.loads(raw) if raw else None
    except urllib.error.HTTPError as err:
        if ok_missing and err.code in (404, 422):
            return None
        raise SystemExit(f"{method} {url}: HTTP {err.code} {err.read()[:300]!r}")


def first_line(message):
    return message.splitlines()[0].strip() if message else ""


def rate(text):
    if IMPORTANT.search(text):
        return "important"
    if SKIP.search(text):
        return None
    if NOTABLE.search(text):
        return "notable"
    return None


def sdk_bump(files):
    """The new sdk-swift revision when the commit changes the BitwardenSdk pin, else None."""
    for f in files:
        patch = f.get("patch") or ""
        if not f.get("filename", "").endswith(".yml") or "sdk-swift" not in patch and "BitwardenSdk" not in patch:
            continue
        m = re.search(r"^\+\s*revision:\s*(\w+)(.*)$", patch, re.M)
        if m:
            return (m.group(1)[:10] + m.group(2)).strip()
    return None


def pass_y_coverage(files):
    """How many of the commit's changed Swift files still exist in Pass-Y (a hint whether it applies)."""
    swift = [f["filename"] for f in files if f.get("filename", "").endswith(".swift")]
    if not swift:
        return ""
    present = sum(1 for name in swift if (REPO_ROOT / name).exists())
    return f" - {present}/{len(swift)} changed Swift files still in Pass-Y"


def ios_commits(state, items):
    since = state.get("ios_sha") or BASE_COMMIT
    cmp = call("GET", f"/repos/{IOS}/compare/{since}...main")
    commits = cmp.get("commits", [])[:MAX_COMMITS]
    for c in commits:
        sha = c["sha"]
        title = first_line(c["commit"]["message"])
        detail = call("GET", f"/repos/{IOS}/commits/{sha}")
        files = detail.get("files", [])
        bump = sdk_bump(files)
        level = "important" if bump else rate(title)
        if not level:
            continue
        note = f" - **SDK bump to {bump}**" if bump else ""
        items.append({
            "key": f"ios-commit:{sha[:12]}",
            "level": level,
            "text": f"bitwarden/ios [{sha[:9]}](https://github.com/{IOS}/commit/{sha}): {title}{note}"
                    f"{pass_y_coverage(files)}",
        })
    if commits:
        state["ios_sha"] = commits[-1]["sha"]


def releases(repo, items, label, tag_filter=None):
    for r in call("GET", f"/repos/{repo}/releases?per_page=10") or []:
        if r.get("draft") or r.get("prerelease"):
            continue
        tag = r["tag_name"]
        if tag_filter and not tag_filter(tag):
            continue
        body = r.get("body") or ""
        security = " - **mentions security**" if re.search(r"security|cve-|ghsa-|vulnerab", body, re.I) else ""
        items.append({
            "key": f"release:{repo}:{tag}",
            "level": "important",
            "text": f"{label} release [{tag}]({r['html_url']}) ({r['published_at'][:10]}){security}",
        })


def advisories(repo, items):
    for a in call("GET", f"/repos/{repo}/security-advisories?per_page=20", ok_missing=True) or []:
        if a.get("state") != "published":
            continue
        items.append({
            "key": f"ghsa:{a['ghsa_id']}",
            "level": "important",
            "text": f"Security advisory {repo} [{a['ghsa_id']}]({a['html_url']}) ({a.get('severity', '?')}, "
                    f"{(a.get('published_at') or '')[:10]}): {a.get('summary', '')}",
        })


def load_state(repo):
    issues = call("GET", f"/repos/{repo}/issues?labels=upstream-watch-state&state=all&per_page=5") or []
    if not issues:
        return None, {}
    issue = issues[0]
    m = re.search(r"```json\n(.*?)\n```", issue.get("body") or "", re.S)
    return issue["number"], (json.loads(m.group(1)) if m else {})


def save_state(repo, number, state):
    body = ("State of `Scripts-passy/upstream_watch.py` (see Docs/Upstream.md). Edited by the workflow; do not edit "
            "by hand unless resetting.\n\n```json\n" + json.dumps(state, indent=1) + "\n```\n")
    if number:
        call("PATCH", f"/repos/{repo}/issues/{number}", {"body": body})
    else:
        created = call("POST", f"/repos/{repo}/issues",
                       {"title": "Upstream watch state", "body": body, "labels": ["upstream-watch-state"]})
        call("PATCH", f"/repos/{repo}/issues/{created['number']}", {"state": "closed"})


def ensure_labels(repo):
    for name, color in (("upstream-watch", "d93f0b"), ("upstream-watch-state", "cccccc")):
        call("POST", f"/repos/{repo}/labels", {"name": name, "color": color}, ok_missing=True)


def main():
    repo = os.environ.get("GITHUB_REPOSITORY", "enrzh/pass-y")
    notify = os.environ.get("NOTIFY", "").strip()
    dry = os.environ.get("DRY_RUN") == "1"
    number, state = load_state(repo)
    first_run = not state
    seen = set(state.get("seen", []))

    items = []
    ios_commits(state, items)
    releases(IOS, items, "bitwarden/ios", lambda t: t.endswith("-bwpm"))
    releases(VW, items, "Vaultwarden")
    advisories(IOS, items)
    advisories(VW, items)

    new = [i for i in items if i["key"] not in seen]
    if first_run:
        # The first run reports the commits since the Pass-Y base, but not every old release or advisory.
        new = [i for i in new if i["key"].startswith("ios-commit:")]
    important = [i for i in new if i["level"] == "important"]
    notable = [i for i in new if i["level"] == "notable"]

    report = []
    if important:
        report += ["## Important", *[f"- [ ] {i['text']}" for i in important], ""]
    if notable:
        report += ["## Notable", *[f"- {i['text']}" for i in notable], ""]
    print("\n".join(report) or "nothing new")

    if dry:
        return
    if important:
        mention = f"@{notify} " if notify else ""
        body = (f"{mention}upstream changed in a way that may need a Pass-Y update. Decide per item (cherry-pick with "
                "`git cherry-pick -x`, not relevant, or later) and record it in Docs/Upstream.md.\n\n"
                + "\n".join(report)
                + f"\nCompared bitwarden/ios up to `{state.get('ios_sha', '')[:12]}`. Rated by keywords: check each.\n")
        ensure_labels(repo)
        call("POST", f"/repos/{repo}/issues", {
            "title": f"Upstream: {len(important)} important change(s) to check",
            "body": body,
            "labels": ["upstream-watch"],
        })
    ensure_labels(repo)
    order = state.get("seen", []) + [i["key"] for i in items if i["key"] not in seen]
    state["seen"] = order[-MAX_SEEN:]  # Oldest dropped first.
    save_state(repo, number, state)


if __name__ == "__main__":
    sys.exit(main())
