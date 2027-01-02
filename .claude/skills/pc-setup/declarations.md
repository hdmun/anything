# 선언

셋업이 맞추는 Windows 설정·앱·외부 스킬·설정 파일의 목록이다. 개발툴은 [dev-tools.md](dev-tools.md) 에 있다. 진행 방법은 [SKILL.md](SKILL.md) 를 따른다.

- `tools/check-all.ps1` 이 `## <분류>` 절의 표를 읽는다. 절 제목과 칸 이름은 스크립트와 함께 바꾼다. 확인 기준도 스크립트에 있다.
- 승격 칸이 `필요` 인 항목과 범위가 `machine` 인 winget 앱은 승격 항목이다.
- 다운로드 URL 은 적지 않는다. 셋업할 때 공식 문서에서 찾는다.

## Windows 설정

레지스트리 값과 명령은 공식 문서(Microsoft Learn)에서 찾는다. "현재 사용자"라고 적은 설정은 현재 사용자 것만 바꾼다.

| 설정 | 원하는 상태 | 승격 | 왜 |
|---|---|---|---|
| Windows PowerShell 5.1 실행 정책 | 현재 사용자 범위가 `RemoteSigned` | | |
| 개발자 모드 | 켜짐 | 필요 | 관리자 없이 심볼릭 링크를 만든다(agent-accounts 가 쓴다) |
| 긴 경로 | 켜짐 | 필요 | |
| 원격 데스크톱 | 켜짐, 네트워크 수준 인증(NLA) 요구, 방화벽의 원격 데스크톱 규칙 허용 | 필요 | |
| 최대 절전 | 꺼짐 | 필요 | |
| 전원 | AC 전원에서 절전 안 함, 모니터 끄기 15분 | | |
| 파일 확장자 표시 | 현재 사용자: 켜짐 | | |
| 숨김 파일 표시 | 현재 사용자: 켜짐 | | |
| 작업 표시줄 검색 | 현재 사용자: 검색 아이콘만 표시 | | |

- 전원: 지금 쓰는 전원 구성표의 AC 값만 바꾼다. 배터리(DC) 값은 그대로 둔다.

## 앱

| 앱 | 원천 | 원천 힌트 | 범위 | 버전 줄 | 승격 | 왜 |
|---|---|---|---|---|---|---|
| Git | winget | `Git.Git` | machine | | 필요 | 기반 도구 |
| PowerShell 7 | 공식 배포 | PowerShell 7 독립 Win32 ZIP (`PowerShell/PowerShell`) | | | | 기반 도구: `tools/` 스크립트가 쓴다. MSIX/Store 판은 공유 AppX 컨테이너 오류로 실행 중인 pwsh 창을 한꺼번에 죽일 수 있어 쓰지 않는다 |
| Pester | 공식 배포 | PowerShell Gallery 의 `Pester` 모듈 | | | | 기반 도구: 저장소의 테스트가 Pester 6 으로 돈다 |
| 7-Zip | winget | `7zip.7zip` | machine | | | |
| Everything | winget | `voidtools.Everything` | machine | | | |
| Obsidian | winget | `Obsidian.Obsidian` | user | | | |
| Chrome | 공식 배포 | Google Chrome 설치 프로그램(안정 채널) | | | 필요 | |
| Discord | winget | `Discord.Discord` | user | | | |
| Python | winget | `Python.Python.3.13` | user | 3.13 | 필요 | 기반 도구: relay 플러그인·pre-commit 훅·일부 스킬의 스크립트가 쓴다 |
| iCloud | winget msstore | `9PKTQ5699M62` | | | | |
| nvm | 공식 배포 | nvm-windows 2.x 설치 프로그램 | | | | 기반 도구: Node 버전 관리 |
| Node | nvm | | | 26 | | 기반 도구: 외부 스킬의 `npx`·statusline 이 쓴다 |
| RaiDrive | 공식 배포 | RaiDrive Mount | | | 필요 | |
| D2Coding | 공식 배포 | NAVER D2Coding 글꼴 | | | | 터미널·편집기 글꼴 |
| NVIDIA 드라이버 | 공식 배포 | NVIDIA 그래픽 드라이버 | | | | |

- winget 앱은 범위 칸의 범위로 설치한다.
- 공식 배포 앱은 아래 절의 설치 파일(최신 안정 버전)과 조용한 설치 방법을 그대로 쓴다. 같은 앱의 다른 설치 파일로 바꾸지 않는다.
- 의존: Pester 는 PowerShell 7 에, Node 는 nvm 에 의존한다.
- NVIDIA 드라이버는 에이전트가 설치하지 않는다. 다르면 `할 일` 이다.

### PowerShell 7

- 설치 파일: 공식 GitHub 저장소(`PowerShell/PowerShell`) 최신 안정 릴리스의 독립 Win32 ZIP `PowerShell-<버전>-win-x64.zip`(7.7+ 는 `.msi` 없이 `.zip` 과 `.msixbundle` 만 배포한다). Microsoft Store 나 기본 `winget install Microsoft.PowerShell` 같은 MSIX/AppX 판은 쓰지 않는다. MSIX 판은 모든 `pwsh.exe` 가 하나의 Windows Desktop AppX 컨테이너를 공유해, 잦거나 동시 실행 시 `Appinfo` 활성화 실패(`0x80070005`, `AppModel-Runtime/Admin` 212·208)로 컨테이너가 지워지면서(`217`) 열려 있던 Orca 터미널 `pwsh.exe` 전체가 종료 코드 1 로 한꺼번에 죽을 수 있다.
- 조용한 설치: 일반 권한으로 압축을 `%LOCALAPPDATA%\Programs\PowerShell\7` 에 풀고, `pwsh -NoProfile -File tools/add-user-path.ps1 -Entry '%LOCALAPPDATA%\Programs\PowerShell\7' -Prepend` 로 사용자 `PATH` 맨 앞(`%LOCALAPPDATA%\Microsoft\WindowsApps` 앞)에 넣는다(`WM_SETTINGCHANGE` 알림 포함). 기존 MSIX 패키지(`Get-AppxPackage -Name Microsoft.PowerShell`)가 있으면 `Remove-AppxPackage` 로 지워 `WindowsApps\pwsh.exe` 가 잡히지 않게 한다.
- 확인: `Get-AppxPackage -Name '*PowerShell*'` 결과가 비어 있고, `where.exe pwsh` 와 `(Get-Command pwsh).Source` 가 `%LOCALAPPDATA%\Programs\PowerShell\7\pwsh.exe` 를 가리킨다(`WindowsApps` 아님).

### Chrome

- 설치 파일: Chrome Enterprise 다운로드 페이지의 안정 채널·64비트(x86)·MSI. 모든 사용자용이다.
- 조용한 설치: 승격 단계에서 `msiexec /i <MSI> /qn /norestart`

### nvm

- 설치 파일: 공식 GitHub 저장소(`nvm-windows/nvm`) 최신 안정 릴리스의 Community Build `nvm-<버전>-x64-setup.exe`. MSI 판은 쓰지 않는다.
- 조용한 설치: 일반 권한으로 `nvm-<버전>-x64-setup.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART`. `/DIR` 은 주지 않는다.
- 설치 프로그램이 스스로 UAC 를 물을 수 있다. 질문의 실행 줄에 `(UAC 를 물을 수 있음, 거부해도 됨)` 을 붙인다.

### Pester

- 설치 파일: 없다. PowerShell Gallery 에서 현재 사용자 범위로 받는다.
- 조용한 설치: 일반 권한 pwsh 에서 `Install-Module Pester -Scope CurrentUser -MinimumVersion 6.0.0 -Force -SkipPublisherCheck`

### RaiDrive

- 설치 파일: raidrive.com 다운로드 페이지의 RaiDrive Mount GUI EXE `RaiDrive.Mount_<버전>_x64.exe`. MSI 판은 쓰지 않는다.
- 조용한 설치: 없다. 승격 단계 스크립트가 EXE 를 스위치 없이 실행하고 기다린다(`Start-Process -Wait`). 설치 창은 사람이 끝까지 진행한다. 스크립트를 보일 때 "RaiDrive 설치 창이 뜬다"고 적는다.

### D2Coding

- 설치 파일: 공식 GitHub 저장소(`naver/d2-coding-font`) 최신 릴리스 zip 의 `D2CodingAll/` 안 `.ttc`
- 조용한 설치: ttc 를 `%LOCALAPPDATA%\Microsoft\Windows\Fonts` 에 복사하고, HKCU `Software\Microsoft\Windows NT\CurrentVersion\Fonts` 에 그 파일 경로를 값으로 등록한다. 값 이름은 ttc 의 글꼴 이름을 ` & ` 로 잇고 ` (TrueType)` 을 붙인다(예: `D2Coding & D2Coding ligature (TrueType)`).

## 외부 스킬

| 외부 스킬 | 저장소 | 방법 | 스킬 | 에이전트 | 플러그인 | 왜 |
|---|---|---|---|---|---|---|
| mattpocock skills | `mattpocock/skills` | npx | grilling, grill-me, grill-with-docs, wayfinder, domain-modeling, prototype, research, setup-matt-pocock-skills | Claude Code·Codex·Antigravity CLI | | 앞의 넷을 쓰고, 뒤의 넷은 그 본문이 부르거나 안내한다 |
| im-not-ai (Antigravity) | `epoko77-ai/im-not-ai` | npx | 전체 | Antigravity CLI | | 한국어 윤문. Codex 판은 사람이 설치한다([README.md](README.md)) |
| im-not-ai (Claude) | `epoko77-ai/im-not-ai` | Claude 플러그인 | | Claude Code | `humanize-korean@im-not-ai` | 서브에이전트가 플러그인으로만 들어온다 |
| fluent-korean | `snflkd/fluent-korean` | Claude 플러그인 | | Claude Code | `fluent-korean@fluent-korean` | 출력 스타일 |
| pstack | `backnotprop/pstack` | npx | 전체 | Claude Code·Codex·Antigravity CLI | `pstack@cursor-plugins` | `cursor/plugins` 의 pstack 을 여러 에이전트용으로 고친 판 |

### npx

- 맞춤: `pwsh -NoProfile -File tools/install-skills.ps1 -Name '<외부 스킬>'`. `npx skills` 를 직접 실행하지 않는다.
- 스킬 칸: 설치할 이름을 쉼표로 적는다. `전체` 는 저장소가 그때 내는 스킬 모두다. 두 줄이 같은 이름의 스킬을 원하지 않게 한다(예: `tdd`·`teach` 는 mattpocock 과 pstack 에 모두 있다).
- 플러그인 칸: 같은 스킬을 다시 로드하는 Claude 플러그인이다. 설치돼 있으면 제거를 `할 일` 로 알린다.
- 설치 자리: Codex 가 있는 줄은 `~/.agents/skills` 에 두고, `~/.claude` 와 서브 Claude 폴더에는 그리로 가는 링크를 둔다. Antigravity CLI 는 `~/.agents/skills` 를 직접 읽는다. Antigravity CLI 만 있는 줄은 `-a antigravity` 로 `~/.gemini/config/skills` 에 설치하고, 그 자리에 있는지로 확인한다.
- 이름이 같은 다른 스킬이 이미 있으면 덮어쓰지 않고 `실패` 다.
- 이름을 뺀 스킬도 PC 에서 지우지 않는다. 사람이 지운다([README.md](README.md)).
- Node 에 의존한다.
- pstack 을 이번에 설치했으면 `할 일: Claude Code 대화에서 /setup-pstack` 을 남긴다.

### Claude 플러그인

- 맞춤: `detail` 에 나온 Claude 폴더마다 두 명령을 차례로 실행한다. `-y`·`--accept-command` 는 붙이지 않는다.
  1. `claude plugin marketplace add <저장소> --json`
  2. `claude plugin install <플러그인> --json`
- 폴더는 명령과 같은 셸 호출에서 정한다.
  - `~/.claude`: `Remove-Item Env:CLAUDE_CONFIG_DIR -ErrorAction Ignore; <명령>`. 이 폴더를 값으로 정하지 않는다.
  - 그 밖의 폴더: `$env:CLAUDE_CONFIG_DIR = '<폴더>'; <명령>`
- 마켓플레이스가 선언한 명령을 받아들이라고 하면 실행하지 않고 `실패: 마켓플레이스 명령 확인 필요` 다.
- 한 폴더라도 재확인을 통과하지 못하면 `실패: <폴더>: <이유>` 다. 나머지 폴더는 그대로 시도한다.
- Git 과 개발툴 Claude Code 에 의존한다.
- fluent-korean 을 이번에 설치한 폴더마다 `할 일: <폴더>: /output-style fluent-korean:fluent-korean` 을 남긴다. 사람이 그 폴더로 띄운 Claude Code 대화에서 친다.

## 설정 파일

| 설정 파일 | 원래 자리 | 거는 방법 | 저장소 정본 |
|---|---|---|---|
| git 사용자 설정 | `~/.gitconfig` | 로컬 파일이 include | `config/gitconfig` |

- 맞춤: `tools/link-config.ps1` 에 check-all.ps1 출력의 `mode`·`target` 과 정본의 절대 경로를 넘긴다.
- PC 마다 다른 값은 정본에 넣지 않는다.
