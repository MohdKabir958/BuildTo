#!/usr/bin/env python3
"""Upsert (or resolve) a single CI failure comment on a pull request.

Each job owns one marker (e.g. <!-- splyzo-ui-guard:ratchet -->). On
failure the job calls this script: if a comment with its marker already
exists on the PR it is edited in place, otherwise one comment is created.
Re-runs therefore update the same comment instead of spamming the PR, and
concurrent jobs never overwrite each other because their markers differ.
All comment pages are searched (a busy PR has more than one page of 100),
and duplicate marker comments left by older runs are deleted, so exactly
one comment per marker survives.

On success the job calls this script with --resolve: the marker comment
is edited to say the failure is resolved in the latest run, so a stale
failure comment never keeps reading as a current failure after the job
goes green. With no marker comment, --resolve is a no-op.

Only pull_request events comment. On other events this is a no-op.
Commenting is best-effort: workflow steps are continue-on-error so a
comment failure never masks the real job result, but this script still
exits non-zero on API/config errors so the step shows the failure.

Usage:
  guard_failure_comment.py --marker ratchet --title "Ratchet failed" \
      --log "Hard-coded UI text ratchet=/tmp/guard-ratchet.log" [--dry-run]
  guard_failure_comment.py --marker ratchet --title "Ratchet failed" --resolve

Environment: GITHUB_EVENT_NAME, GITHUB_REPOSITORY, PR_NUMBER, GH_TOKEN,
optional RUN_URL.
"""
import argparse
import json
import os
import sys
import urllib.request
from pathlib import Path

MAX_LOG_CHARS = 5000
MAX_FAILURE_CHARS = 9000
MAX_BODY_CHARS = 60000
# Pagination bounds: a busy PR is searched page by page, but never
# forever and never silently truncated. Hitting the cap raises, so the
# (continue-on-error) step shows the failure instead of posting a
# duplicate because the marker comment was beyond the searched pages.
MAX_COMMENT_PAGES = 100  # 100 pages x 100 comments = 10,000 comments
API_TIMEOUT_SECONDS = 30


def failure_blocks(text):
    """TAP/flutter failure details, not just names.

    Node TAP puts the assertion/error/stack in the indented YAML block
    after each ``not ok`` line, ending at a ``  ...`` line. A names-only
    list plus log tail hides the actual error when failures are early.
    """
    lines = text.splitlines()
    blocks = []
    i = 0
    while i < len(lines):
        line = lines[i]
        if line.startswith("not ok ") or "[E]" in line:
            block = [line]
            i += 1
            # Capture the following detail block (bounded per failure).
            while i < len(lines) and len(block) < 28:
                nxt = lines[i]
                if nxt.startswith("not ok ") or nxt.startswith("ok ") or nxt.startswith("# Subtest:"):
                    break
                block.append(nxt)
                i += 1
                if nxt.strip() == "...":
                    break
            blocks.append("\n".join(block))
        else:
            i += 1
    joined = "\n".join(blocks[:26])
    if len(joined) > MAX_FAILURE_CHARS:
        joined = joined[:MAX_FAILURE_CHARS] + "\n...(failure details truncated)..."
    return joined


def log_tail(path):
    try:
        text = Path(path).read_text(errors="ignore")
    except OSError:
        return "(log file not found)"
    text = text.replace("```", "` ` `")  # keep the code fence intact
    if len(text) > MAX_LOG_CHARS:
        # Failure details first: a plain tail hides which test failed and
        # why when the failing subtest is early in a long log.
        head = failure_blocks(text)
        text = (head + "\n...(truncated)...\n" + text[-MAX_LOG_CHARS:]) if head else "...(truncated)...\n" + text[-MAX_LOG_CHARS:]
    return text.strip() or "(log was empty)"


def build_body(marker, title, logs, run_url):
    parts = [f"<!-- splyzo-ui-guard:{marker} -->", f"## CI failure: {title}"]
    if run_url:
        parts.append(f"[Workflow run]({run_url})")
    for label, path in logs:
        parts.append(
            f"<details><summary>{label}</summary>\n\n"
            f"```\n{log_tail(path)}\n```\n\n</details>"
        )
    body = "\n\n".join(parts)
    return body[:MAX_BODY_CHARS]


def build_resolved_body(marker, title, run_url):
    parts = [
        f"<!-- splyzo-ui-guard:{marker} -->",
        f"## Resolved: {title}",
        "The job that posted this failure comment passed in its latest run. "
        "The earlier failure this comment reported is stale, not current.",
    ]
    if run_url:
        parts.append(f"[Latest workflow run]({run_url})")
    return "\n\n".join(parts)


def api(method, url, token, payload=None):
    request = urllib.request.Request(
        url,
        method=method,
        data=json.dumps(payload).encode() if payload is not None else None,
        headers={
            "Authorization": f"Bearer {token}",
            "Accept": "application/vnd.github+json",
            "X-GitHub-Api-Version": "2022-11-28",
            "User-Agent": "splyzo-ui-guard",
            "Content-Type": "application/json",
        },
    )
    with urllib.request.urlopen(request, timeout=API_TIMEOUT_SECONDS) as response:
        return json.loads(response.read() or b"null")


def find_comments(repo, pr_number, marker, token):
    """All comment ids carrying this marker, across every page.

    Fail-closed pagination: a non-list response, a comment without an
    id, a repeated page (page parameter ignored upstream), or more
    than MAX_COMMENT_PAGES full pages all raise instead of returning
    a partial result that would post a duplicate marker comment.
    """
    needle = f"<!-- splyzo-ui-guard:{marker} -->"
    found = []
    seen_ids = set()
    for page in range(1, MAX_COMMENT_PAGES + 1):
        comments = api(
            "GET",
            f"https://api.github.com/repos/{repo}/issues/{pr_number}"
            f"/comments?per_page=100&page={page}",
            token,
        )
        if not isinstance(comments, list):
            raise ValueError(
                f"comment list page {page} is not a list: "
                f"{type(comments).__name__}")
        page_ids = []
        for comment in comments:
            if not isinstance(comment, dict) or "id" not in comment:
                raise ValueError(
                    f"comment on page {page} has no id: {comment!r}")
            page_ids.append(comment["id"])
            if needle in (comment.get("body") or "") \
                    and comment["id"] not in found:
                found.append(comment["id"])
        if page_ids and seen_ids.issuperset(page_ids):
            raise ValueError(
                f"comment pagination repeated page {page}; "
                "refusing to return a partial search")
        seen_ids.update(page_ids)
        if len(comments) < 100:
            return found
    raise ValueError(
        f"more than {MAX_COMMENT_PAGES} full comment pages; "
        "refusing to return a partial search")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--marker", required=True)
    parser.add_argument("--title", required=True)
    parser.add_argument("--log", action="append", default=[],
                        help="LABEL=PATH, repeatable")
    parser.add_argument("--dry-run", action="store_true",
                        help="print the comment body instead of posting")
    parser.add_argument("--resolve", action="store_true",
                        help="mark the marker comment resolved (job passed)")
    args = parser.parse_args()

    logs = []
    for item in args.log:
        label, _, path = item.partition("=")
        logs.append((label, path))
    run_url = os.environ.get("RUN_URL", "")
    if args.resolve:
        body = build_resolved_body(args.marker, args.title, run_url)
    else:
        body = build_body(args.marker, args.title, logs, run_url)

    if args.dry_run:
        print(body)
        return 0
    if os.environ.get("GITHUB_EVENT_NAME") != "pull_request":
        print("Not a pull_request event; skipping failure comment.")
        return 0
    repo = os.environ.get("GITHUB_REPOSITORY", "")
    pr_number = os.environ.get("PR_NUMBER", "")
    token = os.environ.get("GH_TOKEN", "")
    if not (repo and pr_number and token):
        # A pull_request run that cannot comment is a wiring bug; fail the
        # (continue-on-error) step visibly instead of silently skipping.
        print("ERROR: missing GITHUB_REPOSITORY/PR_NUMBER/GH_TOKEN on a "
              "pull_request event; cannot upsert failure comment.",
              file=sys.stderr)
        return 2

    existing = find_comments(repo, pr_number, args.marker, token)
    if existing:
        first, duplicates = existing[0], existing[1:]
        api("PATCH", f"https://api.github.com/repos/{repo}/issues/comments/{first}",
            token, {"body": body})
        verb = "Resolved" if args.resolve else "Updated"
        print(f"{verb} existing failure comment {first} (marker {args.marker}).")
        for duplicate in duplicates:
            api("DELETE",
                f"https://api.github.com/repos/{repo}/issues/comments/{duplicate}",
                token)
            print(f"Deleted duplicate failure comment {duplicate} "
                  f"(marker {args.marker}).")
    elif args.resolve:
        print(f"No failure comment to resolve (marker {args.marker}).")
    else:
        api("POST", f"https://api.github.com/repos/{repo}/issues/{pr_number}/comments",
            token, {"body": body})
        print(f"Created failure comment (marker {args.marker}).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
