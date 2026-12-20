#!/usr/bin/env python3
"""Unit tests for tooling/upstream_sync.py."""

from __future__ import annotations

import io
import json
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path

TOOLING_DIR = Path(__file__).resolve().parent
if str(TOOLING_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLING_DIR))

import upstream_sync  # noqa: E402


class UpstreamSyncTest(unittest.TestCase):
    def setUp(self) -> None:
        self.policy = upstream_sync.load_policy(upstream_sync.DEFAULT_POLICY)

    def test_removed_keep_overrides_removed_dir(self) -> None:
        self.assertEqual(
            upstream_sync.classify_path("app/lib/ui/bots/bot_format.dart", self.policy),
            "fork_owned",
        )
        self.assertEqual(
            upstream_sync.classify_path("app/lib/ui/bots/bots_page.dart", self.policy),
            "removed",
        )
        self.assertEqual(
            upstream_sync.classify_path("runtime/lib/vendor-agent-backends.mjs", self.policy),
            "fork_owned",
        )
        self.assertEqual(
            upstream_sync.classify_path("runtime/lib/rtbuild.py", self.policy),
            "removed",
        )

    def test_classify_buckets(self) -> None:
        buckets = upstream_sync.classify_paths(
            [
                "app/ios/Runner/AppDelegate.swift",
                "app/lib/ui/settings/settings_screen.dart",
                "runtime/agent-host/lib/agents/catalog.js",
                "README.md",
            ],
            self.policy,
        )
        self.assertEqual(buckets["removed"], ["app/ios/Runner/AppDelegate.swift"])
        self.assertEqual(buckets["fork_owned"], ["app/lib/ui/settings/settings_screen.dart"])
        self.assertEqual(buckets["shared"], ["runtime/agent-host/lib/agents/catalog.js"])
        self.assertEqual(buckets["unclassified"], ["README.md"])

    def test_exclusions_take_priority_over_workflows_and_shared_packages(self) -> None:
        for path in (
            "./.github/workflows/ios-compile.yml",
            "app/lib/l10n/parts/root_zh.arb",
            "app/android/app/src/main/res/values-en/root_strings.xml",
            "packages/dsh_client/test/dsh_go_v15_test.dart",
            "runtime/tests/bridge-agent-plugin-mcp.test.mjs",
        ):
            self.assertEqual(upstream_sync.classify_path(path, self.policy), "removed", path)
        for path in (
            ".github/workflows/release-windows.yml",
            ".github/workflows/ohos-compile.yml",
            "runtime/agent-host/lib/agents/hub.js",
            "app/lib/ui/workspace/directory_picker.dart",
            "packages/dsh_client/lib/src/dsh_go_api.dart",
        ):
            self.assertEqual(upstream_sync.classify_path(path, self.policy), "fork_owned", path)

    def test_sparse_cleanup_only_removes_tracked_exclusions(self) -> None:
        with tempfile.TemporaryDirectory() as tmp, redirect_stdout(io.StringIO()):
            root = Path(tmp)
            subprocess.run(["git", "init", "-q"], cwd=root, check=True)
            removed = "runtime/bridge/hidden.js"
            keep = "runtime/lib/vendor-agent-backends.mjs"
            untracked = "runtime/bridge/local.js"
            for path in (removed, keep, untracked):
                (root / path).parent.mkdir(parents=True, exist_ok=True)
                (root / path).touch()
            subprocess.run(["git", "add", "--", removed, keep], cwd=root, check=True)
            subprocess.run(["git", "update-index", "--skip-worktree", removed], cwd=root, check=True)
            (root / removed).unlink()
            self.assertEqual(upstream_sync.run_check_guard(root, self.policy), 1)
            self.assertEqual(upstream_sync.run_apply_removed(root, self.policy, dry_run=True), 0)
            self.assertEqual(upstream_sync.find_removed_files_present(root, self.policy), [removed, untracked])
            self.assertEqual(upstream_sync.run_apply_removed(root, self.policy, dry_run=False), 0)
            self.assertEqual(upstream_sync.find_removed_files_present(root, self.policy), [untracked])
            self.assertTrue((root / keep).exists())

    def test_sparse_guard_reads_staged_import_outside_checkout(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            subprocess.run(["git", "init", "-q"], cwd=root, check=True)
            path = "app/lib/sample.dart"
            (root / path).parent.mkdir(parents=True)
            line = "import 'root/root_channel.dart';"
            (root / path).write_text(line + "\n", encoding="utf-8")
            subprocess.run(["git", "add", "--", path], cwd=root, check=True)
            subprocess.run(["git", "update-index", "--skip-worktree", path], cwd=root, check=True)
            (root / path).unlink()
            self.assertEqual(upstream_sync.find_removed_imports(root, self.policy), [(path, 1, line)])

    def test_default_scan_checks_real_merge_base(self) -> None:
        with tempfile.TemporaryDirectory() as tmp, redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            root = Path(tmp)
            subprocess.run(["git", "init", "-q"], cwd=root, check=True)
            for msg in ("baseline", "update"):
                subprocess.run(
                    ["git", "-c", "user.name=Test", "-c", "user.email=test@example.invalid",
                     "-c", "commit.gpgSign=false", "commit", "--allow-empty", "-qm", msg],
                    cwd=root, check=True,
                )
            policy = root / "policy.json"
            policy.write_text(json.dumps({"last_synced_upstream_sha": "HEAD~1", "upstream_branch": "HEAD"}))
            args = ["--repo-root", tmp, "--policy", str(policy), "--dry-run"]
            self.assertEqual(upstream_sync.main(args), 1)
            self.assertEqual(upstream_sync.main(args + ["--target", "HEAD~1"]), 0)
            self.assertEqual(upstream_sync.main(args + ["--base", "HEAD~1"]), 0)

    def test_guard_detects_present_removed_file_and_import(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            subprocess.run(["git", "init", "-q"], cwd=root, check=True)
            keep_file = root / "app/lib/ui/bots/bot_format.dart"
            keep_file.parent.mkdir(parents=True)
            keep_file.write_text("String ok() => 'ok';\n", encoding="utf-8")

            bad_file = root / "app/lib/ui/engine/engine_page.dart"
            bad_file.parent.mkdir(parents=True)
            bad_file.write_text("class EnginePage {}\n", encoding="utf-8")

            bad_import = root / "app/lib/sample.dart"
            bad_import.write_text(
                "import 'package:dsh_app/ui/chat/dsh_ui/card.dart';\n",
                encoding="utf-8",
            )

            self.assertEqual(
                upstream_sync.find_removed_files_present(root, self.policy),
                ["app/lib/ui/engine/engine_page.dart"],
            )
            hits = upstream_sync.find_removed_imports(root, self.policy)
            self.assertEqual(len(hits), 1)
            self.assertEqual(hits[0][0], "app/lib/sample.dart")
            self.assertEqual(hits[0][1], 1)


if __name__ == "__main__":
    unittest.main()
