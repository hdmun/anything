# 개발툴

이 저장소의 도구와 규칙이 쓰는 개발툴의 목록이다. 셋업은 기본으로 확인만 하고, 사람이 고른 것만 설치한다. `tools/check-all.ps1` 이 표를 읽어 확인하고 설치 명령을 만든다. 셋업하는 에이전트는 이 파일을 읽지 않아도 된다.

- 프로젝트마다 다른 개발툴(IDE·언어·DB 등)은 넣지 않는다. 그 프로젝트에서 정한다.
- 절 제목이 고르기에 쓰는 분류다. 한 줄이 개발툴 하나다.
- 버전은 보지 않는다. 범위가 `machine` 인 winget 개발툴은 승격 항목이다.
- 설치 안내 칸은 공식 배포 개발툴에만 쓰는 사람용 안내다. 셋업은 실행하지 않는다.
- 공식 배포 개발툴을 더하면 확인 방법을 스크립트의 `Get-DevToolResult` 에도 더한다.

## GitHub

| 개발툴 | 원천 | 원천 힌트 | 범위 | 설치 안내 |
|---|---|---|---|---|
| GitHub CLI | winget | `GitHub.cli` | machine | |
| Gitleaks | winget | `Gitleaks.Gitleaks` | user | |

## 에이전트

| 개발툴 | 원천 | 원천 힌트 | 범위 | 설치 안내 |
|---|---|---|---|---|
| Orca | winget | `StablyAI.Orca` | user | |
| Claude Code | 공식 배포 | Claude Code 네이티브 설치 | | Claude Code 공식 문서의 Windows 네이티브 설치. 그 뒤 `pwsh -NoProfile -File tools/add-user-path.ps1 -Entry <claude 폴더> -Prepend` 로 PATH 맨 앞에 넣는다 |
| agy | 공식 배포 | Antigravity CLI | | Antigravity 공식 문서의 CLI 설치 스크립트. PATH 가 없으면 `pwsh -NoProfile -File tools/add-user-path.ps1 -Entry <agy 폴더>` |
| Codex CLI | 공식 배포 | Codex CLI 공식 설치 | | Codex 공식 문서의 Windows 설치 스크립트 |
