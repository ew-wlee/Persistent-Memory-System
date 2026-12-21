# Product decisions and roadmap

**Problem.** After switching assistants, a user can reconstruct the latest plan but lose the reasoning behind discarded options. A useful handoff should recover those decisions without exposing the entire conversation archive.

| Decision | Rationale | Cost and next check |
| --- | --- | --- |
| Separate storing, retrieving and sharing | People rarely want to approve every inferred detail. Strong evidence can become locally useful while uncertainty stays available for correction. | Incorrect rules can activate a bad memory. Measure corrections and stale reuse. |
| Require explicit grants for external tools | Local recall does not imply permission to share. A revision pin prevents later edits silently expanding access. | Client credentials and renewals require care. Compare renewal friction with exposure avoided. |
| Combine exact matches with local Chinese embeddings | IDs and exact phrases need predictable matches. Paraphrases need semantic retrieval. | Small corpora can return plausible distractors. Compare abstention and retrieval on harder negatives. |
| Preserve a local evidence trail | Users can inspect a decision, correct an error and withdraw access. | Plaintext history and backups require separate management. |
| Keep model access read-only | A model cannot silently change the evidence it is answering from through these tools. | The owner uses the CLI for new intake and corrections. |

## Stage 4

1. Reduce redundant reads and measure token budgets per task against the [pilot](evaluation.md). Include negative questions and conflicting versions.
2. Explore explicitly scoped incremental sources and update proposals. Maintain a clear boundary between user statements and inference.
3. Track time spent preparing context, correcting answers and maintaining grants. Only claim net time savings after measuring all three over repeated work.

## 面试讲述提纲

从一次换客户端后必须重讲项目背景的场景切入。说明为什么只保存对话摘要仍会丢掉曾经否决的方案。演示一次检索、一次纠正和旧授权失效。最后展示三组对照，解释为什么省去手动输入仍可能增加总 Token。下一轮优先验证重复读取和无关召回问题。
