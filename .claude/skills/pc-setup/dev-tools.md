# 개발툴

셋업이 기본으로 확인만 하고, 사람이 고른 것만 설치하는 개발툴의 목록이다. `tools/check-all.ps1` 이 표를 읽어 확인하고 설치 명령을 만든다. 셋업하는 에이전트는 이 파일을 읽지 않아도 된다.

- 절 제목이 고르기에 쓰는 분류다. 한 줄이 개발툴 하나다.
- 버전은 보지 않는다. 범위가 `machine` 인 winget 개발툴은 승격 항목이다.
- 설치 안내 칸: 공식 배포 개발툴은 사람에게 보일 안내, 그 밖은 설치 명령 뒤에 덧붙일 주의 사항이다. 셋업은 이 칸을 실행하지 않는다.
- 공식 배포 개발툴을 더하면 확인 방법을 스크립트의 `Get-DevToolResult` 에도 더한다.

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
| Claude Code | 공식 배포 | Claude Code 네이티브 설치 | | Claude Code 공식 문서의 Windows 네이티브 설치. 그 뒤 `pwsh -NoProfile -File tools/add-user-path.ps1 -Entry <claude 폴더> -Prepend` 로 PATH 맨 앞에 넣는다 |
| agy | 공식 배포 | Antigravity CLI | | Antigravity 공식 문서의 CLI 설치 스크립트. PATH 가 없으면 `pwsh -NoProfile -File tools/add-user-path.ps1 -Entry <agy 폴더>` |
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
| Node.js 23 | winget | `OpenJS.NodeJS.23` | | 꼭 필요할 때만 설치한다 (주의: 앱 nvm 이 Node 를 맡아 겹친다) |
| fnm | winget | `Schniz.fnm` | | 꼭 필요할 때만 설치한다 (주의: 앱 nvm 과 같은 일을 하는 Node 버전 관리자라 겹친다) |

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
