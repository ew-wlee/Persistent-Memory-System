# Client access · 客户端授权

For v1 follow the [conversational setup guide](connect.md). It stores separate grants in PMS/connections. Only explicitly writable project or full-library grants receive mutation tools. Current and future eligible revisions follow these two scopes. Fixed-revision grants remain read-only. Existing pms-access/1 files always remain read-only.

## Legacy Windows CLI and read-only MCP

For v0.6.0 wizard grants use the local connection page to revoke. Its files live under `%LOCALAPPDATA%\PMS\connections`. The commands below manage separate CLI grants. The owner-only `pms catalog --db FILE` command lists shareable versions locally, including full bodies. Do not paste this output into a chat.

Run from the extracted package or installed directory in PowerShell 7.4+. Use a fresh client alias per trust boundary. A grant shares only the selected revisions. The default server still opens the fictional exercise. Run `.\demo.ps1` to try the independent client without external accounts.

## 从虚构项目开始

```powershell
$db = Join-Path $env:TEMP "garden-$([guid]::NewGuid())/demo.sqlite3"
.\pms.exe init --db $db
.\pms.exe import --db $db --project garden-demo --file .\examples\garden.json --confirm 'F1@1,F2@1'
$g = .\access.ps1 grant -Client garden01 -Database $db -Hours 2 -Scopes @{'garden-demo'=@('F1@1')}
$reply = .\client.ps1 -Config "$($g.directory)/mcp.json" -Requests @(
    @{name='get_current_context';arguments=@{task='我周末去哪里上课？'}}
    @{name='read_memory';arguments=@{id='1/F1'}}
)
$reply.result.structuredContent.records
.\access.ps1 status -Client garden01
Get-Content "$($g.directory)/audit.jsonl" -Tail 5
```

The independent client accepts a trusted local config that runs an executable. Do not load downloaded configurations. For an existing personal database inspect `.\pms.exe manage --db $db --project garden-demo` locally. Use the current revision of each intended record. A multi-project example is `-Scopes ([ordered]@{garden=@('A@2','B@1');study='A@1'})`. The default lifetime is 24 hours. Grants expire after at most 90 days. Use `-Root` consistently for custom storage outside the checkout.

授权在本机用户目录下生成。一个别名对应一个授权主体，默认目录为 `%LOCALAPPDATA%\PMS\access\<client>`。下面四个文件是同一令牌的不同格式。为其他客户端重新签发独立授权。生成文件不会修改全局设置。只把需要的配置交给受信任的本地客户端。所有配置都含明文访问令牌，不能发给模型、放入仓库或粘贴到聊天里。

| 客户端 | 使用方式 |
| --- | --- |
| 独立 PowerShell 客户端 | 上述 `client.ps1`，可加 `-Modern` 测试无状态发现 |
| Codex | 将 `codex.toml` 中的独立 `[mcp_servers.pms]` 配置放进专用 CODEX_HOME 的 config.toml。`codex mcp list` 检查，重新启动对应会话。在源码目录可以用 `.\tests\codex-probe.ps1 -Config "$($g.directory)/codex.toml" -Query '上课'` 测试临时会话，无需模型调用 |
| DeepSeek Harness | 已有 web 配置用 `dsh web --patch "$($g.directory)/web.yml"`。本次测试的 headless 版本缺少 MCP 管理器，`headless.yml` 会插入插件并启用凭据服务。先用 `--dump-config` 在本地核查，输出包含令牌。补丁替换对应插件配置，优先使用独立环境。模型和登录方式另由该环境配置 |
| Cursor 等支持 stdio 的客户端 | 将 `mcp.json` 中的 `pms` 条目合入客户端私有 MCP 配置，不要覆盖其他服务。此模板尚未在 Cursor 内实测 |

在信任的环境中运行，授权期间任何能使用该客户端工具的会话都可能读到全部授权条目。需要隔离时禁用其他文件、命令、网络和历史工具。不要给不可信客户端直接文件权限。模型服务可能保留问题、工具结果或推理记录。

```powershell
.\access.ps1 revoke -Client garden01
.\access.ps1 status -Client garden01
```

撤销使后续调用失效。已经开始的查询、导出的片段和对话副本不会被撤回。修改授权先撤销再重新签发，替换客户端配置并重启。若记录被纠正、过期或遗忘，原授权不会自动跟随新版本。status 反映授权文件状态，实际可读范围还取决于当前库。使用完后清理客户端的副本。

## Server contract

- `pms-mcp.exe --access ABSOLUTE_DIRECTORY` reads `PMS_ACCESS_TOKEN` from the environment. A random 256-bit bearer token selects a SHA-256-named policy file. Client names and protocol metadata provide no authority. Possession of a copied token and access to its directory grants the same privileges. This is application-level isolation within a trusted OS account.
- Each tool call reloads the grant, checks its expiry and opens SQLite read-only. Up to eight projects, each with at most 256 explicit ID, revision and body digest pins. Searches select eligible keys before exact matching or KNN limits. Project-scoped reads are separate transactions. A live write can fall between projects. The model stays loaded until exit.
- `search_memory(query)` and `get_current_context(task)` return up to three rows across scopes. The latter uses the same relevance threshold as CLI context on schema 3. Pass the exact returned ID to `read_memory(id)`. The prefix is the one-based scope position. No project names, raw citations, paths or conflict details leave this adapter. IDs and text are still visible. A miss is an empty array. Invalid arguments and writes are rejected. `propose_update` remains reserved for Stage 4 and is not advertised.
- A grant must be valid at startup. Invalid credentials, unreadable policy or missing audit storage fail closed. The audit file contains timestamps, client alias, event, PID, count and elapsed milliseconds. Treat these as local metadata. Audit is per launch/tool event, not a tamper-proof record. Never reuse the Stage 2 exercise directory for personal data.
