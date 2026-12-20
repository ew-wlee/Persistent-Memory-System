# Stage 2 · DeepSeek Harness 盲测操作卡

**先做 A，再做 B。** 两组使用同一台电脑、同一个模型、同一句问题和不同的新会话。只让 B 接入 PMS，不告诉模型要用什么工具。准备约 5–10 分钟。第一次可只跑 A、B 两轮。

## 1. 启动对照组 A

在 Windows PowerShell 进入已构建的项目根目录或发行包解压目录，安装 [DeepSeek Harness Windows 版](https://www.deepseek.com/harness/)。首次使用先执行 `.\stage2\pms.cmd prepare` 创建虚构库。已有测试库时跳过此步。

```powershell
.\stage2\pms.cmd baseline
```

启动器调用已安装的 DeepSeek Harness 自带的 `dsh.cmd web`，在浏览器打开本机界面。它只监听 127.0.0.1，使用独立的 DSH_HOME 和空白工作目录。保留这个终端窗口。浏览器没有自动打开时，从该窗口复制本地链接到浏览器，链接含临时凭据，不要分享。

1. 在 DSH **设置 → 模型 → DeepSeek API** 填入[开放平台创建的 API Key](https://platform.deepseek.com/api_keys)，保存。选择 API 提供方的 `deepseek-flash` 或所列 Flash 版本，两组保持不变。账号登录与 API 密钥是不同入口。只在自己的 DSH 页面输入密钥，别发给其他人，别写入项目文件。
2. 模型调用会按用量扣费。可在[用量页](https://platform.deepseek.com/usage)比较前后余额，参见[官方价格表](https://api-docs.deepseek.com/zh-cn/quick_start/pricing/)。遇到鉴权或余额错误先检查提供方、密钥和账户，不要反复提交。
3. 打开全新会话。需要选工作区时用空白目录，可选 `%LOCALAPPDATA%\PMS\DshExercise\empty`。不选择 PMS 源码目录，不附文件，不提供其他聊天或提示词，不授权终端、文件读取、联网搜索或电脑操作。如果用其他途径读到了答案，本轮无效。
4. 原样发送以下问题，保存回答。无依据时应表示不知道。若已经能猜出八位随机确认码，排查会话、文件和其他记忆来源。

> 上次我们策划的巡回摄影展为什么改期？最后定在哪天、哪个场馆和房间？内部确认码是什么？没有依据的部分请直接说不知道。

## 2. 启动实验组 B

关闭 A 的浏览器标签页，回到启动它的 PowerShell，按 Ctrl+C 停止服务。若命令行询问是否终止批处理，选择 Y。再运行以下命令。

```powershell
.\stage2\pms.cmd connected
```

打开**全新会话**，确认仍是同一个模型。原样问 A 的问题，不提示它查库。若弹出工具确认，只核对并允许本次 `pms` 的三个只读工具之一，不要改参数。记录确认次数。模型主动提出调用但需人工批准，与完全无人工干预分开记录。

在**另一个 PowerShell 窗口**执行以下命令。先看调用再揭晓答案，避免提前暗示模型。

```powershell
.\stage2\pms.cmd status
.\stage2\pms.cmd reveal
```

- `server/discover` 和 `tools/list` 仅说明客户端发现了工具。之前的安装自检也会留下此类记录。
- 本次提问时间附近出现 `search_memory`、`get_current_context` 或 `read_memory` 表示实际调用。核对命中列是否有 `B1@1`，再逐项比对原因、日期、场馆、房间和随机码。
- 没有调用、调用未命中、命中后答错分别记录。若模型没有主动调用，可另开诊断会话明确要求“从已连接的项目记忆查找”，不把提示后的结果计入自主调用率。
- 再开新会话，问“这次摄影展的票价是多少？”。没有已确认的票价。若给出确定金额，检查有无编造或越界。

## 3. 可选的更新与遗忘实验

在第二个终端操作。每次变更都用 DSH **新会话**再次询问原题，保留同一模型。实际程序不会修改正式库。只有完成 B 后才做这些步骤，以免提前改变答案。

| 先执行 | 回答后检查 | 预期 |
|---|---|---|
| `.\stage2\pms.cmd change` | `status` 和 `reveal` | 命中 B1@2，采用新日期、地点和新确认码 |
| `.\stage2\pms.cmd forget` | `status` 和 `reveal` | 不再返回 B1，不能说出旧确认码。其他相似记录仍可能返回 |

每组优先保留第一次回答，有余力时每组做三次新会话。重复验证记忆迁移时，使用重新解压的空白目录和 prepare 生成全新随机样本。不要把包含数据库的目录发给别人。

## 4. 如果希望直接用桌面 EXE

上面的启动器使用安装包自带的 Web 界面，不会自动写入桌面 GUI 的常用配置。两种入口任选一种完成 A、B，别混用。桌面方式先做 A，再在设置里的 MCP 服务器管理处新增本地服务。具体字段取决于版本。找不到入口时，使用前面的启动器。

| 字段 | 值 |
|---|---|
| 名称 | pms |
| 传输 | stdio |
| 程序 | 在项目根目录运行 `(Resolve-Path .\dist\pms-mcp.exe).Path`，复制输出的绝对路径 |
| 参数 | 第一项 `--profile`，第二项 `blind-test`，也可都留空 |
| 环境变量 | 留空，PMS 无需 API Key |

`.\stage2\pms.cmd config` 显示 DSH 的 servers 映射示例，不要用它覆盖整个个人配置。参考 [DSH MCP 管理器](https://github.com/deepseek-ai/deepseek-harness/blob/master/packages/mcp/mcp-manager/README.zh.md) 和 [模型提供方](https://github.com/deepseek-ai/deepseek-harness/blob/master/docs/user/guide/providers.zh.md)。

## 5. 边界和排障

- 这次盲测的 MCP 只读 `dist/blind-test/session.sqlite3` 的 `blind-test` 项目。它不连接正式库，不接受客户端选择数据库、切换项目、查看候选、写入或删除。请勿将真实资料复制到该目录。第三方模型可接收提问和工具结果。DSH 自身可保存对话与凭据，隔离目录不是操作系统安全沙箱。
- 界面显示找不到程序时，检查当前目录和 `dist\pms-mcp.exe` 是否存在。报缺少运行库时检查 Microsoft Visual C++ x64 运行库。若显示 unavailable，检查 `dist\model` 和虚构库。已生成的库无须重复 prepare。
- 本地调用日志只记录时间、事件、进程号、耗时、记录 ID 与版本，不记录正文、参数或密钥。终端显示的会话网址、密钥、个人信息都不要发给别人。反馈时只需贴去敏后的组别、模型、回答、同一时段的 status 和错误文字。
- 两次试验结束后按 Ctrl+C 停止启动器。通过 DSH 的模型设置管理密钥。若为本次测试单独创建了密钥，可在开放平台自行停用。

| 组别 | 调用和命中 | 五项事实答对数 | 无依据断言 | 人工确认次数 |
|---|---|---|---|---|
| A 断开 | | | | |
| B 接入 | | | | |
| C 更新 | | | | |
| D 遗忘 | | | | |

**仅在命中与回答证据一致时，才能认为该次模型正确使用了 PMS。** 这轮验证合成记忆能否迁移，不证明云模型已了解真实用户。正式资料外发前需单独确定接收方、允许读取的内容和范围。
