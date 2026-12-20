# Persistent Memory System

[![Windows](https://github.com/ew-wlee/Persistent-Memory-System/actions/workflows/windows.yml/badge.svg)](https://github.com/ew-wlee/Persistent-Memory-System/actions/workflows/windows.yml)
[中文使用指南](README.zh-CN.md) · [Privacy](docs/privacy.md) · [Changelog](CHANGELOG.md) · [MIT](LICENSE)

PMS is a local memory store for AI agents on Windows x64. It keeps the source and revision of each record, retrieves relevant context in Chinese, and lets you correct or forget a record across sessions.

**What works today** — The CLI manages local projects. The read-only MCP server demonstrates retrieval against a separate fictional project. Personal databases are inaccessible through this server. ChatGPT history import and authorized access to real projects are future work.

## Try it in an empty database

From the repository root in PowerShell 7.4+ on Windows x64, run the following with the Microsoft Visual C++ x64 runtime installed. The first build downloads the tools, SQLite, ONNX Runtime and the model in [dependencies.lock](dependencies.lock) using Windows curl and tar. Each download is checked against its SHA-256 digest. Inference runs locally.

```powershell
.\build.ps1 -Test
$db = Join-Path $env:TEMP "pms-demo-$([guid]::NewGuid())\memory.sqlite3"
.\dist\pms.exe init --db $db
.\dist\pms.exe import --db $db --project garden-demo --file .\examples\garden.json --confirm 'F1@1,F2@1'
.\dist\pms.exe search --db $db --project garden-demo --mode vector --query '周末在哪里上课？'
.\dist\pms.exe context --db $db --project garden-demo --query '上课前需要准备什么？' --include-pending
```

The [garden example](examples/garden.json) has two reviewed records. F1 explains why a class moved to the greenhouse. F3 is an unconfirmed suggestion and appears only under `pending_review`. Use `.\dist\pms.exe --help` for correction, deletion, reindexing and benchmarking commands.

When a client is using `dist`, run `.\build.ps1 -Isolated -Test` and use `build\verified` instead of `dist` for this CLI demo. Both CLI builds share the same default personal database when `--db` is omitted.

## Try a read-only MCP client

After a standard build, run `.\stage2\pms.cmd prepare` once, then `.\stage2\pms.cmd config` for the local stdio command. The [blind test guide](stage2/README.md) explains the comparison with and without access. The server exposes `search_memory`, `read_memory` and `get_current_context`. A cloud client can send questions and tool responses to its provider.

## How the pieces fit

| Module | Responsibility |
| --- | --- |
| [Core](src/core) | SQLite transactions, review state, revision history, deletion markers and project-scoped sqlite-vec retrieval |
| [Embedding](src/embedding) | WordPiece tokenization, ONNX Runtime and normalized 512-dimensional BGE vectors |
| [CLI](src/cli) | Windows paths, UTF-8 JSON and explicit approval of record revisions |
| [MCP](src/mcp) | Read-only stdio adapter bound to a synthetic database |

Hybrid search ranks exact matches first and fills remaining slots with nearest neighbors. A similarity score alone does not establish relevance. The tokenizer covers common Chinese and English inputs and accepts up to 510 content tokens.

## Development

Run `.\tests\repository.ps1` after staging, inspect `git diff --cached`, then run `.\build.ps1 -CleanBuild -Test`. [Windows CI](.github/workflows/windows.yml) checks the tracked files and runs both [CLI](tests/acceptance.ps1) and [MCP](tests/mcp.ps1) tests in temporary databases. No API credentials or external AI clients are needed.

Original code is distributed under the [MIT license](LICENSE). See [COMPONENTS.txt](COMPONENTS.txt) for third-party notices and model sources.
