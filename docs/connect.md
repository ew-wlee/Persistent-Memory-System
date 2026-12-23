# Connect PMS from a local AI conversation

Use this procedure when the user requests installation. A question about PMS alone does not authorize installation. Keep credentials and memory contents out of the setup transcript.

1. Identify the current client and platform. Only continue on a supported local machine where you can run programs. Use the v1.0.0 tag of https://github.com/ew-wlee/Persistent-Memory-System in a fresh directory. Review the platform script before running it. For local development use a freshly built runtime. Never fall back to the v0.6 wizard.
2. Deploy in the current user's profile. The script prints the absolute path of the CLI. It does not authorize a client or open a window.

| Target | GitHub release | Local development |
| --- | --- | --- |
| Windows x64 | `$pms = & ./install.ps1` | `$pms = & ./install.ps1 -LocalArchive ./PMS-1.0.0-win-x64.zip` |
| Apple Silicon | `pms="$(bash install-mac.sh)"` | `pms="$(bash install-mac.sh build-mac/PMS)"` |

3. Run `& $pms connections` on Windows or `"$pms" connections` on Mac. Return the active scope if already connected. Do not replace a grant or upgrade it without explicit consent.
4. Ask once in the current conversation unless the user already provided all details. For example, “要让 Codex 在接下来 24 小时内读取当前和未来所有项目的可共享记忆，并允许新增、纠错和删除吗？也可以选只读、限定项目或指定版本。云端模型可能看到返回的内容。” Name the actual client. Explain that deletion requires conversational confirmation and that automatic saves require write access. Respect narrower choices. Installation alone does not grant memory access.
5. Only after approval, use the matching command below, with the actual client, duration (1–2160 hours) and scope. Replace the leading `pms` with the returned CLI invocation. Use `--write` only when explicitly approved. No browser is needed for full or project access.

```text
pms connect --client codex --scope all --hours 24 --write --yes
pms connect --client deepseek --scope projects --projects 花艺,绘画 --hours 24 --yes
```

For specific revisions, run `pms open` and let the owner select and authorize locally. Never read the catalog or connection files into chat. To change a scope, revoke the old grant only when requested, then create a new one. For revocation use `pms disconnect --client codex --yes` or substitute `deepseek`.

6. Tell the user whether configuration succeeded. Codex may require a restart to discover the tools. For DeepSeek Harness, launch the separate local Web profile with `pms harness` when requested. This does not change the native desktop profile. Do not claim the client has retrieved anything until a tool call has succeeded. Start archiving only the material the user has authorized.

## Developer builds

On Windows run `./build.ps1 -Isolated` then `./tests/package.ps1 -RuntimeOnly`. On Mac run `bash build-mac.sh`. The archive is a transport artifact for the script. Users should not need to choose their architecture, manually extract files, open a desktop application or paste tokens.
