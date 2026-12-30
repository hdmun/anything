# -*- coding: utf-8 -*-
"""git 이 필요한 CLI 경로 — diff-guard, review-branch 의 구현 라운드 세기, trust 파일 조작."""
import json
import os
import pathlib
import subprocess
import sys
import tempfile
import unittest

from helpers import SCRIPTS


def git(repo, *args):
    return subprocess.run(["git", "-C", str(repo), *args], check=True, capture_output=True, text=True).stdout.strip()


def cli(*args, env=None):
    return subprocess.run([sys.executable, str(SCRIPTS / "relay_cli.py"), *args], capture_output=True, env=env)


def without_agents():
    """PATH 를 비운 환경 — 이 PC 에 깔린 agy 의 모델 목록이 바뀌어도 테스트 결과가 같게 한다."""
    return dict(os.environ, PATH="")


class GitRepoCase(unittest.TestCase):
    def setUp(self):
        self._d = tempfile.TemporaryDirectory()
        self.repo = pathlib.Path(self._d.name)
        git(self.repo, "init", "-q", "-b", "main")
        git(self.repo, "config", "user.email", "t@example.com")
        git(self.repo, "config", "user.name", "t")
        git(self.repo, "config", "core.autocrlf", "false")
        (self.repo / "a.txt").write_text("a\n", encoding="utf-8")
        git(self.repo, "add", ".")
        git(self.repo, "commit", "-q", "-m", "base")
        self.base = git(self.repo, "rev-parse", "HEAD")

    def tearDown(self):
        self._d.cleanup()

    def commit(self, name, msg):
        (self.repo / name).write_text(name + "\n", encoding="utf-8")
        git(self.repo, "add", ".")
        git(self.repo, "commit", "-q", "-m", msg)


class DiffGuard(GitRepoCase):
    def test_empty_range_fails(self):
        r = cli("diff-guard", "--worktree", str(self.repo), "--base", self.base)
        self.assertEqual(r.returncode, 1)
        self.assertTrue(r.stderr.strip())

    def test_nonempty_range_passes(self):
        self.commit("b.txt", "feat(T-1): b\n\nImplemented-by: agy/x")
        r = cli("diff-guard", "--worktree", str(self.repo), "--base", self.base)
        self.assertEqual(r.returncode, 0, r.stderr)

    def test_bad_base_is_input_error(self):
        r = cli("diff-guard", "--worktree", str(self.repo), "--base", "deadbeef")
        self.assertEqual(r.returncode, 2)


class ReviewBranchCli(GitRepoCase):
    def test_counts_implemented_by_trailers(self):
        self.commit("b.txt", "feat(I-42): b\n\nImplemented-by: agy/Gemini 3.8 Flash (Medium)")
        self.commit("r.json", "review(I-42): r1 changes_requested\n\nReviewed-by: codex/gpt-6-luna")
        self.commit("c.txt", "feat(I-42): fix\n\nImplemented-by: agy/Gemini 3.8 Flash (Medium)")
        reviews = self.repo / ".relay" / "reviews"
        reviews.mkdir(parents=True)
        for n, s in ((1, "a"), (2, "b"), (3, "c")):
            (reviews / ("I-42.r%d.json" % n)).write_text(json.dumps({
                "taskId": "I-42", "verdict": "changes_requested",
                "findings": [{"severity": "MAJOR", "file": "x", "summary": s, "repro": "r"}]}), encoding="utf-8")
        r = cli("review-branch", "--task", "I-42", "--worktree", str(self.repo), "--base", self.base)
        self.assertEqual(r.returncode, 0, r.stderr)
        d = json.loads(r.stdout)
        self.assertEqual(d["action"], "judge")
        self.assertEqual((pathlib.Path(d["judgment"]).name, d["prior"]), ("I-42.j1.json", []))
        self.assertEqual(d["impl_rounds"], 2)
        self.assertEqual(d["review_rounds"], 3)

    def test_resumed_task_counts_only_reports_after_base(self):
        reviews = self.repo / ".relay" / "reviews"
        reviews.mkdir(parents=True)
        bad = {"taskId": "I-42", "verdict": "changes_requested",
               "findings": [{"severity": "MAJOR", "file": "x", "summary": "같은 지적", "repro": "r"}]}
        (reviews / "I-42.r1.json").write_text(json.dumps(bad), encoding="utf-8")
        self.commit("b.txt", "review(I-42): r1\n\nReviewed-by: codex/m")
        new_base = git(self.repo, "rev-parse", "HEAD")        # 재개: 스냅숏을 다시 뜬 직후
        self.commit("c.txt", "feat(I-42): again\n\nImplemented-by: agy/x")
        (reviews / "I-42.r2.json").write_text(json.dumps(bad), encoding="utf-8")   # 아직 커밋 안 함
        r = cli("review-branch", "--task", "I-42", "--worktree", str(self.repo), "--base", new_base)
        self.assertEqual(r.returncode, 0, r.stderr)
        d = json.loads(r.stdout)
        # r1 은 앞 시도의 것이라 세지 않는다
        self.assertEqual((d["action"], d["review_rounds"]), ("judge", 1))

    def test_missing_reviews_is_input_error(self):
        r = cli("review-branch", "--task", "I-42", "--worktree", str(self.repo), "--base", self.base)
        self.assertEqual(r.returncode, 2)


class ResumeCli(GitRepoCase):
    def resume(self, tasks):
        r = cli("resume", "--worktree", str(self.repo), "--tasks", tasks)
        self.assertEqual(r.returncode, 0, r.stderr)
        return json.loads(r.stdout)

    def setUp(self):
        super().setUp()
        git(self.repo, "checkout", "-q", "-b", "I-45-ante")

    def test_first_task_when_nothing_done(self):
        self.assertEqual(self.resume("I-46,I-47"), {"action": "start", "task": "I-46", "done": []})

    def test_skips_tasks_with_relay_done_trailer(self):
        self.commit("r.json", "review(I-46): r1 pass\n\nReviewed-by: codex/m\nRelay-Done: I-46")
        self.commit("s.md", "spec(I-47): 스냅숏")       # 멈춘 태스크 — 트레일러 없음
        self.assertEqual(self.resume("I-46,I-47"), {"action": "start", "task": "I-47", "done": ["I-46"]})

    def test_all_done_means_pr(self):
        self.commit("r.json", "review(I-46): r1 pass\n\nReviewed-by: codex/m\nRelay-Done: I-46")
        self.commit("q.json", "review(I-47): r2 pass\n\nReviewed-by: codex/m\nRelay-Done: I-47")
        self.assertEqual(self.resume("I-46,I-47"), {"action": "pr", "done": ["I-46", "I-47"]})

    def test_trailers_on_main_are_not_counted(self):
        git(self.repo, "checkout", "-q", "main")
        self.commit("old.json", "review(I-46): pass\n\nRelay-Done: I-46")
        git(self.repo, "checkout", "-q", "-b", "I-45-other")
        self.assertEqual(self.resume("I-46")["action"], "start")


class ResumeDefaultBranch(GitRepoCase):
    def test_resume_without_base_uses_roles_default_branch(self):
        git(self.repo, "checkout", "-q", "-b", "develop")
        self.commit("d.json", "review(I-46): pass\n\nRelay-Done: I-46")   # develop 에 있다 — 셈에서 빠져야 한다
        git(self.repo, "checkout", "-q", "-b", "I-45-ante")
        self.commit("e.json", "review(I-47): pass\n\nRelay-Done: I-47")
        (self.repo / ".relay").mkdir()
        (self.repo / ".relay" / "roles.json").write_text(json.dumps({"default_branch": "develop"}), encoding="utf-8")
        r = cli("resume", "--worktree", str(self.repo), "--tasks", "I-46,I-47")
        self.assertEqual(r.returncode, 0, r.stderr)
        # develop..HEAD 를 본다. main..HEAD 였다면 I-46 도 끝난 것으로 셌다
        self.assertEqual(json.loads(r.stdout), {"action": "start", "task": "I-46", "done": ["I-47"]})

    def test_explicit_base_branch_wins(self):
        git(self.repo, "checkout", "-q", "-b", "I-45-ante")
        self.commit("e.json", "review(I-47): pass\n\nRelay-Done: I-47")
        (self.repo / ".relay").mkdir()
        (self.repo / ".relay" / "roles.json").write_text(json.dumps({"default_branch": "nope"}), encoding="utf-8")
        r = cli("resume", "--worktree", str(self.repo), "--tasks", "I-47", "--base-branch", "main")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(json.loads(r.stdout)["action"], "pr")


class CommitGuard(GitRepoCase):
    def test_attributed_commits_pass(self):
        self.commit("b.txt", "feat(I-42): b\n\nImplemented-by: agy/x")
        self.commit("r.json", "review(I-42): r1 pass\n\nReviewed-by: codex/m")
        r = cli("commit-guard", "--worktree", str(self.repo), "--base", self.base)
        self.assertEqual(r.returncode, 0, r.stderr)

    def test_worker_self_commit_fails(self):
        # 실측(T-004 dd95130): agy 가 git commit 권한으로 직접 커밋 — 트레일러 없음
        self.commit("b.txt", "feat(I-42): b\n\nImplemented-by: agy/x")
        self.commit("c.txt", "fix(analysis): 무작위 입력 검사 추가")
        r = cli("commit-guard", "--worktree", str(self.repo), "--base", self.base)
        self.assertEqual(r.returncode, 1)
        err = r.stderr.decode("utf-8")
        self.assertIn("fix(analysis)", err)
        self.assertNotIn("feat(I-42)", err)

    def test_judgment_commit_is_attributed(self):
        self.commit("j.json", "judge(I-42): j1 dismiss\n\nJudged-by: claude/opus\nRelay-Done: I-42")
        r = cli("commit-guard", "--worktree", str(self.repo), "--base", self.base)
        self.assertEqual(r.returncode, 0, r.stderr)

    def test_merge_commits_ignored(self):
        git(self.repo, "checkout", "-q", "-b", "side")
        self.commit("s.txt", "feat(T-1): s\n\nImplemented-by: agy/x")
        git(self.repo, "checkout", "-q", "main")
        self.commit("m.txt", "feat(T-1): m\n\nImplemented-by: agy/x")
        git(self.repo, "merge", "-q", "--no-ff", "side", "-m", "Merge branch 'side'")
        r = cli("commit-guard", "--worktree", str(self.repo), "--base", self.base)
        self.assertEqual(r.returncode, 0, r.stderr)

    def test_empty_range_passes(self):
        self.assertEqual(cli("commit-guard", "--worktree", str(self.repo), "--base", self.base).returncode, 0)


class OrcaCli(unittest.TestCase):
    def test_model_reviewer_cli(self):
        with tempfile.TemporaryDirectory() as d:
            c = pathlib.Path(d) / "config.toml"
            c.write_text('model = "gpt-6-luna"\ncheck_for_update_on_startup = false\n[tui]\nterminal_title = ["app-name"]\n', encoding="utf-8")
            none = str(pathlib.Path(d) / "no-user.json")
            r = cli("model", "reviewer", "--config", str(c), "--repo", d, "--user-config", none)
            out = json.loads(r.stdout)
            self.assertEqual((out["action"], out["reason"]), ("human", "reviewer_model_unset"))   # config.toml 의 model 은 쓰지 않는다

    def test_model_reviewer_cli_reads_both_layers(self):
        with tempfile.TemporaryDirectory() as d:
            d = pathlib.Path(d)
            c = d / "config.toml"
            c.write_text('model = "gpt-6-luna"\ncheck_for_update_on_startup = false\n[tui]\nterminal_title = ["app-name"]\n', encoding="utf-8")
            u = d / "user.json"
            u.write_text(json.dumps({"reviewer": {"model": "gpt-9", "effort": "low"}}), encoding="utf-8")
            (d / ".relay").mkdir()
            (d / ".relay" / "models.json").write_text(json.dumps({"reviewer": {"effort": "xhigh"}}), encoding="utf-8")
            out = json.loads(cli("model", "reviewer", "--config", str(c), "--repo", str(d), "--user-config", str(u)).stdout)
            self.assertEqual((out["model"], out["effort"]), ("gpt-9", "xhigh"))

    def test_model_bad_file_exits_2(self):
        with tempfile.TemporaryDirectory() as d:
            u = pathlib.Path(d) / "user.json"
            u.write_text(json.dumps({"coordinator": {"model": "a b"}}), encoding="utf-8")
            r = cli("model", "coordinator", "--repo", d, "--user-config", str(u))
            self.assertEqual(r.returncode, 2)
            self.assertIn("user.json", r.stderr.decode("utf-8"))

    def test_model_session_role(self):
        with tempfile.TemporaryDirectory() as d:
            u = pathlib.Path(d) / "user.json"
            u.write_text(json.dumps({"designer": {"model": "opus", "effort": "max"}}), encoding="utf-8")
            out = json.loads(cli("model", "designer", "--repo", d, "--user-config", str(u)).stdout)
            self.assertEqual(out["command"], "claude --model opus --effort max")

    def test_model_coordinator_returns_worker_start_arguments(self):
        with tempfile.TemporaryDirectory() as d:
            u = pathlib.Path(d) / "user.json"
            u.write_text(json.dumps({"coordinator": {"effort": "high"}}), encoding="utf-8")
            out = json.loads(cli("model", "coordinator", "--repo", d, "--user-config", str(u)).stdout)
            self.assertEqual((out["action"], out["agent"], out["model"], out["effort"]), ("launch", "claude", "opus", "high"))


class ModelsInitCli(unittest.TestCase):
    def run_init(self, d, *args):
        return cli("models-init", "--repo", str(d), "--no-verify", *args)

    def test_writes_repo_file_that_models_command_reads_back(self):
        with tempfile.TemporaryDirectory() as d:
            r = self.run_init(d, "--reviewer-model", "gpt-9", "--reviewer-effort", "xhigh",
                              "--implementer-model", "gemini-3.8-flash", "--implementer-effort", "low")
            self.assertEqual(r.returncode, 0, r.stderr)
            path = pathlib.Path(d) / ".relay" / "models.json"
            self.assertEqual(json.loads(path.read_text(encoding="utf-8")),
                             {"reviewer": {"model": "gpt-9", "effort": "xhigh"}, "implementer": {"model": "gemini-3.8-flash", "effort": "low"}})
            self.assertNotIn(bytes([13]), path.read_bytes())   # LF 로 쓴다
            out = json.loads(cli("models", "--repo", d, "--user-config", str(pathlib.Path(d) / "none.json"),
                                 env=without_agents()).stdout)
            self.assertEqual((out["implementer"]["model"], out["implementer"]["effort"]), ("gemini-3.8-flash", "low"))

    def test_claude_roles_too(self):
        # 진행자는 이제 relay 가 띄우는 워커라 파일 값이 그대로 worker-start 인자가 된다 (ADR 0004)
        with tempfile.TemporaryDirectory() as d:
            r = self.run_init(d, "--coordinator-model", "sonnet", "--coordinator-effort", "medium",
                              "--designer-model", "opus", "--designer-effort", "max")
            self.assertEqual(r.returncode, 0, r.stderr)
            path = pathlib.Path(d) / ".relay" / "models.json"
            self.assertEqual(json.loads(path.read_text(encoding="utf-8")),
                             {"designer": {"model": "opus", "effort": "max"}, "coordinator": {"model": "sonnet", "effort": "medium"}})
            out = json.loads(cli("models", "--repo", d, "--user-config", str(pathlib.Path(d) / "none.json")).stdout)
            self.assertEqual((out["coordinator"]["model"], out["coordinator"]["effort"]), ("sonnet", "medium"))
            self.assertEqual(out["designer"]["command"], "claude --model opus --effort max")

    def test_refuses_to_overwrite_without_force(self):
        with tempfile.TemporaryDirectory() as d:
            self.assertEqual(self.run_init(d, "--reviewer-model", "a").returncode, 0)
            r = self.run_init(d, "--reviewer-model", "b")
            self.assertEqual(r.returncode, 2)
            self.assertIn("--force", r.stderr.decode("utf-8"))
            path = pathlib.Path(d) / ".relay" / "models.json"
            self.assertEqual(json.loads(path.read_text(encoding="utf-8"))["reviewer"]["model"], "a")
            self.assertEqual(self.run_init(d, "--reviewer-model", "b", "--force").returncode, 0)
            self.assertEqual(json.loads(path.read_text(encoding="utf-8"))["reviewer"]["model"], "b")

    def test_invalid_values_exit_2_and_write_nothing(self):
        with tempfile.TemporaryDirectory() as d:
            for args in (("--reviewer-model", "x;y"), ("--reviewer-model", "a", "--reviewer-effort", "minimal"), ()):
                self.assertEqual(self.run_init(d, *args).returncode, 2, args)
            self.assertFalse((pathlib.Path(d) / ".relay").exists())

    def test_print_does_not_write(self):
        with tempfile.TemporaryDirectory() as d:
            r = self.run_init(d, "--reviewer-model", "gpt-9", "--print")
            self.assertEqual(json.loads(r.stdout), {"reviewer": {"model": "gpt-9"}})
            self.assertFalse((pathlib.Path(d) / ".relay").exists())

    def test_output_path_override(self):
        with tempfile.TemporaryDirectory() as d:
            out = pathlib.Path(d) / "sub" / "m.json"
            self.assertEqual(self.run_init(d, "--reviewer-model", "gpt-9", "--output", str(out)).returncode, 0)
            self.assertTrue(out.exists())


class ValidateCli(unittest.TestCase):
    def test_exit_codes(self):
        with tempfile.TemporaryDirectory() as d:
            p = pathlib.Path(d) / "I-42.r1.json"
            p.write_text(json.dumps({"taskId": "I-42", "verdict": "pass", "findings": []}), encoding="utf-8")
            self.assertEqual(cli("validate-review", str(p)).returncode, 0)
            p.write_text(json.dumps({"taskId": "I-43", "verdict": "pass", "findings": []}), encoding="utf-8")
            r = cli("validate-review", str(p))
            self.assertEqual(r.returncode, 1)
            self.assertIn("taskId", r.stderr.decode("utf-8"))
            p.write_text("{not json", encoding="utf-8")
            self.assertEqual(cli("validate-review", str(p)).returncode, 1)


class TrustCli(unittest.TestCase):
    def test_add_remove_roundtrip(self):
        with tempfile.TemporaryDirectory() as d:
            s = pathlib.Path(d) / "settings.json"
            s.write_text(json.dumps({"model": "m"}), encoding="utf-8")
            r = cli("trust", "add", "C:/w/T-1", "--settings", str(s))
            self.assertEqual(r.returncode, 0)
            self.assertIn("added", r.stdout.decode())
            self.assertIn("already", cli("trust", "add", "C:/w/T-1", "--settings", str(s)).stdout.decode())
            self.assertIn("removed", cli("trust", "remove", "C:/w/T-1", "--settings", str(s)).stdout.decode())
            self.assertEqual(json.loads(s.read_text(encoding="utf-8"))["trustedWorkspaces"], [])

    def test_prune_is_dry_run_by_default(self):
        with tempfile.TemporaryDirectory() as d:
            root = pathlib.Path(d) / "ws"
            (root / "p" / "alive").mkdir(parents=True)
            dead = str(root / "p" / "dead")
            s = pathlib.Path(d) / "settings.json"
            s.write_text(json.dumps({"trustedWorkspaces": [dead, str(root / "p" / "alive")]}), encoding="utf-8")
            r = cli("trust", "prune", "--root", str(root), "--settings", str(s))
            self.assertEqual(r.returncode, 0)
            self.assertIn("dead", r.stdout.decode())
            self.assertEqual(len(json.loads(s.read_text(encoding="utf-8"))["trustedWorkspaces"]), 2)
            cli("trust", "prune", "--root", str(root), "--settings", str(s), "--apply")
            self.assertEqual(json.loads(s.read_text(encoding="utf-8"))["trustedWorkspaces"], [str(root / "p" / "alive")])


if __name__ == "__main__":
    unittest.main()
