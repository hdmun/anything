# 개발툴 (dev-tools.md)

**셋업**이 기본으로 확인만 하고, 사람이 고른 것만 설치하는 **개발툴**의 **선언**이다. 진행 방법은 [SETUP.md](SETUP.md) 를 따른다. 개발툴이 아닌 앱과 기반 도구는 [apps.md](apps.md) 에 있다.

## 기본 규칙

- **확인**: 원천마다 아래 기준으로 본다. 기준을 통과하면 `그대로`다. 통과하지 못하면 사람이 고를 때만 설치하고(아래 **설치**), 고르지 않으면 `할 일: <설치 안내>` 다.
  - winget·winget msstore: [apps.md](apps.md) 「기본 규칙」의 같은 원천 기준을 쓴다.
  - scoop: 그 앱이 scoop 에 설치돼 있다. scoop 이 없으면 통과하지 못한다.
  - pnpm: pnpm 전역 설치 목록에 그 패키지가 있다. pnpm 이 없으면 통과하지 못한다.
  - go: `go env GOPATH` 의 `bin` 폴더에 그 도구의 실행 파일이 있다. Go 가 없으면 통과하지 못한다.
  - 공식 배포: 아래 「공식 배포 확인 기준」이나 그 항목의 절에 적은 기준을 쓴다.
- **버전**: 확인하지 않는다. 어느 버전이든 설치돼 있으면 `그대로`다.
- **설치 안내**: 셋업이 원천별 틀에 원천 힌트와 범위를 넣어 `할 일:` 에 적을 안내를 만든다. 고르지 않은 개발툴을 사람이 나중에 설치할 때 쓴다.
  - winget: `winget install --id <원천 힌트> -e --scope <범위>` (범위 칸이 비면 `--scope` 를 붙이지 않는다)
  - winget msstore: `winget install --id <원천 힌트> -e --source msstore`
  - scoop: `scoop install <원천 힌트>`
  - pnpm: `pnpm add -g <원천 힌트>`
  - go: `go install <원천 힌트>@latest`
  - 공식 배포: 설치 안내 칸을 그대로 옮긴다. 방법이 바뀔 수 있어 칸에는 어디에서 찾는지만 적는다.
  - 공식 배포가 아닌 항목의 설치 안내 칸은 주의 사항이다. 만든 명령 뒤에 덧붙여 옮긴다.
- **설치**: 사람이 [SETUP.md](SETUP.md) 「개발툴 고르기」에서 고른 개발툴만 설치한다. 셋업은 위 원천별 틀로 만든 명령을 그대로 실행한다(`tools/check-all.ps1` 출력의 `install`). winget·winget msstore 명령 끝에는 `--accept-package-agreements --accept-source-agreements --disable-interactivity` 를 붙인다. 설치 안내 칸은 실행하지 않는다.
  - 공식 배포 개발툴은 골라도 설치하지 않고 `할 일` 로 남긴다. [apps.md](apps.md) 의 공식 배포 앱처럼 설치 파일과 조용한 설치 방법을 선언에 고정하지 않았기 때문이다(셋업은 방법을 즉석에서 찾지 않는다).
  - scoop 원천은 scoop 이 있을 때만 설치한다. scoop 은 선언에 없어 셋업이 설치하지 않는다. scoop 이 없으면 `할 일: scoop 을 먼저 설치한 뒤 <설치 안내>` 다.
  - pnpm 원천은 [apps.md](apps.md) 의 pnpm 에, go 원천은 Go 에 의존한다. 앞 항목이 `실패` 면 `실패: <앞 항목> 실패` 다.
- **승격**: 범위가 `machine` 인 winget 개발툴은 승격 항목이다(**승격 단계**에서 설치한다). 범위 칸이 빈 winget 개발툴은 일반 권한으로 설치한다.

## Git·버전 관리

| 개발툴 | 원천 | 원천 힌트 | 범위 | 설치 안내 |
|---|---|---|---|---|
| Git LFS | winget | `GitHub.GitLFS` | machine | |
| GitHub CLI | winget | `GitHub.cli` | machine | |
| Fork | winget | `Fork.Fork` | user | |
| TortoiseGit | winget | `TortoiseGit.TortoiseGit` | machine | |
| lazygit | winget | `JesseDuffield.lazygit` | user | |
| WinMerge | winget | `WinMerge.WinMerge` | machine | |
| Gitleaks | winget | `Gitleaks.Gitleaks` | user | |
| git-filter-repo | scoop | `main/git-filter-repo` | | |
| GitHub Desktop | winget | `GitHub.GitHubDesktop` | | |

## 셸·터미널·작은 도구

| 개발툴 | 원천 | 원천 힌트 | 범위 | 설치 안내 |
|---|---|---|---|---|
| Windows Terminal | winget | `Microsoft.WindowsTerminal` | user | |
| nano | scoop | `main/nano` | | |
| Sysinternals Handle | winget | `Microsoft.Sysinternals.Handle` | user | |

## IDE·편집기

| 개발툴 | 원천 | 원천 힌트 | 범위 | 설치 안내 |
|---|---|---|---|---|
| VS Code | winget | `Microsoft.VisualStudioCode` | user | |
| Notepad++ | winget | `Notepad++.Notepad++` | machine | |
| Visual Studio Enterprise | winget | `Microsoft.VisualStudio.Enterprise` | machine | |
| Visual Studio Enterprise 2022 | winget | `Microsoft.VisualStudio.2022.Enterprise` | | |
| Rider | winget | `JetBrains.Rider` | machine | |
| CLion | winget | `JetBrains.CLion` | | |
| IntelliJ IDEA Ultimate | winget | `JetBrains.IntelliJIDEA.Ultimate` | | |
| Cursor | winget | `Anysphere.Cursor` | | |
| Antigravity | winget | `Google.Antigravity` | user | |
| Antigravity IDE | winget | `Google.AntigravityIDE` | | |
| Android Studio | winget | `Google.AndroidStudio` | machine | |
| Orca | winget | `StablyAI.Orca` | user | |
| Unity Hub | winget | `Unity.UnityHub` | | |
| Unity 2022 에디터 | winget | `Unity.Unity.2022` | | Unity Hub 에서 설치해도 된다 |
| Unity 6000 에디터 | winget | `Unity.Unity.6000` | | Unity Hub 에서 설치해도 된다 |

## AI 도구

| 개발툴 | 원천 | 원천 힌트 | 범위 | 설치 안내 |
|---|---|---|---|---|
| Claude Code | 공식 배포 | Claude Code 네이티브 설치 | | Claude Code 공식 문서의 Windows 네이티브 설치. 그 뒤 PATH 는 [Claude Code](#claude-code) 절대로 맞춘다 |
| agy | 공식 배포 | Antigravity CLI | | Antigravity 공식 문서의 CLI 설치 스크립트. 그 뒤 PATH 는 [agy](#agy) 절대로 맞춘다 |
| Codex CLI | pnpm | `@openai/codex` | | |
| Copilot CLI | winget | `GitHub.Copilot` | | |
| Gemini CLI | pnpm | `@google/gemini-cli` | | |
| opencode | pnpm | `opencode-ai` | | |
| ui-ux-pro-max-cli | pnpm | `ui-ux-pro-max-cli` | | |
| Ollama | winget | `Ollama.Ollama` | | |
| llama.cpp | winget | `ggml.llamacpp` | | |
| Paseo | winget | `Paseo.Paseo` | | |
| CodexBar | winget | `Finesssee.Win-CodexBar` | | |

## 런타임·SDK

| 개발툴 | 원천 | 원천 힌트 | 범위 | 설치 안내 |
|---|---|---|---|---|
| Ruby 3.4 (DevKit 포함) | winget | `RubyInstallerTeam.RubyWithDevKit.3.4` | user | |
| Bun | 공식 배포 | Bun 공식 설치 스크립트 | | Bun 공식 문서의 Windows 설치 스크립트. PATH 가 없으면 `pwsh -NoProfile -File tools/add-user-path.ps1 -Entry <bun 폴더>` |
| Flutter | 공식 배포 | Flutter SDK stable 채널 | | Flutter 공식 문서의 Windows 설치(stable 채널). `bin` 폴더는 `pwsh -NoProfile -File tools/add-user-path.ps1 -Entry <flutter\bin>` 으로 PATH 에 넣는다 |
| CMake | 공식 배포 | CMake Windows 설치 프로그램(MSI) | | CMake 공식 다운로드 페이지의 Windows 설치 프로그램(MSI) |
| .NET SDK 9 | winget | `Microsoft.DotNet.SDK.9` | | |
| OpenJDK 17 | winget | `Microsoft.OpenJDK.17` | | |
| LLVM MinGW (UCRT) | winget | `MartinStorsjo.LLVM-MinGW.UCRT` | | |
| Node.js 23 | winget | `OpenJS.NodeJS.23` | | 꼭 필요할 때만 설치한다 (주의: [apps.md](apps.md) 의 nvm 이 Node 를 맡아 겹친다) |
| fnm | winget | `Schniz.fnm` | | 꼭 필요할 때만 설치한다 (주의: [apps.md](apps.md) 의 nvm 과 같은 일을 하는 Node 버전 관리자라 겹친다) |

## Go 도구

| 개발툴 | 원천 | 원천 힌트 | 범위 | 설치 안내 |
|---|---|---|---|---|
| gopls | go | `golang.org/x/tools/gopls` | | |
| staticcheck | go | `honnef.co/go/tools/cmd/staticcheck` | | |
| buf | go | `github.com/bufbuild/buf/cmd/buf` | | |
| protoc-gen-go | go | `google.golang.org/protobuf/cmd/protoc-gen-go` | | |
| protoc-gen-go-grpc | go | `google.golang.org/grpc/cmd/protoc-gen-go-grpc` | | |

## 컨테이너·Linux

| 개발툴 | 원천 | 원천 힌트 | 범위 | 설치 안내 |
|---|---|---|---|---|
| Docker Desktop | winget msstore | `XP8CBJ40XLBWKX` | | |
| WSL | 공식 배포 | Windows Subsystem for Linux | | 관리자 창에서 `wsl --install --no-distribution` 뒤 재부팅 |
| Ubuntu 24.04 | 공식 배포 | WSL 배포판 `Ubuntu-24.04` | | `wsl --install -d Ubuntu-24.04` 뒤 처음 실행해 사용자를 만든다 |

## DB·서버

| 개발툴 | 원천 | 원천 힌트 | 범위 | 설치 안내 |
|---|---|---|---|---|
| DB Browser for SQLite | winget | `DBBrowserForSQLite.DBBrowserForSQLite` | machine | |
| Another Redis Desktop Manager | winget | `qishibo.AnotherRedisDesktopManager` | machine | |
| DBeaver | 공식 배포 | DBeaver Community 설치 프로그램 | | DBeaver 공식 다운로드 페이지의 Community 설치 프로그램을 현재 사용자용으로 실행한다 |
| Grafana Enterprise | winget | `GrafanaLabs.Grafana.Enterprise` | | |
| SQL Server LocalDB 2019·2025 | 공식 배포 | Visual Studio 설치 프로그램의 「SQL Server Express LocalDB」 구성 요소 | | Visual Studio 설치 프로그램에서 「SQL Server Express LocalDB」 구성 요소를 고른다 |
| ODBC Driver 17 for SQL Server | winget | `Microsoft.msodbcsql.17` | | |
| Web Deploy | winget | `Microsoft.WebDeploy` | | |

## 공식 배포 확인 기준

한 줄로 끝나는 확인 기준을 모은 목록이다. 여러 줄인 항목은 아래에 절을 따로 둔다.

- Bun: `bun` 명령이 있다.
- CMake: Windows 의 설치된 프로그램 목록에 이름이 `CMake` 인 항목이 있다.
- Ubuntu 24.04: WSL 배포판 목록에 `Ubuntu-24.04` 가 있다. WSL 이 없으면 통과하지 못한다.
- DBeaver: Windows 의 설치된 프로그램 목록에 이름이 `DBeaver` 로 시작하는 항목이 있다.
- SQL Server LocalDB 2019·2025: Windows 의 설치된 프로그램 목록에 이름이 `Microsoft SQL Server 2019 LocalDB` 로 시작하는 항목과 `Microsoft SQL Server 2025 LocalDB` 로 시작하는 항목이 둘 다 있다.
- Codex CLI(pnpm 항목): 기본 규칙(pnpm 전역 설치 목록)에 더해, [apps.md](apps.md) 「pnpm」 절의 `PNPM_HOME` 기준을 통과한다.

## Claude Code

- 확인: `claude` 실행 파일이 있고, 그 실행 파일이 든 폴더가 사용자 PATH 의 **맨 앞**에 있다.
- PATH 가 맨 앞이 아니면 `할 일: pwsh -NoProfile -File tools/add-user-path.ps1 -Entry <claude 폴더> -Prepend` 다. 다른 설치 경로(npm 등)의 `claude` 보다 먼저 잡히게 하려는 것이다.

## agy

- 확인: `agy` 실행 파일이 있고, 그 실행 파일이 든 폴더가 사용자 PATH 에 있다.
- 공식 설치 스크립트가 PATH 를 넣지 않는 경우가 있다. PATH 만 없으면 `할 일: pwsh -NoProfile -File tools/add-user-path.ps1 -Entry <agy 폴더>` 다.

## Unity 에디터

- 확인: winget 설치 목록에 원천 힌트의 ID 가 있거나, Unity Hub 의 에디터 설치 폴더(Hub 설정의 설치 위치) 아래에 이름이 그 버전 줄(`2022.`·`6000.`)로 시작하는 폴더가 있고 그 안에 `Editor\Unity.exe` 가 있다.

## WSL

- 확인: WSL 패키지가 설치돼 있고, Windows 기능 `VirtualMachinePlatform` 이 켜져 있다.
- 패키지는 있지만 기능이 아직 켜지지 않았으면(재부팅 전) `할 일: 재부팅` 이다.

## Flutter

- 확인: `flutter` 명령(`flutter.bat`)이 있고, 그 `bin` 폴더가 사용자 PATH 에 있다.
