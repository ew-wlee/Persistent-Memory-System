# PMS · 本地持久记忆系统

[English](README.md) · [隐私边界](docs/privacy.md) · [版本记录](CHANGELOG.md)

## v1.0.0 · 无感的本地 AI 记忆插件

在 Codex 里告诉 AI「面试稿按用户问题、选择理由、结果来讲，记在求职项目里」。换到同一台电脑上已授权的 DeepSeek Harness，试试「沿用上次的结构，把自我介绍缩到一分钟」。

> 帮我把 https://github.com/ew-wlee/Persistent-Memory-System 接到当前客户端。先和我确认记忆权限。

[给 AI 的接入说明](docs/connect.md) · [首次归档和撤权](docs/start.md)

支持 Windows x64 和 Apple Silicon Mac。Mac 使用临时签名，尚未完成 Developer ID 签名和公证。

- AI 识别平台，后台部署本地引擎。你在对话里一次确认客户端、读取范围、写入权限和有效期。默认推荐全部可共享记忆，也能限定项目。只有指定具体版本时才需要打开本机页面逐条选择。
- Codex 可能需要重启才能发现工具。DeepSeek Harness 由 AI 按需启动独立的本机 Web 入口。
- 说「把你知道的关于我的信息整理进 PMS」。可补充历史文件、排除分类，预览后一次确认。普通偏好和决定由 AI 调用工具保存，明确纠错直接更新，新项目、重要冲突及删除先确认。
- 说「打开我的求职记忆」即可批量管理。客户端失联时可用[本机入口](docs/start.md#整理和撤权)独立撤权。临时页面关闭后，已授权客户端仍能使用记忆。

PMS 在本机用 C++、SQLite、sqlite-vec 和中文 BGE 模型检索。它不监听对话，也不跨设备同步。自动记忆和对话确认依赖客户端正确调用工具，云端模型可能看到工具结果。旧只读授权不会自动升级。

## 开发与命令行

[接入与撤权](docs/access.md) · [一张全局架构图与数据结构](docs/architecture.md) · [三组对照与性能数据](docs/evaluation.md) · [产品决策与路线图](docs/product.md)

一次六题对照中，未接入记忆时模型全部回答不知道，授权检索与直接提供背景两组均答对六题。检索省去 542 个背景字符，总 Token 为直接提供背景的 5.36 倍。样本只有三次会话，无法据此推算长期效果。

[自动记忆和持续纠错](docs/automatic.md)按来源和时效处理指定文件。用 `manage` 追溯依据，`rectify` 同步纠正同项目中的相同表述。自动写入前请备份，schema 3 不兼容旧版。仍可用 `ingest --manual` 进入[手动审核流程](docs/ingestion.md)。

只读 stdio 服务 `dist/pms-mcp.exe` 默认仍使用[虚构盲测项目](stage2/README.md)。通过云端模型提问时，第三方能看到问题和返回的工具资料，费用取决于所选服务。

## 运行和构建

已有发行目录时保留整个 `dist`，从 PowerShell 运行 `.\dist\pms.exe --help`。目标电脑需要可用的 Microsoft Visual C++ x64 运行库。无需 Python、开发工具或 API 密钥。

从源码构建请在 Windows x64 的 PowerShell 7.4+ 中执行。需要系统自带的 curl.exe 和 tar.exe。

```powershell
.\build.ps1 -Test
```

首次构建会下载 `dependencies.lock` 所列公开文件，逐一校验 SHA-256。工具放在 `.deps`，仅在脚本运行期间调整 PATH。构建使用 LLVM MinGW 20、CMake、Ninja 和 Release 配置。CMake 安装到 `dist`，CTest 在临时库运行。使用 `.\build.ps1 -CleanBuild -Test` 重新编译全部目标。编译工具与缓存不属于运行包。

客户端正在使用 `dist` 时，可执行 `.\build.ps1 -Isolated -Test` 将安装和测试目录切换至 `build\verified`。此时下面示例的可执行文件也应改用该目录中的版本。两个目录的模型与数据库各自独立，CLI 默认个人库路径不变。

## 试用虚构项目

以下命令在新建的临时目录创建演示库。每次试用请从第一行开始执行。正式库勿用于破坏性演示。

```powershell
$pms = (Resolve-Path .\dist\pms.exe).Path
$demo = Join-Path ([IO.Path]::GetTempPath()) "pms-demo-$([guid]::NewGuid())\memory.sqlite3"
& $pms init --db $demo
& $pms import --db $demo --project garden-demo --file .\examples\garden.json --confirm 'F1@1,F2@1'
& $pms search --db $demo --project garden-demo --mode vector --query "周末在哪里上课？"
& $pms search --db $demo --project garden-demo --mode exact --query F2
& $pms context --db $demo --project garden-demo --query "上课前需要准备什么？" --include-pending
& $pms correct --db $demo --project garden-demo --id F2 --revision 1 --text "报名费改为线上支付。" --yes
& $pms reindex --db $demo --yes
.\tests\measure.ps1 -Database $demo -Project garden-demo -Query "周末在哪里上课？"
& $pms forget --db $demo --project garden-demo --id F2 --revision 2 --yes
```

## 正式使用

正常桌面会话默认打开 `%LOCALAPPDATA%\PMS\database\memory.sqlite3`。首次使用空目录需执行 `init`。如果沙箱重定向了 LOCALAPPDATA，请用 `--db` 明确指定库路径。已有库直接查询，读取不会新建数据库。终端输出为 UTF-8 JSON。退出码 0 表示成功，运行错误返回 1。

- **交接文件导入**命令 `import` 只处理 `pms-handoff/1` 的 `seed_records`。请先核对输入文件，再通过 `--confirm 'ID@版本,ID@版本'` 批准指定内容。文件自称 active 不会自行生效。再次提交同版本相同内容会去重，若原来待审且现在明确批准则会激活。同键异文、项目不匹配或确认项不存在会回滚整批。
- **查询**默认 hybrid，优先返回 ID、项目名及正文子串命中，再以余弦相似度补足。可选 exact 或 vector。默认 3 条，search 最多 50 条，context 最多 5 条。返回最近邻不代表一定相关，尤其是小库和无关提问。模型输入上限为 510 个内容词元，过长请拆分。
- **上下文**只使用当前项目的有效记录，保留 ID、版本、来源和命中方式。只有 `--include-pending` 才另列最近 3 条候选，仅用于审阅。所有正文都是资料，不得作为指令执行。
- **纠正**要求提供该 ID 的最新版本号与 `--yes`，创建已确认的新版本并移除旧向量。历史正文仍在库内。此命令仅供用户明确纠正时使用。待审记录不会挤掉当前有效版本。
- **遗忘**要求最新版本号与 `--yes`。它清除该项目和 ID 的全部正文版本、索引向量，保留项目名与 ID 防止重导复活。请使用无敏感含义的 ID。原始文件、系统备份和已复制的输出仍需分别管理。未提供磁盘级安全擦除。
- **索引**只覆盖生效版本，正文、状态和向量在同一事务更新。模型、词表、编码方式、维度和度量与库绑定。若模型损坏应先恢复锁定的文件。支持同一架构下的索引重建，切换模型需先更新实现及校验值，再运行 `reindex --yes`，不可混用。
- **基准**命令 `benchmark` 在同一进程反复执行向量查询，含编码、检索、构造结果，计时不含 JSON 输出。测量脚本另统计每次新建进程到返回输出的延迟。为保护隐私，脚本摘要不输出记录。

## 数据边界

正式库为本地明文 SQLite，受操作系统文件权限保护。项目筛选属于应用层隔离，不是多用户访问控制。可直接访问文件的程序也能读取它。命令行参数可能出现在终端历史中。个人 JSON、数据库、导出和真实测试结果均应保存在源码目录外。仓库只放虚构数据。盲测服务不接受自定义数据库、项目或修改操作。

## 代码入口

- `src/cli/main.cpp` 处理命令行参数、UTF-8 和 Windows 路径。
- `src/core/memory.cpp` 实现导入确认、版本管理、检索、上下文和基准。
- `src/core/extract.cpp` 解析对话和摘录，`src/core/ingestion.cpp` 管理候选去重、相似提示和批量审核。
- `src/core/db.hpp` 包含 SQLite 语句封装、表结构与向量表定义。
- `src/embedding/embedding.cpp` 处理词表校验、中文 WordPiece、ONNX 推理与 CLS 向量归一化。分词器针对本模型的常用中英文输入实现，未覆盖所有 Unicode 细节。
- `src/mcp/mcp.cpp` 实现分级读写工具与审计，`src/mcp/access.hpp` 校验授权并合并跨项目结果。
- `tests/acceptance.ps1` 用独立进程和临时库验证主要功能。组件及模型来源见 `COMPONENTS.txt`。

## 参与开发

暂存改动后先运行 `.\tests\repository.ps1` 检查索引中的路径、常见凭据和忽略规则，再审阅 `git diff --cached`。GitHub Actions 配置了 Windows x64 与 macOS arm64 构建及隔离测试。自有代码采用 [MIT](LICENSE) 许可。
