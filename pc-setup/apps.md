# 앱 (apps.md)

**셋업**이 설치하는 앱·**런타임**·전역 도구의 **선언**이다. 진행 방법은 [SETUP.md](SETUP.md) 를 따른다. 이 파일에는 무엇을·왜·확인 기준을 적는다. 공식 배포 앱은 그 앱의 절에 설치 파일 종류와 조용한 설치 옵션도 적는다. 다운로드 URL 은 버전마다 바뀌므로 적지 않고, 셋업할 때 공식 문서에서 찾는다.

개발툴은 [dev-tools.md](dev-tools.md) 에 둔다. 여기에 있는 기반 도구(왜 칸에 "기반 도구"라고 적은 앱)는 [CONTEXT.md](CONTEXT.md) 의 **개발툴** 정의를 따른다.

## 기본 규칙

- **확인**: 원천마다 아래 기준으로 본다. 기준을 통과하면 `그대로`다.
  - winget·winget msstore: 그 원천의 설치 목록에 원천 힌트의 ID 가 정확히 일치하는 항목으로 있다.
  - nvm: `nvm` 명령이 있고, 버전 줄에 맞는 Node 가 설치돼 있으며 지금 쓰는 Node 다.
  - 공식 배포: 표 아래 그 앱의 절에 적은 기준을 쓴다.
- **공식 배포 앱의 설치**: 앱 절에 `설치 파일`·`조용한 설치` 줄이 있으면 그대로 설치한다(pnpm·NVIDIA 드라이버처럼 그 줄이 없는 앱은 그 절의 말을 따른다). 셋업이 실행 중에 찾는 것은 그 설치 파일의 다운로드 URL(최신 버전)뿐이다. 다른 종류의 설치 파일(같은 앱의 MSI·EXE 등)로 바꾸지 않는다.
- **버전 다름**: 버전은 버전 줄 칸이나 앱 절에 기대 버전이 있는 앱만 본다. 설치된 버전이 그와 다르면 셋업이 스스로 올리거나 내리지 않는다. 항목 질문에 `버전 다름: <설치됨> / <선언>` 으로 보이고, 사람이 `그대로 둠` 과 `맞춤` 가운데 고른다. `그대로 둠` 을 고르면 결과는 `그대로`다.
- **범위**: winget 앱은 범위 칸의 범위(`user`/`machine`)로 설치한다. msstore 와 그 밖의 원천에는 범위 칸이 없다.
- **승격**: 승격 칸이 `필요`인 앱과, 범위가 `machine` 인 winget 앱은 승격 항목이다(**승격 단계**에서 맞춘다).
- **의존**: 표의 순서대로 진행한다. 앞 항목이 `실패`면 그 항목에 의존하는 항목은 시도하지 않고 `실패: <앞 항목> 실패`로 기록한다. Node 는 nvm 에, pnpm 은 Node 에 의존한다.

## 목록

| 앱 | 원천 | 원천 힌트 | 범위 | 버전 줄 | 승격 | 왜 |
|---|---|---|---|---|---|---|
| Git | winget | `Git.Git` | machine | | 필요 | 기반 도구: 저장소·git 훅·셋업 밖 도구 설치의 바탕. Git Bash 를 함께 넣는다 |
| PowerShell 7 | winget | `Microsoft.PowerShell` | user | | | 기반 도구: 저장소 도구와 `tools/` 스크립트가 pwsh 로 돈다 |
| Pester | 공식 배포 | PowerShell Gallery 의 `Pester` 모듈 | | | | 기반 도구: `pc-setup/tests` 가 Pester 6 으로 돈다 |
| 7-Zip | winget | `7zip.7zip` | machine | | | |
| Everything | winget | `voidtools.Everything` | machine | | | |
| Obsidian | winget | `Obsidian.Obsidian` | user | | | |
| Chrome | 공식 배포 | Google Chrome 설치 프로그램(안정 채널) | | | 필요 | |
| Discord | winget | `Discord.Discord` | user | | | |
| Python | winget | `Python.Python.3.13` | user | 3.13 | 필요 | 기반 도구: codex-statusline 이 의존한다. py 런처 설치에 관리자 권한이 필요하다 |
| Go | winget | `GoLang.Go` | machine | | | 기반 도구: 개발툴의 `go install` 이 쓴다 |
| iCloud | winget msstore | `9PKTQ5699M62` | | | | |
| nvm | 공식 배포 | nvm-windows 2.x 설치 프로그램 | | | | 기반 도구: Node 버전 관리(nvm-windows 2.x) |
| Node | nvm | | | 26 | | 기반 도구: pnpm 과 전역 패키지의 바탕 |
| pnpm | 공식 배포 | npm 전역 패키지 `pnpm` | | | | 기반 도구: 개발툴의 `pnpm add -g` 가 쓴다 |
| RaiDrive | 공식 배포 | RaiDrive Mount | | | 필요 | |
| D2Coding | 공식 배포 | NAVER D2Coding 글꼴 | | | | 터미널·편집기 글꼴 |
| NVIDIA 드라이버 | 공식 배포 | NVIDIA 그래픽 드라이버 | | | | |

## Git

- 확인: 기본 규칙(winget 목록에 `Git.Git`)을 따른다.
- winget 매니페스트가 설치 프로그램을 `ElevationRequirement: elevatesSelf` 로 적고, user·machine 범위에 같은 설치 파일을 쓴다(범위를 고르는 스위치가 없다). 실제로 일반 권한 창에서 `--scope user` 로 설치했을 때 UAC 가 뜨고 `C:\Program Files\Git` 에 설치됐다. 그래서 범위를 `machine`, 승격 `필요` 로 둔다.
- 옛 Git: 옛 부트스트랩이 넣은 Git(`%LOCALAPPDATA%\Programs\Git` 폴더나 사용자 PATH 의 `%LOCALAPPDATA%\Programs\Git\cmd` 항목)이 남아 있으면 Git 결과와 따로 `할 일: 옛 Git 정리(PATH 항목·폴더)` 로 알린다. 셋업은 지우지 않는다.

## Chrome

- 확인: Windows 의 설치된 프로그램 목록에 이름이 정확히 `Google Chrome` 인 항목이 있다. `Google Chrome Beta` 같은 다른 채널은 통과하지 않는다.
- winget 목록으로 확인하지 않는다. winget 이 이미 설치된 안정 채널 Chrome 을 다른 ID(Beta)로 잘못 잡는 경우가 있다.
- 모든 사용자용으로 설치한다(승격 단계에서).
- 설치 파일: Chrome Enterprise 다운로드 페이지의 안정 채널·64비트(x86)·MSI 파일.
- 조용한 설치: 승격 단계에서 `msiexec /i <MSI> /qn /norestart`. Google 배포 문서가 MSI 를 `msiexec /q` 로 조용히 실행하라고 적는다(`/qn` 은 같은 뜻).

## nvm

- 확인: `nvm` 명령이 있다. 기대 버전은 2.x 다. 1.x 가 설치돼 있으면 기본 규칙의 **버전 다름**으로 다룬다.
- 설치 파일: 공식 GitHub 저장소(`nvm-windows/nvm`) 최신 안정 릴리스의 Community Build 설치 프로그램 `nvm-<버전>-x64-setup.exe`(Inno Setup). 사용자 범위(`%LOCALAPPDATA%\Author Software\nvm`)에 설치된다. MSI 판(Certified Build)은 쓰지 않는다.
- 조용한 설치: 일반 권한으로 `nvm-<버전>-x64-setup.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART`. 공식 문서가 관리자로 실행하지 말라고 한다. `/DIR` 은 주지 않는다(기본값이 아니면 설치가 멈춘다).
- 설치 프로그램이 이벤트 원본 등록을 위해 스스로 UAC 를 물을 수 있다(공식 문서). 이것은 셋업의 승격이 아니다. 거부해도 이벤트 뷰어의 원본 이름만 `Unknown` 으로 보이고 로그는 그대로 남는다. 항목 질문의 실행 줄에 `(UAC 를 물을 수 있음, 거부해도 됨)` 을 붙인다.

## pnpm

- 확인: `pnpm` 명령이 있고, 사용자 환경 변수 `PNPM_HOME` 이 있으며 그 폴더가 사용자 PATH 에 있다. 어떤 방법으로 설치했는지는 보지 않는다(독립 실행 스크립트로 설치한 pnpm 도 통과한다).
- 없을 때만 npm 전역 패키지로 설치한다. 그 뒤 `PNPM_HOME` 을 공식 문서의 방법으로 정한다. Node 에 의존한다.

## Pester

- 확인: 현재 사용자 범위(문서 폴더의 `PowerShell\Modules\Pester` 나 `WindowsPowerShell\Modules\Pester`)에 버전 폴더가 있다. Windows 에 함께 들어 있는 모든 사용자 범위의 Pester(`C:\Program Files\WindowsPowerShell\Modules\Pester`, 3.4.0)는 세지 않는다.
- 기대 버전은 6 이상이다. `pc-setup/tests` 가 Pester 6 으로 돈다. 현재 사용자 범위에 6 미만만 있으면 기본 규칙의 **버전 다름**(`버전 다름: <가장 높은 버전> / 6 이상`)으로 다룬다.
- 설치 파일: 없다. PowerShell Gallery 의 `Pester` 모듈을 받는다.
- 조용한 설치: 일반 권한 pwsh 에서 `Install-Module Pester -Scope CurrentUser -MinimumVersion 6.0.0 -Force -SkipPublisherCheck`. `-SkipPublisherCheck` 는 Windows 에 함께 든 Pester 3.4.0 과 서명자가 달라 설치가 멈추는 것을 막는다. PowerShell 7 에 의존한다.

## RaiDrive

- 확인: Windows 의 설치된 프로그램 목록에 이름이 `RaiDrive` 로 시작하는 항목이 있다.
- 설치 파일: raidrive.com 다운로드 페이지의 RaiDrive Mount GUI EXE 설치 프로그램 `RaiDrive.Mount_<버전>_x64.exe`. MSI 판은 쓰지 않는다. 2026-12 셋업에서 MSI 가 1603 으로 실패했다(셸 확장 등록 실패, .NET 10 Desktop Runtime 이 없어서로 보인다). MSI 는 선행 구성 요소(.NET 10 Desktop Runtime·WebView2·WinFSP)를 넣지 않는 것으로 보인다. 공식 설치 문서는 없는 선행 구성 요소를 설치 프로그램이 넣는다고 적는다.
- 조용한 설치: 공식 문서에 조용한 설치 스위치가 없다. 승격 단계 스크립트가 EXE 를 스위치 없이 실행하고 끝나기를 기다린다(`Start-Process -Wait`). 설치 창이 뜨므로 사람이 끝까지 진행한다. 승격 단계 스크립트를 보일 때 "RaiDrive 설치 창이 뜬다"고 적는다. 이것은 [SETUP.md](SETUP.md) 4단계의 "사람에게 묻는 창을 띄우지 않는다"의 예외다.
- 재부팅을 요구하면 `할 일: 재부팅 뒤 셋업을 다시 실행` 으로 기록한다.

## D2Coding

- 확인: 현재 사용자 글꼴 목록에 이름이 `D2Coding` 으로 시작하는 글꼴이 있고, 그 글꼴 파일이 실제로 있다.
- 현재 사용자 글꼴로 설치한다(관리자 없이). 공식 릴리스의 모든 굵기를 담은 글꼴 묶음 파일을 쓴다.
- 설치 파일: 공식 GitHub 저장소(`naver/d2-coding-font`) 최신 릴리스의 zip 안 `D2CodingAll/` 폴더의 `.ttc` 파일(표준·리거처 네 굵기를 모두 담는다).
- 조용한 설치: 설치 프로그램이 없다. ttc 를 `%LOCALAPPDATA%\Microsoft\Windows\Fonts` 에 복사하고, HKCU `Software\Microsoft\Windows NT\CurrentVersion\Fonts` 에 그 파일 경로를 값으로 등록한다. 값 이름은 ttc 의 글꼴 이름을 ` & ` 로 이은 뒤 ` (TrueType)` 을 붙인다(VER1.4.0 은 `D2Coding & D2Coding ligature (TrueType)`).

## NVIDIA 드라이버

- 확인: 디스플레이 장치 가운데 NVIDIA 장치가 없으면 `그대로`다. NVIDIA 장치가 있으면 그 장치의 드라이버 제공자가 NVIDIA 여야 `그대로`다.
- 에이전트는 드라이버를 설치하지 않는다. 기준과 다르면 `할 일: NVIDIA 드라이버 설치`로 기록한다.

