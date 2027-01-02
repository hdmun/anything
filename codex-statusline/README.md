# Codex statusline

Codex CLI의 custom MCP statusline이다. `claude-statusline` 구현과 `agy-statusline/PROMPT.md`의 표시 방식을 참고했다. 외부 의존성 없이 Node.js 24+ 로 `statusline.mjs` 를 실행한다. 같은 출력을 내는 `statusline.py`(Python 3)는 참고·폴백용으로 남겨 둔다. 한쪽을 고치면 다른 쪽도 맞춘다. 컨텍스트 사용률이 없거나 `null`이면 `🧠 ░░░░░░░░░░ 0%`를 표시한다. 나머지 없는 값은 생략한다.

```text
🤖 GPT-6 (high) | 📁 anything | 🧠 ██████░░░░ 62% | 124k/200k | ⏳ codex 5h 30% (🔄 2h9m)  7d 10% | 💰 $1.23
```

| 기존 항목 | Codex 대응 |
| --- | --- |
| 모델·effort·폴더명 | `thread.model.display_name`, `reasoning_level`, `workspace.cwd` |
| 컨텍스트 게이지·토큰 | `thread.usage.context`의 `used_percentage`, `used_tokens`, `context_window_size` |
| 한도 쓴 %·리셋 | `account.rate_limits`의 primary/secondary window, 실제 이름·기간 표시 |
| 비용 | `thread.usage.cost.total_cost_usd` |
| Git 브랜치·변경 표시, 실행 시간, recap | 스냅샷에 없음: 생략 |

위 예시는 넓은 터미널에서 모델/폴더 그룹과 사용량 그룹을 같은 줄에 표시한 것이다.

게이지는 10칸이며 사용률 50% 미만은 초록, 80% 미만은 노랑, 그 이상은 빨강이다. 한도도 쓴 %(`used_percent`)를 보이고 같은 기준으로 색을 고른다. ANSI 대신 UI tree 색상을 사용한다. 모델명은 굵게, effort·토큰·리셋 시간·빈 게이지·구분자는 `status-metadata` 색상으로 표시한다. UI schema에 dim 속성이 없어 보조 색상으로 구별한다. 한도는 이름과 모래시계를 묶음마다 한 번만 표시하며, 기간은 `5h`·`7d`로 줄인다. 복수 한도는 각각 이름을 유지한다.

타입 정의에 수직 레이아웃이 없어 고정 두 줄을 보장하지 않는다. 바깥 `row(gap=1, wrap=wrap)` 아래 모델/폴더 `row(gap=1, wrap=nowrap)`와 사용량 `row(gap=1, wrap=wrap)`를 둔다. 렌더러가 각 항목의 가장자리 공백을 제거하므로 구분자 텍스트는 `|`만 두고 `gap=1`로 좌우 한 칸을 확보한다. 두 그룹이 모두 있을 때만 그룹 사이에도 구분자를 넣는다. 모델과 폴더가 모두 없으면 사용량 앞에 구분자를 넣지 않는다. 좁은 터미널에서는 자동 줄바꿈한다. 별도 git 명령이나 transcript 탐색은 하지 않는다.

공식 `create-statusline` 스킬의 `assets/statusline.py` starter를 재사용해 `statusline.py` 를 만들었고, `statusline.mjs` 는 그것을 옮긴 것이다. 매 `resources/read` 요청의 스냅샷을 사용하므로 스레드별 상태를 저장하지 않는다. 예외는 계정 한도 하나다. `account.rate_limits` 는 세션 첫 응답 전 등에는 스냅샷에 없으므로, 받을 때마다(값이 바뀌었을 때만) 저장해 두고 없을 때 마지막 값을 보인다. 리셋 시각이 지난 창은 0%, 리셋 시간 없음으로 보인다. 캐시: `CODEX_HOME`(MCP 프로세스에 없으면 설치 위치 `<CODEX_HOME>/statusline/` 의 상위, 그것도 아니면 `~/.codex`)의 `statusline-rate-limits.json`. 읽기·쓰기 실패는 무시한다.

## 설치

```powershell
pwsh -NoProfile -File codex-statusline/install.ps1 -Check   # 먼저 보기 (아무것도 쓰지 않는다)
pwsh -NoProfile -File codex-statusline/install.ps1
```

대상은 `~/.codex` 와 `~/.agent-accounts/codex/*` 다(각자 `CODEX_HOME`). 폴더가 없으면 건너뛴다. 폴더마다 아래를 맞춘다.

- `statusline.mjs` 를 `<CODEX_HOME>/statusline/statusline.mjs` 로 복사한다. 워크트리를 지워도 복사본은 남는다.
- `config.toml` 에 키 세 개를 둔다. 같은 키에 다른 값이 있으면 덮어쓴다. 다른 키·주석·줄바꿈은 그대로 둔다.

```toml
[features]
tui_extensions_statusline = true

[mcp_servers.codex-statusline]
command = "<node 실행 파일>"
args = ["<CODEX_HOME>/statusline/statusline.mjs"]

[tui]
status_line_provider = { server = "codex-statusline", tool = "statusline" }
```

- `<node 실행 파일>` 은 `node` 의 `process.execPath` 다. Node.js 를 실행하지 못하면 `실패: …` 를 출력하고 아무것도 쓰지 않는다. `-Node <명령>` 으로 다른 명령을 줄 수 있다.
- `node` 는 물려받은 PATH 뒤에 레지스트리의 시스템·사용자 PATH 를 더해서 찾는다. 방금 설치한 Node.js 도 찾기 위해서다. 후보를 앞에서부터 실행해 보고 처음 성공한 것을 쓴다. 넓힌 PATH 는 스크립트가 끝나면 되돌린다.
- 예전 Python 판이 설치된 폴더에서는 `command`·`args` 를 Node.js 값으로 바꾼다. 예전 복사본 `<CODEX_HOME>/statusline/statusline.py` 는 지우지 않는다. 더는 쓰이지 않으므로 손으로 지워도 된다.
- 처음 설치한 뒤에는 TUI 를 재시작하고 새 대화에서 상태 줄이 나오는지 한 번 확인한다. 다른 스레드로 전환해 모델·경로·사용률이 해당 스레드를 따르는지도 본다.

셋업은 이 도구를 설치하지 않는다. 사람이 `pwsh -NoProfile -File codex-statusline/install.ps1`(먼저 보려면 `-Check`)을 직접 실행한다.

출력은 한 줄이다: `그대로` / `다름 (<파일>, …)`(`-Check`) / `바꿈 (<파일>, …)` / `실패: …`. 여러 파일이면 `실패` 가 먼저 보인다.

실패로 기본 footer가 나오면 F2에서 오류를 확인한다. 오류나 timeout은 polling을 멈추므로 `/statusline` → **Choose a status line provider** 에서 다시 선택한다. 파일을 갱신한 뒤에는 stdio 프로세스를 재시작한다.

## 검증

```powershell
python codex-statusline/self_check.py                                   # statusline.mjs
python codex-statusline/self_check.py codex-statusline/statusline.py    # 폴백용 Python 판
python codex-statusline/self_check.py "$env:USERPROFILE/.codex/statusline/statusline.mjs"
codex mcp get codex-statusline
```

`self_check.py` 는 Python 으로 돌리고, 확장자가 `.mjs` 면 `node` 로, `.py` 면 그 Python 으로 대상을 실행한다.

검증은 실제 stdio 프로세스에서 초기화·도구 광고·대표 스냅샷·그룹 구성과 색상/강조·그룹 사이 구분자와 좌우 한 칸·모델/폴더 누락 시 선행 구분자 없음·사용률 0/null 및 percentage/context/usage/thread 누락·optional 누락·연속 스레드 변경·잘못된 URI·한도 캐시(리셋 지남, 깨진 파일 포함)·복수 한도를 확인하고 대표 렌더 트리와 텍스트를 출력한다. 캐시는 임시 `CODEX_HOME` 에 쓴다. 실제 TUI 표시는 위 선택 절차를 거쳐 별도로 확인한다.
