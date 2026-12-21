# 手动模式 · 本地导入与审核

`ingest --manual` 把指定文件中的用户陈述整理成候选。`review` 只读展示原文、来源、时效和相似项。`decide` 根据你列出的 ID 和版本整批处理。只有已确认且未过期的记忆才会出现在正式检索结果中。

默认自动模式见 [Stage 3.3 指南](automatic.md)。以下仅介绍手动模式。

**旧库兼容。** 0.3 可以读取旧库。首次成功执行 `ingest --manual` 或 `decide` 会在同一事务里把库从 schema 1 升到 2。0.2 无法打开升级后的库。若需保留回退能力，请在所有写入进程关闭后保留独立备份。只读审核不会升级。

## 用虚构资料试一次

在解压后的程序目录打开 PowerShell 7.4+。以下命令只使用新建的临时库。源码隔离构建对应目录为 `build\verified`。

```powershell
$pms = (Resolve-Path .\pms.exe).Path
$work = New-Item -ItemType Directory -Path (Join-Path $env:TEMP "pms-demo-$([guid]::NewGuid())")
$db = Join-Path $work.FullName 'demo.sqlite3'
$inputFile = Join-Path $work.FullName 'sources.json'
$decisions = Join-Path $work.FullName 'decisions.json'
& $pms init --db $db
@{
    format='pms-sources/1'
    project='garden'
    records=@(
        @{role='user';source='cursor';source_ref='thread1/msg1';text='我喜欢在阳台种薄荷。我计划学习插花。'}
        @{role='document';kind='experience';source='resume';source_ref='p1';text='在苗圃实习三个月'}
    )
} | ConvertTo-Json -Depth 6 | Set-Content -Encoding utf8 $inputFile
& $pms ingest --manual --db $db --project garden --file $inputFile
$page = & $pms review --db $db --project garden | ConvertFrom-Json
$page.records | Format-List id,revision,kind,text,metadata,source_ref,related
```

下面的虚构示例确认种植偏好，修改学习计划，拒绝实习摘录。编辑会保留原文并产生待审核的新版本。

```powershell
$pref = $page.records | Where-Object kind -eq preference
$goal = $page.records | Where-Object kind -eq goal
$exp = $page.records | Where-Object kind -eq experience
@{
    format='pms-review/1'
    project='garden'
    decisions=@(
        @{id=$pref.id;revision=$pref.revision;action='approve'}
        @{id=$goal.id;revision=$goal.revision;action='edit';text='我计划学习春季插花'}
        @{id=$exp.id;revision=$exp.revision;action='reject'}
    )
} | ConvertTo-Json -Depth 6 | Set-Content -Encoding utf8 $decisions
& $pms decide --db $db --project garden --file $decisions --yes
& $pms search --db $db --project garden --query '薄荷'
& $pms review --db $db --project garden --id $goal.id
```

## 输入格式

- **ChatGPT**。用 `pms.exe ingest --manual --db FILE --project P --file conversations.json` 读取解压后的 JSON 数组或单个带 mapping 的会话。沿 current_node 追溯父节点，只取当前分支可见的用户文本。忽略助手、系统、工具、附件、代码围栏和其他分支。source_ref 记录会话 ID、节点 ID、文本块序号和该块内的 UTF-16 起始偏移。observed_at 保留消息原时间，缺失时为 null。
- **整理过的摘录**。参见上面的 `pms-sources/1` 示例。每条提供 role、source、source_ref、text，可额外提供 observed_at 和 valid_until。user 默认走提取规则，document 必须带 kind。显式 kind 会把整条摘录作为一个已分类候选，请只提供核对过的单条内容。不能直接读取 PDF、Cursor 私有数据库或在线账号。
- **旧版交接文件**。继续用 `import` 读取 `pms-handoff/1`。旧版待审项同样可通过 review 和 decide 处理，缺失的证据字段不会被补造。

支持 profile、preference、experience、goal、project、decision、insight 和 state 八类。输入按 UTF-8 JSON 读取，导入文件上限 256 MiB，决策文件上限 16 MiB。提取阶段跳过超过 510 个 UTF-16 单元的单句。模型仍受 510 个内容词元限制。

## 审核与时效

- 默认每次列出 50 条待审项，`--limit 200 --offset 0` 可调整分页。has_more 表示还有下一页。写入后重新查询页面。用 `review --id ID` 查看指定 ID 的历史版本，包括拒绝项。
- 同项目中正文完全相同的记录跳过，保留首次来源。原句生成稳定 ID，重复导入不会撤销编辑、拒绝或遗忘。相同内容在其他项目独立管理。
- related 列出同页候选和正式库中最接近的相关项，最多 5 条。普通提示的余弦阈值为 0.78，同类且出现变化词时放宽至 0.52。possible_change 是人工复核提示。程序不会据此自动合并、改写或拒绝。
- approve 确认当前候选，reject 将其移出队列并保留审核历史。edit 可修改 text、kind 和 valid_until，后者设为 null 可清除期限。日期为含当日的 UTC 日期 YYYY-MM-DD。time_scope 记录历史、当前、临时或不明语境。只有显式期限控制过期过滤，历史信息可保留供查询。
- 要把新候选并入其他已生效 ID，用 `action='replace'` 并同时给出 target_id 和 target_revision。新候选须从第 1 版起均未经确认。其版本转入目标 ID 的历史，目标原有效版和向量退出检索，原候选 ID 禁止重导。想让两条记忆并存时用 approve。
- 每批每个 ID 只能出现一次，包括替换目标。缺项、版本冲突、非法日期或向量写入失败会回滚整批。结果不确定时先用 review 查询。确认之后如需修正，使用 correct 创建新版本。

## 数据边界

提取采用本地中英文规则，可能漏掉隐含偏好，也可能误判代述、假设或复杂时间关系。含常见凭据标记的原句会被跳过，其他内容仅尝试标记敏感程度。请先移除机密内容。visibility 为 private，项目和字段均不提供系统级权限控制。个人库、原始导出、终端输出和决策文件都可能含明文，请保存在仓库外。只读 MCP 仍绑定独立的虚构测试库。
