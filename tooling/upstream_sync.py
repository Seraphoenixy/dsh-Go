#!/usr/bin/env python3
"""Upstream sync triage, removed-path cleanup, and no-DSH regression guard.

Designed for blob:none partial clones and sparse-checkout working trees:
triage relies on `git diff --name-only` so deleted platform directories are
never fetched into the working tree during inspection.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_POLICY = Path(__file__).resolve().parent / "upstream" / "policy.json"

GUARD_SCAN_ROOTS = (
    "app/lib",
    "runtime/agent-host",
    "runtime/tests",
)
GUARD_SCAN_SUFFIXES = (".dart", ".js", ".mjs", ".cjs", ".ts")
IMPORT_LINE_RE = re.compile(
    r"""^\s*(?:import|export|part|require\s*\(|from\s+['"])|require\s*\(""",
)


def normalize_path(path: str) -> str:
    return path.replace("\\", "/").lstrip("./")


def load_policy(path: Path) -> dict[str, Any]:
    with path.open("r", encoding="utf-8") as fh:
        data = json.load(fh)
    for key in ("removed", "removed_keep", "removed_import_patterns", "fork_owned", "shared"):
        data.setdefault(key, [])
    return data


def _matches_entry(rel_path: str, entry: str) -> bool:
    entry = normalize_path(entry)
    if entry.endswith("/"):
        return rel_path.startswith(entry)
    return rel_path == entry


def is_removed(rel_path: str, policy: dict[str, Any]) -> bool:
    rel = normalize_path(rel_path)
    if any(_matches_entry(rel, keep) for keep in policy["removed_keep"]):
        return False
    return any(_matches_entry(rel, item) for item in policy["removed"])


def classify_path(rel_path: str, policy: dict[str, Any]) -> str:
    rel = normalize_path(rel_path)
    if is_removed(rel, policy):
        return "removed"
    if any(_matches_entry(rel, item) for item in policy["fork_owned"]):
        return "fork_owned"
    if any(_matches_entry(rel, item) for item in policy["shared"]):
        return "shared"
    return "unclassified"


def classify_paths(paths: list[str], policy: dict[str, Any]) -> dict[str, list[str]]:
    buckets: dict[str, list[str]] = {
        "removed": [],
        "fork_owned": [],
        "shared": [],
        "unclassified": [],
    }
    for raw in paths:
        rel = normalize_path(raw.strip())
        if not rel:
            continue
        buckets[classify_path(rel, policy)].append(rel)
    for items in buckets.values():
        items.sort()
    return buckets


def _git(repo_root: Path, *args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["git", *args],
        cwd=repo_root,
        text=True,
        encoding="utf-8",
        errors="replace",
        capture_output=True,
        check=False,
    )


def find_removed_files_present(repo_root: Path, policy: dict[str, Any]) -> list[str]:
    found: set[str] = set()
    keep = {normalize_path(p) for p in policy["removed_keep"]}
    for entry in policy["removed"]:
        norm = normalize_path(entry)
        target = repo_root / norm
        if not target.exists():
            continue
        if target.is_file():
            if norm not in keep:
                found.add(norm)
            continue
        for root, _, files in os.walk(target):
            for name in files:
                rel = normalize_path(os.path.relpath(os.path.join(root, name), repo_root))
                if rel not in keep:
                    found.add(rel)
    return sorted(found)


def find_removed_imports(repo_root: Path, policy: dict[str, Any]) -> list[tuple[str, int, str]]:
    patterns = [re.compile(p) for p in policy["removed_import_patterns"]]
    if not patterns:
        return []
    hits: list[tuple[str, int, str]] = []
    for root_rel in GUARD_SCAN_ROOTS:
        root_dir = repo_root / root_rel
        if not root_dir.exists():
            continue
        for dirpath, dirnames, filenames in os.walk(root_dir):
            dirnames[:] = [d for d in dirnames if d not in ("node_modules", ".dart_tool", "gen")]
            for name in filenames:
                if not name.endswith(GUARD_SCAN_SUFFIXES):
                    continue
                file_path = Path(dirpath) / name
                rel = normalize_path(os.path.relpath(file_path, repo_root))
                try:
                    content = file_path.read_text(encoding="utf-8", errors="ignore")
                except OSError:
                    continue
                for lineno, line in enumerate(content.splitlines(), start=1):
                    if not IMPORT_LINE_RE.search(line):
                        continue
                    if any(pat.search(line) for pat in patterns):
                        hits.append((rel, lineno, line.strip()))
    return hits


def run_check_guard(repo_root: Path, policy: dict[str, Any]) -> int:
    present = find_removed_files_present(repo_root, policy)
    imports = find_removed_imports(repo_root, policy)
    if not present and not imports:
        print("OK: no removed paths or removed-path imports detected.")
        return 0
    if present:
        print(f"FAIL: {len(present)} removed path(s) present in working tree:")
        for rel in present:
            print(f"  - {rel}")
    if imports:
        print(f"FAIL: {len(imports)} import/require reference(s) to removed paths:")
        for rel, lineno, text in imports:
            print(f"  - {rel}:{lineno}: {text}")
    return 1


def run_dry_run(repo_root: Path, policy: dict[str, Any], base: str, target: str) -> int:
    proc = _git(repo_root, "diff", "--name-only", f"{base}..{target}")
    if proc.returncode != 0:
        sys.stderr.write(proc.stderr or f"git diff failed for {base}..{target}\n")
        return proc.returncode
    changed = [line.strip() for line in proc.stdout.splitlines() if line.strip()]
    buckets = classify_paths(changed, policy)
    print(f"Upstream diff {base}..{target}: {len(changed)} file(s)")
    for key in ("removed", "fork_owned", "shared", "unclassified"):
        items = buckets[key]
        print(f"  {key}: {len(items)}")
        for item in items[:20]:
            print(f"    - {item}")
        if len(items) > 20:
            print(f"    ... (+{len(items) - 20} more)")
    return 0


def run_apply_removed(repo_root: Path, policy: dict[str, Any], dry_run: bool) -> int:
    proc = _git(repo_root, "diff", "--name-only", "--diff-filter=U")
    conflicted = [line.strip() for line in proc.stdout.splitlines() if line.strip()]
    present = find_removed_files_present(repo_root, policy)
    targets = sorted(
        {normalize_path(p) for p in conflicted if is_removed(p, policy)} | set(present)
    )
    if not targets:
        print("OK: no conflicted or present removed paths to clean.")
        return 0
    if dry_run:
        print(f"DRY-RUN: would git rm -f {len(targets)} removed path(s):")
        for rel in targets:
            print(f"  - {rel}")
        return 0
    rm_proc = _git(repo_root, "rm", "-f", "--ignore-unmatch", "--", *targets)
    if rm_proc.returncode != 0:
        sys.stderr.write(rm_proc.stderr or "git rm failed\n")
        return rm_proc.returncode
    print(f"Removed {len(targets)} path(s) matching policy.removed.")
    return 0


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--policy", type=Path, default=DEFAULT_POLICY)
    parser.add_argument("--repo-root", type=Path, default=REPO_ROOT)
    parser.add_argument("--check-guard", action="store_true", help="Fail if removed paths or imports reappear.")
    parser.add_argument("--dry-run", action="store_true", help="Classify upstream diff or preview --apply-removed.")
    parser.add_argument("--apply-removed", action="store_true", help="Run git rm -f on conflicted/present removed paths.")
    parser.add_argument("--base", help="Base ref/SHA for --dry-run (defaults to policy.last_synced_upstream_sha).")
    parser.add_argument("--target", help="Target ref/SHA for --dry-run (defaults to policy.upstream_branch).")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    policy = load_policy(args.policy)
    if args.apply_removed:
        return run_apply_removed(args.repo_root, policy, dry_run=args.dry_run)
    if args.check_guard:
        return run_check_guard(args.repo_root, policy)
    if args.dry_run:
        base = args.base or policy["last_synced_upstream_sha"]
        target = args.target or policy["upstream_branch"]
        return run_dry_run(args.repo_root, policy, base, target)
    return run_check_guard(args.repo_root, policy)


if __name__ == "__main__":
    raise SystemExit(main())
