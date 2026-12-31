#!/usr/bin/env python3
"""Unit tests for guard_failure_comment.py (API mocked, no network).

Run: python3 scripts/qa/guard_failure_comment_test.py
"""
import importlib.util
import os
import sys
import unittest
from pathlib import Path
from unittest import mock

SPEC = importlib.util.spec_from_file_location(
    "guard_failure_comment",
    Path(__file__).with_name("guard_failure_comment.py"),
)
guard = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(guard)

MARKER = "ratchet"
NEEDLE = f"<!-- splyzo-ui-guard:{MARKER} -->"


def comment(cid, body="unrelated"):
    return {"id": cid, "body": body}


class FindCommentsTest(unittest.TestCase):
    def test_searches_beyond_first_page(self):
        # A busy PR: marker comment is on page 2. The old first-page-only
        # search missed it and posted a duplicate every run.
        page1 = [comment(i) for i in range(100)]
        page2 = [comment(1000, f"{NEEDLE}\nold failure"), comment(1001)]
        with mock.patch.object(guard, "api", side_effect=[page1, page2]) as api:
            found = guard.find_comments("o/r", "144", MARKER, "tok")
        self.assertEqual(found, [1000])
        self.assertEqual(api.call_count, 2)
        self.assertIn("page=2", api.call_args_list[1][0][1])

    def test_returns_all_duplicates(self):
        page = [comment(1, NEEDLE), comment(2, NEEDLE), comment(3)]
        with mock.patch.object(guard, "api", return_value=page):
            self.assertEqual(
                guard.find_comments("o/r", "144", MARKER, "tok"), [1, 2]
            )


    def test_exactly_full_page_then_empty_terminates(self):
        page1 = [comment(i) for i in range(100)]
        with mock.patch.object(guard, "api", side_effect=[page1, []]) as api:
            self.assertEqual(
                guard.find_comments("o/r", "144", MARKER, "tok"), [])
        self.assertEqual(api.call_count, 2)

    def test_non_list_page_raises_not_partial(self):
        with mock.patch.object(guard, "api", return_value={"message": "x"}):
            with self.assertRaises(ValueError):
                guard.find_comments("o/r", "144", MARKER, "tok")

    def test_repeated_page_raises_not_infinite_loop(self):
        page = [comment(i) for i in range(100)]
        with mock.patch.object(guard, "api", return_value=page):
            with self.assertRaises(ValueError):
                guard.find_comments("o/r", "144", MARKER, "tok")

    def test_page_cap_raises_not_silent_truncation(self):
        pages = [[comment(p * 100 + i) for i in range(100)]
                 for p in range(guard.MAX_COMMENT_PAGES)]
        with mock.patch.object(guard, "api", side_effect=pages):
            with self.assertRaises(ValueError):
                guard.find_comments("o/r", "144", MARKER, "tok")

    def test_comment_without_id_raises(self):
        with mock.patch.object(guard, "api", return_value=[{"body": NEEDLE}]):
            with self.assertRaises(ValueError):
                guard.find_comments("o/r", "144", MARKER, "tok")


class MainTest(unittest.TestCase):
    def run_main(self, argv, existing):
        env = {
            "GITHUB_EVENT_NAME": "pull_request",
            "GITHUB_REPOSITORY": "o/r",
            "PR_NUMBER": "144",
            "GH_TOKEN": "tok",
            "RUN_URL": "https://example.invalid/run/1",
        }
        with mock.patch.dict(os.environ, env, clear=False), \
                mock.patch.object(sys, "argv", ["guard_failure_comment.py"] + argv), \
                mock.patch.object(guard, "find_comments", return_value=existing), \
                mock.patch.object(guard, "api") as api:
            rc = guard.main()
        return rc, api

    def test_failure_upserts_first_and_deletes_duplicates(self):
        rc, api = self.run_main(
            ["--marker", MARKER, "--title", "ratchet failed"], [10, 11, 12]
        )
        self.assertEqual(rc, 0)
        methods = [c[0][0] for c in api.call_args_list]
        self.assertEqual(methods, ["PATCH", "DELETE", "DELETE"])
        self.assertIn("/issues/comments/10", api.call_args_list[0][0][1])
        self.assertIn("CI failure: ratchet failed",
                      api.call_args_list[0][0][3]["body"])

    def test_failure_creates_when_none_exists(self):
        rc, api = self.run_main(
            ["--marker", MARKER, "--title", "ratchet failed"], []
        )
        self.assertEqual(rc, 0)
        self.assertEqual([c[0][0] for c in api.call_args_list], ["POST"])

    def test_resolve_edits_marker_comment_to_resolved(self):
        rc, api = self.run_main(
            ["--marker", MARKER, "--title", "ratchet failed", "--resolve"], [10]
        )
        self.assertEqual(rc, 0)
        self.assertEqual([c[0][0] for c in api.call_args_list], ["PATCH"])
        body = api.call_args_list[0][0][3]["body"]
        self.assertIn("Resolved: ratchet failed", body)
        self.assertIn(NEEDLE, body)

    def test_resolve_without_comment_is_noop(self):
        rc, api = self.run_main(
            ["--marker", MARKER, "--title", "ratchet failed", "--resolve"], []
        )
        self.assertEqual(rc, 0)
        api.assert_not_called()

    def test_missing_config_on_pull_request_fails_visibly(self):
        env = {"GITHUB_EVENT_NAME": "pull_request", "GITHUB_REPOSITORY": "",
               "PR_NUMBER": "", "GH_TOKEN": ""}
        with mock.patch.dict(os.environ, env, clear=False), \
                mock.patch.object(sys, "argv",
                                  ["guard_failure_comment.py", "--marker",
                                   MARKER, "--title", "x"]):
            self.assertEqual(guard.main(), 2)

    def test_non_pull_request_is_noop(self):
        env = {"GITHUB_EVENT_NAME": "push"}
        with mock.patch.dict(os.environ, env, clear=False), \
                mock.patch.object(sys, "argv",
                                  ["guard_failure_comment.py", "--marker",
                                   MARKER, "--title", "x"]), \
                mock.patch.object(guard, "api") as api:
            self.assertEqual(guard.main(), 0)
            api.assert_not_called()


if __name__ == "__main__":
    unittest.main(verbosity=2)
