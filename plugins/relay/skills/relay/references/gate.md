# 게이트 독립 재검증 (f)

> 이 파일은 SKILL.md의 단계 절차 중 일부다. SKILL.md의 불변식과 함께 읽는다. (게이트)

## (f) 게이트 독립 재검증

워커가 자체 루프로 게이트를 돌리지만, `worker_done` 수신 후 **진행자가 같은 게이트를 직접 다시 실행한다.**

**그 전에 워커가 직접 커밋하지 않았는지 본다.** 구현자·리뷰어는 커밋하지 않는다(역할 파일). 그런데 agy는 `git commit` 권한이 있으면 직접 커밋한다 — 그러면 트레일러 없는 커밋이 생겨 구현 라운드가 1 적게 세진다.

```bash
python "$RELAY/scripts/relay_cli.py" commit-guard --worktree <worktree> --base <base> ; echo "exit=$?"
```

- 종료코드 1이면 귀속 트레일러(`Implemented-by:`/`Reviewed-by:`)가 없는 커밋이 stderr에 나온다. **이력을 그대로 둔 채**(이력이 증거다) 워커를 `worker-keep-open` 으로 남기고 멈춤 보고 — (h).
- 리뷰 워커의 `worker_done` 뒤에도 같은 검사를 한다.

**구현 워커면 셀프 체크에 빠진 항목이 있는지 본다.** 체크리스트가 없는 저장소면 그대로 통과한다.

```bash
python "$RELAY/scripts/relay_cli.py" self-check --task I-<n> --worktree <worktree> ; echo "exit=$?"
```

- 종료코드 1이면 구현 dispatch 에 stderr 를 그대로 `send` 해 **한 번만** 돌려보낸다(방법은 `review.md` 「수정 라운드」). 라운드로 세지 않는다. 두 번째도 1이면 게이트로 가고, PR 본문 `warnings:` 에 `셀프 체크 빠짐: I-<n>` 을 적는다.
- 진행자는 빠진 항목만 본다. 적힌 내용이 맞는지는 판단하지 않는다. 통과한 결과는 명령이 워크트리 밖으로 치운다 — 리뷰어에게 넘기거나 알리지 않는다.

**게이트를 다시 돌리는 이유**

- 이유 1: 워커의 자체 보고를 신뢰하되 검증한다.
- 이유 2: 셸 명령이라 LLM 토큰을 쓰지 않는다 — 사실상 공짜다.
- 이유 3: **게이트를 통과하지 못한 코드를 리뷰 워커에게 넘기면 codex 토큰이 낭비된다.**

**이 단계는 워커에 대한 신뢰와 무관하게 매번 한다.** 셸 명령이라 LLM 비용이 0이므로, 신뢰가 쌓였다는 것은 이 단계를 뺄 근거가 되지 못한다. 비용이 0인 검증을 없애서 얻는 것은 없고, 한 번의 거짓 완료를 놓치면 그 뒤 모든 라운드가 오염된다.

게이트 명령은 repo마다 다르며 spec의 인수 조건에 명시된다.
예를 들어 Go repo라면 `go build ./... && go vet ./... && go test ./...` 이다.

**게이트는 반드시 종료코드로 판정한다.** 출력을 파이프로 넘기면 파이프라인의 마지막 명령이 종료코드를 결정하므로 앞 명령의 실패가 사라진다.

```bash
# 잘못됨 — head의 종료코드를 보게 되어 실패해도 통과로 읽힌다
go build ./... 2>&1 | head -3 && echo "OK"

# 올바름
go build ./... ; echo "build exit=$?"
go test  ./... > gate.log 2>&1 ; echo "test exit=$?"
```

**워커의 보고를 검증하려고 만든 단계가 스스로 거짓 양성을 내면 그 단계는 없느니만 못하다.**

### 측정 명령이 거짓 양성을 내지 않게 하는 세 가지

종료코드 함정 외에 거짓 양성을 내는 것이 셋 더 있다. 모두 "검증했다고 믿었는데 사실은 아무것도 검증하지 않은" 경우다.

**1. 증분 빌드 도구는 캐시를 무효화하고 돌린다.**
`tsc -b`는 `.tsbuildinfo`를 보고 최신이라고 판단하면 아무 일도 하지 않고 조용히 끝난다.

```bash
# 검증 목적이면 항상 강제 재빌드
./node_modules/.bin/tsc -b --force > tsc.log 2>&1 ; echo "exit=$?"
```

**2. 오류를 셀 때 파일 접두사 없는 줄을 놓치지 않는다.**
컴파일러는 파일에 귀속되지 않는 **설정 수준 오류**를 파일 경로 없이 출력한다(예: `error TS2688: Cannot find type definition file for 'node'.`). `grep -E "^packages/.*error TS"` 같은 패턴은 이런 줄을 통째로 건너뛴다.

```bash
# 위험 — 설정 오류가 안 잡힌다
grep -E "^packages/.*error TS" tsc.log | sort -u | wc -l

# 안전 — 파일 유무와 무관하게 센다
grep -cE "error TS[0-9]+" tsc.log
```

**3. 매니페스트가 바뀌었으면 의존성을 다시 설치하고 잰다.**
머지로 `package.json`/lockfile이 갱신되어도 체크아웃의 `node_modules`는 그대로다.

- 머지 후 검증 전에 의존성을 동기화한다.
- 새 워크트리에서는 (c) 4의 기준선 게이트(`start.md`)가 같은 일을 한다.

### 재검증이 실패하면

커밋하지 않는다. 구현 dispatch 에 `send` 해 다시 고치게 한다. 방법은 (g) 「수정 라운드」와 같다(`review.md`). 본문: `I-<n> 게이트 재검증 실패. 명령: <게이트 명령> / 종료코드: <n> / 로그 끝 20줄: <로그> / 원본 명세: .relay/specs/I-<n>-<슬러그>.md / base: <base>`.

- 게이트를 통과하지 못했으므로 구현 라운드로 세지 않는다(커밋이 없다).
- 같은 태스크에서 재검증이 두 번째로 실패하면 멈춤 보고 — (h).

### 게이트 통과 즉시 커밋한다

리뷰 결과를 기다리지 않고, 게이트가 초록이면 그 자리에서 구현자 커밋을 만든다.

- **이유**: 리뷰가 `SPEC_VIOLATION`이나 `BLOCKER`를 올려도 이미 코드는 게이트를 통과한 유효한 산출물이다. 커밋을 리뷰 결과 뒤로 미루면 에스컬레이션이 걸릴 때마다 워크트리에 커밋 안 된 변경만 남고, 사람이 diff로 확인할 수 있는 이력이 없다.
- 커밋 이후 리뷰나 사람이 수정을 요구하면 그 수정은 **새 커밋**으로 쌓는다. 기존 커밋을 amend하지 않는다 — 라운드마다 커밋이 남아야 몇 번째 라운드에서 무엇이 고쳐졌는지 `git log`로 보인다.
- 커밋 메시지에 태스크 ID와 구현자 모델을 적는다. 제목은 `feat(I-<n>): ...`, 본문 끝에 **트레일러 형식으로** `Implemented-by: agy/<모델>`.
  모델명은 추측하지 않는다. (d) `implementer.md` 3의 영수증 `launch.effective.model`을 쓴다(예: `Implemented-by: agy/gemini-3.8-flash`).
  agy 기본 모델로 띄웠으면 그 값이 `null`이다 — 그때만 최신 agy 로그의 마지막 모델 라벨을 쓴다:
  `ls -t ~/.gemini/antigravity-cli/log/cli-*.log | head -1 | xargs grep -o 'label="[^"]*"' | tail -1` (예: `label="Gemini 3.8 Flash (Medium)"` → `Implemented-by: agy/Gemini 3.8 Flash (Medium)`). 라벨이 없으면 `agy/unknown`.
  **산문(`구현: agy / ...`)이 아니라 트레일러여야 한다.** 포맷이 갈리면 `git log --format='%(trailers:key=Implemented-by)'` 같은 기계 판독이 깨지고, "`git log`만 보고 어느 단계가 무엇을 만들었는지 가린다"는 목적 자체가 무너진다.
- 이 커밋 하나로 (g)의 심각도 분기 전체가 "커밋할지 말지"가 아니라 "다음 라운드를 여는지"만 정하면 되게 바뀐다.

> 게이트가 소스를 고쳐 가며 도는 변이 테스트이면 `references/gate-mutation.md`를 Read 한다. 그 밖에는 읽지 않는다.
