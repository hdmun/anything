# -*- coding: utf-8 -*-
"""구현자 셀프 체크 — 결과 파일에 빠진 항목이 있는지만 본다 (ADR 0012).

체크리스트는 저장소의 .relay/roles.json `self_check`(규칙 한 줄씩의 배열)이고, 역할 파일에 번호를 붙여 렌더링한다.
적힌 내용이 맞는지는 보지 않는다 — 그것은 리뷰의 일이다.
"""
import json
import pathlib
import re

RESULT_REL = ".relay/self-check.json"      # .gitignore 의 relay 블록에 있다
NOT_APPLICABLE = "해당 없음"
FILE_LINE_RE = re.compile(r"[^\s:]:\d+")


def items(roles_vars):
    """roles.json 내용 → 체크리스트. 키가 없으면 []. 형식 오류면 ValueError."""
    v = roles_vars.get("self_check", [])
    if not isinstance(v, list) or not all(isinstance(x, str) and x.strip() and "\n" not in x for x in v):
        raise ValueError("self_check 는 한 줄 문자열의 배열이다")
    return [x.strip() for x in v]


def check(checklist, path, task):
    """오류 목록(비면 통과)."""
    if not checklist:
        return []
    path = pathlib.Path(path)
    if not path.is_file():
        return ["셀프 체크 결과가 없다: %s" % RESULT_REL]
    try:
        r = json.loads(path.read_text(encoding="utf-8-sig"))
    except ValueError as e:
        return ["셀프 체크 JSON 파싱 실패: %s" % e]
    rows = r.get("items") if isinstance(r, dict) else None
    if not isinstance(rows, list) or not all(isinstance(x, dict) for x in rows):
        return ["셀프 체크의 items 가 객체 배열이 아니다"]
    errs = [] if r.get("taskId") == task else ["taskId 가 다르다: %r != %r" % (r.get("taskId"), task)]
    for n, text in enumerate(checklist, 1):
        found = [x.get("evidence") for x in rows if x.get("item") == n]
        if not found:
            errs.append("항목 %d 이 빠졌다: %s" % (n, text))
        elif not all(isinstance(e, str) and (e.strip().startswith(NOT_APPLICABLE) or FILE_LINE_RE.search(e)) for e in found):
            errs.append("항목 %d 에 확인한 파일:줄 도 「%s」도 없다: %s" % (n, NOT_APPLICABLE, text))
    return errs


def archive(path, git_dir, task):
    """통과한 결과를 git 디렉터리로 옮긴다 — 리뷰어가 보지 않고, 다음 라운드가 옛 결과로 통과하지 않는다."""
    d = pathlib.Path(git_dir) / "relay" / "self-check"
    d.mkdir(parents=True, exist_ok=True)
    n = 1 + len(list(d.glob("%s.k*.json" % task)))
    dst = d / ("%s.k%d.json" % (task, n))
    dst.write_bytes(pathlib.Path(path).read_bytes())
    pathlib.Path(path).unlink()
    return dst
