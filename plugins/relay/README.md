# relay

[Orca](https://www.onorca.dev) orchestration 위에서 AI 코딩 에이전트를 역할별로 묶어 **구현 이슈 하나를 PR 까지** 옮기는 Claude Code 플러그인.

| 역할 | 실행 주체 | 하는 일 |
|---|---|---|
| 설계자 | **설계 세션** — 사람이 연 Claude Code 세션 (Opus·high) | 구현 이슈(하위 이슈 = 태스크, 5개 이하)를 쓰고 `relay:start` 로 진행자를 띄운 뒤 끝난다 |
| 진행자 | **진행자 세션** — handoff 가 이슈 워크트리에 띄우는 Claude Code 세션 (Opus·low) | Run 을 소유한다. 태스크마다 spec 스냅숏, 워커 기동, 게이트 재검증, 리뷰 분기. 모든 태스크 뒤 PR 하나 |
| 구현자 | agy (Antigravity CLI) — 진행자의 워커 | spec 을 코드로 옮기고 게이트를 통과시킨다 |
| 리뷰어 | codex — 진행자의 워커 | 커밋된 변경을 spec 과 대조해 심각도별 JSON 리포트를 낸다 |
| 판정 | 진행자의 서브에이전트 (Opus·high) | 수정 라운드를 열 지적마다 수용·기각·보류·멈춤을 정한다. 구현자의 반박과 spec 해석 질문에도 답한다 |

설계는 드물고 짧지만 판단이 무겁고, 진행은 잦고 길지만 대부분 조건 분기다. 그래서 설계 세션은 handoff 뒤 끝나고, 진행은 effort 를 낮춘 진행자 세션이 맡는다. 드문 판단(리뷰 지적, spec 해석)만 effort 가 높은 판정 서브에이전트에 맡긴다. 감독(대기·무응답·정리)은 Orca 의 깨우기와 영수증을 따르고, relay 는 그 위의 정책만 더한다([ADR 0005](docs/adr/0005-design-session-hands-off-to-coordinator.md)·[0009](docs/adr/0009-supervision-follows-orca-wake.md)). 상태는 Orca(Run/Task/Dispatch), git(브랜치·트레일러), 트래커(구현 이슈)가 소유한다.

## 준비물

1. **Orca** — `orca` CLI가 PATH에 있어야 한다. 설계 세션은 Orca 터미널 안에서 연다.
   - **Orca 스킬** `orchestration`·`orca-cli`(`~/.agents/skills/`)가 있어야 한다. Orca 설치에 들어 있다. `relay_cli.py doctor` 가 검사한다(`skill:*`).
2. **gh** — GitHub 트래커의 구현 이슈를 읽는다(`handoff-check`·`snapshot`). 인증이 안 되어 있으면 `handoff-check` 가 종료코드 2 로 멈춘다. 설치: `winget install GitHub.cli`, 인증: `gh auth login`.
3. **agy** — trust 등록은 Orca가 한다(`worker-start`가 agy를 띄우기 직전에 워크트리를 `trustedWorkspaces`에 추가). Orca는 지우지 않으므로 진행자가 PR 을 열 때 지운다.
4. **codex** — `~/.codex/config.toml`에 아래 두 키가 필요하다. 없으면 Orca가 codex 기동을 감지하지 못하거나 업데이트 프롬프트에서 멈춘다.

   ```toml
   check_for_update_on_startup = false

   [tui]
   terminal_title = ["app-name", "activity", "project-name"]
   ```

5. **Python 3.11+** — `relay_cli.py` 와 `/relay:init` 이 쓴다(표준 라이브러리의 `tomllib`). 3.10 이하면 `pip install tomli`.
6. **gitleaks** — 푸시·PR·코멘트 앞 유출 검사(`publish`)가 쓴다. 설치: `winget install Gitleaks.Gitleaks`. 없으면 `doctor` 가 `FAIL gitleaks` 다.

## 설치

`<저장소>` 는 이 저장소를 받은 폴더다(새 PC 는 `$HOME\anything`). 셋업을 돌린 PC 에서는 환경 변수 `ANYTHING_REPO` 에 이 경로가 들어 있다.

마켓플레이스 소스는 이 저장소의 **로컬 폴더**다.

```bash
claude plugin marketplace add <저장소>
claude plugin install relay@hdmun-scripts
```

설정 디렉터리를 여러 개 쓰면(`~/.claude`, 서브 계정 폴더) 각각에서 설치한다. 스킬은 넷이다: `relay`(진행자 세션), `relay:start`(설계 세션), `relay:spec`(구현 이슈 쓰기), `relay:auto-merge`(일괄 진행).

## 사용

### 1. 저장소 준비 — `/relay:init`

relay를 쓸 저장소에서 한 번 실행한다. 워커가 읽는 역할 파일과 게이트 로그 `.gitignore` 항목을 만든다.

```
/relay:init            # 없으면 생성, 있고 다르면 거부
/relay:init --check    # 쓰지 않고 드리프트만 확인 (종료코드 1 = 드리프트)
/relay:init --force    # 템플릿으로 덮어쓰기
```

| 생성물 | 정본 |
|---|---|
| `.relay/roles/implementer.md`, `.relay/roles/reviewer.md` | 플러그인 `templates/` (공유 규범) + 저장소의 `.relay/roles.json` (게이트 명령 등 고유분) |
| `.gitignore`의 `# >>> relay gate logs >>>` 블록 | `.relay/roles.json`의 `gate_logs` |

**셀프 체크** — `.relay/roles.json` 의 `self_check` 에 자주 어기는 규칙을 한 줄씩 적으면, 구현자가 완료 보고 전에 자기 diff 와 하나씩 대조해 `파일:줄` 을 남긴다. 진행자는 빠진 항목이 있는지만 본다. 키가 없으면 이 단계를 건너뛴다. 린터나 테스트로 잡을 수 있는 규칙은 여기 말고 게이트에 넣는다.

```json
"self_check": ["테스트 실패 메시지에 입력과 기대값이 있다", "새 공개 함수에 문서 주석이 있다"]
```

역할 파일은 손으로 고치지 않는다. 공유 규범은 템플릿을, 저장소 고유분은 `.relay/roles.json`을 고치고 `--force`로 다시 만든다.
워커는 `AGENTS.md`/`CLAUDE.md`의 링크를 통해서만 역할 파일에 도달하므로 링크를 걸어 둔다.

### 2. 설계 세션 — 구현 이슈를 쓰고 `relay:start`

구현 이슈를 트래커에 쓴다. 형식은 `skills/spec/references/spec-template.md` 다.

- 하위 이슈가 있으면 하위 이슈 하나가 태스크 하나(5개 이하), 트래커의 blocking 이 의존이다. 없으면 이슈 자체가 태스크다([ADR 0007](docs/adr/0007-implementation-issue-is-one-branch-one-pr.md)).
- 이슈는 쓰기 권한자(`OWNER`·`MEMBER`·`COLLABORATOR`)가 쓴다. 이슈가 spec 의 정본이고, 진행자는 태스크를 시작할 때 본문을 스냅숏으로 뜬다([ADR 0006](docs/adr/0006-implementation-issue-is-spec-canonical.md)).

그다음 "이 구현 이슈 relay 로 넘겨줘"처럼 요청한다. `relay:start` 가:

```
doctor (머신 점검) + handoff-check --issue <URL> (태스크 수·필수 절·작성자)   ← 둘 다 끝까지, FAIL 이면 띄우지 않는다
→ model coordinator
→ base-branch (기본 브랜치: .relay/roles.json 의 default_branch, 없으면 main)
→ worktree create --name I-<n>-<슬러그> --no-parent --base-branch <기본 브랜치> --agent claude   (I-<n>- 로 시작하는 워크트리가 있으면 그 이름으로 agent launch)
→ 끝
```

### 3. 진행자 세션 — 구현 이슈 하나

기동 줄 `relay: 구현 이슈 <URL> / 슬러그: <슬러그>` 로 떠서 이슈 워크트리 안에서 태스크를 차례로 돈다.

```
doctor → handoff-check(태스크 목록) → 기준선 게이트 → run-create·task-create --deps → resume(어디서부터)
태스크마다: snapshot → agy 기동(--worktree current) → 대기 → 게이트 재검증 → 구현 커밋
          → diff-guard → codex 리뷰 → review-branch → 라운드를 열 지적이 없으면 Relay-Done 트레일러, 다음 태스크
          → 있으면 판정 → 수용한 지적만 수정 라운드 (없으면 Relay-Done, 재리뷰 없음)
모든 태스크 뒤: PR 하나 (부모·하위 이슈 Closes, trust remove) → 사람에게 보고
```

**머지는 하지 않는다.** PR(경로 A) 또는 브랜치(경로 B, local-markdown)까지만 만들고, 머지는 사람이 한다.

#### 판정과 멈춤 보고

진행자는 지적이 맞는지 정하지 않고, spec 을 스스로 해석하지 않고, 이슈를 고치지 않는다([ADR 0008](docs/adr/0008-coordinator-never-edits-spec-stops-and-ends.md)·[0012](docs/adr/0012-every-round-opening-finding-is-judged.md)).

| 상황 | 처리 |
|---|---|
| `SPEC_VIOLATION`·`BLOCKER`·`MAJOR` 지적, 구현자의 반박 | 판정 서브에이전트(`model judge`)가 지적마다 정한다 → `.relay/judgments/I-<n>.jN.json` 커밋. 수용한 지적만 고친다 |
| 고치려면 spec 에 없는 결정이 필요한 지적 | 데이터 손실·보안 문제·프로세스 중단이면 멈춤 보고, 아니면 PR 본문 「사람이 정할 것」 |
| `CONVENTION`(규칙만 어긴 지적)·`MINOR` | 라운드를 열지 않는다. `CONVENTION` 은 라운드가 열리면 함께 판정한다. 남으면 PR 본문에 적는다 |
| 구현자의 spec 해석 질문 | 판정 서브에이전트가 답한다. spec 으로 답이 안 나오면 멈춤 보고 |
| 기동 실패 circuit-break, `outcome_unknown`, doctor FAIL 등 | 멈춤 보고 |
| 워커가 확인창에 멈춤(`agent_prompt_blocked`) | 사람이 그 터미널에서 직접 처리한다(자동 응답 금지). 진행자는 기다린다 |

**멈춤 보고**는 구현 이슈 코멘트로 남고 진행자 세션은 끝난다. 워커는 `worker-keep-open` 으로 남는다(증거). **재개**는 사람이 이슈를 고친 뒤 같은 이슈로 다시 `relay:start` 하는 것이다 — 같은 이슈 워크트리에서 `Relay-Done` 이 붙은 태스크를 건너뛰고, 멈춘 태스크는 스냅숏을 다시 떠 라운드를 처음부터 센다([ADR 0010](docs/adr/0010-one-issue-worktree-workers-close-themselves.md)).

## 구조

```
plugins/relay/
  .claude-plugin/plugin.json      버전
  skills/relay/SKILL.md           진행자 세션: 진입, 불변식, Orca 기본과 다른 점, 단계 목록 (절차의 정본)
  skills/relay/references/        단계별 절차(start·implementer·reviewer·gate·review·stop·finish·merge …), 리뷰·판정 JSON 스키마
  skills/start/SKILL.md           설계 세션: 두 검사, 진행자 기동 (relay:start)
  skills/start/references/        진행자 세션 기동 공유 절차 (launch)
  skills/spec/SKILL.md            구현 이슈 작성 (relay:spec)
  skills/spec/references/         spec 템플릿 (구현 이슈 본문 형식)
  skills/auto-merge/SKILL.md      일괄 진행 (relay:auto-merge)
  docs/field-notes.md             실측 사례 서사 (사람용, 스킬이 가리키지 않음)
  commands/init.md                /relay:init
  scripts/relay_cli.py            단일 진입점 (relay_cli.py <sub>)
  scripts/relaylib/               relay 정책 — 정본은 이 코드와 tests/ (ADR 0001)
  scripts/render_roles.py         하위 호환 진입점 (= relay_cli.py roles)
  templates/*.md.tmpl             역할 파일 템플릿
  tests/                          단위 테스트 (unittest, 표준 라이브러리만)
  evals/                          판단형 평가 (claude plugin eval) — SKILL.md 산문이 옳은 행동을 끌어내는가
  CONTEXT.md                      용어집 (진행자 세션, 판정 서브에이전트, 멈춤 보고, 재개 …)
  docs/adr/                       구조 결정 기록
  docs/plan.md                    진행 중인 작업 계획
```

### `relay_cli` 명령 목록

`python scripts/relay_cli.py <명령>` 으로 실행하는 서브커맨드:

- `doctor`: 머신 점검
- `handoff-check`: 기동 전 검사 (태스크 수·필수 절·작성자)
- `batch-plan`: 일괄 진행 시작 검사 (진행 목록·순서·모든 이슈 검사)
- `merge-check`: 머지 조건 검사
- `batch-report`: 일괄 진행 완료 보고 본문 생성
- `publish`: 유출 검사 후 원격에 내보내기 (`push`·`pr`·`comment`)
- `snapshot`: spec 스냅숏 커밋
- `resume`: 재개할 태스크 결정
- `base-branch`: 기본 브랜치 결정 (`.relay/roles.json` 의 `default_branch`, 없으면 `main`)
- `judgment`: 판정 검증(`validate`), 판정 뒤 분기(`branch`), 반박을 판정에 맡길지(`objection`), PR 본문에 남길 지적(`notes`)
- `diff-guard` / `commit-guard`: 변경 및 커밋 규칙 검사
- `self-check`: 구현자 셀프 체크에 빠진 항목이 있는지 검사
- `review-branch` / `validate-review`: 리뷰 리포트 검증 및 분기
- `model` / `models` / `models-init`: 모델·effort 설정
- `roles`: 역할 파일 렌더링 및 드리프트 검증
- `trust`: trustedWorkspaces 관리
- `smoke` / `warmup`: 워커 리허설 및 예열

## 플러그인 고치기

1. 이 폴더의 소스를 고친다. 설치본(`~/.claude*/plugins/cache/hdmun-scripts/relay/<version>/`)은 관리 복사본이라 직접 고치지 않는다.
   정책(분기·판정)을 바꾸면 `scripts/relaylib/` 과 `tests/` 를 함께 고친다. 테스트는 커밋 때 pre-commit hook이 돌린다(최초 1회 `git config core.hooksPath .githooks`). 직접 돌리려면:

   ```bash
   python -m unittest discover -s plugins/relay/tests
   ```

2. `SKILL.md`나 `templates/`를 바꿨으면 버전을 올리기 전에 평가를 돌린다. 케이스 14개 × 3회 × 플러그인 있음/없음 = 84회 실행이라 비용이 든다.

   ```bash
   cd plugins/relay
   claude plugin eval . --no-publish            # 기본 threshold 1.0 — 한 번이라도 어기면 종료코드 1
   ```

   실제 장애가 하나 생기면 `evals/`에 케이스를 하나 더한다. 테스트 3층의 분담: 정책 코드는 `tests/`, 산문(명령 대응·금지 행동·발동 조건)은 `evals/`, 실제 CLI 경계는 `relay_cli.py smoke`.

3. `.claude-plugin/plugin.json`의 `version`을 올린다.
4. 머지한 뒤 **main이 체크아웃된 상태에서** 설정 디렉터리마다 `claude plugin update relay`를 실행한다. 마켓플레이스 소스가 로컬 폴더라 체크아웃된 내용이 그대로 설치된다.
5. 진행 중인 relay 세션은 재시작해야 새 스킬을 읽는다.
6. 템플릿(`templates/`)이 바뀐 버전이면 relay를 쓰는 저장소마다 역할 파일을 갱신한다 — 아래 「사용 중인 저장소 갱신」.

## 사용 중인 저장소 갱신

플러그인을 업데이트해도 **저장소에 생성된 역할 파일은 그대로**다. 저장소마다 손으로 다시 렌더링해야 한다.

| 저장소 쪽 파일 | 플러그인에서 오는가 | 갱신 방법 |
|---|---|---|
| `.relay/roles/implementer.md`, `reviewer.md` | 예 (템플릿) | 아래 절차 |
| `.gitignore`의 relay 블록 | 예 (`gate_logs`) | 아래 절차가 함께 처리 |
| `.relay/roles.json` | 아니오 — 저장소 소유 | 손으로 고친다 |
| `.relay/specs/`, `.relay/reviews/` | 아니오 — 산출물 | 건드리지 않는다 |

스킬(`SKILL.md`)만 바뀐 버전이면 저장소 쪽은 할 일이 없다. 바뀐 파일은 `git log -p <이전 태그나 커밋>.. -- plugins/relay/templates` 로 확인한다.

### 절차 (저장소 하나당 약 3분)

1. **진행 중인 태스크가 없는지 확인한다.** 워커는 **워크트리 안의** 역할 파일을 읽으므로, 태스크 도중에 main을 갱신해도 그 태스크엔 반영되지 않는다. 반대로 워크트리에서 갱신하면 변경이 태스크 diff에 섞여 리뷰에서 spec 밖 변경으로 잡힌다.

   ```bash
   git -C <repo> worktree list     # main 외에 relay 이슈 워크트리(I-*)가 있으면 그 Run 이 끝난 뒤에 한다
   ```

2. **기본 브랜치에서, 작업 트리가 깨끗한 상태로** 드리프트를 확인한다.

   ```bash
   P=$(ls -d ~/.claude/plugins/cache/hdmun-scripts/relay/*/ | sort -V | tail -1)   # 설치된 최신 버전
   cd <repo>
   python "$P/scripts/relay_cli.py" roles --plugin-root "$P" --repo . --check ; echo "exit=$?"
   ```

   Claude 세션 안이라면 `/relay:init --check` 와 같다.
   1.1.x 설치본에는 `relay_cli.py`가 없다 — 그때는 `python -X utf8 "$P/scripts/render_roles.py" …`(같은 인자)를 쓴다. `-X utf8`이 없으면 Windows 파이프 출력에서 cp949 `UnicodeEncodeError`로 죽는다.

3. **결과를 읽는다.**

   | 출력 | 뜻 | 할 일 |
   |---|---|---|
   | `OK 드리프트 없음` (exit 0) | 이미 최신 | 끝 |
   | `OK 내용 동일. 스탬프만 낡음` (exit 0) | 버전 스탬프만 다름 | 선택. 맞추려면 4번 |
   | `DRIFT ...` (exit 1) | 템플릿이 바뀌었다 | diff를 읽고, 템플릿 쪽이 맞으면 4번. 저장소 쪽이 맞으면 **템플릿을 고친다**(저장소 파일을 손으로 고치지 않는다) |
   | `치환되지 않은 자리표시자: [...]` (exit 2) | 새 버전이 변수를 추가했다 | 그 키를 `.relay/roles.json`에 넣고 2번부터 다시 |
   | `필수 키가 없거나 비어 있습니다: ...` (exit 2) | 변수 파일이 불완전하다 | 그 키를 채우고 2번부터 다시 |

4. **덮어쓰고 커밋한다.**

   ```bash
   python "$P/scripts/relay_cli.py" roles --plugin-root "$P" --repo . --force
   git diff --stat                      # .relay/roles/*.md 와 .gitignore 만 바뀌어야 한다
   git add .relay/roles .gitignore
   git commit -m "chore(relay): 역할 파일 relay-roles v<버전> 반영"
   ```

5. **다음 태스크부터 적용된다.** 새 워크트리는 갱신된 main에서 분기하므로 따로 할 일이 없다.

### 현황 확인

relay를 쓰는 저장소와 각 역할 파일의 버전을 한 번에 본다.

```bash
for r in ~/repo/*/; do
  if [ -f "$r/.relay/roles.json" ]; then
    echo "$(basename "$r")  $(head -1 "$r/.relay/roles/implementer.md" | grep -o 'v[0-9.]*')"
  fi
done
```

**모델 버전은 플러그인에 적지 않는다.** 기본값은 계열(Opus, Sonnet, agy 기본 모델)이고, 실제 버전은 커밋 트레일러(`Implemented-by:`, `Reviewed-by:`)로 남는다. 새 모델이 나와도 플러그인을 고칠 필요가 없다.

## 모델·effort 설정

역할별 model·effort 는 설정 파일로 정한다. 파일은 둘이고 필드 단위로 겹친다(저장소 파일이 사용자 파일을 덮는다). 둘 다 없으면 기본 동작이다.

| 파일 | 용도 |
|---|---|
| `~/.relay/models.json` | 사용자 전역 — 계정·쿼터에 따른 개인 선호 |
| `<저장소>/.relay/models.json` | 저장소별 — 팀 통일, 또는 이 저장소만 다르게 |

```json
{
  "designer":    { "model": "opus",   "effort": "high" },
  "coordinator": { "model": "opus",   "effort": "low" },
  "implementer": { "model": "gemini-3.8-flash", "effort": "low" },
  "reviewer":    { "model": "gpt-6-luna", "effort": "high" },
  "judge":       { "model": "opus",   "effort": "high" }
}
```

| 역할 | 적용 방식 | 생략하면 |
|---|---|---|
| designer | 강제하지 못한다(사람이 연 세션). `relay_cli.py model designer` 가 `claude --model … --effort …` 를 알려 준다 | 사용자가 고른 세션 그대로 |
| coordinator | `relay:start` 가 진행자 세션을 `worktree create --agent claude --model … --effort …` 로 띄운다 | `opus` / `low` |
| implementer (agy) | 진행자가 `worker-start --agent antigravity [--model … --effort …]` 로 띄운다 | agy 기본 모델 |
| reviewer (codex) | 진행자가 `worker-start --agent codex --model … --effort …` 로 띄운다 | `model` 은 **필수**(없으면 기동 거부), `effort` 는 `high` |
| judge | 진행자가 판정 서브에이전트를 Agent 도구의 `model`·`effort` 로 띄운다. 별칭(`opus`·`sonnet`·`haiku`·`fable`)만 받는다 | `opus` / `high` |

- **리뷰어 모델은 codex 의 `~/.codex/config.toml` 과 분리돼 있다.** `config.toml` 의 `model`(평소 용도)은 읽지 않고, 사전 조건 키(`check_for_update_on_startup`, `tui.terminal_title`)만 확인한다.
- 구현자 `model` 은 `agy models` 의 기본 이름(`gemini-3.8-flash`)이다. `gemini-3.8-flash-low` 처럼 effort 가 이름에 든 모델에 `effort` 를 같이 주면 agy 가 거부하므로 doctor 와 결정기가 미리 막는다.
- 모르는 역할·필드, 허용 문자(영문·숫자·`._:/-`) 밖의 model 값, 역할별 허용 목록 밖의 effort 는 거부한다. 값이 셸 명령줄에 들어가기 때문이다.
- 확인: `python scripts/relay_cli.py models` (역할 전부 한눈에) / `python scripts/relay_cli.py doctor` (`models` 줄).

### 설정 파일 만들기 — `models-init`

역할별(`designer`·`coordinator`·`implementer`·`reviewer`·`judge`) model/effort 를 한 줄로 파일에 쓴다. 옵션은 `--<역할>-model`·`--<역할>-effort` 이다. 쓰기 전에 `agy models`, codex `models_cache.json` 과 대조해 안 되는 조합은 거부한다(종료코드 2, 아무것도 쓰지 않음).

```bash
cd <프로젝트>
python "$P/scripts/relay_cli.py" models-init \
  --reviewer-model gpt-6-luna --reviewer-effort high \
  --implementer-model gemini-3.8-flash --implementer-effort low
# wrote <프로젝트>/.relay/models.json
# 저장소 설정이다 — 팀과 공유하려면 git add .relay/models.json
```

(`P` 는 위 「1.3.0 으로 올리기」 4번의 설치 경로. 이 저장소 안에서는 `python plugins/relay/scripts/relay_cli.py …`.)

| 옵션 | 뜻 |
|---|---|
| `--repo <dir>` | 파일을 만들 프로젝트 (기본: 현재 디렉터리). 결과는 `<dir>/.relay/models.json` |
| `--user` | 프로젝트 대신 사용자 전역 `~/.relay/models.json` 에 만든다 |
| `--print` | 쓰지 않고 내용만 출력한다 (미리 보기) |
| `--force` | 이미 있어도 덮어쓴다. 없으면 기존 파일이 있을 때 거부한다 |
| `--no-verify` | agy·codex 목록 대조를 건너뛴다 (오프라인) |
| `--output <file>` | 만들 파일 경로를 직접 지정 |

넘긴 값만 파일에 들어간다. 예를 들어 `--reviewer-effort xhigh` 만 주면 `{"reviewer": {"effort": "xhigh"}}` 가 되어 모델은 사용자 전역 파일 값을 그대로 쓴다. 진행자 값(`--coordinator-model sonnet --coordinator-effort medium` 등)은 다음 handoff 부터 적용된다. 설계자 값은 안내용이다 — 사람이 연 세션의 모델은 바꾸지 못한다.

### 리뷰어(codex) 모델 고르기

리뷰어 모델은 codex 를 평소에 쓰는 모델(`~/.codex/config.toml` 의 `model`)과 **별개**다. 설정 파일에 `reviewer.model` 이 없으면 리뷰 단계가 시작되지 않는다.

1. **목록과 effort 를 본다.** codex 가 캐시해 둔 모델 목록에서 `slug` 가 `model` 값이다.

   ```bash
   python -c "
   import json,pathlib
   for m in json.loads((pathlib.Path.home()/'.codex'/'models_cache.json').read_text(encoding='utf-8'))['models']:
       if m.get('visibility')=='list': print(m['slug'], [x['effort'] for x in m['supported_reasoning_levels']])"
   # gpt-6-luna [low, medium, high, xhigh, max]
   # gpt-6-sol  [low, medium, high, xhigh, max, ultra]
   ```

2. **`~/.relay/models.json` 에 적는다.** 모델마다 지원하는 effort 가 다르다(`ultra` 는 `gpt-6-sol` 계열만).

   ```json
   { "reviewer": { "model": "gpt-6-luna", "effort": "high" } }
   ```

   | 원하는 것 | `reviewer` |
   |---|---|
   | 기본 리뷰 | `{"model": "gpt-6-luna", "effort": "high"}` |
   | 어려운 변경만 깊게 | `{"model": "gpt-6-sol", "effort": "ultra"}` |
   | effort 만 바꾸기 | `{"model": "gpt-6-luna", "effort": "medium"}` (model 은 항상 필요) |

   `effort` 를 생략하면 `high` 다. `model` 을 생략하면 기동하지 않는다.
3. **저장소마다 다르게 하려면** `<저장소>/.relay/models.json` 에 같은 형식으로 적는다. 필드 단위로 사용자 파일을 덮는다. 예를 들어 이 파일에 `{"reviewer": {"effort": "xhigh"}}` 만 있으면 모델은 사용자 파일의 것, effort 만 `xhigh` 다.
4. **확인한다.** `reviewer-model` 줄이 `OK` 여야 한다. 모델이 지원하지 않는 effort 는 `FAIL`, 목록에 없는 모델은 `WARN`(캐시가 낡았거나 사용자 정의 모델일 수 있어 막지 않는다).

   ```bash
   python scripts/relay_cli.py doctor | grep -E "codex|reviewer-model"
   # OK   codex           리뷰어 모델: gpt-6-luna / high (relay 설정 파일)
   # OK   reviewer-model  gpt-6-luna / high (codex 모델 목록에 있음)
   ```

5. **실제로 뜨는지 본다.** smoke 가 설정대로 `worker-start --agent codex --model … --effort …` 로 띄우고 `worker_done` 까지 확인한다(워커는 스스로 닫힌다).

   ```bash
   python scripts/relay_cli.py smoke --dir <저장소> --agent codex
   ```

6. **`config.toml` 에서 필요한 것은 사전 조건 키 두 개뿐**이다(위 「준비물」 3번). `model` 은 있어도 없어도 리뷰어에 영향이 없다.

리뷰 리포트 커밋의 `Reviewed-by: codex/<모델>` 트레일러는 `worker-start` 응답의 `launch.effective.model` — Orca가 실제로 띄운 모델이다.

### 구현자(agy) 모델 고르기

1. **목록을 본다.** 왼쪽 ID 가 `model` 에 쓰는 값이다.

   ```bash
   agy models
   # gemini-3.8-flash-high    Gemini 3.8 Flash (High)
   # gemini-3.8-flash-low     Gemini 3.8 Flash (Low)
   # gemini-3.1-pro-high      Gemini 3.1 Pro (High)
   # claude-sonnet-5-5-medium Claude Sonnet 5.5 (Medium)
   ```

2. **ID 끝의 `-low`/`-medium`/`-high` 를 떼고** 기본 이름을 `model` 에, 그 레벨을 `effort` 에 적는다.

   | 원하는 것 | `models.json` 의 `implementer` |
   |---|---|
   | Gemini 3.8 Flash, 낮은 effort | `{"model": "gemini-3.8-flash", "effort": "low"}` |
   | Gemini 3.1 Pro, 높은 effort | `{"model": "gemini-3.1-pro", "effort": "high"}` |
   | Claude Sonnet 5.5, 중간 effort | `{"model": "claude-sonnet-5-5", "effort": "medium"}` |
   | 모델은 agy 기본, effort 만 | **안 된다** — Orca는 `--effort` 를 `--model` 없이 받지 않는다(`human / effort_needs_model`) |
   | 전부 agy 기본 | 이 키를 지운다 |

3. **모델마다 지원하는 effort 가 다르다.** `gemini-3.1-pro` 는 `low`/`high` 만 있다. 없는 조합은 agy 가 거부하며 기동 실패 예산을 쓰므로, 적은 뒤에 반드시 `doctor` 로 확인한다.

   ```bash
   python scripts/relay_cli.py doctor | grep models
   # OK   models  설정 1개 읽음; 구현자: gemini-3.8-flash / low
   ```

4. **하지 말 것**: `"model": "gemini-3.8-flash-low"` 처럼 레벨이 붙은 ID 에 `effort` 를 같이 주기. agy 가 `conflicts with --effort` 로 거부한다. 레벨 붙은 ID 만 쓰고 `effort` 를 비우는 것은 된다.
5. **실제로 뜨는지 확인한다.** Orca 에 등록된 워크트리가 필요하다(`plugins/relay` 같은 하위 폴더는 `selector_not_found`).

   ```bash
   python scripts/relay_cli.py smoke --dir <저장소> --agent antigravity
   ```

   `"passed": true` 면 설정대로 기동되고 `worker_done` 까지 왔다는 뜻이다. 같은 저장소의 설정을 바꾸지 않고 다른 값을 시험하려면 `--user-config <임시 파일>` 을 준다.

커밋 트레일러 `Implemented-by: agy/<모델>` 은 `worker-start` 응답의 `launch.effective.model` 이다. agy 기본 모델로 띄워 그 값이 `null` 이면 agy 로그의 마지막 모델 라벨을 쓴다.

## 5.0.0 으로 올리기

5.0.0 은 리뷰 지적을 모두 판정한 뒤 수용한 것만 고친다([ADR 0012](docs/adr/0012-every-round-opening-finding-is-judged.md)). 판정 기록(`.relay/judgments/`)의 형식과 `review-branch` 의 `action` 이 바뀌어 4.x 와 섞어 쓸 수 없다.

1. **relay Run 이 하나도 떠 있지 않아야 한다.** 진행 중인 태스크는 끝낸 뒤 올린다.
2. 설정 디렉터리마다 플러그인을 갱신하고, 열려 있는 세션에서 `/reload-plugins` 를 한다(아래 4.0.0 의 2·3번과 같다).
3. **저장소마다 역할 파일을 다시 만든다** — 위 「사용 중인 저장소 갱신」. 두 역할 파일과 `.gitignore` 블록이 모두 바뀐다. 옛 역할 파일로 돌리면 구현자가 기각된 지적까지 고친다.
4. 자주 어기는 규칙이 있으면 3번 전에 `.relay/roles.json` 에 `self_check` 를 적는다. 없어도 된다.

## 4.0.0 으로 올리기 (다른 작업 경로·설정 디렉터리)

4.0.0 은 저장소 폴더 이름을 바꿨다 — `.ai/` 가 `.relay/` 가 되고, 폴더가 relay 이름을 가지므로 파일 이름의 `relay-` 접두어가 빠진다(`roles.json`, `models.json`). 하위 호환은 없다: 옛 폴더만 있는 저장소에서 `/relay:init` 은 아무것도 쓰지 않고 멈춘다. `~/.relay/` 아래 사용자 파일은 그대로다. 스킬 이름도 바뀌었다: `relay:handoff` → `relay:start`, `relay:batch`(`/relay:batch <URL>`) → `relay:auto-merge`(`/relay:auto-merge <URL>`). 둘을 나누는 기준은 자동 머지 여부다.

1. **relay Run 이 하나도 떠 있지 않아야 한다.** `orca orchestration run-list`, 그리고 `I-*` 워크트리가 없는지 본다.
2. **설정 디렉터리마다 플러그인을 갱신한다.** 마켓플레이스 소스가 로컬 폴더(`<저장소>`)라 **main 이 체크아웃된 상태**여야 한다.

   ```bash
   git -C <저장소> branch --show-current          # main 이어야 한다
   claude plugin marketplace update hdmun-scripts
   claude plugin update relay                                    # ~/.claude
   CLAUDE_CONFIG_DIR=<서브 계정 폴더> claude plugin update relay    # 서브 계정 폴더
   ```

3. **열려 있는 Claude 세션에서 `/reload-plugins`.**
4. **저장소마다 설정 파일을 옮긴다.** 둘째·셋째 줄은 그 파일이 있을 때만.

   ```bash
   git mv .ai/relay-roles.json .relay/roles.json
   git mv .ai/relay-models.json .relay/models.json
   git mv .ai/leak-allow.toml .relay/leak-allow.toml
   ```

5. **역할 파일을 새 폴더에 다시 만든다.** `/relay:init --force` 를 돌린 뒤 옛 역할 파일을 지운다.

   ```bash
   git rm -r .ai/roles
   ```

6. **`AGENTS.md`/`CLAUDE.md` 의 역할 파일 링크를 `.relay/roles/` 로 고친다.**
7. **커밋한다.** 옛 `.ai/` 아래 spec 스냅숏·리뷰 리포트는 옮기지 않는다(기록이다).

## 알려진 한계

- 실전으로 아직 검증하지 못한 동작이 있다 — `--worktree current` 워커 기동, 닫힌 구현 워커에 `send` 해 수정 라운드 다시 열기, 판정 서브에이전트, 재개. 첫 실전 Run(poker-server #45 Ante)에서 확인한다. 목록은 [docs/plan.md](docs/plan.md)의 「미검증」에 있다.
- 진행자 한 명이 이슈의 태스크를 모두 돌아 컨텍스트가 쌓인다. 그래서 태스크는 5개 이하다. 문제로 측정되면 연쇄 핸드오프를 다시 본다(ADR 0005).
- 실행은 순차다. DAG(`--deps`)는 처음부터 정의하되 병렬 전환은 연속 5개 태스크가 멈춤 보고 없이 통과한 뒤에 한다.
- Windows + Git Bash 기준으로 작성됐다. `/`로 시작하는 인자는 `MSYS_NO_PATHCONV=1`이 필요하다.

## 참고

- 용어: [CONTEXT.md](CONTEXT.md)
- 정책은 코드, orca 사용법은 Orca 가이드가 정본인 이유: [ADR 0001](docs/adr/0001-policy-in-code.md)·[ADR 0003](docs/adr/0003-delegate-launch-to-orca.md)
- 설계 세션이 handoff 하고 끝나는 이유: [ADR 0005](docs/adr/0005-design-session-hands-off-to-coordinator.md). 감독을 Orca 에 맡기는 이유: [ADR 0009](docs/adr/0009-supervision-follows-orca-wake.md)
- Orca 가이드: Orca 스킬 `orchestration`·`orca-cli` 가 버전에 맞는 가이드를 불러온다
