"""Run real MCP stdio requests against the repository or installed provider (.mjs: node, .py: this Python)."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time


sys.stdout.reconfigure(encoding="utf-8")
provider = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).with_name("statusline.mjs")
if provider.suffix == ".py":
    command = [sys.executable, "-u", str(provider)]
else:
    node = shutil.which("node")
    assert node, "node 를 찾지 못했다"
    command = [node, str(provider)]
uri = "ui://codex-statusline/footer"


def read(state):
    return {"uri": uri, "_meta": {"com.openai/codex-statusline-state": state}}


def snapshot(thread_id, model, cwd, percentage):
    return {"thread": {"id": thread_id, "model": {"display_name": model, "reasoning_level": "high"},
                       "workspace": {"cwd": cwd},
                       "usage": {"context": {"used_percentage": percentage}}}}


requests = [
    ("initialize", {}),
    ("tools/list", {}),
    ("resources/read", read(snapshot("one", "GPT-6", "C:/작업/one", 42.4))),
    ("resources/read", read({"thread": {"model": {"display_name": "GPT-6"},
                                       "workspace": {"cwd": "C:/one"},
                                       "usage": {"context": {}}}})),
    ("resources/read", read(snapshot("two", "GPT-6 mini", "D:/two", 0))),
    ("resources/read", read({})),
    ("resources/read", {"uri": "ui://unknown/footer"}),
]
rich = snapshot("rich", "GPT-6", "C:/work", 85)
rich["thread"]["usage"]["context"].update(used_tokens=124000, context_window_size=200000)
rich["thread"]["usage"]["cost"] = {"total_cost_usd": 1.23}
rich["account"] = {"rate_limits": [{"limit_id": "codex", "limit_name": None,
    "primary_limit": {"used_percent": 30, "window_minutes": 300,
                      "resets_at": time.time() + 7800},
    "secondary_limit": {"used_percent": 110, "window_minutes": 10080, "resets_at": None}}]}
requests.append(("resources/read", read(rich)))
requests.append(("resources/read", read(snapshot("next", "GPT-6", "C:/work", 1))))
home = Path(tempfile.mkdtemp(prefix="codex-statusline-check-"))  # never the real ~/.codex
cache = home / "statusline-rate-limits.json"


def run(requests):
    wire = [{"jsonrpc": "2.0", "id": i, "method": method, "params": params}
            for i, (method, params) in enumerate(requests)]
    wire.insert(1, {"jsonrpc": "2.0", "method": "notifications/initialized"})
    result = subprocess.run(
        command,
        input="".join(json.dumps(request) + "\n" for request in wire),
        capture_output=True, text=True, encoding="utf-8", timeout=5, check=True,
        env={**os.environ, "CODEX_HOME": str(home)},
    )
    assert not result.stderr, result.stderr
    return [json.loads(line) for line in result.stdout.splitlines()]


def plain(node):
    if isinstance(node, str):
        return node
    return "".join(plain(child) for child in node.get("children", []))


def row_text(row):
    return (" " * row["props"]["gap"]).join(
        (row_text(child) if child.get("type") == "row" else plain(child)).strip()
        for child in row["children"])


def tree_of(reply):
    return json.loads(reply["result"]["contents"][0]["text"])


def labels_of(reply):
    return [plain(item) for row in tree_of(reply)["children"]
            for item in row["children"] if row["type"] == "row" and plain(item) != "|"]


def styled(node, label, **props):
    if isinstance(node, str):
        return False
    return (plain(node) == label and all(node.get("props", {}).get(k) == v for k, v in props.items())
            or any(styled(child, label, **props) for child in node.get("children", [])))


replies = run(requests)
assert [reply["id"] for reply in replies] == list(range(len(requests)))
assert replies[0]["result"]["capabilities"] == {"tools": {}, "resources": {}}
tool, = replies[1]["result"]["tools"]
assert tool["name"] == "statusline"
assert tool["_meta"]["openai/ui"]["entrypoints"] == [
    {"type": "statusline", "resourceUri": uri}
]
expected = [
    ["🤖 GPT-6 (high)", "📁 one", "🧠 ████░░░░░░ 42%"],
    ["🤖 GPT-6", "📁 one", "🧠 ░░░░░░░░░░ 0%"],
    ["🤖 GPT-6 mini (high)", "📁 two", "🧠 ░░░░░░░░░░ 0%"],
    ["🧠 ░░░░░░░░░░ 0%"],
]
for reply, labels in zip(replies[2:6], expected):
    resource, = reply["result"]["contents"]
    assert resource["uri"] == uri
    assert resource["mimeType"] == "application/json"
    tree = json.loads(resource["text"])
    assert row_text(tree) == " | ".join(labels)
    assert tree["type"] == "row" and tree["props"] == {"gap": 1, "wrap": "wrap"}
    assert labels_of(reply) == labels
    assert len(tree["children"]) == (3 if len(labels) > 1 else 1)
    for row in tree["children"]:
        if row["type"] != "row":
            assert plain(row) == "|"
            continue
        assert row["props"]["gap"] == 1
        children = row["children"]
        assert plain(children[0]) != "|" and plain(children[-1]) != "|"
        assert all(plain(child) == "|" for child in children[1::2])
assert replies[6]["error"]["code"] == -32602
tree = json.loads(replies[7]["result"]["contents"][0]["text"])
labels = labels_of(replies[7])
assert labels[:4] == ["🤖 GPT-6 (high)", "📁 work", "🧠 █████████░ 85%", "124k/200k"]
assert len(tree["children"]) == 3
assert plain(tree["children"][1]) == "|"
for row in tree["children"]:
    if row["type"] != "row":
        continue
    assert row["props"]["gap"] == 1
    assert all(plain(child) == "|" for child in row["children"][1::2])
assert tree["children"][0]["props"]["wrap"] == "nowrap"
assert row_text(tree["children"][0]) == "🤖 GPT-6 (high) | 📁 work"
assert labels[4].startswith("⏳ codex 5h 30% (🔄 2h")
assert labels[4].endswith("  7d 100%")
assert labels[5:] == ["💰 $1.23"]
assert plain(tree).count("⏳") == 1 and plain(tree).count("codex") == 1
assert styled(tree, "GPT-6", color="status-model", weight="bold")
assert styled(tree, " (high)", color="status-metadata")
assert styled(tree, "|", color="status-metadata")
assert styled(tree, "░", color="status-metadata")
assert styled(tree, " 85%", color="red")
assert styled(tree, "30%", color="green") and styled(tree, "100%", color="red")
assert styled(tree, "124k/200k", color="status-metadata")
assert styled(tree, "$1.23", color="green")
assert styled(tree, labels[4][labels[4].index(" (🔄"):labels[4].index("  7d")], color="status-metadata")
# no rate_limits in the snapshot -> last saved value from the cache
assert json.loads(cache.read_text(encoding="utf-8")) == rich["account"]["rate_limits"]
cached = labels_of(replies[8])
assert cached[3].startswith("⏳ codex 5h 30% (🔄 2h") and cached[3].endswith("  7d 100%")
# cached window whose reset time has passed -> 0%, no reset time
stale = json.loads(cache.read_text(encoding="utf-8"))
stale[0]["primary_limit"]["resets_at"] = time.time() - 60
cache.write_text(json.dumps(stale), encoding="utf-8")
assert labels_of(run([("initialize", {}), requests[2]])[1])[3:] == [
    "⏳ codex 5h 0%  7d 100%"]
# broken cache -> limits omitted, statusline still renders
cache.write_text("{broken", encoding="utf-8")
assert labels_of(run([("initialize", {}), requests[2]])[1]) == expected[0]
# Multiple accounts/windows retain their names; missing durations remain distinguishable.
limits_only = {"account": {"rate_limits": [
    {"limit_name": "review", "primary_limit": {"used_percent": 50, "window_minutes": 90},
     "secondary_limit": {"used_percent": 80}},
    {"limit_id": "codex", "secondary_limit": {"used_percent": -5, "window_minutes": 30}},
    {"limit_id": "empty"},
]}}
reply, = run([("resources/read", read(limits_only))])
assert labels_of(reply) == ["🧠 ░░░░░░░░░░ 0%", "⏳ review 1h30m 50%  secondary 80%", "⏳ codex 30m 0%"]
assert len(tree_of(reply)["children"]) == 1
assert styled(tree_of(reply), "50%", color="yellow")
assert styled(tree_of(reply), "80%", color="red")
cache.unlink()
reply, = run([("resources/read", read({"thread": {"usage": {
    "context": {"used_tokens": 0, "context_window_size": 200000},
    "cost": {"total_cost_usd": 0}}}}))])
assert labels_of(reply) == ["🧠 ░░░░░░░░░░ 0%", "0/200k", "💰 $0.00"]
# Explicit zero/null and missing percentage/context/usage/thread always show an empty gauge.
zero_states = [
    snapshot("zero", "GPT-6", "C:/work", percentage) for percentage in (0, None)
] + [{"thread": {"usage": {"context": {}}}}, {"thread": {"usage": {}}},
     {"thread": {}}, {}]
zero_states += [{"thread": {"model": {"display_name": "GPT-6"}}},
                {"thread": {"workspace": {"cwd": "C:/work"}}}]
for reply in run([("resources/read", read(state)) for state in zero_states]):
    assert labels_of(reply)[-1] == "🧠 ░░░░░░░░░░ 0%"
    assert row_text(tree_of(reply)) == " | ".join(labels_of(reply))
    assert styled(tree_of(reply), "░░░░░░░░░░", color="status-metadata")
    assert styled(tree_of(reply), " 0%", color="green")
print("RENDER TREE: " + json.dumps(tree, ensure_ascii=False))
print("RENDER TEXT: " + row_text(tree))
home.rmdir()
print("PASS: MCP handshake, tools/list, resource reads, grouped layout/styles, missing optional fields, thread switch, invalid URI, rate limit cache, multiple limits")
