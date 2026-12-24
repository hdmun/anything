# 저장소 도구 (repo-tools.md)

**셋업**이 설치하는 **저장소 도구**의 **선언**이다. 진행 방법은 [SETUP.md](SETUP.md) 를 따른다. 도구를 확인하고 설치하는 기준은 도구가 쥔다. 자세한 내용은 그 도구의 README 에 있다.

## 기본 규칙

- **셋업은 도구의 `install.ps1` 만 실행한다.** 레지스트리·작업 스케줄러·git config 를 직접 건드리지 않는다.
  - 확인: `pwsh -NoProfile -File <위치>/install.ps1 -Check` (읽기만 하므로 계획 승인 전에 실행해도 된다)
  - 맞춤: `pwsh -NoProfile -File <위치>/install.ps1`
  - `<위치>` 는 저장소 위치 칸의 경로를 저장소 폴더 기준 절대 경로로 바꾼 것이다.
  - 출력 읽는 법은 [SETUP.md](SETUP.md) 「지킬 규칙」 4 를 따른다.
- **`할 일` 출력**: `install.ps1` 이 `할 일: …` 을 출력하면 그 줄을 그대로 끝 요약의 `할 일:` 에 옮긴다. `바꿈 (…) · 할 일: …` 처럼 다른 결과 말 뒤에 붙으면 결과 말은 첫 낱말로 정하고, `· ` 뒤의 `할 일: …` 만 끝 요약의 `할 일:` 에 옮긴다.
- **일반 권한 도구**(승격 칸이 비어 있음): 확인 단계에서 `-Check` 를 실행한다. 계획 승인 뒤 `install.ps1` 로 맞추고, 다시 `-Check` 를 실행해 그 출력으로 `바꿈`/`실패` 를 정한다(`그대로`가 나오면 `바꿈`).
- **승격 도구**(승격 칸이 `필요`): 맞춤에 관리자 권한이 필요하다. 확인은 일반 권한 도구처럼 확인 단계에서 `-Check` 를 실행한다. 일반 권한으로 판정할 근거가 없으면 `-Check` 는 `확인 못 함: …` 을 출력하고, check-all.ps1 은 이를 `승격 안에서 확인` 으로 낸다("확인 못 함" 과 구분한다).
  - `그대로`·`할 일`: 맞출 항목이 아니다. 승격 단계에 넣지 않는다. 다른 승격 항목도 없으면 UAC 를 묻지 않는다.
  - `다름`·`승격 안에서 확인`: **승격 단계**의 스크립트에 `install.ps1` 실행을 넣는다(멱등이라 상태가 맞으면 `그대로`를 출력한다). 승격 블록에서 다른 점을 `다름` 이면 그 `detail`, 아니면 `승격 안에서 확인` 으로 묻는다.
  - 승격 단계에서는 `install.ps1` 출력 한 줄을 로그 파일에 남기고, 에이전트는 그 줄로 결과 말을 정한다. `바꿈`은 로그의 줄이 `바꿈` 으로 시작할 때다.

## 목록

| 도구 | 저장소 위치 | 승격 |
|---|---|---|
| rdp-notify | `rdp-notify/` | 필요 |
| git 훅 | `.githooks/` | |
| agent-rules | `agent-rules/` | |
| agent-skills | `agent-skills/` | |
| claude-statusline | `claude-statusline/` | |
| agy-statusline | `agy-statusline/` | |
| codex-statusline | `codex-statusline/` | |

## rdp-notify

- 일반 권한 `-Check` 는 관리자 실행이 남긴 **등록 흔적**으로 판정한다. 흔적이 없으면(흔적이 생기기 전에 등록한 PC 포함) `승격 안에서 확인` 이라 승격 단계에서 한 번 확인하고, 그때 흔적이 생겨 다음 셋업부터는 UAC 를 묻지 않는다. 흔적의 위치·형식·한계는 [../rdp-notify/README.md](../rdp-notify/README.md) 「등록 흔적」에 있다.
- 설정 파일(env)이 없으면 `할 일` 을 출력한다. 작업을 등록했거나(`바꿈`) 작업이 다르면(`다름`) 그 결과 말 뒤에 `· 할 일: …` 을 붙여 한 줄로 낸다. env 파일은 사람이 만든다([../rdp-notify/README.md](../rdp-notify/README.md)).

## agent-rules

- 사용자 전역 규칙 파일(`~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.gemini/GEMINI.md`)을 만든다(**에이전트 폴더**의 예외, [CONTEXT.md](CONTEXT.md)). 생성 표시가 없는 파일이 있으면 `할 일` 을 출력한다. `-Force` 실행은 사람이 내용을 옮긴 뒤 한다([../agent-rules/README.md](../agent-rules/README.md)).

## agent-skills

- 직접 만든 스킬을 `~/.claude/skills`·`~/.agents/skills` 로 복사한다(**에이전트 폴더**의 예외). 생성 표시가 없고 내용이 다른 스킬 폴더가 있으면 `할 일` 을 출력한다. `-Force` 실행은 사람이 내용을 옮긴 뒤 한다([../agent-skills/README.md](../agent-skills/README.md)).

## statusline (claude·agy·codex)

- 각 에이전트 폴더의 statusline 설정을 저장소 스크립트로 덮어쓴다(**에이전트 폴더**의 예외). 대상과 바꾸는 키는 각 README 에 있다: [../claude-statusline/README.md](../claude-statusline/README.md), [../agy-statusline/README.md](../agy-statusline/README.md), [../codex-statusline/README.md](../codex-statusline/README.md).
- codex-statusline 은 Python 에 의존한다. [apps.md](apps.md) 의 Python 이 `실패` 면 실행하지 않고 `실패: Python 실패` 로 기록한다.
