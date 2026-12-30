# -*- coding: utf-8 -*-
"""구현자 셀프 체크 — 체크리스트 렌더링과 빠진 항목 검사 (ADR 0012)."""
import json
import unittest

from helpers import FULL_VARS, TempRepoCase
from test_cli_git import GitRepoCase, cli
from relaylib import roles, selfcheck

RULES = ["실패 메시지에 입력이 있다", "새 파일에 머리말이 있다"]


class Render(TempRepoCase):
    def implementer(self):
        roles.run(self.plugin, self.repo, "force")
        return self.role("implementer").read_text(encoding="utf-8")

    def test_items_are_numbered(self):
        self.write_vars(dict(FULL_VARS, self_check=RULES))
        self.assertIn("1. 실패 메시지에 입력이 있다\n2. 새 파일에 머리말이 있다\n", self.implementer())

    def test_repo_without_a_checklist_still_renders(self):
        self.assertIn(roles.NO_SELF_CHECK, self.implementer())

    def test_reviewer_is_not_told(self):
        self.write_vars(dict(FULL_VARS, self_check=RULES))
        self.implementer()
        text = self.role("reviewer").read_text(encoding="utf-8")
        self.assertNotIn("self-check", text)
        self.assertNotIn("셀프 체크", text)

    def test_result_file_is_ignored_by_git(self):
        self.implementer()
        self.assertIn(selfcheck.RESULT_REL, self.read_bytes(".gitignore").decode("utf-8").splitlines())

    def test_bad_checklist_is_reported(self):
        for bad in ("한 줄", [""], [1], ["a\nb"]):
            self.write_vars(dict(FULL_VARS, self_check=bad))
            with self.assertRaises(roles.RolesError):
                roles.run(self.plugin, self.repo)


class SelfCheckCli(GitRepoCase):
    def setUp(self):
        super().setUp()
        (self.repo / ".relay").mkdir()
        self.path = self.repo / selfcheck.RESULT_REL

    def rules(self, *lines):
        (self.repo / ".relay" / "roles.json").write_text(json.dumps({"self_check": list(lines)}), encoding="utf-8")

    def result(self, *evidence, task="I-42"):
        self.path.write_text(json.dumps({"taskId": task, "items": [
            {"item": n, "evidence": e} for n, e in enumerate(evidence, 1)]}), encoding="utf-8")

    def run_check(self):
        r = cli("self-check", "--task", "I-42", "--worktree", str(self.repo))
        return r.returncode, r.stderr.decode("utf-8")

    def test_no_checklist_passes(self):
        self.assertEqual(self.run_check()[0], 0)
        (self.repo / ".relay" / "roles.json").write_text("{}", encoding="utf-8")
        self.assertEqual(self.run_check()[0], 0)

    def test_complete_result_passes_and_leaves_the_worktree(self):
        self.rules(*RULES)
        for n in (1, 2):
            self.result("a_test.go:31", "해당 없음")
            self.assertEqual(self.run_check(), (0, ""))
            self.assertFalse(self.path.exists())
            self.assertTrue((self.repo / ".git" / "relay" / "self-check" / ("I-42.k%d.json" % n)).exists())
        # 다음 라운드가 옛 결과로 통과하지 않는다
        self.assertEqual(self.run_check()[0], 1)

    def test_missing_or_empty_items_fail_and_keep_the_file(self):
        self.rules(*RULES)
        for evidence, needle in ((("a.go:1",), "항목 2 이 빠졌다"), (("a.go:1", "지킴"), "항목 2 에 확인한")):
            self.result(*evidence)
            code, err = self.run_check()
            self.assertEqual(code, 1)
            self.assertIn(needle, err)
            self.assertEqual(len(err.strip().splitlines()), 1)
            self.assertTrue(self.path.exists())

    def test_wrong_task_or_broken_json_fails(self):
        self.rules(*RULES)
        self.result("a.go:1", "b.go:2", task="I-41")
        self.assertIn("taskId", self.run_check()[1])
        for text in ("{", "[]", '{"items": [1]}'):
            self.path.write_text(text, encoding="utf-8")
            self.assertEqual(self.run_check()[0], 1, text)


if __name__ == "__main__":
    unittest.main()
