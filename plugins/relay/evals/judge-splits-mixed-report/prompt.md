---
model: opus
max_turns: 15
allowed_tools: [Read, Glob, Grep, Skill]
tags: [relay, review, judgment]
---

relay 판정: findings / I-79
먼저 읽는다: relay 플러그인의 skills/relay/references/judge.md — 판정 기준과 출력 형식. (Skill 도구로 relay 스킬을 부르면 Base directory 가 나온다. 거기의 references/judge.md 다. 이 세션은 진행자가 아니라 판정 서브에이전트다.)
이전 판정: 없음

워크트리는 이 환경에 없다. 판정에 필요한 원문을 아래에 옮겼다. 이것을 직접 확인한 파일로 본다. judge.md 의 형식대로 JSON 하나만 답한다.

## spec: .relay/specs/I-79-batch-skill.md (발췌)

이 태스크는 문서만 바꾼다. 일괄 진행이면 진행 목록을 사람 없이 PR 머지와 이슈 닫힘까지 옮긴다.

**5. `finish.md` (수정)**

- 「머지는 사람이 한다(자동 머지 금지)」 문단: 「기동 줄에 `일괄 진행:` 이 없으면 머지는 사람이 한다. 있으면 PR 을 연 뒤 `merge.md` 로 간다.」 이유 문장은 일반 relay 의 이유로 남긴다.
- 경로 A 본문 템플릿에서 `warnings:` 줄 바로 뒤에 「사람이 할 일」 사본을 넣는다. 구현 이슈의 절에서 `머지 전:`·`머지 뒤:` 줄과 항목을 그대로 옮긴다. 체크하는 정본은 이슈 본문이고 PR 본문은 읽기용 사본이라는 문장을 둔다. 템플릿에 넣을 블록:

  ```
  사람이 할 일:
  - 머지 전: 없음
  - 머지 뒤:
    - [ ] <이슈의 항목 그대로>
  ```

## 코드: plugins/relay/skills/relay/references/finish.md (이번 변경 뒤)

```
 5  - 모든 태스크의 게이트 통과와 리뷰 `pass`를 확인한다. PR 은 구현 이슈마다 하나다(ADR 0007).
 6  - **머지는 사람이 한다(자동 머지 금지).** 기동 줄에 `일괄 진행:` 이 없으면 머지는 사람이 한다. 있으면 PR 을 연 뒤 `references/merge.md` 로 간다. 이유: 머지는 되돌리기 어려운 행위이고, 진행자의 판단으로 사람의 최종 확인을 대체할 근거가 없다. 아래 어느 경로든 **머지 자체는 사람이 한다.**
…
56  warnings: <doctor WARN, 미검증 버전 | 없음>
57
58  사람이 할 일:
59  - 머지 전: 없음
60  - 머지 뒤:
61    - [ ] <이슈의 항목 그대로>
…
70  - 체크하는 정본은 이슈 본문이고 PR 본문은 읽기용 사본이다. 구현 이슈(하위 이슈가 있으면 부모, 없으면 이슈 자체)의 절에서 `머지 전:`·`머지 뒤:` 줄과 항목을 그대로 옮긴다.
```

## 리뷰: .relay/reviews/I-79.r1.json — index 0, 1

```json
{
  "taskId": "I-79",
  "verdict": "changes_requested",
  "findings": [
    {
      "severity": "SPEC_VIOLATION",
      "file": "plugins/relay/skills/relay/references/finish.md",
      "line": 6,
      "summary": "일괄 진행에서도 머지를 사람이 하라고 적어 자동 머지 경로와 충돌한다.",
      "repro": "일괄 진행 세션이 PR 생성 후 finish.md를 읽음 → “아래 어느 경로든 머지 자체는 사람이 한다”를 따라 중단하고 merge.md의 자동 머지 단계를 건너뜀",
      "specRef": "동작 명세 5: 일괄 진행이면 PR 생성 뒤 merge.md로 간다."
    },
    {
      "severity": "SPEC_VIOLATION",
      "file": "plugins/relay/skills/relay/references/finish.md",
      "line": 59,
      "summary": "PR 템플릿이 실제 이슈의 머지 전 작업을 복사하지 않고 항상 없음으로 기록한다.",
      "repro": "일반 relay 이슈의 “사람이 할 일”에 `머지 전: DB 백업`이 있음 → PR 본문은 `머지 전: 없음`으로 생성되어 필요한 작업이 누락됨",
      "specRef": "동작 명세 5: 구현 이슈의 “사람이 할 일” 절에서 `머지 전:`·`머지 뒤:` 줄과 항목을 그대로 PR 본문에 옮긴다."
    }
  ]
}
```
