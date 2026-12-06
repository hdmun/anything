# 외부 스킬 (external-skills.md)

**셋업**이 설치하거나 확인하는 **외부 스킬**의 **선언**이다. 진행 방법은 [SETUP.md](SETUP.md) 를 따른다. 방법이 `npx` 인 줄은 셋업이 설치하고, `Claude 플러그인` 인 줄은 확인만 한다.

## 기본 규칙

- **저장소** 칸은 GitHub 저장소 `owner/repo` 다.
- **에이전트** 칸의 이름은 `skills list` 의 표시 이름과 같다. `-a` 값은 Claude Code 가 `claude-code`, Codex 가 `codex`, Antigravity CLI 가 `antigravity` 다.
- **npx 확인**: 아래 두 명령은 설치하지 않으므로 계획 승인 전에 실행해도 된다.
  1. `npx skills add <저장소> -l` 로 저장소의 스킬 이름 목록을 얻는다.
  2. `npx skills list -g --json` 에서 그 이름마다 `source` 가 저장소와 같고, `agents` 에 에이전트 칸의 표시 이름이 모두 있으면 `그대로`다. 하나라도 빠지면 맞출 항목이다.
- **npx 맞춤**: `npx skills add <저장소> -g -a <-a 값 …> -s '*' -y` 를 실행하고, npx 확인으로 다시 확인한다. 이 명령 틀은 [SETUP.md](SETUP.md) 「지킬 규칙」 5 의 예외라서 공식 문서에서 찾지 않는다.
- **버전**: 확인하지 않는다.
- **의존**: npx 는 Node 에 의존한다. [apps.md](apps.md) 의 Node 가 `실패` 면 방법이 `npx` 인 줄은 시도하지 않고 `실패: Node 실패` 로 기록한다.
- **Claude 폴더**: `~/.claude` 와 서브 계정 폴더다. 서브 계정 폴더를 찾는 기준은 [../claude-statusline/README.md](../claude-statusline/README.md) 를 따른다. 서브 계정 폴더의 `skills` 는 `~/.claude/skills` 로 걸린 링크라 npx 를 폴더마다 다시 돌리지 않는다. 플러그인은 폴더마다 따로 있어서 폴더마다 확인한다.
- **Claude 플러그인 확인**: Claude 폴더마다 `plugins/installed_plugins.json` 의 `plugins` 에 플러그인 칸의 ID 가 `scope` 가 `user` 인 항목으로 있으면 그 폴더는 통과다. 모든 Claude 폴더가 통과하면 `그대로`, 아니면 `할 일` 이다.
  - 통과하지 못한 폴더마다 `할 일: <Claude 폴더>: <그 줄 절의 명령>` 을 남긴다. 서브 계정 폴더는 그 폴더를 `CLAUDE_CONFIG_DIR` 로 정하고 띄운 Claude Code 에서 실행한다고 덧붙인다.
  - 셋업은 이 플러그인을 설치하지 않는다. **확인 전용 선언**처럼 확인 단계에서 끝까지 확인하고 뒤에서 다시 확인하지 않는다.
- **중복 플러그인**: 에이전트 칸에 Claude Code 가 있는 `npx` 줄만 본다. Claude 폴더의 `installed_plugins.json` 에 있는 플러그인 가운데, 설치 폴더(`installPath`)의 `.claude-plugin/plugin.json` 의 `repository` 가 그 줄의 저장소를 가리키는 것이 있으면 중복이다.
  - 셋업은 그 플러그인을 지우지 않고, npx 설치도 그대로 한다. 플러그인 스킬은 `<플러그인>:<스킬>` 이름으로 로드되고 npx 는 `skills/` 에 넣으므로 서로 덮어쓰지 않는다.
  - 그 줄의 결과 말과 별개로 끝 요약의 `할 일:` 에 `<Claude 폴더> 의 <플러그인> 플러그인 제거 (스킬이 두 번 로드됨)` 를 남긴다. 개수는 그 줄의 결과 말로만 센다.

## 목록

| 외부 스킬 | 저장소 | 방법 | 에이전트 | 플러그인 | 왜 |
|---|---|---|---|---|---|
| mattpocock skills | `mattpocock/skills` | npx | Claude Code·Codex·Antigravity CLI | | 저장소의 스킬 전부를 세 에이전트에 같이 쓴다 |
| im-not-ai (Antigravity) | `epoko77-ai/im-not-ai` | npx | Antigravity CLI | | 한국어 윤문 스킬. Codex 는 Codex 전용 판을 써야 해서 셋업에서 빼고 [README.md](README.md) 의 안내로 사람이 설치한다 |
| im-not-ai (Claude) | `epoko77-ai/im-not-ai` | Claude 플러그인 | Claude Code | `humanize-korean@im-not-ai` | 서브에이전트 9개(`agents/`)를 쓰는 다중 호출 경로는 플러그인으로만 들어온다 |
| fluent-korean | `snflkd/fluent-korean` | Claude 플러그인 | Claude Code | `fluent-korean@fluent-korean` | Claude Code 출력 스타일 |
| pstack | `cursor/plugins` | Claude 플러그인 | Claude Code | `pstack@cursor-plugins` | Claude Code 전용 플러그인이라 플러그인으로만 들어온다 |

## im-not-ai (Claude)

- 설치 명령: `/plugin marketplace add epoko77-ai/im-not-ai` · `/plugin install humanize-korean@im-not-ai`

## fluent-korean

- 설치 명령: `/plugin marketplace add snflkd/fluent-korean` · `/plugin install fluent-korean@fluent-korean` · `/output-style fluent-korean:fluent-korean`
- 마지막 명령으로 출력 스타일을 고르면 그 폴더의 `settings.json` 에 `"outputStyle": "fluent-korean:fluent-korean"` 이 남는다. 셋업은 이 키를 확인하지 않는다.

## pstack

- 설치 명령: `/plugin marketplace add cursor/plugins` · `/plugin install pstack@cursor-plugins` · `/pstack:setup-pstack`
- 마지막 명령은 모델 선택을 `~/.claude/rules/pstack-models.md` 에 쓴다. 셋업은 이 파일을 확인하지 않는다.
