# 판정과 멈춤 보고 (h)

> 이 파일은 SKILL.md의 단계 절차 중 일부다. SKILL.md의 불변식과 함께 읽는다. (판정·멈춤)

목차: 트리거 표 / 판정 서브에이전트(띄운다·분기를 묻는다·커밋한다·반박) / 멈춤 보고(유출 검사) / 시도와 라운드

진행자는 지적이 맞는지 정하지 않고 spec 을 스스로 해석하지 않는다. 아래 셋은 **판정 서브에이전트**에 맡기고, 그 밖에 혼자 풀 수 없는 것은 **멈춤 보고**를 남기고 끝난다(ADR 0005·0008·0012). 물어볼 위 세션은 없다.

| 트리거 | 처리 |
|---|---|
| `review-branch`의 `judge` — 수정 라운드를 열 지적이 있다 | 판정 (`findings`) |
| 구현자의 `반박:` | 판정 (`objection`) |
| 워커의 spec 해석 `question` | 판정 (`question`) |
| `judgment branch`의 `stop` — 위험한데 spec 에 없는 결정이 필요하다, 같은 지적이 거듭 나온다 | 멈춤 보고 |
| 워커의 `escalation`(`stopReason`이면 다시 지시한 뒤 두 번째), spec 해석이 아닌 질문 중 진행자가 답할 수 없는 것 | 멈춤 보고 |
| `doctor`·`handoff-check` `FAIL`, 스냅숏 `author_not_trusted`, 빨간 기준선 | 멈춤 보고 — (c) |
| `publish`의 `stop` | 멈춤 보고 (브랜치·워크트리는 남긴다) |
| 머지 단계: `merge-check` FAIL, main 과 충돌, 합친 결과 게이트 실패, `gh pr merge` 실패(셋 다 PR 은 연 채), main 깨짐(닫힌 이슈에 코멘트), 다음 handoff 실패(다음 이슈에 코멘트, 자기 워크트리를 남김) | 멈춤 보고 — `references/merge.md` |
| Orca의 기동 실패 circuit-break, 영수증의 `outcome_unknown`, `commit-guard` 실패, 같은 태스크의 게이트 재검증 두 번째 실패, 그 밖에 문서가 사람을 부르라는 곳 | 멈춤 보고 — (d)(f), SKILL.md 불변식 |

일괄 진행에서 멈추면 진행 목록 전체가 멈춘다. 멈춘 진행자 세션은 다음 이슈를 handoff 하지 않고, 자기 워크트리를 지우지 않는다.

`agent_prompt_blocked` 는 끝나지 않고 사람이 그 터미널에서 처리하기를 기다린다(SKILL.md 불변식). 사람이 처리했다고 이 세션에 말하면 막힌 단계부터 이어 간다.

## 판정 서브에이전트

### 1. 띄운다

```bash
python "$RELAY/scripts/relay_cli.py" model judge
# {"action": "launch", "agent": "subagent", "model": "opus", "effort": "high", "source": "default"}
```

- `launch` 의 `model`·`effort` 를 **Agent 도구**의 `model`·`effort` 에 그대로 준다. `human / judge_model_invalid` 면 설정의 `judge.model` 이 Agent 도구 별칭이 아니다 — 멈춤 보고.
- 프롬프트는 **경로를 넘긴다.** 본문으로 넘기는 것은 워커의 질문·반박 원문뿐이다. 지적에 대한 진행자의 의견은 적지 않는다.

  ```
  relay 판정: <findings|objection|question> / I-<n>
  먼저 읽는다: <$RELAY>/skills/relay/references/judge.md — 판정 기준과 출력 형식
  워크트리: <worktree> / base: <base>
  spec: <worktree>/.relay/specs/I-<n>-<슬러그>.md
  리뷰: <worktree>/.relay/reviews/I-<n>.rN.json — index <review-branch 의 findings>   (findings·objection)
  이전 판정: <결정기의 prior 경로들 | 없음>                                        (findings·objection)
  원문: <워커의 질문 또는 반박>                                                    (question·objection)
  ```

### 2. 분기를 묻는다

**`findings`·`objection`** — 받은 JSON 을 결정기가 준 `judgment` 경로(`.relay/judgments/I-<n>.jN.json`)에 그대로 쓰고 묻는다.

```bash
python "$RELAY/scripts/relay_cli.py" judgment branch <worktree>/.relay/judgments/I-<n>.jN.json --worktree <worktree> --base <base>
# {"action": "fix_round", "judgment": …, "review": "I-9.r1.json", "round": 2, "accept": [0], "dismiss": [1], "defer": []}
```

| `action` | 할 일 |
|---|---|
| `rewrite` | `errors` 를 붙여 서브에이전트를 **한 번만** 다시 부르고 같은 파일에 덮어쓴다. 또 `rewrite` 면 멈춤 보고 |
| `fix_round` | 판정 기록 커밋 → 수정 라운드 — (g). `accept` 의 지적만 보낸다 |
| `success` | 판정 기록 커밋(`Relay-Done`) → 태스크 성공, 다음 태스크. 재리뷰하지 않는다 |
| `reply` | 반박의 답 — 아래 「반박」 |
| `stop` | 판정 기록 커밋 → 구현·리뷰 워커를 둘 다 `worker-keep-open` 으로 남긴다 → 멈춤 보고. 첫 줄은 `stop_summary` |

**`question`** — 받은 JSON 을 워크트리 밖 임시 파일에 쓰고 `judgment validate <파일> --reason question` 으로 본다. 종료코드 1 이면 위 `rewrite` 처럼 한다. `answer` 면 `instruction` 을 근거(`rationale`)째 `reply` 하고, `stop` 이면 `stop_summary` 로 멈춤 보고를 한다. 커밋하지 않는다.

### 3. 판정 기록을 커밋한다

결과와 상관없이 남긴다(`stop` 포함 — 증거다).

```
judge(I-<n>): jN <action>

Judged-by: claude/<Agent 도구가 띄운 모델>
Relay-Done: I-<n>        ← success 일 때만
```

- `Relay-Done` 이 있으면 재개 때 `resume` 이 그 태스크를 건너뛴다(ADR 0010).
- `Judged-by:` 는 귀속 트레일러다 — `commit-guard` 가 진행자 커밋으로 받는다.
- 기각·보류한 지적은 PR 을 열 때 `judgment notes` 가 본문에 옮긴다 — (i).

### 반박

구현자는 수용된 지적을 고치기 전에 `반박: <리포트>#<index>` 로 시작하는 `ask` 를 보낼 수 있다. 원문을 워크트리 밖 임시 파일에 쓰고 묻는다.

```bash
python "$RELAY/scripts/relay_cli.py" judgment objection --task I-<n> --worktree <worktree> --base <base> --body-file <파일>
```

- `answer` → `text` 를 그대로 `reply` 한다. 판정하지 않는다.
- `judge` → 위 1·2 를 `objection` 으로 돈다. `reply` 가 나오면 결정과 그 `rationale`, 그리고 `고칠 지적: <remaining>` 을 `reply` 한다. `remaining` 이 비면 `고칠 지적: 없음. 바꾼 것 없이 worker_done 을 보낸다` 로 답한다.
- **반박의 판정 기록은 구현자의 `worker_done` 뒤에 커밋한다** — 그 전에는 구현자가 같은 워크트리에서 일하고 있다.
  - `remaining` 이 비었고 `git -C <worktree> status --porcelain` 에 판정 기록 말고 바뀐 것이 없으면, 그 커밋에 `Relay-Done` 을 붙이고 태스크를 성공으로 끝낸다.
  - 그 밖에는 `Relay-Done` 없이 커밋하고 (f) 로 간다.

## 멈춤 보고

1. **증거를 커밋으로 남긴다.** 리뷰 리포트는 (g)대로, 판정 기록은 위대로 커밋한다. 구현 커밋은 (f)에서 이미 있다.
2. 정착한 워커는 출구 표대로 `worker-keep-open` 으로 남긴다 — (i).
3. **구현 이슈에 코멘트를 단다**(트래커가 local-markdown 이면 이슈 파일은 고치지 않고 사람에게만 보고한다).
   코멘트는 `python "$RELAY/scripts/relay_cli.py" publish comment --worktree <worktree> --issue <이슈 URL> --body-file <파일>` 로 단다.
   그 명령이 `stop/leak` 이면 `python "$RELAY/scripts/relay_cli.py" publish comment --worktree <worktree> --issue <이슈 URL> --leak-notice` 로 고정 문장만 단다. 그것도 실패하면 세션 출력에만 남긴다.

   첫 줄이 사람이 정해야 할 것 한 줄이다:

   ```
   relay 멈춤 — I-<n> <사유>: <사람이 정해야 할 것 한 줄>
   근거: <worktree>/.relay/reviews/I-<n>.rN.json, <worktree>/.relay/judgments/I-<n>.jN.json, <spec 절>, <파일:줄>
   워크트리: <worktree> / base: <base> / 브랜치: <branch>
   재개: 이슈를 고친 뒤 같은 이슈로 relay:start
   ```

   기동 줄에 `일괄 진행:` 이 있으면 `references/stop-batch.md` 를 Read 하고 그 형식으로 단다.

   유출 검사로 멈춘 경우(푸시·PR 의 `stop/leak`·`allowlist_changed`)의 보고: 첫 줄에 `파일:줄`·규칙 id 만 적고 값은 적지 않는다. 로그 경로(`.relay/leak/…`)를 적는다. 재개 줄에는 두 길을 적는다.
   - 오탐: `~/.relay/leak-rules.toml` 이나 저장소의 `.relay/leak-allow.toml`(사람이 main 에 커밋)을 고친 뒤 같은 이슈로 `relay:start`.
   - 진짜 값: 원인(예: 이슈 본문의 실제 값)을 고치고, 이슈 워크트리와 브랜치를 지운 뒤 같은 이슈로 `relay:start`.
   - 진행자는 커밋 이력을 고치지 않는다.

4. 이 세션에도 같은 내용을 남기고 끝난다. PR 은 열지 않는다. 끝난 태스크의 커밋은 브랜치에 남는다(ADR 0007).

멈춘 이유가 relay 문서나 `relay_cli` 판정에 없는 것이었으면, 멈춤 보고 끝에 `규칙 제안: <한 줄>` 을 더한다. 반영은 사람이 승인한 뒤 플러그인 소스에서 한다. 진행자는 relay 문서를 고치지 않는다.

### 시도와 라운드를 구분한다

용어의 정본은 `$RELAY/CONTEXT.md`다.

| 용어 | 뜻 | 세는 법 (재개해도 남는 곳) |
|---|---|---|
| **기동 실패** | 워커가 태스크 프롬프트를 받기 전에 실패한 것. Orca가 영수증으로 보고한 실패(`agent_readiness`, `agent_prompt_blocked` 등)와 `outcome_unknown`을 모두 포함한다. **라운드가 아니다** | Orca Task의 실패 이력 |
| **구현 라운드** | 게이트를 통과해 커밋으로 남은 구현 한 번 | `git log <base>..HEAD`의 `Implemented-by:` 트레일러 커밋 수 — **트레일러가 빠진 커밋은 세지 못한다** |
| **리뷰 라운드** | 리뷰 리포트 하나 | `<base>` 이후에 추가된 `.relay/reviews/I-<n>.r*.json` 파일 개수 |
| **총 라운드** | 구현 라운드 + 리뷰 라운드 | 위 둘의 합 (기록용, 한도 없음) |

- **기동 실패의 끝은 Orca의 3회 circuit-break다.** 그 전까지는 Orca 가이드 `recovery-and-cleanup`의 복구 절차대로 같은 Task에 다시 띄운다. 단 `outcome_unknown`·`agent_prompt_blocked` 는 다시 띄우지 않는다 — SKILL.md 불변식대로 한다(`outcome_unknown` 은 멈춤 보고, `agent_prompt_blocked` 는 사람을 기다린다). breaker가 걸리면 멈춤 보고(ADR 0009).
- 기동 실패는 환경 문제이고 구현자의 실력과 무관하므로 라운드로 세지 않는다.
