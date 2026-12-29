"""현재 프로젝트에 SESSION.md 방식을 적용한다. 사용법은 ../SKILL.md 에 있다."""
import argparse
import json
import os
import re
import subprocess
import sys
from pathlib import Path

ASSETS = Path(__file__).resolve().parent.parent / "assets"
START, END = "<!-- session-md:start -->", "<!-- session-md:end -->"


class SetupError(Exception):
    pass


def git(cwd, *args):
    r = subprocess.run(["git", "-C", str(cwd), *args], capture_output=True, encoding="utf-8")
    return r.stdout.strip() if r.returncode == 0 else None


def read(path):
    """(LF 로 바꾼 본문, 원래 줄바꿈, BOM 여부)"""
    if not path.exists():
        return "", "\n", False
    raw = path.read_bytes()
    try:
        text = raw.decode("utf-8-sig")
    except UnicodeDecodeError as e:
        raise SetupError(f"{path} 가 UTF-8 이 아니다") from e
    return text.replace("\r\n", "\n"), "\r\n" if "\r\n" in text else "\n", raw.startswith(b"\xef\xbb\xbf")


def encode(text, newline, bom):
    return (b"\xef\xbb\xbf" if bom else b"") + text.replace("\n", newline).encode("utf-8")


def plan_settings(path):
    text, newline, bom = read(path)
    try:
        data = json.loads(text) if text.strip() else {}
    except json.JSONDecodeError as e:
        raise SetupError(f"{path} 를 JSON 으로 읽지 못했다: {e}") from e
    if not isinstance(data, dict):
        raise SetupError(f"{path} 의 최상위 값이 객체가 아니다")
    if data.get("autoMemoryEnabled") is False:
        return None
    data["autoMemoryEnabled"] = False
    m = re.search(r"\n([ \t]+)\"", text)
    indent = m.group(1) if m else "  "
    return encode(json.dumps(data, ensure_ascii=False, indent=indent) + "\n", newline, bom)


def plan_rules(path, block):
    text, newline, bom = read(path)
    if text.count(START) != text.count(END) or text.count(START) > 1:
        raise SetupError(f"{path} 의 session-md 표시가 짝이 맞지 않거나 여러 개다")
    if START in text:
        a, b = text.index(START), text.index(END) + len(END)
        if a > b:
            raise SetupError(f"{path} 의 session-md 표시 순서가 뒤집혔다")
        new = text[:a] + block.strip() + text[b:]
    else:
        new = (text.rstrip("\n") + "\n\n" if text.strip() else "") + block
    return None if new == text else encode(new, newline, bom)


def rule_files(top):
    """규칙을 넣을 파일. CLAUDE.md 가 AGENTS.md 를 불러오면 한 곳에만 넣는다."""
    agents, claude = top / "AGENTS.md", top / "CLAUDE.md"
    if not claude.exists():
        return [agents]
    if not agents.exists():
        return [claude]
    if claude.resolve() == agents.resolve() or re.search(r"(?m)(^|\s)@(\./)?AGENTS\.md\b", read(claude)[0]):
        return [agents]
    return [agents, claude]


def memory_dirs(root):
    slug = re.sub(r"[^A-Za-z0-9]", "-", str(root))
    homes = [Path.home() / ".claude", *sorted(Path.home().glob(".claude-*"))]
    if os.environ.get("CLAUDE_CONFIG_DIR"):
        homes.insert(0, Path(os.environ["CLAUDE_CONFIG_DIR"]))
    found = {}
    for home in homes:
        d = home / "projects" / slug / "memory"
        if d.is_dir() and any(d.glob("*.md")):
            found.setdefault(d.resolve(), d)
    return list(found.values())


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--scope", choices=["shared", "local"], default="shared")
    ap.add_argument("--check", action="store_true", help="쓰지 않고 바뀔 것만 보여 준다")
    args = ap.parse_args()

    cwd = Path.cwd()
    top_text = git(cwd, "rev-parse", "--show-toplevel")
    top = Path(top_text).resolve() if top_text else cwd
    root = top
    notes = []
    if top_text:
        first = (git(cwd, "worktree", "list", "--porcelain") or "").split("\n\n")[0].splitlines()
        if "bare" in first:
            notes.append("첫 워크트리가 bare 저장소다. SESSION.md 위치를 사용자와 정한다")
        elif first:
            root = Path(first[0].removeprefix("worktree ")).resolve()

    local = args.scope == "local"
    settings = top / ".claude" / ("settings.local.json" if local else "settings.json")
    rules = [top / "CLAUDE.local.md"] if local else rule_files(top)
    session = root / "SESSION.md"
    block = read(ASSETS / "rules.md")[0]

    # 쓰기 전에 모든 변경을 먼저 계산한다. 하나라도 실패하면 아무것도 쓰지 않는다.
    plans = [(settings, plan_settings(settings))]
    plans += [(p, plan_rules(p, block)) for p in rules]
    template = (ASSETS / "SESSION.template.md").read_bytes()
    plans.append((session, None if session.exists() else template))

    if top_text:
        exclude = Path(git(cwd, "rev-parse", "--path-format=absolute", "--git-path", "info/exclude"))
        wanted = ["/SESSION.md", "/SESSION.archive.md"]
        if local:
            wanted += ["/CLAUDE.local.md", "/.claude/settings.local.json"]
        text, newline, bom = read(exclude)
        missing = [w for w in wanted if w not in text.splitlines()]
        new = (text.rstrip("\n") + "\n" if text.strip() else "") + "\n".join(missing) + "\n"
        # 기록 파일이 잠깐이라도 git 에 보이지 않게 제외 목록을 먼저 쓴다.
        plans.insert(0, (exclude, encode(new, newline, bom) if missing else None))

        if git(root, "ls-files", "SESSION.md"):
            notes.append("SESSION.md 가 이미 git 에 커밋돼 있어 제외되지 않는다. 추적을 끊을지 사용자에게 묻는다")
        if not local:
            for p in [settings, *rules]:
                if git(top, "check-ignore", str(p)) and not git(top, "ls-files", str(p)):
                    notes.append(f"{p} 는 git 에서 무시된다. 새 워크트리에는 적용되지 않는다")
    if os.environ.get("CLAUDE_CODE_DISABLE_AUTO_MEMORY") == "0":
        notes.append("환경 변수 CLAUDE_CODE_DISABLE_AUTO_MEMORY=0 이 설정을 이기고 메모리를 켠다")

    for path, data in plans:
        if data is None:
            print(f"그대로: {path}")
            continue
        verb = "바꿈" if path.exists() else "만듦"
        if not args.check:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        print(f"{verb}{' 예정' if args.check else ''}: {path}")
    for d in memory_dirs(root):
        print(f"메모리: {d}")
    for n in notes:
        print(f"주의: {n}")


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    try:
        main()
    except (SetupError, OSError) as e:
        print(f"실패: {e}")
        sys.exit(1)
