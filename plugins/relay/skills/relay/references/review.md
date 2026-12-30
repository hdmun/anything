# 리뷰 결과 처리 (g)

> 이 파일은 SKILL.md의 단계 절차 중 일부다. SKILL.md의 불변식과 함께 읽는다. (리뷰 분기)

리뷰어는 `.relay/reviews/I-<n>.rN.json`(`N`은 리뷰 라운드 번호, 1부터)을 쓰고 `worker_done`의 `--report-path`로 경로를 넘긴다.

**라운드마다 파일을 따로 남기는 이유는 (h)의 카운터 때문이다.** 라운드 수를 진행자의 컨텍스트에 들고 있지 않는다 — 재개한 진행자도 같은 수를 센다. `<base>` 이후에 추가된 리포트 파일 개수가 곧 리뷰 라운드 수이고(`review-branch` 가 센다), git에 남아 세션과 무관하게 유지된다. 파일 번호 `N` 은 라운드 수와 별개로 이어 간다.

`worker_done`을 받으면 **판정을 스크립트에 맡긴다.** 검증·심각도 분기가 한 번에 나온다.

```bash
python "$RELAY/scripts/relay_cli.py" review-branch --task I-<n> --worktree <worktree> --base <base>
# {"action": "fix_round", "report": ".../I-<n>.r1.json", "review_rounds": 1, "impl_rounds": 1, "round": 2, "severities": ["MAJOR"]}
```

| `action` | 할 일 |
|---|---|
| `rewrite` | 리포트가 `references/review-schema.json`을 어겼다. `errors`를 리뷰어에게 그대로 보내 재작성을 요구한다 — 비용은 리뷰 1회 재실행뿐. **리포트를 커밋하지 않는다** |
| `success` | 리포트를 커밋하고 이 태스크를 끝낸다 — 다음 태스크로 (c), 모두 끝났으면 PR (i). `CONVENTION`·`MINOR`만 있어도 여기로 온다 (수정을 요구하지 않는다 — 핑퐁 방지) |
| `fix_round` | 리포트를 커밋하고 아래 「수정 라운드」. `round`가 다음 리뷰 라운드 번호다 |
| `escalate` | 리포트를 커밋하고 판정 서브에이전트에 맡긴다 — (h). `reason`이 판정의 사유다 |

판정 규칙(심각도 우선순위, 반복 지적 비교)의 정본은 `scripts/relaylib/review.py`와 그 테스트다. 여기서 다시 계산하지 않는다.
**왜 이렇게 나누는가**: `SPEC_VIOLATION`은 진행 루프(low effort)가 판단하지 않는다 — spec 안에서는 판정 서브에이전트가 판정하고, spec 이 틀렸으면 멈춘다(ADR 0008). 같은 지적이 직전 라운드에 이어 또 나오면 구현자로는 못 고친다는 뜻이다.

리뷰 리포트 커밋은 아래 형식을 따른다. 구현 커밋의 `Implemented-by:`와 짝이다.

```
review(I-<n>): rN <verdict>

Reviewed-by: codex/<리뷰 워커 영수증의 launch.effective.model>
Relay-Done: I-<n>          ← `success` 일 때만. 진행자가 붙인다
```

**`Relay-Done: I-<n>` 은 재개의 근거다**(ADR 0010). `relay_cli resume` 이 이 트레일러로 끝난 태스크를 건너뛴다. 빠뜨리면 재개 때 그 태스크를 다시 돈다. 워커가 아니라 진행자가 커밋할 때 붙인다 — commit-guard 와 같은 이유다.

### 수정 라운드는 구현 dispatch 에 `send` 한다

워커는 `worker_done` 뒤 스스로 닫히고, 닫힌 워커에 `send` 하면 Orca 가 후속 Task 로 다시 연다(Orca 1.4.247, ADR 0010). 명령은 Orca 가이드를 따른다.

1. 이전 **구현** dispatch 에 `send` 한다. 본문: `I-<n> 수정 라운드 N. 리뷰: .relay/reviews/I-<n>.rN.json / 원본 명세: .relay/specs/I-<n>-<슬러그>.md / base: <base> / 지적마다 같은 패턴을 변경 대상 파일 전체에서 찾아 함께 고친다.`
2. 영수증을 `implementer.md` 3대로 읽는다. 다시 연 워커는 이전 세션 컨텍스트를 이어 가므로 배경을 다시 설명할 필요가 없다.

- 다시 열기가 기동 실패로 끝나면 `implementer.md` 2(예열)·3대로 **새 워커**를 `--agent antigravity`로 띄운다. **맥락은 잃는다** — 수정 지시가 리뷰 파일과 원본 명세 경로를 담고 있으므로 그것으로 충분해야 한다.
- **리뷰어는 라운드마다 새 워커**로 띄운다(`reviewer.md`) — 이전 리뷰의 맥락에 끌려가지 않게. 리뷰 dispatch 에는 `send` 하지 않는다.

**구현 커밋은 (f)에서 이미 만들어져 있다.** 분기는 그 커밋을 만들지 여부가 아니라 다음 라운드를 열지를 정한다. 수정 라운드의 결과는 기존 커밋을 amend하지 않고 **새 커밋**으로 쌓는다.
