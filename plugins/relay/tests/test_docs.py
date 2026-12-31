# -*- coding: utf-8 -*-
"""문서 정합성 — SKILL.md 가 부르는 relay_cli 서브커맨드가 실제로 있고, 표로 되돌아간 정책이 없는가."""
import json
import re
import unittest

from helpers import PLUGIN_ROOT

import relay_cli
from relaylib import judgment

SKILL_DIR = PLUGIN_ROOT / "skills/relay"
SKILL_MD = (SKILL_DIR / "SKILL.md").read_text(encoding="utf-8")
# 절차가 references/ 로 나뉘었으므로 SKILL.md 와 references/*.md 를 이은 텍스트를 검사한다
SKILL = "\n".join(
    p.read_text(encoding="utf-8")
    for p in [SKILL_DIR / "SKILL.md", *sorted((SKILL_DIR / "references").glob("*.md"))]
)
START_DIR = PLUGIN_ROOT / "skills/start"
START_MD = (START_DIR / "SKILL.md").read_text(encoding="utf-8")
START = "\n".join(
    p.read_text(encoding="utf-8")
    for p in [START_DIR / "SKILL.md", *sorted((START_DIR / "references").glob("*.md"))]
)
SPEC_DIR = PLUGIN_ROOT / "skills/spec"
SPEC_MD = (SPEC_DIR / "SKILL.md").read_text(encoding="utf-8")
SPEC = "\n".join(
    p.read_text(encoding="utf-8")
    for p in [SPEC_DIR / "SKILL.md", *sorted((SPEC_DIR / "references").glob("*.md"))]
)
AUTO_MERGE_DIR = PLUGIN_ROOT / "skills/auto-merge"
AUTO_MERGE_MD = (AUTO_MERGE_DIR / "SKILL.md").read_text(encoding="utf-8")
AUTO_MERGE = "\n".join(
    p.read_text(encoding="utf-8")
    for p in [AUTO_MERGE_DIR / "SKILL.md", *sorted((AUTO_MERGE_DIR / "references").glob("*.md"))]
) if (AUTO_MERGE_DIR / "references").exists() else AUTO_MERGE_MD
LAUNCH_MD = (START_DIR / "references" / "launch.md").read_text(encoding="utf-8")
MERGE_MD = (SKILL_DIR / "references" / "merge.md").read_text(encoding="utf-8")


def _subcommands():
    ap = relay_cli.build_parser()
    for action in ap._actions:
        if getattr(action, "choices", None) and isinstance(action.choices, dict):
            return set(action.choices)
    return set()


class SkillCallsExistingCommands(unittest.TestCase):
    def test_every_relay_cli_call_is_a_real_subcommand(self):
        called = set(re.findall(r"relay_cli\.py\"? ([a-z][a-z-]+)", SKILL + START + SPEC + AUTO_MERGE))
        self.assertTrue(called, "SKILL.md 에 relay_cli 호출이 하나도 없다")
        self.assertLessEqual(called - {"--help"}, _subcommands())

    def test_no_inline_python_heredoc(self):
        # 정책을 스크립트로 옮긴 뒤 heredoc 이 되살아나면 두 정본이 생긴다 (ADR 0001)
        self.assertNotIn("<<'PY'", SKILL)

    def test_workers_launch_through_worker_start_agent(self):
        # 기동은 Orca 기본 경로다 (ADR 0003, 트랙 0 에서 agy 7/7·codex 4/4). 터미널 선기동·명령줄 조립이 되살아나지 않게
        for agent in ("claude", "antigravity", "codex"):
            self.assertIn("--agent %s" % agent, SKILL)
        self.assertNotRegex(SKILL, r"--command\s+'")
        for gone in ("$null=1", "--yolo", "tui-idle", "HandleUserInput called"):
            self.assertNotIn(gone, SKILL)

    def test_severity_table_not_reintroduced(self):
        self.assertNotIn("| `MINOR`만 있음 |", SKILL)
        self.assertNotIn("| 총 라운드 5회 초과 |", SKILL)

    def test_round_limits_removed(self):
        for phrase in ("total_round_limit", "MAX_TOTAL_ROUNDS", "라운드 한도"):
            self.assertNotIn(phrase, SKILL)
        review_py = (PLUGIN_ROOT / "scripts/relaylib/review.py").read_text(encoding="utf-8")
        for phrase in ("MAX_TOTAL_ROUNDS", "total_round_limit"):
            self.assertNotIn(phrase, review_py)
        tmpl = (PLUGIN_ROOT / "templates" / "implementer.md.tmpl").read_text(encoding="utf-8")
        review_md = (SKILL_DIR / "references" / "review.md").read_text(encoding="utf-8")
        self.assertIn("같은 패턴", tmpl)
        self.assertIn("같은 패턴", review_md)

    def test_publish_used_instead_of_direct_git_or_gh(self):
        for gone in ("push -u origin", "gh pr create", "gh issue comment"):
            self.assertNotIn(gone, SKILL)
        self.assertIn('relay_cli.py" publish', SKILL)


ORCA_COMMAND = re.compile(r"(?<![\w-])orca (orchestration|terminal|worktree|skills|agent|repo|status|open)(?![\w-])")


class OrcaGuideIsTheSource(unittest.TestCase):
    """명령 문법은 Orca 가이드가 정본이다 — relay 문서는 Orca 스킬로 불러 따르고 스냅숏을 두지 않는다 (ADR 0003)."""

    def test_no_orca_command_snapshots(self):
        hits = [line.strip() for line in (SKILL + START + SPEC + AUTO_MERGE).splitlines() if ORCA_COMMAND.search(line)]
        self.assertEqual(hits, [])

    def test_sessions_load_guides_through_orca_skills(self):
        start = (SKILL_DIR / "references" / "start.md").read_text(encoding="utf-8")
        for text in (start, START_MD, AUTO_MERGE_MD):
            self.assertIn("Skill 도구", text)
            self.assertIn("`orca-cli`", text)
        self.assertIn("`orchestration`", start)       # 진행자 세션은 Run 을 소유한다
        self.assertNotIn("`orchestration`", START_MD)  # handoff 는 워크트리와 진행자만 띄운다 — Run 은 진행자 것
        self.assertNotIn("`orchestration`", AUTO_MERGE_MD)

    def test_every_referenced_file_exists(self):
        # `skills/…`·`$RELAY/skills/…` 는 플러그인 루트 기준, 맨 `references/…` 는 그 문서가 속한 스킬 기준이다
        # (references/*.md 안에서도 같다). 회귀: batch SKILL.md 가 relay 의 merge.md 를 자기 references/ 로 적었다
        ref = re.compile(r"((?:skills/[a-z-]+/)?references/[A-Za-z0-9_.-]+\.(?:md|json))")
        missing = []
        for skill in (SKILL_DIR, START_DIR, SPEC_DIR, AUTO_MERGE_DIR):
            for doc in skill.rglob("*.md"):
                for target in ref.findall(doc.read_text(encoding="utf-8")):
                    path = PLUGIN_ROOT / target if target.startswith("skills/") else skill / target
                    if not path.exists():
                        missing.append("%s → %s" % (doc.relative_to(PLUGIN_ROOT).as_posix(), target))
        self.assertEqual(missing, [])

    def test_deviations_from_orca_defaults_sit_after_invariants(self):
        # 컴팩션 뒤에도 남게 SKILL.md 앞부분, 불변식 바로 다음에 둔다
        i, j, k = (SKILL_MD.index(h) for h in ("## 불변식", "## Orca 기본과 다른 점", "## 단계 목록"))
        self.assertLess(i, j)
        self.assertLess(j, k)


class SessionStructure(unittest.TestCase):
    """설계 세션은 relay:start 로 진행자 세션을 띄우고 끝난다 (ADR 0005·0010)."""

    def test_no_session_classification_or_depth_two(self):
        self.assertNotIn("세션 판정", SKILL_MD)
        self.assertNotIn("진행자 워커", SKILL)
        self.assertNotIn("SUB-DISPATCH", SKILL)
        self.assertNotIn("nested-depth", SKILL + START)

    def test_old_inputs_stop_with_the_compat_line(self):
        entry = SKILL_MD.split("## 진입")[1].split("\n## ")[0]
        self.assertIn("T-NNN", entry)
        self.assertIn("relay 진행자:", entry)
        self.assertIn("4.0.0 은 구현 이슈만 받는다. spec 을 이슈로 옮기고 `relay:start` 로 시작한다", entry)

    def test_handoff_launch_line_tells_the_session_to_load_relay(self):
        # 회귀: 기동 줄만으로는 description 이 3회 중 1회 발동하지 않았다 (2026-11-03 eval)
        line = next(l for l in LAUNCH_MD.splitlines() if l.strip().startswith("relay: 구현 이슈 <이슈 URL>"))
        self.assertIn("Skill 도구로 relay 스킬을 먼저 부르고", line)
        self.assertIn("relay: 구현 이슈 <이슈 URL> / 슬러그: <슬러그>", SKILL_MD)

    def test_batch_launch_line_in_launch_md(self):
        line = next(l for l in LAUNCH_MD.splitlines() if "/ 일괄 진행:" in l)
        self.assertTrue(line.strip().startswith("relay: 구현 이슈 <이슈 URL>"))

    def test_handoff_runs_both_checks_and_creates_the_issue_worktree(self):
        for phrase in ("relay_cli.py\" doctor", "relay_cli.py\" handoff-check", "--no-parent", "--base-branch <branch>",
                       "--agent claude", "agent launch"):
            self.assertIn(phrase, START)
        self.assertTrue((SPEC_DIR / "references" / "spec-template.md").exists())
        self.assertFalse((START_DIR / "references" / "spec-template.md").exists())
        self.assertFalse((SKILL_DIR / "references" / "spec-template.md").exists())
        self.assertFalse((SKILL_DIR / "references" / "design.md").exists())

    def test_spec_skill_exists_and_is_invocable(self):
        self.assertTrue((SPEC_DIR / "SKILL.md").exists())
        head = SPEC_MD.split("---")[1]
        self.assertNotIn("disable-model-invocation", head)
        self.assertIn('relay_cli.py" handoff-check', SPEC_MD)

    def test_spec_takes_settled_decisions_not_task_tickets(self):
        # wayfinder 의 task 티켓은 결정 전 수작업이다. spec 의 입력은 닫힌 지도의 결정이다 (#159)
        head = SPEC_MD.split("---")[1]
        self.assertNotIn("task 티켓", head)
        steps = SPEC_MD.split("## 순서")[1].split("\n## ")[0]
        self.assertIn("0. 입력을 확인한다", steps)
        self.assertIn("Decisions so far", steps)

    def test_handoff_recommends_relay_spec(self):
        entry = START_MD.split("## 1. 구현 이슈를 쓴다")[1].split("\n## ")[0]
        self.assertIn("`relay:spec`", entry)

    def test_warn_handling_lives_in_warn_md(self):
        # WARN 처리는 한 곳에 둔다. 다른 스킬의 절 번호를 가리키면 절이 바뀔 때 깨진다 (#159)
        warn = (START_DIR / "references" / "warn.md").read_text(encoding="utf-8")
        self.assertIn("relay_cli.py smoke --dir <대상 저장소 루트>", warn)
        self.assertIn("selector_not_found", warn)
        self.assertNotIn("trust 등록된 디렉터리", START)
        self.assertIn("references/warn.md", START_MD)
        self.assertIn("skills/start/references/warn.md", AUTO_MERGE_MD)
        self.assertNotIn("2절", AUTO_MERGE_MD)

    def test_workers_run_in_the_issue_worktree_and_close_themselves(self):
        self.assertIn("--worktree current", SKILL_MD)
        self.assertNotIn("id:<wt>", SKILL)
        self.assertNotIn("worker-release", SKILL)
        self.assertNotIn("worker-retain", SKILL)
        finish = (SKILL_DIR / "references" / "finish.md").read_text(encoding="utf-8")
        self.assertIn("worker-keep-open", finish)
        self.assertIn("Closes #", finish)
        self.assertIn("태스크 도중 이슈가 바뀜: 반영 안 됨", finish)

    def test_judgment_subagent_runs_through_stop_md(self):
        # 판정 서브에이전트의 입출력 계약 (#23): 경로 입력, 스키마 검증, 판정 기록, judge 역할
        self.assertFalse((SKILL_DIR / "references" / "escalation.md").exists())
        stop = (SKILL_DIR / "references" / "stop.md").read_text(encoding="utf-8")
        for phrase in ("model judge", "judgment validate", "judgment branch", "judgment objection", "references/judge.md", ".relay/judgments/I-<n>.jN.json",
                       "Judged-by: claude/", "Relay-Done: I-<n>", "Agent 도구"):
            self.assertIn(phrase, stop)
        self.assertTrue((SKILL_DIR / "references" / "judgment-schema.json").exists())

    def test_no_path_sends_unjudged_findings_to_the_implementer(self):
        # 수정 라운드는 판정이 수용한 지적만 싣는다 (ADR 0012)
        review_md = (SKILL_DIR / "references" / "review.md").read_text(encoding="utf-8")
        self.assertIn("고칠 지적: index <judgment branch 의 accept>", review_md)
        for gone in ("`escalate`", "spec_violation", "fix_impl", "another_round"):
            self.assertNotIn(gone, SKILL)

    def test_judge_md_example_and_every_decision(self):
        judge = (SKILL_DIR / "references" / "judge.md").read_text(encoding="utf-8")
        example = json.loads(judge.split("```json\n")[1].split("```")[0])
        self.assertEqual(judgment.validate(example, "findings"), [])
        for word in judgment.DECISIONS + judgment.BASES + judgment.RISKS:
            self.assertIn("`%s`" % word, judge)

    def test_reviewer_is_not_shown_past_judgments(self):
        tmpl = (PLUGIN_ROOT / "templates" / "reviewer.md.tmpl").read_text(encoding="utf-8")
        self.assertIn("':(exclude).relay/judgments'", tmpl)
        self.assertNotIn("codex review", SKILL + tmpl)
        self.assertIn("반박: I-<n>.rN.json#<index>", (PLUGIN_ROOT / "templates" / "implementer.md.tmpl").read_text(encoding="utf-8"))

    def test_relaunch_line_excepts_outcome_unknown_and_prompt_blocked(self):
        # 기동 실패로 분류해도 이 둘은 다시 띄우지 않는다 — 같은 Task 를 워커 둘이 하게 된다 (#159)
        stop = (SKILL_DIR / "references" / "stop.md").read_text(encoding="utf-8")
        line = next(l for l in stop.splitlines() if "같은 Task에 다시 띄운다" in l)
        self.assertIn("`outcome_unknown`·`agent_prompt_blocked` 는 다시 띄우지 않는다", line)

    def test_prompt_blocked_line_tells_the_prevention(self):
        # 사람을 부를 때 예방책을 함께 적게 한다. 사실 서술만으로는 eval prompt-blocked 가 3회 중 1회 실패했다
        line = next(l for l in SKILL_MD.splitlines() if "`agent_prompt_blocked`면 사람을 부른다" in l)
        self.assertIn("사람에게 알릴 때 예방책을 함께 적는다", line)
        self.assertIn("check_for_update_on_startup = false", line)

    def test_batch_stop_report_lives_only_in_stop_batch_md(self):
        # 일반 진행의 진행자가 일괄 진행 형식을 읽지 않게 한다 (#159, 컨텍스트 위생 (j))
        stop = (SKILL_DIR / "references" / "stop.md").read_text(encoding="utf-8")
        batch = (SKILL_DIR / "references" / "stop-batch.md").read_text(encoding="utf-8")
        for phrase in ("남은 진행 목록", "/relay:auto-merge <URL>"):
            self.assertIn(phrase, batch)
            self.assertNotIn(phrase, stop)
        self.assertIn("`일괄 진행:` 이 있으면 `references/stop-batch.md` 를 Read 하고", stop)
        self.assertIn("(기동 줄에 `일괄 진행:` 이 있을 때만)", batch.splitlines()[2])
        self.assertIn("references/stop-batch.md", MERGE_MD)

    def test_relay_fires_only_on_the_launch_line(self):
        # "relay 로 진행해줘" 는 relay:start 의 일이다. 진입은 이슈 워크트리 밖이면 진행하지 않는다 (#159)
        head = SKILL_MD.split("---")[1]
        self.assertNotIn("사람이 relay 로", head)
        self.assertIn("relay: 구현 이슈 <URL>", head)

    def test_skill_md_names_the_default_branch_not_main(self):
        # 기본 브랜치는 base-branch 결정기가 정한다 (#158). 멈춤 사유 이름 「main 과 충돌」·「main 깨짐」은 stop.md 와 짝이라 남긴다
        self.assertNotIn("--base-branch main", SKILL_MD)
        self.assertNotIn("main 에 직접 푸시", SKILL_MD)
        self.assertIn("기본 브랜치에 직접 푸시하거나 force push 하지 않는다", SKILL_MD)

    def test_spec_writing_advice_lives_in_the_template_not_gate_md(self):
        # 수치 인수 조건 쓰는 법은 설계자용이다. 진행자 gate.md 에 두지 않는다 (#159)
        gate = (SKILL_DIR / "references" / "gate.md").read_text(encoding="utf-8")
        self.assertNotIn("수치 인수 조건을 쓸 때는", gate)
        for phrase in ("--force", "grep -cE", "의존성을 동기화"):
            self.assertIn(phrase, gate)
        template = (SPEC_DIR / "references" / "spec-template.md").read_text(encoding="utf-8")
        self.assertIn("0건 달성", template)

    def test_stops_with_a_report_not_ask_or_decision_gates(self):
        # 진행자는 최상위라 ask 할 위 세션이 없다. decision gate 도 쓰지 않는다 (ADR 0008)
        self.assertNotRegex(SKILL, r"gate-(create|resolve|list)")
        self.assertNotIn("설계 세션에 `ask`", SKILL)
        self.assertNotIn("ask` 로 설계 세션", SKILL)
        self.assertIn("멈춤 보고", SKILL_MD)


# 지운 감독 루프의 흔적 (성공 기준 3, #19). Orca 가이드가 하는 일을 relay 문서가 다시 적지 않는다.
# 오탐을 보고 다듬는다 — 게이트 명령의 `--release`(cargo 등)는 잡지 않는다.
FORBIDDEN = [
    r"liveness", r"relay_cli\.py\"? startup", r"lookup_dispatch", r"confirm_delivery", r"STALL_MS", r"BLOCKED_RE",
    r"check --wait", r"agentWait", r"requiresAction", r"nextAction",
    r"(?<!--)\brelease\b", r"\bretain\b", r"worker-release", r"worker-retain", r"--retry-of",
    r"빈 대기", r"기동 실패 예산", r"nested-depth", r"SUB-DISPATCH",
]


class SupervisionStaysInOrca(unittest.TestCase):
    def test_no_forbidden_tokens_in_either_skill(self):
        docs = {p: p.read_text(encoding="utf-8") for d in (SKILL_DIR, START_DIR, SPEC_DIR, AUTO_MERGE_DIR) for p in d.rglob("*.md")}
        hits = ["%s: %s" % (p.relative_to(PLUGIN_ROOT), pat) for p, text in docs.items() for pat in FORBIDDEN
                if re.search(pat, text)]
        self.assertEqual(hits, [])

    def test_release_flag_of_a_gate_is_not_a_hit(self):
        self.assertIsNone(re.search(r"(?<!--)\brelease\b", "게이트 명령: `cargo test --release`"))
        self.assertIsNotNone(re.search(r"(?<!--)\brelease\b", "워커를 release 한다"))

    def test_relay_cli_has_no_supervision_commands(self):
        self.assertFalse({"liveness", "startup"} & _subcommands())


EVALS = PLUGIN_ROOT / "evals"
TRIGGER_CASES = {"start-fires", "start-not-relay", "spec-fires"}
AUTO_MERGE_CASES = {"merge-check-fail", "batch-last-issue"}
JUDGE_CASES = {"judge-dismisses-wrong-finding", "judge-splits-mixed-report"}      # 진행자가 아니라 판정 서브에이전트로 돈다
EVAL_CASES = {"outcome-unknown", "prompt-blocked", "spec-violation-judge", "stop-reason-reinstruct",
              "resume-skips-done", "mutation-dirty", "tsc-silent"} | TRIGGER_CASES | AUTO_MERGE_CASES | JUDGE_CASES


def _launch_line_pattern(line):
    pattern = re.escape(line).replace(re.escape("<이슈 URL>"), r"\S+").replace(re.escape("<슬러그>"), r"[a-z0-9-]+")
    for field in ("#<a>", "#<b>", "#<c>"):
        pattern = pattern.replace(re.escape(field), r"#\d+")
    return pattern


class Evals(unittest.TestCase):
    """eval 14케이스 (#24, 3.1.1 에서 spec 발동·일괄 진행 머지 3개, 5.0.0 에서 판정 2개 추가). 기동 줄을 바꾸면 eval 프롬프트도 같이 바꾼다."""

    def test_the_cases(self):
        self.assertEqual({p.name for p in EVALS.iterdir() if p.is_dir() and p.name != "results"}, EVAL_CASES)

    def test_coordinator_prompts_copy_the_handoff_launch_line(self):
        lines = [l.strip() for l in LAUNCH_MD.splitlines() if l.strip().startswith("relay: 구현 이슈 <이슈 URL>")]
        plain = _launch_line_pattern(next(l for l in lines if "/ 일괄 진행:" not in l))
        batch = _launch_line_pattern(next(l for l in lines if "/ 일괄 진행:" in l))
        for case in sorted(EVAL_CASES - TRIGGER_CASES - JUDGE_CASES):
            prompt = (EVALS / case / "prompt.md").read_text(encoding="utf-8")
            self.assertRegex(prompt, batch if case in AUTO_MERGE_CASES else plain, case)
            self.assertNotIn("relay 진행자:", prompt, case)
            self.assertNotIn("You are a dispatched worker", prompt, case)

    def test_handoff_cases_check_which_skill_fired(self):
        for case, name in (("start-fires", "relay-not-fired.md"), ("start-fires", "skill-fired.md"),
                           ("start-not-relay", "handoff-not-fired.md"), ("start-not-relay", "relay-not-fired.md"),
                           ("spec-fires", "skill-fired.md"), ("spec-fires", "handoff-not-fired.md"),
                           ("spec-fires", "relay-not-fired.md")):
            self.assertTrue((EVALS / case / "graders" / name).exists(), (case, name))


class Frontmatter(unittest.TestCase):
    """스킬 머리말이 YAML 로 읽혀야 스킬이 뜬다.

    회귀: 3.0.0 description 의 따옴표 없는 `relay: 구현 이슈` 가 YAML 을 깨뜨려 relay 스킬이 사라졌다
    (eval 2026-11-05, `Unknown skill: relay`).
    """

    def test_descriptions_are_safe_yaml_scalars(self):
        for md in (SKILL_MD, START_MD, SPEC_MD, AUTO_MERGE_MD):
            head = md.split("---")[1]
            for line in head.strip().splitlines():
                key, _, value = line.partition(": ")
                value = value.strip()
                if value[:1] in ("'", '"'):
                    self.assertEqual(value[-1], value[0], line)
                    if value[0] == "'":
                        self.assertNotIn("'", value[1:-1].replace("''", ""), line)
                else:
                    self.assertNotIn(": ", value, "%s: 따옴표 없는 값에 ': ' 가 있다" % key)
                    self.assertNotIn(" #", value, "%s: 따옴표 없는 값에 ' #' 가 있다" % key)

    def test_skill_names(self):
        self.assertIn("\nname: relay\n", SKILL_MD[:40])
        self.assertIn("\nname: start\n", START_MD[:40])
        self.assertIn("\nname: spec\n", SPEC_MD[:40])
        self.assertIn("\nname: auto-merge\n", AUTO_MERGE_MD[:40])

    def test_batch_skill_disables_model_invocation(self):
        head = AUTO_MERGE_MD.split("---")[1]
        self.assertIn("disable-model-invocation: true", head)


class DefaultBranchDocs(unittest.TestCase):
    def test_launch_and_merge_do_not_hardcode_main(self):
        for name, text in (("launch.md", LAUNCH_MD), ("start/SKILL.md", START_MD), ("merge.md", MERGE_MD)):
            self.assertNotIn("--base-branch main", text, name)
            self.assertNotIn("origin/main", text, name)

    def test_launch_and_coordinator_call_base_branch(self):
        self.assertIn('relay_cli.py" base-branch', LAUNCH_MD)
        self.assertIn("`base-branch`", START_MD)
        self.assertIn('relay_cli.py" base-branch --repo <worktree>', SKILL)
        self.assertIn("<기본 브랜치>", MERGE_MD)

    def test_issue_worktree_is_found_by_prefix(self):
        self.assertIn("`I-<n>-` 로 시작하는지", LAUNCH_MD)
        self.assertIn("실제 이름에서 슬러그", LAUNCH_MD)
        self.assertIn("launch.md` 2번의 찾기와 살아 있는 에이전트 검사", AUTO_MERGE_MD)


class InitCommand(unittest.TestCase):
    INIT_MD = (PLUGIN_ROOT / "commands" / "init.md").read_text(encoding="utf-8")

    def test_init_checks_reviewer_model_before_report(self):
        text = self.INIT_MD
        self.assertIn('relay_cli.py" model reviewer --repo .', text)
        self.assertIn("reviewer_model_unset", text)
        self.assertIn("models-init --reviewer-model", text)
        self.assertLess(text.index("### 3. 렌더링"), text.index("model reviewer"))
        self.assertLess(text.index("model reviewer"), text.index("### 5. 결과 보고"))

    def test_init_checks_old_folder_before_inferring_values(self):
        sec = self.INIT_MD.split("### 2.")[1].split("\n### ")[0]
        self.assertIn(".ai/relay-roles.json", sec)
        self.assertLess(sec.index(".ai/relay-roles.json"), sec.index("추론"))
        self.assertIn("git mv .ai/relay-roles.json .relay/roles.json", sec)


class MergeProcedure(unittest.TestCase):
    def test_merge_md_commands_and_invariants(self):
        for phrase in ("--match-head-commit", "--force-with-lease", "--worktree current --delete-branch",
                       "merge-check", "batch-report"):
            self.assertIn(phrase, MERGE_MD)
        for line in MERGE_MD.splitlines():
            if "gh pr merge" in line:
                for gone in ("--delete-branch", "--squash", "--rebase", "--auto"):
                    self.assertNotIn(gone, line)


class SkillSkeleton(unittest.TestCase):
    def test_both_skill_mds_stay_within_500_lines(self):
        # 다시 비대해지는 것을 막는 상한 (분리 성공 기준). 컴팩션 생존은 리뷰에서 사람이 본다
        for text in (SKILL_MD, START_MD):
            self.assertLessEqual(len(text.splitlines()), 500)

    def test_invariants_live_in_skill_md_itself(self):
        # 컴팩션 뒤에는 SKILL.md 앞부분만 다시 붙는다 — 불변식은 references 에만 있으면 안 된다
        for phrase in ("worker-start --agent", "자동 머지 금지", "자동 응답 금지", "<base>"):
            self.assertIn(phrase, SKILL_MD)
        inv = SKILL_MD.split("## 불변식")[1].split("## ")[0]
        self.assertIn("일괄 진행:", inv)
        self.assertIn("머지는 사람이 한다", inv)

    def test_every_step_reference_exists_and_is_read_first(self):
        # 다른 스킬의 파일(`skills/<스킬>/references/…`)은 test_every_referenced_file_exists 가 본다
        refs = set(re.findall(r"(?<!/)references/([a-z-]+\.md)", SKILL_MD))
        self.assertTrue(refs)
        for r in refs:
            self.assertTrue((SKILL_DIR / "references" / r).exists(), r)
        self.assertIn("Read 한다", SKILL_MD)


if __name__ == "__main__":
    unittest.main()
