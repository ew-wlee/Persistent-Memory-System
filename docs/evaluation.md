# Evaluation · v0.5.0

## What changed when the model had access?

One Windows x64 pilot used three separate DeepSeek Harness sessions with DeepSeek Flash. One identical six-question prompt per condition covered project rationale, a rejected approach, communication style, an evaluation decision, ownership boundaries and interview structure. The prompt requested abstention without evidence. It did not instruct the model to call a tool.

| Condition | Answers covering the key facts | Extra background characters | PMS searches / reads | Total tokens | Wall time |
| --- | ---: | ---: | ---: | ---: | ---: |
| A · no memory | 0/6, six abstentions | 0 | 0 / 0 | 6,772 | 9.94 s |
| B · authorized MCP tools | 6/6 | 0 | 6 / 7 | 15,091 | 17.25 s |
| C · same eight records supplied inline | 6/6 | 542 | 0 / 0 | 2,815 | 7.65 s |

B independently searched for each topic. Each target ranked first in its corresponding search. Six of the 18 returned positions matched the single primary target for that question. Adjacent evidence can also be useful. The model opened seven IDs including a related item. No answer in B or C contradicted the selected evidence on manual review. This scores fidelity to a selected record, without external verification of its truth.

**Trade-off.** B removed the need to supply the 542-character background and matched C on this task. It used 5.36 times as many reported tokens and took 9.59 seconds longer. Inline context was cheaper for this small known set. A larger corpus, ambiguous queries and unrelated tasks remain open tests.

### Measurement boundaries

- The sample is one person, eight selected records in two projects and one bundled prompt per arm. Six answers within a session are correlated. A successful tool choice in one session does not estimate population-level autonomous invocation rates.
- The comparison used an empty working directory, separate sessions, read-only execution and disabled shell, file, web and subagent tools. Two startup authentication failures were resolved by resuming A in the same session. A attempted two unavailable commands. C was assembled programmatically from the eight authorized bodies. No human preparation or maintenance time was measured.
- Each question has one primary supporting record. Score 1 if the answer contains the requested decision or practice and its core explanation with no material contradiction. Unknown and missing answers score 0. Manual scoring was performed after the run, without an independent judge. The selected questions have known support.
- Token totals sum the harness's per-step usage, including cache reads. A/B/C cache reads were 3,456 / 8,320 / 1,024. These counts do not measure charges. Times include launching the successful CLI invocation and tool calls. Model inference and network conditions vary.
- The cloud pilot preceded the encoder reuse optimization. A local replay of six context queries after the change preserved every ranked ID. First call 382 ms, remaining five 11–17 ms. No paid rerun. A separate local Codex app-server call listed three tools and returned the expected first result. It exercised the protocol without a Codex model answer.
- An independent client obtained empty results for six out-of-scope or unavailable IDs. Two invalid operations were rejected. A finite set of probes cannot certify privacy. The database digest was unchanged. Grants were revoked. Private questions, answers, logs and records are excluded from the repository.

## Reproduce the offline benchmark

From a Windows package run `.\demo.ps1 -Rounds 10`. The script initializes a temporary garden project, imports two approved records and one unapproved record, issues a scoped grant, invokes MCP in one process, prints the candidates and removes the fixture. The dataset is `examples/garden.json` and the four labeled queries are in the demo. No model API is involved.

A reference run returned the expected first record for **3/4 distinct questions**, repeated 10 times (30/40). The vague location-change query ranked payment ahead of the greenhouse. Both candidates were visible. First call 376 ms, subsequent 39 calls P50 6 ms and P95 9 ms, using server-side integer milliseconds. This tiny schema 1 fixture measures the legacy hybrid path. Repetition measures timing, not extra independent questions.

For a new comparison use three isolated sessions with the same client version and task. Hold the model and all other tools constant. Keep A disconnected, expose only a test grant for B, and give C the exact same approved content inline without MCP. Keep raw results private, compare each answer against the source, inspect tool events and revoke afterward. For a fictional trial ask where class moved, why, how to pay and whether a personal flowerpot is required. The last answer should be unknown.
