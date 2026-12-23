"""Synthetic end-to-end exercise. No browser, external account or model API."""
import json
import os
import subprocess
import sys
import tempfile
from contextlib import ExitStack
from pathlib import Path
from urllib.request import Request, build_opener, ProxyHandler
from urllib.error import HTTPError

bin_dir = Path(sys.argv[1]).resolve()
windows = sys.platform == "win32"
http = build_opener(ProxyHandler({}))


def run(exe, *args, **env):
    proc = subprocess.Popen([bin_dir / (exe + (".exe" if windows else "")), *args],
                            env={**os.environ, **environment, **env},
                            stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            text=True, encoding="utf-8", cwd=home)
    def stop():
        proc.stdin.close()
        try:
            proc.wait(timeout=2)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()
        proc.stdout.close()
    cleanup.callback(stop)
    return proc


def page(action, **fields):
    request = Request(origin + "/api", json.dumps(dict(action=action, **fields)).encode(),
                      {"Origin": origin, "X-PMS": key, "Content-Type": "application/json"})
    with http.open(request, timeout=20) as response:
        return json.load(response)


def connect(client):
    config = json.loads((root / "connections" / client / "mcp.json").read_text(encoding="utf-8"))
    server = config["mcpServers"]["pms"]
    proc = run("pms-mcp", *server["args"], **server["env"])
    def call(name, **arguments):
        params = {"_meta": {"io.modelcontextprotocol/protocolVersion": "2026-07-28"}}
        if name:
            params.update(name=name, arguments=arguments)
        msg = dict(jsonrpc="2.0", id=1, method="tools/call" if name else "tools/list", params=params)
        proc.stdin.write(json.dumps(msg) + "\n")
        proc.stdin.flush()
        answer = json.loads(proc.stdout.readline())
        result = answer.get("result", {})
        if not name:
            return {tool["name"] for tool in result["tools"]}
        return result.get("structuredContent")
    return call


with ExitStack() as cleanup:
    home = Path(cleanup.enter_context(tempfile.TemporaryDirectory(dir=bin_dir.parent, prefix="pms-plugin 中文 "))).resolve()
    root = (home if windows else home / "Library/Application Support") / "PMS"
    environment = dict(LOCALAPPDATA=str(home), HOME=str(home), CODEX_HOME=str(home / "codex"))
    toml = home / "codex/config.toml"
    toml.parent.mkdir()
    initial = b'[mcp_servers.other]\ncommand = "fictional"\n'
    toml.write_bytes(initial)
    manager = run("pms-connect", "--print-url")
    origin, key = manager.stdout.readline().strip().split("/#")
    assert origin.startswith("http://127.0.0.1:") and len(key) == 64
    assert key.encode() not in http.open(origin, timeout=5).read()
    try:
        http.open(Request(origin + "/api", b"{}", {"Origin": origin}), timeout=5)
        raise AssertionError("Missing capability accepted")
    except HTTPError as error:
        assert error.code == 403
    assert not page("list")["records"]
    page("grant", client="codex", mode="all", write=True, hours=2)
    assert toml.read_bytes().startswith(initial)
    writer = connect("codex")
    assert "remember_memory" in writer(None)
    note = dict(project="花艺", kind="decision", text="周日的花艺课安排在温室。")
    pending = writer("remember_memory", **note)
    assert pending["new_projects"] == ["花艺"] and not page("list")["records"]
    result = writer("confirm_memory", confirmation=pending["confirmation"])
    assert result["saved"] == 1 and not writer("confirm_memory", confirmation=pending["confirmation"])
    item = result["records"][0]
    reader = connect("codex")
    assert reader("get_current_context", task="花艺课")["records"][0]["text"] == note["text"]
    print("PASS empty library, new project confirmation, recall in fresh session")
    page("grant", client="deepseek", mode="projects", projects=["花艺"], write=True, hours=2)
    peer = connect("deepseek")
    assert not peer("remember_memory", project="隔离", text="不允许")
    assert peer("remember_memory", project="花艺", text="报名时要带画笔。")["saved"] == 1
    assert writer("search_memory", query="画笔")["records"][0]["project"] == "花艺"
    extra = dict(project="绘画", text="下周画展在广场举行。", kind="project")
    batch = writer("preview_archive", items=[note, extra, extra, dict(note, text="电话 10000000000")])
    assert batch["skipped"] == 3 and batch["count"] == 1 and batch["categories"] == {"project": 1}
    added = writer("confirm_memory", confirmation=batch["confirmation"])["records"][0]
    assert not peer("read_memory", id=added["id"])["records"]
    assert reader("read_memory", id=added["id"])["records"]
    assert not peer("correct_memory", **added, text="不允许")
    print("PASS continuous all vs project scope, archive, deduplication and sensitive exclusion")
    page("revoke", client="deepseek")
    assert not peer("read_memory", id=item["id"])
    row = next(r for r in page("list")["records"] if r["id"] == item["id"])
    page("grant", client="deepseek", mode="records", records=[row], write=False, hours=2)
    pins = connect("deepseek")
    assert "correct_memory" not in pins(None) and pins("read_memory", id=item["id"])["records"]
    assert not pins("correct_memory", **item, text="不允许")
    stale = page("preview", items=[item, added])
    corrected = writer("correct_memory", **item, text="花艺课移至露台。")["records"][0]
    assert corrected["revision"] == 2
    assert not pins("read_memory", id=item["id"])["records"]
    assert reader("read_memory", id=item["id"])["records"][0]["revision"] == 2
    try:
        page("delete", confirmation=stale["confirmation"])
        raise AssertionError("stale delete accepted")
    except HTTPError:
        assert len(page("list")["records"]) == 3
    deletion = writer("preview_forget", items=[corrected, added])
    assert deletion["records"][0]["versions_to_erase"] == 2 and len(page("list")["records"]) == 3
    assert not writer("confirm_memory", confirmation="invalid")
    assert not writer("confirm_memory", confirmation=deletion["confirmation"])
    deletion = writer("preview_forget", items=[corrected, added])
    assert writer("confirm_memory", confirmation=deletion["confirmation"])["deleted"] == 2
    assert writer("remember_memory", **note)["skipped"] == 1
    print("PASS fixed revision, correction, stale batch rollback, one-use confirmation, forgetting")
    preference = dict(project="花艺", text="我喜欢水仙。", kind="preference")
    assert writer("remember_memory", **preference)["saved"] == 1
    conflict = writer("remember_memory", **dict(preference, text="我不喜欢水仙。"))
    assert conflict["records"][0]["replaces"]["text"] == preference["text"]
    assert writer("confirm_memory", confirmation=conflict["confirmation"])["saved"] == 1
    assert reader("search_memory", query="水仙")["records"][0]["text"] == "我不喜欢水仙。"
    print("PASS conflicting preference requires explicit confirmation")
    page("revoke", client="codex")
    assert not writer("remember_memory", **note) and toml.read_bytes() == initial
    page("close")
    assert manager.wait(timeout=5) == 0
    assert pins("search_memory", query="花艺")["records"] == []
    print("PASS live revocation, config restoration and independent session close")
