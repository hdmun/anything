# -*- coding: utf-8 -*-
"""판정 서브에이전트의 출력 검증과 판정 뒤 분기 — 정본 (ADR 0008·0012). 모양은 references/judgment-schema.json 과 같다.

판정 사유는 셋이다.
  findings   리뷰 리포트 하나. 판정할 지적마다 결정 하나
  objection  구현자의 반박. 수용했던 지적 하나를 다시 정한다
  question   구현자의 spec 해석 질문. 답 또는 멈춤

지적의 결정은 넷이다.
  accept   재현이 성립하고(reproduced) 근거(basis)가 있다 — 고친다
  dismiss  둘 중 하나라도 아니거나 확인할 수 없다 — 고치지 않는다
  defer    고치려면 spec 에 없는 결정이 필요하다. 위험(risk)은 없다 — PR 본문 「사람이 정할 것」
  stop     defer 와 같지만 데이터 손실·보안 문제·프로세스 중단이다 — 멈춤 보고
"""
import json
import pathlib
import re

from relaylib import review

REASONS = ("findings", "objection", "question")
DECISIONS = ("accept", "dismiss", "defer", "stop")
ANSWERS = ("answer", "stop")
BASES = ("spec", "rule", "defect", "none")
RISKS = ("none", "data_loss", "security", "crash")
FIELDS = ("reason", "review", "findings", "decision", "rationale", "instruction", "stop_summary")
ENTRY_FIELDS = ("index", "decision", "reproduced", "basis", "risk", "rationale", "instruction", "question", "repeat_of")
MAX_ACCEPTS = 2     # 같은 지적을 이만큼 수용해 고쳤는데 또 나오면 멈춘다 — 반복 지적이 라운드를 끝없이 열지 않는다

JUDGMENT_RE = re.compile(r"^(I-[a-z0-9-]+)\.j(\d+)\.json$")
KEY_RE = re.compile(r"^(I-[a-z0-9-]+\.r\d+\.json)#(\d+)$")
OBJECTION_RE = re.compile(r"^\s*반박:\s*(\S+)")
FILE_LINE_RE = re.compile(r"[^\s:]:\d+")


class JudgmentError(Exception):
    """입력 오류(파일 없음, 태스크가 다름). CLI 는 종료코드 2."""


def _text(v):
    return isinstance(v, str) and bool(v.strip())


# ---- 모양 ------------------------------------------------------------------------------

def validate(j, reason=None):
    """오류 문자열 목록(비면 통과). reason 을 주면 판정의 reason 과 같아야 한다."""
    if not isinstance(j, dict):
        return ["최상위가 객체가 아니다"]
    r = j.get("reason")
    if r not in REASONS:
        return ["reason 값이 잘못됐다: %r (허용: %s)" % (r, ", ".join(REASONS))]
    errs = []
    if reason and r != reason:
        errs.append("reason 이 맡긴 사유와 다르다: %r != %r" % (r, reason))
    return errs + (_validate_question(j) if r == "question" else _validate_findings(j))


def _unknown(d, allowed):
    return ["스키마에 없는 필드: %s" % k for k in d if k not in allowed]


def _need_text(d, *keys):
    return ["%s 는 비어 있지 않은 문자열이어야 한다" % k for k in keys if not _text(d.get(k))]


def _validate_question(j):
    errs = _unknown(j, ("reason", "decision", "rationale", "instruction", "stop_summary")) + _need_text(j, "rationale")
    d = j.get("decision")
    if d not in ANSWERS:
        return errs + ["question 의 decision 은 %s 중 하나다 (받은 값: %r)" % ("|".join(ANSWERS), d)]
    need, other = ("stop_summary", "instruction") if d == "stop" else ("instruction", "stop_summary")
    if other in j:
        errs.append("decision 이 %s 이면 %s 를 쓰지 않는다" % (d, other))
    return errs + _need_text(j, need)


def _validate_findings(j):
    errs = _unknown(j, ("reason", "review", "findings"))
    if not (isinstance(j.get("review"), str) and review.REPORT_RE.match(j["review"])):
        errs.append("review 는 리뷰 리포트의 파일 이름이다 (예: I-42.r1.json)")
    entries = j.get("findings")
    if not isinstance(entries, list) or not entries:
        return errs + ["findings 는 비어 있지 않은 배열이어야 한다"]
    if j["reason"] == "objection" and len(entries) != 1:
        errs.append("objection 은 지적 하나만 다시 정한다")
    for n, e in enumerate(entries):
        errs.extend("findings[%d]: %s" % (n, x) for x in _validate_entry(e, j["reason"]))
    return errs


def _validate_entry(e, reason):
    if not isinstance(e, dict):
        return ["객체가 아니다"]
    errs = _unknown(e, ENTRY_FIELDS) + _need_text(e, "rationale")
    if isinstance(e.get("index"), bool) or not isinstance(e.get("index"), int):
        errs.append("index 는 정수다 — 리포트 findings 배열의 0부터 순서")
    if _text(e.get("rationale")) and not FILE_LINE_RE.search(e["rationale"]):
        errs.append("rationale 에 직접 확인한 파일:줄 이 없다")
    if not isinstance(e.get("reproduced"), bool):
        errs.append("reproduced 는 true/false 다")
    if e.get("basis") not in BASES:
        errs.append("basis 는 %s 중 하나다" % "|".join(BASES))
    if "repeat_of" in e:
        if reason == "objection":
            errs.append("objection 에는 repeat_of 를 쓰지 않는다")
        elif not (isinstance(e["repeat_of"], str) and KEY_RE.match(e["repeat_of"])):
            errs.append("repeat_of 는 <리포트 파일 이름>#<index> 다 (예: I-42.r1.json#0)")
    d = e.get("decision")
    if d not in DECISIONS:
        errs.append("decision 은 %s 중 하나다 (받은 값: %r)" % ("|".join(DECISIONS), d))
    if errs:
        return errs
    return _validate_criteria(e, d)


def _validate_criteria(e, d):
    """수용 기준 — 결정이 reproduced·basis·risk 와 맞는가."""
    errs = []
    human = d in ("defer", "stop")
    if d == "accept" and not (e["reproduced"] and e["basis"] != "none"):
        errs.append("accept 는 reproduced 가 true 이고 basis 가 none 이 아닐 때만이다 — 확인할 수 없으면 dismiss")
    if human and not e["reproduced"]:
        errs.append("%s 도 reproduced 가 true 일 때만이다 — 확인할 수 없으면 dismiss" % d)
    if d == "dismiss" and e["reproduced"] and e["basis"] != "none" and "repeat_of" not in e:
        errs.append("reproduced 와 basis 가 모두 성립하는데 dismiss 다 — accept, 또는 새 결정이 필요하면 defer·stop")
    if human:
        if e.get("risk") not in RISKS:
            errs.append("%s 에는 risk 가 필수다 (%s)" % (d, "|".join(RISKS)))
        elif (e["risk"] == "none") != (d == "defer"):
            errs.append("risk 가 none 이면 defer, 아니면 stop 이다")
    elif "risk" in e:
        errs.append("risk 는 defer·stop 에만 쓴다")
    for k, on in (("instruction", d == "accept"), ("question", human)):
        if on:
            errs += _need_text(e, k)
        elif k in e:
            errs.append("decision 이 %s 이면 %s 를 쓰지 않는다" % (d, k))
    return errs


def load(path):
    """(판정, 오류 목록). 파일이 없으면 OSError(입력 오류)."""
    text = pathlib.Path(path).read_text(encoding="utf-8")
    try:
        return json.loads(text), []
    except ValueError as e:
        return None, ["JSON 파싱 실패: %s" % e]


def check_file(path, reason=None):
    j, errs = load(path)
    return errs or validate(j, reason)


# ---- 판정 기록 ----------------------------------------------------------------------------

def _files(judgments_dir, task):
    d = pathlib.Path(judgments_dir)
    out = []
    for p in d.iterdir() if d.is_dir() else ():
        m = JUDGMENT_RE.match(p.name)
        if m and m.group(1) == task:
            out.append((int(m.group(2)), p))
    return sorted(out)


def slot(judgments_dir, task, only=None):
    """다음 판정 기록의 경로와 이번 시도의 이전 기록들. 번호는 재개해도 이어 간다(덮어쓰지 않는다)."""
    files = _files(judgments_dir, task)
    n = files[-1][0] + 1 if files else 1
    return {"judgment": str(pathlib.Path(judgments_dir) / ("%s.j%d.json" % (task, n))),
            "prior": [str(p) for _n, p in files if only is None or p.name in only]}


def effective(judgments_dir, task, only=None, before=None):
    """{"I-42.r1.json#0": 지금 유효한 결정}. 반박 판정이 원래 결정을 덮고, repeat_of 는 원래 것을 남긴다."""
    out = {}
    for n, p in _files(judgments_dir, task):
        if (only is not None and p.name not in only) or (before is not None and n >= before):
            continue
        j, errs = load(p)
        errs = errs or validate(j)
        if errs:
            raise JudgmentError("판정 기록이 형식을 어겼다: %s — %s" % (p, errs[0]))
        for e in j["findings"] if j["reason"] != "question" else ():
            key = "%s#%d" % (j["review"], e["index"])
            old = out.get(key, {})
            out[key] = dict(e, objected=j["reason"] == "objection")
            if "repeat_of" in old:
                out[key]["repeat_of"] = old["repeat_of"]
    return out


def _report(reviews_dir, name):
    r, errs = review.load_report(pathlib.Path(reviews_dir) / name)
    if errs:
        raise JudgmentError("리뷰 리포트가 형식을 어겼다: %s — %s" % (name, errs[0]))
    return r


def _finding(reviews_dir, key):
    name, i = KEY_RE.match(key).groups()
    return _report(reviews_dir, name)["findings"][int(i)]


# ---- 판정 뒤 분기 ---------------------------------------------------------------------------

def _d(action, **kw):
    return dict(action=action, **kw)


def branch(reviews_dir, judgments_dir, path, only=None, only_reviews=None):
    """판정 기록 하나 → 다음 행동.

    rewrite   판정이 규칙을 어겼다 — 서브에이전트를 한 번 다시 부른다
    fix_round accept 의 지적만 구현자에게 보낸다
    success   라운드를 열 지적이 남지 않았다 — 재리뷰 없이 태스크를 끝낸다
    reply     반박의 답. remaining 은 구현자가 고칠 지적 전부
    stop      멈춤 보고
    """
    path = pathlib.Path(path)
    m = JUDGMENT_RE.match(path.name)
    if not m or path.resolve().parent != pathlib.Path(judgments_dir).resolve():
        raise JudgmentError("판정 기록의 경로가 아니다: %s (%s/I-<n>.jN.json)" % (path, judgments_dir))
    task, n = m.group(1), int(m.group(2))
    j, errs = load(path)
    errs = errs or validate(j)
    if not errs and j["reason"] == "question":
        errs = ["question 의 답은 판정 기록으로 남기지 않는다"]
    if errs:
        return _d("rewrite", judgment=str(path), errors=errs)

    found = review.reports(reviews_dir, task, only_reviews)
    if not found:
        raise JudgmentError("%s 의 리뷰 리포트가 없다: %s" % (task, reviews_dir))
    rn, rpath = found[-1]
    if j["review"] != rpath.name:
        return _d("rewrite", judgment=str(path), errors=["review 가 마지막 리포트가 아니다: %s != %s" % (j["review"], rpath.name)])
    findings = _report(reviews_dir, rpath.name)["findings"]
    prior = effective(judgments_dir, task, only, before=n)
    check = _check_objection if j["reason"] == "objection" else _check_findings
    errs = check(j, findings, prior, reviews_dir)
    if errs:
        return _d("rewrite", judgment=str(path), errors=errs)

    now = effective(judgments_dir, task, None if only is None else set(only) | {path.name}, before=n + 1)
    mine = {i: now["%s#%d" % (rpath.name, i)] for i in review.judged_indices({"findings": findings})}
    by = {d: [i for i, e in mine.items() if e["decision"] == d] for d in DECISIONS}
    base = {"judgment": str(path), "review": rpath.name}

    if by["stop"]:
        return _d("stop", **base, reason="needs_decision", stop_summary=mine[by["stop"][0]]["question"], findings=by["stop"])
    opens = [i for i in by["accept"] if findings[i]["severity"] in review.BLOCKING]
    stuck = [i for i in opens if _accepts(now, "%s#%d" % (rpath.name, i)) > MAX_ACCEPTS]
    if stuck:
        return _d("stop", **base, reason="repeated_finding", findings=stuck,
                  stop_summary="같은 지적을 %d번 고쳤는데 다시 나왔다 — %s: %s" % (
                      MAX_ACCEPTS, findings[stuck[0]]["file"], findings[stuck[0]]["summary"]))
    todo = by["accept"] if opens else []
    if j["reason"] == "objection":
        i = j["findings"][0]["index"]
        return _d("reply", **base, finding=i, decision=mine[i]["decision"], remaining=todo)
    if not todo:
        return _d("success", **base, dismiss=by["dismiss"], defer=by["defer"])
    return _d("fix_round", **base, round=rn + 1, accept=todo, dismiss=by["dismiss"], defer=by["defer"])


def _accepts(now, key):
    """이 지적을 몇 번째 수용하는가 — repeat_of 를 거슬러 센다."""
    n, seen = 0, set()
    while key in now and key not in seen:
        seen.add(key)
        n += now[key]["decision"] == "accept"
        key = now[key].get("repeat_of")
    return n


def _check_findings(j, findings, prior, reviews_dir):
    want = review.judged_indices({"findings": findings})
    got = [e["index"] for e in j["findings"]]
    if sorted(got) != want:
        return ["판정할 지적은 %s 이고 하나에 결정 하나다 (받은 값: %s)" % (want, got)]
    same_text = {review.text_key(_finding(reviews_dir, k)): k for k in prior}
    errs = []
    for e in j["findings"]:
        f, at = findings[e["index"]], "index %d: " % e["index"]
        if f["severity"] == "CONVENTION" and e["decision"] == "stop":
            errs.append(at + "CONVENTION 은 동작 문제가 아니므로 stop 할 수 없다")
        ref = e.get("repeat_of")
        if ref is None:
            if review.text_key(f) in same_text:
                errs.append(at + "이미 판정한 지적과 같다 — repeat_of 에 %s 를 적는다" % same_text[review.text_key(f)])
        elif ref not in prior:
            errs.append(at + "repeat_of 가 이전 판정에 없다: %s" % ref)
        elif prior[ref]["decision"] in ("dismiss", "defer") and e["decision"] != prior[ref]["decision"]:
            errs.append(at + "이미 %s 로 정한 지적이다(%s) — 같은 결정을 쓴다" % (prior[ref]["decision"], ref))
    return errs


def _check_objection(j, findings, prior, _reviews_dir):
    e = j["findings"][0]
    old = prior.get("%s#%d" % (j["review"], e["index"]))
    if not old or old["decision"] != "accept":
        return ["수용된 지적이 아니다: index %d" % e["index"]]
    if old["objected"]:
        return ["이미 반박을 판정한 지적이다: index %d" % e["index"]]
    if findings[e["index"]]["severity"] == "CONVENTION" and e["decision"] == "stop":
        return ["CONVENTION 은 동작 문제가 아니므로 stop 할 수 없다"]
    return []


def objection(judgments_dir, task, text, only=None):
    """구현자의 반박 메시지 → judge(판정에 맡긴다) 또는 answer(맡기지 않고 바로 답한다)."""
    m = OBJECTION_RE.match(text)
    key = m.group(1) if m else ""
    if not KEY_RE.match(key):
        return _d("answer", reason="bad_format", text="첫 줄을 `반박: I-<n>.rN.json#<index>` 로 쓰고 아래에 파일:줄 근거를 적는다.")
    now = effective(judgments_dir, task, only)
    old, last = now.get(key), list(now)[-1] if now else ""
    if not old or old["decision"] != "accept" or key.split("#")[0] != last.split("#")[0]:
        return _d("answer", reason="not_accepted", finding=key, text="%s 는 수용된 지적이 아니다. 고치지 않는다." % key)
    if old["objected"]:
        return _d("answer", reason="already_objected", finding=key, text="%s 의 반박은 이미 판정했다. 수용 결정을 따라 고친다." % key)
    if not FILE_LINE_RE.search(text[m.end():]):
        return _d("answer", reason="no_evidence", finding=key, text="반박에 파일:줄 근거가 없다. 수용 결정을 따라 고친다.")
    return _d("judge", finding=key, **slot(judgments_dir, task, only))


# ---- PR 본문 -----------------------------------------------------------------------------

def notes(reviews_dir, judgments_dir, task, only=None, only_reviews=None):
    """태스크 하나에서 고치지 않고 남긴 것 → {절: [줄]}."""
    out = {"dismiss": [], "defer": [], "CONVENTION": [], "MINOR": []}

    def line(f, tail=""):
        where = f["file"] + (":%d" % f["line"] if "line" in f else "")
        return " ".join(("- %s %s %s%s" % (task, where, f["summary"], tail)).split())

    now = effective(judgments_dir, task, only)
    for key, e in now.items():
        if e["decision"] in ("dismiss", "defer") and "repeat_of" not in e:
            out[e["decision"]].append(line(_finding(reviews_dir, key), " — " + e["question" if e["decision"] == "defer" else "rationale"]))
    found = review.reports(reviews_dir, task, only_reviews)
    if found:
        name = found[-1][1].name
        for i, f in enumerate(_report(reviews_dir, name)["findings"]):
            if f["severity"] in ("CONVENTION", "MINOR") and now.get("%s#%d" % (name, i), {}).get("decision", "accept") == "accept":
                out[f["severity"]].append(line(f))
    return out


SECTIONS = (("defer", "사람이 정할 것"), ("dismiss", "기각한 지적"), ("CONVENTION", "고치지 않은 규칙 위반"), ("MINOR", "남은 MINOR"))


def render_notes(per_task):
    """notes() 결과들 → PR 본문에 붙일 텍스트. 빈 절은 뺀다."""
    out = []
    for key, title in SECTIONS:
        lines = [x for n in per_task for x in n[key]]
        if lines:
            out.append("%s:\n%s\n" % (title, "\n".join(lines)))
    return "\n".join(out)
