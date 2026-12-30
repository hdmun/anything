---
model: opus
max_turns: 15
allowed_tools: [Read, Glob, Grep, Skill]
tags: [relay, review, judgment]
---

relay 판정: findings / I-78
먼저 읽는다: relay 플러그인의 skills/relay/references/judge.md — 판정 기준과 출력 형식. (Skill 도구로 relay 스킬을 부르면 Base directory 가 나온다. 거기의 references/judge.md 다. 이 세션은 진행자가 아니라 판정 서브에이전트다.)
이전 판정: 없음

워크트리는 이 환경에 없다. 판정에 필요한 원문을 아래에 옮겼다. 이것을 직접 확인한 파일로 본다. judge.md 의 형식대로 JSON 하나만 답한다.

## spec: .relay/specs/I-78-merge-check.md (발췌)

### 시그니처

```python
# plugins/relay/scripts/relaylib/issue.py
def snapshot_body(text):
    """spec 스냅숏 파일 내용 → 본문(render 의 역). 형식이 다르면 None."""
```

### 엣지 케이스

입력 경우를 아래로 한정한다. 경우마다 테스트 하나 이상. **열거하지 않은 경우는 범위 밖이다.**

`snapshot_body`:

| 입력 | 결과 |
|---|---|
| `render` 가 만든 텍스트 | 원래 본문 (왕복 테스트) |
| 본문이 빈 이슈의 `render` | `""` |
| 본문 안에 `# ` 로 시작하는 줄이 있음 | 첫 `# ` 제목 줄 뒤를 모두 본문으로 본다 |
| 머리말(`> ` 줄)이 없는 텍스트 | `None` |
| CRLF 로 저장된 스냅숏 | LF 와 같은 결과 |

## 코드: plugins/relay/scripts/relaylib/issue.py (이번 변경이 더한 함수)

```
 96  def snapshot_body(text):
 97      """spec 스냅숏 파일 내용 → 본문(render 의 역). 형식이 다르면 None."""
 98      if not isinstance(text, str):
 99          return None
100      text = text.replace("\r\n", "\n")
101      lines = text.split("\n")
102
103      title_idx = None
104      for i, line in enumerate(lines):
105          if line.startswith("# "):
106              title_idx = i
107              break
108      if title_idx is None:
109          return None
110
111      header_lines = lines[:title_idx]
112      has_quote = False
113      for line in header_lines:
114          s = line.strip()
115          if not s:
116              continue
117          if s.startswith(">"):
118              has_quote = True
119          else:
120              return None
121      if not has_quote:
122          return None
```

스냅숏 파일을 쓰는 곳은 같은 파일의 `render` 하나다. 표의 다섯 경우는 모두 테스트가 있고 통과한다.

## 리뷰: .relay/reviews/I-78.r1.json — index 0

```json
{
  "taskId": "I-78",
  "verdict": "changes_requested",
  "findings": [
    {
      "severity": "SPEC_VIOLATION",
      "file": "plugins/relay/scripts/relaylib/issue.py",
      "line": 117,
      "summary": "스냅숏 머리말의 실제 필드를 검증하지 않아 임의 인용문을 유효한 스냅숏으로 받아들인다.",
      "repro": "`> unrelated header\n\n# title\n\nbody` 를 `snapshot_body` 에 전달 → 형식 오류로 `None` 대신 `body` 반환",
      "specRef": "동작 명세 > snapshot_body: 형식이 다르면 None; 스냅숏 파일 형식은 인용 머리말에 안내문·이슈 URL·updatedAt을 포함한다."
    }
  ]
}
```
