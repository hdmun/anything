# pc-setup

Windows 11 집 PC 를 저장소의 선언대로 맞추는 셋업 스킬이다. 에이전트(Claude Code·Codex·agy)가 [SKILL.md](SKILL.md) 를 읽고 진행한다. 여러 번 돌려도 결과가 같다.

## 새 PC

1. **일반 권한** Windows PowerShell 창에서 실행한다.

   ```powershell
   irm https://raw.githubusercontent.com/hdmun/anything/main/.claude/skills/pc-setup/bootstrap.ps1 | iex
   ```

   winget·Git·pwsh·에이전트 하나를 준비하고 저장소를 `$HOME\anything` 에 받는다. Git 을 설치할 때 UAC 가 한 번 뜬다.

2. 끝에 나온 두 줄을 그대로 친다.

   ```powershell
   cd $HOME\anything
   claude --dangerously-skip-permissions "pc-setup 스킬로 셋업해"
   ```

3. 셋업이 끝나면 아래 「손으로 할 일」을 한다.

다른 에이전트나 브랜치를 쓸 때:

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/hdmun/anything/<branch>/.claude/skills/pc-setup/bootstrap.ps1))) -Branch <branch> -Agent agy
```

## 이미 셋업한 PC

원래 저장소 폴더(워크트리 아님)에서 연 에이전트에게 말한다.

| 하고 싶은 일 | 하는 말 |
|---|---|
| 맞추기 | `/pc-setup` 또는 "셋업해" |
| 상태만 보기 | `/pc-setup 확인` 또는 "셋업 상태 확인해" |
| 남은 항목을 한 번에 맞추기 | `진행` |
| 멈추기 | `중단` |
| 개발툴을 미리 고르기 | "셋업해. 개발툴: <분류나 이름>" |
| 저장한 선택 되돌리기 | "셋업해. Orca 다시 묻기" |

- 이 PC 의 선택은 `~/.config/pc-setup/choices.json` 에 저장된다.
- 앱 업그레이드는 셋업이 하지 않는다. `winget upgrade` 등으로 직접 한다.
- 셋업 폴더가 `pc-setup/` 에서 이곳으로 옮겨져, 그 전에 셋업한 PC 는 `~/.gitconfig` 의 include 가 끊긴다. 셋업을 한 번 다시 돌리면 고쳐진다.
- 셋업은 선언에서 빠진 스킬을 지우지 않는다. 옛 선언으로 mattpocock skills 전체를 설치한 PC 에서는 `npx skills list -g` 로 보고 `npx skills remove -g <이름> ...` 로 직접 지운다. 서브 계정 창에서는 `CLAUDE_CONFIG_DIR` 를 먼저 뺀다. 서브 Claude 폴더의 `skills/<이름>` 링크는 남으므로 함께 지운다.
- pstack 은 플러그인에서 npx 설치로 바뀌었다. 끝 요약에 `pstack@cursor-plugins` 제거가 나오면 그 Claude 폴더에서 플러그인을 지운다.

## 손으로 할 일

셋업 끝 요약의 `할 일` 과 아래를 한다.

### 계정과 비밀값

- [ ] SSH 키, `~/.ssh/config`, 각종 토큰을 넣는다.
- [ ] `gh auth login` 으로 GitHub CLI 에 로그인한다.
- [ ] 작업 저장소들을 clone 한다.

### 저장소 도구

원래 저장소 폴더에서 필요한 것만 실행한다. 먼저 보려면 `-Check` 를 붙인다.

- [ ] rdp-notify: env 파일을 만든 뒤([README](../../../rdp-notify/README.md) 설치 1~2번) **관리자 창**에서 `pwsh -NoProfile -File rdp-notify/install.ps1`
- [ ] git 훅: `pwsh -NoProfile -File .githooks/install.ps1`
- [ ] 전역 규칙: `pwsh -NoProfile -File agent-rules/install.ps1` ([README](../../../agent-rules/README.md))
- [ ] 직접 만든 스킬: `pwsh -NoProfile -File agent-skills/install.ps1` ([README](../../../agent-skills/README.md))
- [ ] Claude Code statusline: `pwsh -NoProfile -File claude-statusline/install.ps1` ([README](../../../claude-statusline/README.md))
- [ ] agy statusline: `pwsh -NoProfile -File agy-statusline/install.ps1` ([README](../../../agy-statusline/README.md))
- [ ] Codex statusline: `pwsh -NoProfile -File codex-statusline/install.ps1` 뒤 TUI 재시작 ([README](../../../codex-statusline/README.md))

### 에이전트

- [ ] agent-accounts: `$PROFILE` 에 dot-source 한 줄을 넣는다 ([README](../../../agent-accounts/README.md))
- [ ] relay 플러그인: 설정 폴더마다 설치하고, `~/.codex/config.toml` 의 사전 조건 키 두 개를 맞춘다 ([README](../../../plugins/relay/README.md))
- [ ] im-not-ai 의 Codex 판: im-not-ai 저장소를 clone 한 폴더의 Git Bash 에서 `./install.sh --codex-only --copy` ([INSTALL.md](https://github.com/epoko77-ai/im-not-ai/blob/main/INSTALL.md))
- [ ] 선언에 없는 플러그인과 `settings.json` 의 나머지 키를 맞춘다.

### Windows Terminal

- [ ] 설정의 기본값 프로필에서 글꼴을 `D2Coding` 으로 고른다.
- [ ] 에이전트 CLI 에서 `Shift+Enter` 로 줄을 바꾸도록, 그 키에 Esc 다음 Enter 를 보내는 "입력 보내기" 동작을 등록한다.

## 고치기

- 앱·외부 스킬·설정 파일·Windows 설정은 [declarations.md](declarations.md), 개발툴은 [dev-tools.md](dev-tools.md) 의 표에 한 줄을 더하거나 뺀다. 개발툴에는 이 저장소가 쓰는 것만 둔다. 줄을 빼도 PC 에 설치된 것은 지워지지 않는다.
- 저장소의 Pester 테스트를 모두 돌린다(Pester 6 이상, 저장소 맨 위 폴더에서):

  ```powershell
  Invoke-Pester -Path (git ls-files '*.Tests.ps1') -CI
  ```
