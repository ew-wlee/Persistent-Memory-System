# Stage 3.3 · 自动记忆与持续纠错

在 PowerShell 7.4+ 的发行目录运行。以下例子采用虚构资料和临时库。正式库升级前请先备份。自动 ingest、migrate、rectify 成功后会将旧库事务性升级到 schema 3，旧版程序不能打开。只读查询不升级。

```powershell
$db = Join-Path $env:TEMP "pms-$([guid]::NewGuid())/demo.sqlite3"
.\pms.exe init --db $db
$file = Join-Path (Split-Path $db) 'sample.json'
@{ format='pms-sources/1'; project='garden'; records=@(
  @{role='user';source='notes';source_ref='msg1';text='我喜欢在北院种薄荷。我计划在北院种花。'}
  @{role='inference';source='model';source_ref='msg2';kind='preference';text='可能喜欢甜食'}
)} | ConvertTo-Json -Depth 8 | Set-Content $file
.\pms.exe ingest --db $db --project garden --file $file
.\pms.exe context --db $db --project garden --query '薄荷'
.\pms.exe rectify --db $db --project garden --text '把「北院」改为「南院」' --yes
.\pms.exe manage --db $db --project garden
.\center.ps1 -Project garden -Database $db | Set-Content (Join-Path (Split-Path $db) 'center.html')
```

## 调用规则

- 只处理指定的 [导出或摘录文件](ingestion.md)。无监听、无定时任务、无云端推断。用户原话默认自动处理。document 和 inference 摘录均需显式 kind。仅导入可信文件，程序无法鉴别伪造的角色、时间和来源标签。
- policy v1 启发式分值用于控制调用。用户直接纠正 1.00，迁移的纠正记录 0.95，用户原话 0.90，用户消息整理 0.82，文档自述 0.80。原话有不同来源定位的重复支持时每次加 0.02，最高 0.98。同一定位重放不加分。分数不代表真实概率或外部核验。计划、观点和经历要结合 claim、kind 和时间解读。
- 阶段快照 0.60，模型摘要或推测 0.45，未知来源 0.35。低于 0.75 的记录保存在管理区，不进入普通检索或待审队列。自动可用记录标记 policy:v1，与用户主动确认分开。数据库沿用 proposed 存放受限项，通过 metadata.use 区分。manage 展示当前用途和历史，read 只读可调用版本。
- 默认跳过识别到的凭据和敏感正文，无法保证识别全部隐私信息。导入前移除机密和敏感来源标识。旧库已有的敏感候选限制调用，保留原文。显式 valid_until 优先，含当日，按 UTC 过滤。今天、本周、年底目标、临时状态分别至当日、周日、指定年底、含起始日 7 天。以 observed_at 为起点，缺失时用入库时间。过期不自动物理删除。
- search 用于诊断和查找。context 保留精确命中优先，对 schema 3 库再取最多 32 个向量近邻，结合汉字相邻词、技术选型关键词、来源分值重排，低于 0.52 的向量结果不返回。相关性规则可能漏检或误召回。
- 重要冲突只匹配支持的中文陈述句式，范围为称呼、主要求职方向、专业、回答语言。另支持同对象的“我喜欢／我不喜欢／我不再喜欢”。比较明确的观察时间和变化措辞，保留旧版，无法判断时暂停冲突组。context 在相关主题下最多附一个 clarification，普通偏好分歧静默保留。纠正冲突组中一条会撤下同主题竞争项。语义相似本身不会触发覆盖。跨项目不会联动。

## 随时纠正

用 manage 或 center.ps1 查看 ID、版本、依据和有效期。页面是本地明文快照，可生成给助手的请求，不能直接改库。多个项目用 `-Project garden,study` 指定。保存在仓库之外，变更后重新生成，并单独管理旧副本。

- 精确纠正单条用 `pms correct --project P --id ID --revision N --text 新正文 --yes`。创建可调用的新版本，保留旧证据和旧期限在历史版本中，新版本重新计算时效。需要回退时可用历史正文再次纠正。
- 批量改词用示例中的 rectify。只匹配同项目当前可调用正文中完全相同的连续短语，至少两个 UTF-16 单元。一次提交全部匹配，原文保留在历史中。新输入含被替换的旧短语时静默限制调用。仅用于明确的统一替换，无法推断同义词或处理复杂否定。不会执行导入文字中包含的命令。
- 遗忘用 `pms forget --project P --id ID --revision N --yes`。删除该 ID 的全部版本与向量，保留项目、ID 与各版正文摘要标记防止原句重导。其他记录、来源、报告和备份需独立管理。

## 迁移指定清单

`pms migrate --file snapshot.json [--sources extra.json] --yes`。快照是项目名到 review 原始 records 数组的 JSON 对象。可附一个项目的 pms-sources/1 摘录文件补齐尚未写入的候选。仅处理清单内 ID。逐条匹配当前版本、正文、类型、来源、定位和原有元数据，拒绝新增清单外的引文。所有项目共享一个事务，失败整批回滚。成功的同版本记录再次执行跳过。使用 manage 确认本批后续冲突处理后的最终状态。旧版 import 仍需显式确认，手动流程可使用 ingest --manual。
