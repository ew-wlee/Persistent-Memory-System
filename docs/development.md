# PMS developer guide

[Overview](../README.md) · [简体中文](development-zh.md) · [macOS build](connect.md#developer-builds)

[Architecture and schema](architecture.md) · [Client setup](access.md) · [Experiment and benchmark](evaluation.md) · [Product decisions and roadmap](product.md)

**Three-session pilot.** With eight selected records, the model answered six questions using MCP and six with inline context. It abstained on all six without context. MCP required 542 fewer typed background characters but used 5.36× the reported tokens of the inline condition. See the [measurement limits](evaluation.md).

The CLI processes only the files you supply. See [automatic intake and correction](automatic.md) or the [manual workflow](ingestion.md). Back up before the first schema 3 write. Older binaries cannot reopen upgraded databases.

## Build on Windows and try an empty database

From the repository root in PowerShell 7.4+ on Windows x64, run the following with the Microsoft Visual C++ x64 runtime installed. The first build downloads the tools, SQLite, ONNX Runtime and the model in [dependencies.lock](../dependencies.lock) using Windows curl and tar. Each download is checked against its SHA-256 digest. Inference runs locally.

```powershell
.\build.ps1 -Test
.\dist\demo.ps1
$db = Join-Path $env:TEMP "pms-demo-$([guid]::NewGuid())\memory.sqlite3"
.\dist\pms.exe init --db $db
.\dist\pms.exe import --db $db --project garden-demo --file .\examples\garden.json --confirm 'F1@1,F2@1'
.\dist\pms.exe search --db $db --project garden-demo --mode vector --query '周末在哪里上课？'
.\dist\pms.exe context --db $db --project garden-demo --query '上课前需要准备什么？' --include-pending
```

The [garden example](../examples/garden.json) has two reviewed records. F1 explains why a class moved to the greenhouse. F3 is an unconfirmed suggestion and appears only under `pending_review`. Use `.\dist\pms.exe --help` for correction, deletion, reindexing and benchmarking commands.

When a client is using `dist`, run `.\build.ps1 -Isolated -Test` and use `build\verified` instead of `dist` for this CLI demo. Both CLI builds share the same default personal database when `--db` is omitted.

## Try a read-only MCP client

After building on Windows run `.\dist\demo.ps1` in PowerShell 7.4+. It uses a temporary fixture and prints ranked candidates. Follow [client setup](access.md) for a real grant. The server exposes `search_memory`, `read_memory` and `get_current_context`. A cloud client can send questions and tool responses to its provider. Without explicit access settings the server stays in [Stage 2 exercise mode](../stage2/README.md).

## How the pieces fit

| Module | Responsibility |
| --- | --- |
| [Core](../src/core) | SQLite transactions, review state, revision history, deletion markers and project-scoped sqlite-vec retrieval |
| [Embedding](../src/embedding) | WordPiece tokenization, ONNX Runtime and normalized 512-dimensional BGE vectors |
| [CLI](../src/cli) | Native paths, UTF-8 JSON and explicit approval of record revisions |
| [MCP](../src/mcp) | Scoped stdio tools, single-use previews, separate read-only fixture and minimal audit |

Hybrid search ranks exact matches first and fills remaining slots with nearest neighbors. A similarity score alone does not establish relevance. The tokenizer covers common Chinese and English inputs and accepts up to 510 content tokens.

## Contributing

Run `.\tests\repository.ps1` after staging, inspect `git diff --cached`, then run `.\build.ps1 -CleanBuild -Test`. [Windows and macOS CI](../.github/workflows/windows.yml) checks the tracked files and runs both [CLI](../tests/acceptance.ps1) and [MCP](../tests/mcp.ps1) tests in temporary databases. No API credentials or external AI clients are needed.

Original code is distributed under the [MIT license](../LICENSE). See [COMPONENTS.txt](../COMPONENTS.txt) for third-party notices and model sources.
