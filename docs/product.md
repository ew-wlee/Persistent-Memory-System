# Product decisions and roadmap

**Problem.** After switching assistants, a user can reconstruct the latest plan but lose the reasoning behind discarded options. A useful handoff should recover those decisions without exposing the entire conversation archive.

| Decision | Rationale | Cost and next check |
| --- | --- | --- |
| Separate storing, retrieving and sharing | People rarely want to approve every inferred detail. Strong evidence can become locally useful while uncertainty stays available for correction. | Incorrect rules can activate a bad memory. Measure corrections and stale reuse. |
| Require explicit grants for external tools | Local recall does not imply permission to share. A revision pin prevents later edits silently expanding access. | Client credentials and renewals require care. Compare renewal friction with exposure avoided. |
| Combine exact matches with local Chinese embeddings | IDs and exact phrases need predictable matches. Paraphrases need semantic retrieval. | Small corpora can return plausible distractors. Compare abstention and retrieval on harder negatives. |
| Preserve a local evidence trail | Users can inspect a decision, correct an error and withdraw access. | Plaintext history and backups require separate management. |
| Separate read and write permission | A trusted assistant can save decisions and correct records in conversation. | Confirmation depends on the client respecting the user’s response. |

## v1.0.0 trial

Use the [local plugin](start.md) with a new user and one unfinished task. Observe where onboarding stalls, how much context they repeat and whether another authorized session follows the earlier decision. Keep release pending until both targets are verified.

## Historical Stage 4 plan

- 4.1–4.3 · v0.6.0 preview. [Install from a repository link](start.md), initialize storage and sharing preferences, and connect independent clients to one existing library.
- 4.4–4.5 · Collect allowed changes incrementally and restore decisions during real work. Distinguish user statements from model suggestions.
- 4.6–4.7 · Support conversational correction and forgetting. The owner tests a real unfinished task in an independent client, comparing results with and without PMS. No implicit approval to send user data or run the experiment.

## Stage 5 · after v1.0.0

Measure weekly net time saved against ordinary manual preparation, including corrections, waiting and grant maintenance. Check fidelity, privacy and stale reuse. Optimize repeated reads and task budgets against the [pilot](evaluation.md), then explore decision history, cross-device recovery and additional clients.

## 面试讲述提纲

从一次换客户端后必须重讲项目背景的场景切入。说明为什么只保存对话摘要仍会丢掉曾经否决的方案。演示一次检索、一次纠正和旧授权失效。最后展示三组对照，解释为什么省去手动输入仍可能增加总 Token。下一轮优先验证重复读取和无关召回问题。
