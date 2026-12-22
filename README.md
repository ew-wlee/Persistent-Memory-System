# Persistent Memory System

[![Windows](https://github.com/ew-wlee/Persistent-Memory-System/actions/workflows/windows.yml/badge.svg)](https://github.com/ew-wlee/Persistent-Memory-System/actions/workflows/windows.yml)
[中文使用指南](README.zh-CN.md) · [Privacy](docs/privacy.md) · [Changelog](CHANGELOG.md) · [MIT](LICENSE)

## Install PMS on Windows x64 · v0.6.0 preview

[Download the setup wizard](https://github.com/ew-wlee/Persistent-Memory-System/releases/download/v0.6.0/PMS-Setup-0.6.0-win-x64.exe) · [中文首次使用与 DeepSeek Harness 接入](docs/start.md)

For a request to install PMS from this repository, use the signed-in user's private GitHub access. After permission to run a local installer, run the repository's [install.ps1](install.ps1) from a trusted checkout on the user's Windows desktop. It uses GitHub CLI to download and verify the pinned release before opening the wizard. If the client cannot access GitHub or start a desktop process, give the user the [release page](https://github.com/ew-wlee/Persistent-Memory-System/releases/tag/v0.6.0). Do not request tokens in chat. Leave database choice, credentials, sharing consent and real client interactions to the owner.

Already installed? Open **PMS 个人记忆** from Start. Use **打开 DeepSeek Harness** for a separate local web profile, or authorize Codex and restart it. The preview supports manual notes and read-only sharing. The ZIP is for developers.

PMS is a local memory store for AI agents on Windows x64. It keeps the source and revision of each record, retrieves relevant context in Chinese, and lets you correct or forget a record across sessions.

Give each client a short-lived grant for specific record revisions. Correcting a record removes the previous grant's access to that content.

[Architecture and schema](docs/architecture.md) · [Client setup](docs/access.md) · [Experiment and benchmark](docs/evaluation.md) · [Product decisions and roadmap](docs/product.md)

**Three-session pilot.** With eight selected records, the model answered six questions using MCP and six with inline context. It abstained on all six without context. MCP required 542 fewer typed background characters but used 5.36× the reported tokens of the inline condition. See the [measurement limits](docs/evaluation.md).

The CLI processes only the files you supply. See [automatic intake and correction](docs/automatic.md) or the [manual workflow](docs/ingestion.md). Back up before the first schema 3 write. Older binaries cannot reopen upgraded databases.

## Try it in an empty database

From the repository root in PowerShell 7.4+ on Windows x64, run the following with the Microsoft Visual C++ x64 runtime installed. The first build downloads the tools, SQLite, ONNX Runtime and the model in [dependencies.lock](dependencies.lock) using Windows curl and tar. Each download is checked against its SHA-256 digest. Inference runs locally.

```powershell
.\build.ps1 -Test
.\dist\demo.ps1
$db = Join-Path $env:TEMP "pms-demo-$([guid]::NewGuid())\memory.sqlite3"
.\dist\pms.exe init --db $db
.\dist\pms.exe import --db $db --project garden-demo --file .\examples\garden.json --confirm 'F1@1,F2@1'
.\dist\pms.exe search --db $db --project garden-demo --mode vector --query '周末在哪里上课？'
.\dist\pms.exe context --db $db --project garden-demo --query '上课前需要准备什么？' --include-pending
```

The [garden example](examples/garden.json) has two reviewed records. F1 explains why a class moved to the greenhouse. F3 is an unconfirmed suggestion and appears only under `pending_review`. Use `.\dist\pms.exe --help` for correction, deletion, reindexing and benchmarking commands.

When a client is using `dist`, run `.\build.ps1 -Isolated -Test` and use `build\verified` instead of `dist` for this CLI demo. Both CLI builds share the same default personal database when `--db` is omitted.

## Try a read-only MCP client

From the extracted Windows package run `.\demo.ps1` in PowerShell 7.4+. It uses a temporary fixture and prints ranked candidates. Follow [client setup](docs/access.md) for a real grant. The server exposes `search_memory`, `read_memory` and `get_current_context`. A cloud client can send questions and tool responses to its provider. Without explicit access settings the server stays in [Stage 2 exercise mode](stage2/README.md).

## How the pieces fit

| Module | Responsibility |
| --- | --- |
| [Core](src/core) | SQLite transactions, review state, revision history, deletion markers and project-scoped sqlite-vec retrieval |
| [Embedding](src/embedding) | WordPiece tokenization, ONNX Runtime and normalized 512-dimensional BGE vectors |
| [CLI](src/cli) | Windows paths, UTF-8 JSON and explicit approval of record revisions |
| [MCP](src/mcp) | Read-only stdio adapter, separate fixture and authorized modes, minimal audit |

Hybrid search ranks exact matches first and fills remaining slots with nearest neighbors. A similarity score alone does not establish relevance. The tokenizer covers common Chinese and English inputs and accepts up to 510 content tokens.

## Development

Run `.\tests\repository.ps1` after staging, inspect `git diff --cached`, then run `.\build.ps1 -CleanBuild -Test`. [Windows CI](.github/workflows/windows.yml) checks the tracked files and runs both [CLI](tests/acceptance.ps1) and [MCP](tests/mcp.ps1) tests in temporary databases. No API credentials or external AI clients are needed.

Original code is distributed under the [MIT license](LICENSE). See [COMPONENTS.txt](COMPONENTS.txt) for third-party notices and model sources.
