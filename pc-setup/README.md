# pc-setup

Windows 11 집 PC 를 **선언**대로(앱·외부 스킬·설정 파일·Windows 설정·저장소 도구) 맞추는 **셋업** 도구다. **개발툴**은 기본으로 확인만 하고, 사람이 **계획**에서 고른 것만 설치한다. 고르지 않은 없는 개발툴은 설치 안내를 `할 일` 로 알린다. 셋업은 에이전트 CLI(Claude Code·agy·Codex)가 [SETUP.md](SETUP.md) 를 읽고 진행한다. 여러 번 돌려도 결과가 같고(멱등), 선언에 없는 것은 보지도 알리지도 지우지도 않는다. 용어는 [CONTEXT.md](CONTEXT.md) 를 따른다.

## 새 PC

새로 설치한 Windows 11 의 **일반 권한** Windows PowerShell 창에서 아래 한 줄을 실행한다.

```powershell
irm https://raw.githubusercontent.com/hdmun/anything/main/pc-setup/bootstrap.ps1 | iex
```

- **부트스트랩**은 winget·Git·pwsh·에이전트 CLI 하나를 준비하고 저장소를 받는다. 이미 있는 것은 그대로 둔다.
- Git 은 winget `Git.Git`(Git for Windows, Git Bash 포함)으로 넣는다. winget 목록에 `Git.Git` 이 없으면 `git` 명령이 있어도(예: 옛 부트스트랩이 `%LOCALAPPDATA%\Programs\Git` 에 넣은 Git) 설치한다. 옛 Git 정리는 셋업이 `할 일` 로 알린다.
- 부트스트랩은 스스로 승격하지 않는다. 다만 Git 을 설치할 때 Git for Windows 설치 프로그램이 UAC 를 한 번 띄운다(winget 매니페스트의 `ElevationRequirement: elevatesSelf`. 모든 사용자용으로 설치된다). Git 이 이미 있으면 띄우지 않는다. 셋업은 관리자 권한이 필요한 항목이 있을 때 최대 1회 띄운다. 관리자 창에서 실행하면 멈춘다.
- 저장소는 `$HOME\anything` 에 받는다.
- 에이전트는 기본이 `claude` 다. `-Agent agy` 나 `-Agent codex` 로 고를 수 있다(아래 브랜치 형식처럼 인자를 넘긴다).
- 부트스트랩은 끝에 두 줄을 출력한다. 사람이 그대로 쳐서 셋업을 시작한다.

  ```powershell
  cd $HOME\anything\pc-setup
  claude --dangerously-skip-permissions "SETUP.md 를 읽고 셋업해"
  ```

  두 번째 줄은 고른 에이전트의 자동 승인 플래그를 붙인 명령이다.
- 끝 요약에 `할 일: 재부팅 뒤 셋업을 다시 실행` 이 나오면 재부팅한 뒤 `pc-setup` 폴더에서 같은 에이전트 명령을 다시 실행한다.
- 다른 브랜치를 쓸 때는 [bootstrap.ps1](bootstrap.ps1) 이 정한 형식을 쓴다.

  ```powershell
  & ([scriptblock]::Create((irm https://raw.githubusercontent.com/hdmun/anything/<branch>/pc-setup/bootstrap.ps1))) -Branch <branch>
  ```

## 손으로 할 일

셋업이 끝난 뒤 사람이 손으로 하는 일이다.

### 비밀값

- [ ] SSH 키와 `~/.ssh/config`(내용이 개인값이라 저장소에 두지 않는다), 각종 토큰을 챙겨 넣는다.
- [ ] `gh auth login` 으로 GitHub CLI 에 로그인한다.

### 작업 저장소

- [ ] 작업 저장소들을 clone 한다.

### 에이전트 폴더

셋업은 **에이전트 폴더**를 건드리지 않는다. 뜻과 예외는 [CONTEXT.md](CONTEXT.md) 에 있다([에이전트 설정 디렉터리 경계 정하기](https://github.com/hdmun/anything/issues/64)).

- [ ] agent-accounts: `$PROFILE` 에 dot-source 한 줄을 넣는다 → [agent-accounts/README.md](../agent-accounts/README.md)
- [ ] 전역 규칙(agent-rules) → [agent-rules/README.md](../agent-rules/README.md)
- [ ] 직접 만든 스킬(agent-skills) → [agent-skills/README.md](../agent-skills/README.md)
- [ ] relay 플러그인: 설정 폴더마다 마켓플레이스 추가와 설치를 실행한다 → [plugins/relay/README.md](../plugins/relay/README.md)
- [ ] Codex `~/.codex/config.toml`: relay 사전 조건 키 두 개(`check_for_update_on_startup = false`, `[tui] terminal_title`)는 [plugins/relay/README.md](../plugins/relay/README.md) 에 적힌 값을 따른다.
- [ ] statusline: 셋업이 저장소 도구로 맞춘다(에이전트 폴더의 예외). Codex 는 처음 한 번 TUI 를 재시작해 상태 줄이 나오는지 본다 → [codex-statusline/README.md](../codex-statusline/README.md)
- [ ] 외부 스킬의 Claude 플러그인: 셋업이 설치한다. 셋업이 끝 요약의 `할 일` 로 남긴 대화 안 단계(`/output-style fluent-korean:fluent-korean`·`/pstack:setup-pstack`)를 그 Claude 폴더의 Claude Code 에서 실행한다 → [external-skills.md](external-skills.md)
- [ ] im-not-ai 의 Codex 판: npx 가 넣는 판은 Claude 용이라 셋업이 Codex 에는 넣지 않는다. im-not-ai 저장소를 clone 한 폴더의 Git Bash 에서 `./install.sh --codex-only --copy` 를 실행한다(`~/.codex/skills/humanize-korean` 에 Codex 전용 판이 들어간다. `--copy` 는 심볼릭 링크 대신 복사해서 clone 폴더를 지워도 남긴다) → [im-not-ai INSTALL.md](https://github.com/epoko77-ai/im-not-ai/blob/main/INSTALL.md)
- [ ] 그 밖의 내용(선언에 없는 플러그인·`settings.json` 의 나머지 키·agy 폴더)은 그 PC 에서 손으로 맞춘다.

### Flutter

- [ ] Android Studio 를 처음 실행해 Android SDK 를 설치하고 `flutter doctor --android-licenses` 를 실행한다([런타임 버전 관리 방식 정하기](https://github.com/hdmun/anything/issues/62)).

### VS Code

- [ ] Settings Sync 에 로그인해 설정과 확장을 맞춘다([설정 파일 관리 방식 정하기: symlink·복사](https://github.com/hdmun/anything/issues/45)).

### 셋업이 알린 할 일

- [ ] 셋업이 대화에 남긴 끝 요약의 `할 일` 항목(예: [rdp-notify/README.md](../rdp-notify/README.md) 의 env 파일 작성, NVIDIA 드라이버, 없는 개발툴의 설치 안내)을 처리한다.

## 이미 셋업한 PC

이미 열린 에이전트 세션이 원래 저장소 폴더(워크트리 아님)에 있으면 거기에 `pc-setup/SETUP.md 를 읽고 셋업해` 라고 친다. 그 세션이 이어서 셋업한다. 없으면 `<저장소>\pc-setup` 폴더에서 에이전트를 띄우고 `SETUP.md 를 읽고 셋업해` 라고 친다. 어느 권한 모드로 열어도 된다. 자동 승인 모드가 아니면 에이전트 도구가 명령마다 묻는다.

- 셋업은 맞출 항목을 하나씩 묻는다(`맞춤 · 빼기 · 중단`). 나머지를 한 번에 하려면 `진행` 이라고 답한다. 승격 항목도 하나씩 묻고, 답을 모두 받은 뒤 UAC 를 한 번만 띄운다 → [SETUP.md](SETUP.md) 「하나씩 진행」
- 확인만 하려면 첫 질문에서 `중단` 이라고 답한다. 끝 요약으로 상태를 보인다.
- 없는 개발툴은 첫 질문에서 고른다. 시작 줄에 `개발툴: <분류나 이름>` 을 붙여도 된다 → [SETUP.md](SETUP.md) 「개발툴 고르기」
- 이 PC 에서만 뺀 항목·버전 선택·고른 개발툴은 셋업 끝에 저장할지 묻고, 저장하면 `~/.config/pc-setup/choices.json`(**PC 로컬 선택 파일**)에 남아 다음 실행부터 다시 묻지 않는다. 되돌리려면 시작 줄에 붙이거나(`SETUP.md 를 읽고 셋업해. VS Code 다시 묻기`) 질문에 `<항목> 다시 묻기` 라고 답한다 → [SETUP.md](SETUP.md) 「PC 로컬 선택 파일」
- 셋업이 끝난 뒤 `다음` 이라고 답하면 다음에 할 수 있는 일 메뉴(개발툴 설치, 남은 맞춤 다시 하기, 손으로 할 일 돕기)를 보이고 고른 일을 이어서 한다 → [SETUP.md](SETUP.md) 「8. 다음에 할 수 있는 일」
- 결과 말의 뜻은 [SETUP.md](SETUP.md) 「결과 말」에 있다.
- 앱 업그레이드는 셋업 밖에서 한다(`winget upgrade`, `scoop update`, `pnpm update -g`, 앱 자체 업데이트).

## 선언

선언 파일 목록과 셋업이 읽는 순서는 [SETUP.md](SETUP.md) 「선언」에 있다.

| 폴더 | 담는 것 |
|---|---|
| `tools/` | PATH 추가·설정 파일 연결 스크립트, 전체 확인 스크립트(`check-all.ps1`), PC 로컬 선택 파일 쓰기 스크립트(`set-choice.ps1`) |
| `config/` | 설정 파일 정본 |

선언에 앱을 더하려면 [apps.md](apps.md) 표에, 개발툴을 더하려면 [dev-tools.md](dev-tools.md) 의 분류 표에 한 줄을 추가한다(URL·경로는 적지 않는다). 선언에서 항목을 빼도 이미 설치된 앱이나 설정은 PC 에서 지워지지 않는다.

## 검증

| 대상 | 방법 |
|---|---|
| 단위 테스트 | `Invoke-Pester -Path pc-setup/tests -CI` (Pester 6 이상은 [apps.md](apps.md) 의 기반 도구라 셋업이 현재 사용자 범위에 설치한다) |
| 멱등 확인 | 이미 셋업한 PC 에서 셋업을 두 번 돌리고, 두 번째 요약이 `바꿈` 0·`실패` 0 인지 본다 |
| 확인 결과가 같은지 | 같은 PC 에서 `pwsh -NoProfile -File pc-setup/tools/check-all.ps1` 을 두 번 돌려 출력이 같은지 본다 |
