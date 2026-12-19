#!/usr/bin/env python3
"""Unit tests for tooling/upstream_sync.py."""

from __future__ import annotations

import sys
import tempfile
import unittest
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
            "unclassified",
        )
        self.assertEqual(
            upstream_sync.classify_path("app/lib/ui/bots/bots_page.dart", self.policy),
            "removed",
        )
        self.assertEqual(
            upstream_sync.classify_path("runtime/lib/vendor-agent-backends.mjs", self.policy),
            "unclassified",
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

    def test_guard_detects_present_removed_file_and_import(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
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
