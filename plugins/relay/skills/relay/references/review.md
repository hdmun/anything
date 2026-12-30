# 리뷰 결과 처리 (g)

> 이 파일은 SKILL.md의 단계 절차 중 일부다. SKILL.md의 불변식과 함께 읽는다. (리뷰 분기)

리뷰어는 `.relay/reviews/I-<n>.rN.json`(`N`은 리뷰 라운드 번호, 1부터)을 쓰고 `worker_done`의 `--report-path`로 경로를 넘긴다.

**라운드마다 파일을 따로 남기는 이유는 (h)의 카운터 때문이다.** 라운드 수를 진행자의 컨텍스트에 들고 있지 않는다 — 재개한 진행자도 같은 수를 센다. `<base>` 이후에 추가된 리포트 파일 개수가 곧 리뷰 라운드 수이고(`review-branch` 가 센다), git에 남아 세션과 무관하게 유지된다. 파일 번호 `N` 은 라운드 수와 별개로 이어 간다.

`worker_done`을 받으면 **판정을 스크립트에 맡긴다.** 검증·심각도 분기가 한 번에 나온다.

```bash
python "$RELAY/scripts/relay_cli.py" review-branch --task I-<n> --worktree <worktree> --base <base>
# {"action": "judge", "report": ".../I-<n>.r1.json", "review_rounds": 1, "impl_rounds": 1, "findings": [0, 2], "severities": ["MAJOR"], "judgment": ".../I-<n>.j1.json", "prior": []}
```

| `action` | 할 일 |
|---|---|
| `rewrite` | 리포트가 `references/review-schema.json`을 어겼다. `errors`를 리뷰어에게 그대로 보내 재작성을 요구한다 — 비용은 리뷰 1회 재실행뿐. **리포트를 커밋하지 않는다** |
| `success` | 리포트를 커밋하고 이 태스크를 끝낸다 — 다음 태스크로 (c), 모두 끝났으면 PR (i). `CONVENTION`·`MINOR`만 있어도 여기로 온다 (수정을 요구하지 않는다 — 핑퐁 방지) |
| `judge` | 리포트를 커밋하고 `findings`의 지적을 판정 서브에이전트에 맡긴다 — (h). 수정 라운드는 그 판정이 `fix_round`일 때만 연다 |

분기 규칙의 정본은 `scripts/relaylib/review.py`·`judgment.py`와 그 테스트다. 여기서 다시 계산하지 않는다.
**왜 모두 판정을 거치는가**: 리뷰어의 지적은 틀릴 수 있고, 구현자는 받은 지적을 그대로 고친다. 틀린 지적이 바로 가면 코드가 명세에서 벗어난다(ADR 0012).

리뷰 리포트 커밋은 아래 형식을 따른다. 구현 커밋의 `Implemented-by:`와 짝이다.

```
review(I-<n>): rN <verdict>

Reviewed-by: codex/<리뷰 워커 영수증의 launch.effective.model>
Relay-Done: I-<n>          ← `review-branch` 가 `success` 일 때만. 진행자가 붙인다
```

**`Relay-Done: I-<n>` 은 재개의 근거다**(ADR 0010). `relay_cli resume` 이 이 트레일러로 끝난 태스크를 건너뛴다. 빠뜨리면 재개 때 그 태스크를 다시 돈다. 워커가 아니라 진행자가 커밋할 때 붙인다 — commit-guard 와 같은 이유다.

### 수정 라운드는 구현 dispatch 에 `send` 한다

워커는 `worker_done` 뒤 스스로 닫히고, 닫힌 워커에 `send` 하면 Orca 가 후속 Task 로 다시 연다(Orca 1.4.247, ADR 0010). 명령은 Orca 가이드를 따른다.

1. 이전 **구현** dispatch 에 `send` 한다. 본문: `I-<n> 수정 라운드 N. 고칠 지적: index <judgment branch 의 accept> / 판정: .relay/judgments/I-<n>.jN.json / 리뷰: .relay/reviews/I-<n>.rN.json / 원본 명세: .relay/specs/I-<n>-<슬러그>.md / base: <base> / 지적마다 같은 패턴을 변경 대상 파일 전체에서 찾아 함께 고친다.`
2. 영수증을 `implementer.md` 3대로 읽는다. 다시 연 워커는 이전 세션 컨텍스트를 이어 가므로 배경을 다시 설명할 필요가 없다.

- 다시 열기가 기동 실패로 끝나면 `implementer.md` 2(예열)·3대로 **새 워커**를 `--agent antigravity`로 띄운다. **맥락은 잃는다** — 수정 지시가 판정 파일, 리뷰 파일과 원본 명세 경로를 담고 있으므로 그것으로 충분해야 한다.
- **리뷰어는 라운드마다 새 워커**로 띄운다(`reviewer.md`) — 이전 리뷰의 맥락에 끌려가지 않게. 기각한 지적이 있어도 리뷰어에게 알리지 않는다(같은 지적은 판정이 거른다). 리뷰 dispatch 에는 `send` 하지 않는다.

**구현 커밋은 (f)에서 이미 만들어져 있다.** 분기는 그 커밋을 만들지 여부가 아니라 다음 라운드를 열지를 정한다. 수정 라운드의 결과는 기존 커밋을 amend하지 않고 **새 커밋**으로 쌓는다.
