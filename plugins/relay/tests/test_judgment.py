# -*- coding: utf-8 -*-
"""판정 서브에이전트의 입출력 계약과 판정 뒤 분기 (ADR 0008·0012)."""
import json
import pathlib
import tempfile
import unittest
from unittest import mock

from helpers import PLUGIN_ROOT
from test_cli_git import GitRepoCase, cli
from test_review import finding, report
from relaylib import judgment, merge, models, orca

import relay_cli

SCHEMA = json.loads((PLUGIN_ROOT / "skills/relay/references/judgment-schema.json").read_text(encoding="utf-8"))


def entry(index=0, decision="accept", **kw):
    e = {"index": index, "decision": decision, "reproduced": decision != "dismiss",
         "basis": "none" if decision == "dismiss" else "defect", "rationale": "src/a.rs:12 에서 확인"}
    if decision == "accept":
        e["instruction"] = "a.rs 의 빈 입력을 막는다"
    if decision in ("defer", "stop"):
        e.update(risk="none" if decision == "defer" else "data_loss", question="빈 입력의 뜻을 정한다")
    e.update(kw)
    return e


def record(*entries, reason="findings", review="I-42.r1.json"):
    return {"reason": reason, "review": review, "findings": list(entries)}


def question(decision="answer", **kw):
    q = {"reason": "question", "decision": decision, "rationale": "spec 「시그니처」 절"}
    q["stop_summary" if decision == "stop" else "instruction"] = "x"
    q.update(kw)
    return q


class Validate(unittest.TestCase):
    def ok(self, j, **kw):
        self.assertEqual(judgment.validate(j, **kw), [])

    def bad(self, j, needle, **kw):
        errs = judgment.validate(j, **kw)
        self.assertTrue(any(needle in e for e in errs), errs)

    def test_every_decision_passes(self):
        for d in judgment.DECISIONS:
            for reason in ("findings", "objection"):
                self.ok(record(entry(0, d), reason=reason))
        for d in judgment.ANSWERS:
            self.ok(question(d))

    def test_accept_needs_both_criteria(self):
        self.bad(record(entry(reproduced=False)), "accept 는")
        self.bad(record(entry(basis="none")), "accept 는")

    def test_unverified_finding_can_only_be_dismissed(self):
        for d in ("defer", "stop"):
            self.bad(record(entry(0, d, reproduced=False)), "확인할 수 없으면 dismiss")

    def test_dismiss_contradicting_its_own_facts_fails(self):
        self.bad(record(entry(0, "dismiss", reproduced=True, basis="spec")), "dismiss 다")
        self.ok(record(entry(0, "dismiss", reproduced=True, basis="none")))
        self.ok(record(entry(0, "dismiss", reproduced=True, basis="spec", repeat_of="I-42.r1.json#0")))

    def test_only_real_risk_stops(self):
        self.bad(record(entry(0, "stop", risk="none")), "risk")
        for risk in ("data_loss", "security", "crash"):
            self.ok(record(entry(0, "stop", risk=risk)))
            self.bad(record(entry(0, "defer", risk=risk)), "risk")
        self.bad(record(entry(risk="none")), "risk")

    def test_rationale_needs_file_and_line(self):
        self.bad(record(entry(rationale="spec 대로다")), "파일:줄")

    def test_required_and_unknown_fields(self):
        for d, k in (("accept", "instruction"), ("defer", "question"), ("stop", "question")):
            e = entry(0, d)
            del e[k]
            self.bad(record(e), k)
        self.bad(record(entry(0, "dismiss", instruction="x")), "instruction")
        self.bad(record(entry(extra=1)), "extra")
        self.bad(record(entry(index=True)), "index")
        self.bad(record(entry(repeat_of="r1#0")), "repeat_of")
        self.bad(record(), "findings")
        self.bad(record(entry(), review="x.json"), "review")
        self.bad(record(entry(0), entry(1), reason="objection"), "하나만")
        self.bad([], "객체")

    def test_question_keeps_one_decision(self):
        self.bad(question("accept"), "question 의 decision")
        self.bad(question("stop", instruction="x"), "instruction")
        q = question()
        del q["instruction"]
        self.bad(q, "instruction")

    def test_reason_must_match_what_was_asked(self):
        self.bad(question(), "맡긴 사유", reason="findings")

    def test_schema_lists_the_same_values(self):
        e, (found, quest) = SCHEMA["$defs"]["entry"], SCHEMA["oneOf"]
        self.assertEqual(found["properties"]["reason"]["enum"] + [quest["properties"]["reason"]["const"]], list(judgment.REASONS))
        self.assertEqual(set(found["properties"]) | set(quest["properties"]), set(judgment.FIELDS))
        self.assertEqual(set(e["properties"]), set(judgment.ENTRY_FIELDS))
        for k, values in (("decision", judgment.DECISIONS), ("basis", judgment.BASES), ("risk", judgment.RISKS)):
            self.assertEqual(e["properties"][k]["enum"], list(values))
        self.assertEqual(quest["properties"]["decision"]["enum"], list(judgment.ANSWERS))

    def test_cli_exit_codes(self):
        with tempfile.TemporaryDirectory() as d:
            good, bad = pathlib.Path(d) / "q.json", pathlib.Path(d) / "bad.json"
            good.write_text(json.dumps(question()), encoding="utf-8")
            bad.write_text("{", encoding="utf-8")
            self.assertEqual(cli("judgment", "validate", str(good), "--reason", "question").returncode, 0)
            self.assertEqual(cli("judgment", "validate", str(bad)).returncode, 1)
            self.assertEqual(cli("judgment", "validate", str(pathlib.Path(d) / "none.json")).returncode, 2)


class Records(unittest.TestCase):
    """리포트와 판정 기록을 폴더에 두고 분기를 본다."""

    def setUp(self):
        self._d = tempfile.TemporaryDirectory()
        self.reviews, self.judgments = pathlib.Path(self._d.name) / "reviews", pathlib.Path(self._d.name) / "judgments"
        self.reviews.mkdir()
        self.judgments.mkdir()

    def tearDown(self):
        self._d.cleanup()

    def review(self, n, *findings):
        blocking = any(f["severity"] in ("SPEC_VIOLATION", "BLOCKER", "MAJOR") for f in findings)
        (self.reviews / ("I-42.r%d.json" % n)).write_text(
            json.dumps(report("changes_requested" if blocking else "pass", *findings)), encoding="utf-8")

    def judge(self, n, j, **kw):
        p = self.judgments / ("I-42.j%d.json" % n)
        p.write_text(json.dumps(j), encoding="utf-8")
        return judgment.branch(self.reviews, self.judgments, p, **kw)

    def objection(self, text, **kw):
        return judgment.objection(self.judgments, "I-42", text, **kw)

    def notes(self):
        return judgment.notes(self.reviews, self.judgments, "I-42")


class Branch(Records):
    def rewrite(self, d, needle):
        self.assertEqual(d["action"], "rewrite", d)
        self.assertTrue(any(needle in e for e in d["errors"]), d)

    def test_only_accepted_findings_open_the_round(self):
        self.review(1, finding("MAJOR", summary="a"), finding("BLOCKER", summary="b"), finding("SPEC_VIOLATION", summary="c"))
        d = self.judge(1, record(entry(0), entry(1, "dismiss"), entry(2, "defer")))
        self.assertEqual((d["action"], d["round"], d["accept"], d["dismiss"], d["defer"]), ("fix_round", 2, [0], [1], [2]))

    def test_nothing_accepted_is_success(self):
        self.review(1, finding("MAJOR", summary="a"), finding("MAJOR", summary="b"))
        d = self.judge(1, record(entry(0, "dismiss"), entry(1, "defer")))
        self.assertEqual((d["action"], d["dismiss"], d["defer"]), ("success", [0], [1]))

    def test_accepted_convention_joins_a_round_but_never_opens_one(self):
        self.review(1, finding("MAJOR", summary="a"), finding("CONVENTION", summary="b"))
        rule = entry(1, basis="rule")
        self.assertEqual(self.judge(1, record(entry(0), rule))["accept"], [0, 1])
        self.assertEqual(self.judge(1, record(entry(0, "dismiss"), rule))["action"], "success")

    def test_stop_wins_over_accept(self):
        self.review(1, finding("MAJOR", summary="a"), finding("BLOCKER", summary="b"))
        d = self.judge(1, record(entry(0), entry(1, "stop")))
        self.assertEqual((d["action"], d["reason"], d["stop_summary"]), ("stop", "needs_decision", "빈 입력의 뜻을 정한다"))

    def test_convention_cannot_stop(self):
        self.review(1, finding("MAJOR", summary="a"), finding("CONVENTION", summary="b"))
        self.rewrite(self.judge(1, record(entry(0), entry(1, "stop"))), "CONVENTION")

    def test_every_finding_but_minor_needs_exactly_one_decision(self):
        self.review(1, finding("MINOR"), finding("MAJOR", summary="a"), finding("CONVENTION", summary="b"))
        for entries in ([entry(1)], [entry(0), entry(1), entry(2)], [entry(1), entry(1), entry(2)]):
            self.rewrite(self.judge(1, record(*entries)), "판정할 지적")

    def test_shape_errors_and_stale_review_ask_rewrite(self):
        self.review(1, finding("MAJOR"))
        self.rewrite(self.judge(1, record(entry(reproduced=False))), "accept 는")
        self.rewrite(self.judge(1, question()), "question")
        self.review(2, finding("MAJOR", summary="new"))
        self.rewrite(self.judge(1, record(entry())), "마지막 리포트")

    def test_dismissed_finding_stays_dismissed(self):
        self.review(1, finding("MAJOR", summary="a"), finding("MAJOR", summary="b"))
        self.judge(1, record(entry(0, "dismiss"), entry(1)))
        self.review(2, finding("BLOCKER", summary=" A "))
        self.rewrite(self.judge(2, record(entry(0))), "repeat_of 에 I-42.r1.json#0")
        self.rewrite(self.judge(2, record(entry(0, repeat_of="I-42.r1.json#0"))), "이미 dismiss")
        self.rewrite(self.judge(2, record(entry(0, repeat_of="I-42.r1.json#7"))), "이전 판정에 없다")
        d = self.judge(2, record(entry(0, "dismiss", repeat_of="I-42.r1.json#0")))
        self.assertEqual(d["action"], "success")

    def test_same_accepted_finding_stops_at_the_third_time(self):
        for n in (1, 2, 3):
            self.review(n, finding("MAJOR", summary="말은 다르다 %d" % n))
            e = entry(0) if n == 1 else entry(0, repeat_of="I-42.r%d.json#0" % (n - 1))
            d = self.judge(n, record(e))
            self.assertEqual(d["action"], "fix_round" if n < 3 else "stop", n)
        self.assertEqual((d["reason"], d["findings"]), ("repeated_finding", [0]))

    def test_earlier_attempt_is_not_prior(self):
        # 재개한 태스크 — 사람이 spec 을 고쳤으므로 앞 시도의 기각은 묶지 않는다
        self.review(1, finding("MAJOR", summary="a"))
        self.judge(1, record(entry(0, "dismiss")))
        self.review(2, finding("MAJOR", summary="a"))
        d = self.judge(2, record(entry(0), review="I-42.r2.json"), only={"I-42.j2.json"}, only_reviews={"I-42.r2.json"})
        self.assertEqual((d["action"], d["round"]), ("fix_round", 3))
        self.assertEqual(judgment.slot(self.judgments, "I-42", {"I-42.j2.json"})["prior"], [str(self.judgments / "I-42.j2.json")])
        self.assertEqual(pathlib.Path(judgment.slot(self.judgments, "I-42", set())["judgment"]).name, "I-42.j3.json")

    def judge(self, n, j, **kw):
        if j.get("review") == "I-42.r1.json" and n > 1 and j["reason"] == "findings":
            j["review"] = "I-42.r%d.json" % n
        return super().judge(n, j, **kw)


class Objection(Records):
    TEXT = "반박: I-42.r1.json#0\nsrc/a.rs:30 이 이미 빈 입력을 막는다"

    def setUp(self):
        super().setUp()
        self.review(1, finding("MAJOR", summary="a"), finding("MAJOR", summary="b"), finding("CONVENTION", summary="c"))
        self.judge(1, record(entry(0), entry(1), entry(2, basis="rule")))

    def object(self, n, index, decision):
        return self.judge(n, record(entry(index, decision), reason="objection"))

    def test_goes_to_the_judge_with_the_prior_record(self):
        d = self.objection(self.TEXT)
        self.assertEqual((d["action"], d["finding"], pathlib.Path(d["judgment"]).name), ("judge", "I-42.r1.json#0", "I-42.j2.json"))
        self.assertEqual(d["prior"], [str(self.judgments / "I-42.j1.json")])

    def test_answered_without_the_judge(self):
        for text, reason in (("반박: 0번\na.rs:1", "bad_format"), ("a.rs:1 이 막는다", "bad_format"),
                             ("반박: I-42.r1.json#9\na.rs:1", "not_accepted"),
                             ("반박: I-42.r1.json#0\n이미 막는다", "no_evidence")):
            d = self.objection(text)
            self.assertEqual((d["action"], d["reason"]), ("answer", reason), text)

    def test_only_once_per_finding(self):
        self.assertEqual(self.object(2, 0, "accept")["remaining"], [0, 1, 2])
        self.assertEqual(self.objection(self.TEXT)["reason"], "already_objected")
        self.assertEqual(self.object(3, 0, "dismiss")["action"], "rewrite")
        self.assertEqual(self.objection(self.TEXT.replace("#0", "#1"))["action"], "judge")

    def test_dismissed_objection_shrinks_the_round(self):
        d = self.object(2, 0, "dismiss")
        self.assertEqual((d["action"], d["finding"], d["decision"], d["remaining"]), ("reply", 0, "dismiss", [1, 2]))
        # 라운드를 여는 지적이 모두 빠지면 CONVENTION 만으로는 고치지 않는다
        self.assertEqual(self.object(3, 1, "defer")["remaining"], [])
        self.assertEqual(self.objection(self.TEXT)["reason"], "not_accepted")

    def test_finding_dismissed_by_objection_is_filtered_next_round(self):
        self.object(2, 0, "dismiss")
        self.review(2, finding("MAJOR", summary="a"))
        d = self.judge(3, record(entry(0, repeat_of="I-42.r1.json#0"), review="I-42.r2.json"))
        self.assertIn("이미 dismiss", d["errors"][0])

    def test_objection_of_an_old_round_is_not_accepted(self):
        self.review(2, finding("MAJOR", summary="z"))
        self.judge(2, record(entry(0), review="I-42.r2.json"))
        self.assertEqual(self.objection(self.TEXT)["reason"], "not_accepted")

    def test_stop(self):
        self.assertEqual(self.object(2, 0, "stop")["action"], "stop")


class Notes(Records):
    def test_sections(self):
        self.review(1, finding("MAJOR", summary="a", line=3), finding("MAJOR", summary="b"), finding("MAJOR", summary="c"),
                    finding("CONVENTION", summary="고친 규칙"))
        self.judge(1, record(entry(0, "dismiss"), entry(1, "defer"), entry(2), entry(3, basis="rule")))
        self.review(2, finding("MAJOR", summary="a"), finding("CONVENTION", summary="규칙"), finding("CONVENTION", summary="틀린 규칙"),
                    finding("MINOR", summary="이름"))
        self.judge(2, record(entry(0, "dismiss", repeat_of="I-42.r1.json#0"), entry(1, basis="rule"), entry(2, "dismiss"),
                             review="I-42.r2.json"))
        text = judgment.render_notes([self.notes()])
        self.assertEqual(text.splitlines(), [
            "사람이 정할 것:", "- I-42 a.go b — 빈 입력의 뜻을 정한다", "",
            "기각한 지적:", "- I-42 a.go:3 a — src/a.rs:12 에서 확인", "- I-42 a.go 틀린 규칙 — src/a.rs:12 에서 확인", "",
            "고치지 않은 규칙 위반:", "- I-42 a.go 규칙", "",
            "남은 MINOR:", "- I-42 a.go 이름"])

    def test_clean_task_has_no_sections(self):
        self.review(1)
        self.assertEqual(judgment.render_notes([self.notes()]), "")


class JudgmentCli(GitRepoCase):
    """리뷰 → 판정 → 성공 → 재개·PR 본문까지 실제 git 위에서."""

    def put(self, folder, name, obj):
        d = self.repo / ".relay" / folder
        d.mkdir(parents=True, exist_ok=True)
        (d / name).write_text(json.dumps(obj), encoding="utf-8")
        return str(d / name)

    def run_json(self, *args):
        r = cli(*args)
        self.assertEqual(r.returncode, 0, r.stderr.decode("utf-8", "replace"))
        return json.loads(r.stdout)

    def test_dismissed_task_finishes_and_resume_skips_it(self):
        from test_cli_git import git
        git(self.repo, "checkout", "-q", "-b", "I-42-x")
        (self.repo / ".relay" / "specs").mkdir(parents=True)
        self.commit(".relay/specs/I-42-x.md", "spec(I-42): 스냅숏")
        base = git(self.repo, "rev-parse", "HEAD")
        self.commit("b.txt", "feat(I-42): b\n\nImplemented-by: agy/x")
        self.put("reviews", "I-42.r1.json", report("changes_requested", finding("MAJOR", summary="a")))
        where = ("--worktree", str(self.repo), "--base", base)
        d = self.run_json("review-branch", "--task", "I-42", *where)
        self.assertEqual(d["action"], "judge")
        path = self.put("judgments", pathlib.Path(d["judgment"]).name, record(entry(0, "dismiss")))
        self.assertEqual(self.run_json("judgment", "branch", path, *where)["action"], "success")
        self.commit("c.txt", "judge(I-42): j1 success\n\nJudged-by: claude/opus\nRelay-Done: I-42")
        self.assertEqual(self.run_json("resume", "--worktree", str(self.repo), "--tasks", "I-42")["action"], "pr")
        handoff_result = {"tasks": [{"task": "I-42", "url": "https://github.com/o/r/issues/42"}], "human": {"before": []}}
        with mock.patch.object(merge.handoff, "check", return_value=handoff_result), \
                mock.patch.object(merge.issue, "fetch", return_value={"body": ""}):
            checks = merge.check("https://github.com/o/r/issues/42", self.repo, None, relay_cli._git, base="main")["checks"]
        self.assertEqual([c["status"] for c in checks if c["name"] == "done:I-42"], ["ok"])
        body = self.repo / "body.md"
        body.write_text("Closes #42\n", encoding="utf-8")
        d = self.run_json("judgment", "notes", "--worktree", str(self.repo), "--tasks", "I-42", "--body-file", str(body))
        self.assertEqual(d["counts"], {"defer": 0, "dismiss": 1, "CONVENTION": 0, "MINOR": 0})
        self.assertIn("기각한 지적:\n- I-42 a.go a", body.read_text(encoding="utf-8"))

    def test_objection_cli_and_wrong_path(self):
        self.put("reviews", "I-42.r1.json", report("changes_requested", finding("MAJOR", summary="a")))
        path = self.put("judgments", "I-42.j1.json", record(entry(0)))
        where = ("--worktree", str(self.repo), "--base", self.base)
        self.assertEqual(self.run_json("judgment", "branch", path, *where)["action"], "fix_round")
        body = self.repo / "ask.txt"
        body.write_text(Objection.TEXT, encoding="utf-8")
        d = self.run_json("judgment", "objection", "--task", "I-42", *where, "--body-file", str(body))
        self.assertEqual(d["action"], "judge")
        self.assertEqual(cli("judgment", "branch", str(body), *where).returncode, 2)


class JudgeModel(unittest.TestCase):
    def test_default_is_opus_high(self):
        self.assertEqual(orca.judge_model({}), {"action": "launch", "agent": "subagent", "model": "opus",
                                                "effort": "high", "source": "default"})

    def test_non_alias_model_needs_a_human(self):
        d = orca.judge_model(models.parse(json.dumps({"judge": {"model": "claude-opus-5-5"}})))
        self.assertEqual((d["action"], d["reason"]), ("human", "judge_model_invalid"))

    def test_configured_alias_and_effort(self):
        d = orca.judge_model(models.parse(json.dumps({"judge": {"model": "sonnet", "effort": "max"}})))
        self.assertEqual((d["model"], d["effort"], d["source"]), ("sonnet", "max", "relay_models"))


if __name__ == "__main__":
    unittest.main()
