#!/usr/bin/env python3
"""Import a KeePassXC CSV export into gopass.

This script is intentionally small and dependency-free (Python 3 stdlib only).

What is imported
----------------
KeePassXC's CSV exporter emits exactly these columns:

    Group, Title, Username, Password, URL, Notes, TOTP, Icon,
    Last Modified, Created

The script maps them to gopass entries:

    <password>
    ---
    username: ...
    url: ...
    notes: ...
    otpauth: ...   # or totp: ... if the CSV contains a raw seed

What is NOT imported
--------------------
KeePassXC's CSV exporter does not include passkeys or custom attributes.
Those cannot be migrated from this file; re-register passkeys in gopass
(or export them through a mechanism that preserves the private key data).
Freedesktop Secret Service consumers are just normal KeePassXC entries, so
they are imported as normal gopass entries. This script does not synthesize
gopass's internal `secret-service/` namespace.

Safety
------
- Dry-run by default; nothing is written unless `--apply` is passed.
- Never prints passwords or OTP secrets.
- Existing entries are skipped unless `--force` is passed.
- Uses `gopass --nosync insert`, so a migration does not push once per row.
  Run `gopass sync` afterwards, or pass `--sync`.

Examples
--------
    ./gopass-import-keepassxc.py export.csv
    ./gopass-import-keepassxc.py export.csv --apply
    ./gopass-import-keepassxc.py export.csv --apply --layout url --strip-root
    ./gopass-import-keepassxc.py export.csv --apply --prefix imported --sync
"""

from __future__ import annotations

import argparse
import csv
import json
import re
import shutil
import subprocess
import sys
from pathlib import Path
from urllib.parse import urlparse

REQUIRED_COLUMNS = {"Title", "Password"}
IMPORTED_COLUMNS = {
    "Group",
    "Title",
    "Username",
    "Password",
    "URL",
    "Notes",
    "TOTP",
}
KNOWN_COLUMNS = IMPORTED_COLUMNS | {"Icon", "Last Modified", "Created"}

PASSKEY_NOTE = (
    "note: KeePassXC CSV exports do not contain passkeys or custom "
    "attributes. Only Group, Title, Username, Password, URL, Notes and TOTP "
    "can be imported from this file."
)


def sanitize_component(value: str | None, fallback: str) -> str:
    """Turn a CSV value into a safe single gopass path component."""
    value = (value or "").strip()
    value = value.replace("/", "-").replace("\\", "-")
    value = re.sub(r"[\x00-\x1f\x7f]", "", value)
    value = re.sub(r"\s+", " ", value).strip(" .")
    return value or fallback


def group_parts(group: str | None, strip_root: bool) -> list[str]:
    parts = [sanitize_component(part, "") for part in (group or "").split("/")]
    parts = [part for part in parts if part]
    if strip_root and parts and parts[0].lower() in {"root", "keepass", "keepassxc"}:
        parts = parts[1:]
    return parts


def url_host(url: str | None) -> str | None:
    url = (url or "").strip()
    if not url:
        return None
    if "://" not in url:
        url = "https://" + url
    try:
        host = urlparse(url).hostname
    except ValueError:
        return None
    if not host:
        return None
    return host.lower().rstrip(".")


def destination(
    row: dict[str, str],
    layout: str,
    prefix_parts: list[str],
    strip_root: bool,
) -> str:
    title = sanitize_component(row.get("Title"), "entry")
    username = sanitize_component(row.get("Username"), "")
    host = url_host(row.get("URL"))

    if layout == "url" and host:
        parts = ["websites", host, username or title]
    else:
        parts = group_parts(row.get("Group"), strip_root) + [title]

    return "/".join(prefix_parts + parts)


def build_content(row: dict[str, str]) -> str:
    """Build the gopass secret body without ever echoing it to stdout."""
    password = row.get("Password") or ""
    if "\n" in password or "\r" in password:
        raise ValueError("password contains a newline")

    body: dict[str, str] = {}
    for source, target in (
        ("Username", "username"),
        ("URL", "url"),
        ("Notes", "notes"),
    ):
        value = row.get(source) or ""
        if value.strip():
            body[target] = value

    totp = (row.get("TOTP") or "").strip()
    if totp:
        # gopass looks for `otpauth` first, then `totp`/`hotp`.
        if totp.startswith("otpauth://"):
            body["otpauth"] = totp
        else:
            body["totp"] = totp

    lines = [password]
    if body:
        lines.append("---")
        for key, value in body.items():
            # JSON string escaping is valid YAML double-quoted scalar syntax.
            lines.append(f"{key}: {json.dumps(value, ensure_ascii=False)}")
    return "\n".join(lines) + "\n"


def gopass_ls(gopass: str) -> set[str]:
    proc = subprocess.run(
        [gopass, "--nosync", "ls", "--flat"],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    if proc.returncode != 0:
        raise RuntimeError(f"`{gopass} ls --flat` failed: {proc.stderr.strip()}")
    return {line for line in proc.stdout.splitlines() if line}


def choose_path(
    path: str,
    existing: set[str],
    claimed: set[str],
    force: bool,
) -> str | None:
    """Return a free path, or None if an existing entry should be skipped."""
    if path in claimed:
        counter = 2
        while True:
            candidate = f"{path}-{counter}"
            if candidate not in claimed and (force or candidate not in existing):
                break
            counter += 1
        claimed.add(candidate)
        return candidate

    if path in existing and not force:
        return None

    claimed.add(path)
    return path


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Import a KeePassXC CSV export into gopass.",
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    parser.add_argument("csv_file", type=Path, help="KeePassXC CSV export")
    parser.add_argument(
        "--apply",
        action="store_true",
        help="actually write entries to gopass (default: dry run)",
    )
    parser.add_argument(
        "--force",
        action="store_true",
        help="overwrite entries that already exist in gopass",
    )
    parser.add_argument(
        "--layout",
        choices=("url", "group"),
        default="url",
        help=(
            "url: websites/<host>/<username> for entries with a URL "
            "(default); group: <Group>/<Title>"
        ),
    )
    parser.add_argument(
        "--prefix",
        default="",
        help="optional path prefix, e.g. 'imported' or 'imported/keepassxc'",
    )
    parser.add_argument(
        "--strip-root",
        action="store_true",
        help="drop a leading Root/ keepass/ keepassxc/ group component",
    )
    parser.add_argument(
        "--gopass",
        default="gopass",
        help="gopass binary to use (default: gopass from PATH)",
    )
    parser.add_argument(
        "--sync",
        action="store_true",
        help="run `gopass sync` after applying",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()

    if args.apply and not shutil.which(args.gopass):
        print(f"error: gopass binary not found: {args.gopass}", file=sys.stderr)
        return 2

    try:
        with args.csv_file.open(newline="", encoding="utf-8-sig") as handle:
            reader = csv.DictReader(handle)
            if not reader.fieldnames:
                print("error: CSV has no header", file=sys.stderr)
                return 2

            missing = REQUIRED_COLUMNS - set(reader.fieldnames)
            if missing:
                print(
                    "error: missing required CSV columns: "
                    + ", ".join(sorted(missing)),
                    file=sys.stderr,
                )
                return 2

            extra = set(reader.fieldnames) - KNOWN_COLUMNS
            if extra:
                print(
                    "note: ignoring extra CSV columns: " + ", ".join(sorted(extra)),
                    file=sys.stderr,
                )

            rows = list(reader)
    except OSError as error:
        print(f"error: cannot read {args.csv_file}: {error}", file=sys.stderr)
        return 2

    print(PASSKEY_NOTE, file=sys.stderr)

    try:
        existing = gopass_ls(args.gopass)
    except (OSError, RuntimeError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 2

    prefix_parts = [sanitize_component(part, "") for part in args.prefix.split("/")]
    prefix_parts = [part for part in prefix_parts if part]

    claimed: set[str] = set()
    imported = skipped = invalid = failed = 0

    for line_number, row in enumerate(rows, start=2):
        if not any((row.get(key) or "").strip() for key in IMPORTED_COLUMNS):
            print(f"line {line_number}: SKIP (empty row)", file=sys.stderr)
            invalid += 1
            continue

        try:
            path = destination(row, args.layout, prefix_parts, args.strip_root)
            content = build_content(row)
        except ValueError as error:
            print(f"line {line_number}: SKIP ({error})", file=sys.stderr)
            invalid += 1
            continue

        chosen = choose_path(path, existing, claimed, args.force)
        if chosen is None:
            print(f"{path}: SKIP (exists)")
            skipped += 1
            continue

        markers = []
        if (row.get("TOTP") or "").strip():
            markers.append("totp")
        if (row.get("Notes") or "").strip():
            markers.append("notes")
        if (row.get("URL") or "").strip():
            markers.append("url")
        marker_text = f" [{', '.join(markers)}]" if markers else ""

        if not args.apply:
            print(f"{chosen}{marker_text}")
            imported += 1
            continue

        proc = subprocess.run(
            [args.gopass, "--nosync", "insert", "--force", chosen],
            input=content.encode("utf-8"),
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        if proc.returncode != 0:
            message = proc.stderr.decode("utf-8", "replace").strip()
            print(f"{chosen}: FAILED: {message}", file=sys.stderr)
            failed += 1
            continue

        print(f"{chosen}{marker_text}")
        imported += 1

    action = "imported" if args.apply else "would import"
    print(
        f"\n{action}: {imported}, skipped: {skipped}, "
        f"invalid: {invalid}, failed: {failed}"
    )

    if args.apply and args.sync:
        proc = subprocess.run([args.gopass, "sync"])
        if proc.returncode != 0:
            print("error: gopass sync failed", file=sys.stderr)
            return proc.returncode
    elif args.apply:
        print("run `gopass sync` to push the changes")

    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
