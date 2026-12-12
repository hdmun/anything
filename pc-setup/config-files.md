# 설정 파일 (config-files.md)

**셋업**이 저장소 정본에 연결하는 **설정 파일**의 **선언**이다. 진행 방법은 [SETUP.md](SETUP.md) 를 따른다.

## 기본 규칙

- **확인과 맞춤은 반드시 `tools/link-config.ps1` 로 한다.** 링크나 include 줄을 직접 만들지 않는다.
  - 확인: `pwsh -NoProfile -File tools/link-config.ps1 -Source <정본> -Target <원래 자리> -Mode <방식> -Check`
  - 맞춤: 같은 명령에서 `-Check` 를 뺀다.
  - `<정본>` 은 저장소 정본 칸의 경로(`pc-setup` 폴더 기준)를 절대 경로로 바꾼 것이다. `<원래 자리>` 는 원래 자리 칸의 경로를 이 PC 의 절대 경로로 바꾼 것이다.
  - `<방식>` 은 거는 방법이 "링크"면 `Link`, "로컬 파일이 include"면 `GitInclude`, "로컬 파일에 정본 값을 합침"이면 `JsonMerge` 다.
- **앱이 스스로 다시 쓰는 설정 파일은 링크로 걸지 않는다.** 링크를 따라 앱이 저장하면 저장소 정본(루트 체크아웃)이 바뀐다. 그런 파일은 로컬 파일로 두고 정본 값만 합치거나(`JsonMerge`), 로컬 파일이 정본을 불러오게(`GitInclude`) 한다.
- **의존**: 설정 파일의 원래 자리는 그 앱이 설치된 뒤에 생긴다. 그 앱이 `실패`면 `실패: <앱> 실패`로 기록한다. 그 앱이 **개발툴**([dev-tools.md](dev-tools.md))이고 `할 일`(설치 안 됨)이면 맞추지 않고 `할 일: <앱> 설치 뒤 셋업을 다시 실행`으로 기록한다.
- 승격 항목은 없다. 링크는 개발자 모드가 켜져 있으면 관리자 없이 만들 수 있다([windows-settings.md](windows-settings.md) 의 개발자 모드).

## 목록

| 설정 파일 | 원래 자리 | 거는 방법 | 저장소 정본 |
|---|---|---|---|
| git 사용자 설정 | `~/.gitconfig` | 로컬 파일이 include | `config/gitconfig` |
| Windows Terminal | Windows Terminal 이 읽는 settings.json | 로컬 파일에 정본 값을 합침 | `config/windows-terminal.json` |
| nano | `~/.nanorc` | 링크 | `config/nanorc` |

## git 사용자 설정

- `~/.gitconfig` 는 이 PC 전용 **로컬 파일**로 남는다. 저장소 정본을 불러오는 include 줄만 맞추고, 그 밖의 줄(이 PC 에만 맞는 값)은 건드리지 않는다.

## Windows Terminal

- 원래 자리는 Windows Terminal 의 설치 방식(winget·Microsoft Store 등)에 따라 다르다. 이 PC 에 설치된 Windows Terminal 이 실제로 읽는 settings.json 을 공식 문서에서 찾아 쓴다([settings.json 위치](https://learn.microsoft.com/en-us/windows/terminal/install#settings-json-file)).
- 개발툴 Windows Terminal([dev-tools.md](dev-tools.md))에 의존한다.
- settings.json 은 이 PC 의 **로컬 파일**이다. Windows Terminal 이 설정을 저장할 때 이 파일을 다시 쓴다(키 뒤 공백·`actions` 순서 등). 그래서 링크로 걸지 않는다.
- 확인 기준: 정본의 값이 로컬 파일에 모두 있으면 `그대로`다. 배열 항목은 `guid`·`id`·`name` 으로 맞춰 보고, 순서·서식·주석과 정본에 없는 값(PC 의 프로필 목록 등)은 따지지 않는다.
- 맞춤은 빠진(다른) 정본 값만 로컬 파일에 합친다. 그 전 파일은 `settings.json.bak-<yyyyMMdd-HHmmss>` 로 백업한다.
- 정본에는 모든 PC 에 같은 값만 둔다. PC 마다 다른 `profiles.list`(Windows Terminal 이 셸을 찾아 만드는 목록)는 넣지 않는다.
- JSON fragment([JSON fragment extensions](https://learn.microsoft.com/en-us/windows/terminal/json-fragment-extensions))는 쓰지 않는다. 공식 문서가 다루는 fragment 내용은 프로필(`profiles`)과 색 구성표(`schemes`)뿐이다. 정본의 `keybindings`·`copyOnSelect`·`copyFormatting`·`defaultProfile`·`newTabMenu`·`profiles.defaults` 를 fragment 에 둘 수 있다는 근거가 없다.

### 링크로 걸린 PC 옮기기

예전 셋업은 settings.json 을 정본으로 가는 링크로 걸었다. 그런 PC 는 셋업을 다시 실행하면 옮겨진다.

1. 확인(`-Mode JsonMerge -Check`)이 `다름: 링크(로컬 파일이 아님)` 을 낸다.
2. 맞춤(`-Mode JsonMerge`)이 링크를 먼저 지우고, 링크가 가리키던 내용에 정본 값을 합친 로컬 파일을 쓴다. 링크를 따라 쓰지 않으므로 정본은 바뀌지 않는다. 맞추기 전에 Windows Terminal 설정 창을 닫는다.
   - 링크가 가리키는 정본에는 이제 `profiles.list` 가 없다. 그래서 옮긴 로컬 파일에도 그 PC 의 프로필 목록(숨김 여부 등)이 없다. Windows Terminal 이 셸을 찾아 목록을 다시 만든다. 예전 값이 필요하면 아래 백업에서 옮긴다.
3. 링크를 걸 때 생긴 백업(`settings.json.bak-<시각>`, 링크 전의 로컬 파일)은 지우지 않는다. 링크 전에만 있던 값이 필요하면 사람이 백업에서 Windows Terminal 설정으로 옮긴다.
4. 링크로 걸린 동안 Windows Terminal 이 정본을 고쳐 루트 체크아웃에 변경이 남았으면, 셋업은 고치지 않는다(규칙 3). 끝 요약의 `할 일:` 에 남기고 사람이 버린다.

## nano

- nano 는 `~/.nanorc` 를 시작할 때 읽는다([nanorc(5)](https://www.nano-editor.org/dist/latest/nanorc.5.html)). 이 파일을 쓴다는 설명은 없다. 그래서 링크로 둔다.

## Codex 설정 스냅샷 (보관 전용)

[config/codex/config.toml](config/codex/config.toml)은 현재 PC의 `~/.codex/config.toml`을 바이트 그대로 보관한 복사본이다. Codex 는 이 파일을 스스로 다시 쓴다(프로젝트 trust·hook trust 상태 등). 그래서 링크로 걸지 않는다. 로컬 절대 경로와 자동 생성된 프로젝트·hook trust 상태도 포함한다. 위 설치 목록에 속하지 않으며 링크·자동 설치 대상이 아니다. 인증 파일, `hooks.json`, skills는 보관하지 않는다.

1. 갱신: 비밀값이 없는지 확인한 뒤 저장소 루트에서 `Copy-Item -LiteralPath "$HOME/.codex/config.toml" -Destination "pc-setup/config/codex/config.toml"`을 실행하고 diff를 확인해 커밋한다. 실행 중인 원본은 바꾸지 않는다.
2. 복구: 필요한 Git 버전의 복사본을 꺼내 경로·trust 상태가 현재 PC에 맞는지 확인한 뒤, Codex를 종료하고 기존 원본을 백업한 다음 수동으로 복사한다.
