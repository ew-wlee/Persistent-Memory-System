# Architecture and memory schema

A client can use the same evidence after switching tools. The user retains local control over corrections, deletion and disclosure.

```mermaid
flowchart TD
  A[Selected ChatGPT branch or structured excerpts] --> B[Parser and evidence extraction]
  B --> C{Provenance, sensitivity, time and conflict checks}
  C -->|eligible| D[Current active revision]
  C -->|uncertain| E[Restricted records and manual queue]
  C -->|detected secrets| F[Skip]
  E --> G[Local management and correction]
  G --> D
  D --> H[(SQLite history and deletion markers)]
  D --> I[BGE local encoder] --> J[(Project-scoped sqlite-vec index)]
  K[Local CLI] --> G
  K --> L[Exact, semantic and context retrieval]
  H --> L
  J --> L
  M[DeepSeek, Codex or independent client] --> N[Scoped stdio MCP]
  N --> O[Check client token, validity, project and revision pins]
  O -->|Write grant| W[Validate project, preview and versions] --> G
  O --> P[Filter eligible keys before ranking] --> L
  L --> Q[Select up to three authorized rows]
  Q --> R[Write minimal audit event]
  R -->|Tool result| M
  L -->|Local output| K
  S[GitHub source, synthetic tests and Windows and macOS CI] -.-> T[Clean install and release package]
```

## What persists

| Store | Meaning and invariant |
| --- | --- |
| memories | A project, ID and revision identify one row. A partial unique index permits one active revision per project and ID. Proposed rows can coexist with it. Superseded bodies are history. |
| detail | JSON added in schema 2. Evidence, provenance, dates and policy fields support review. Schema 3 uses eligibility, confidence, conflict and time rules. Legacy rows may have no metadata. |
| vectors | One indexed embedding per active row keyed by its internal primary key. BGE-small-zh-v1.5 emits 512 floats. Project partition and visible row IDs restrict candidates. |
| meta | Encoder, model and vocabulary fingerprints, dimension and metric bind retrieval to the installed index. |
| forgotten | Deletion markers block replay. Forgetting removes all versions for a selected ID and erases indexed vectors. Backups and other copies remain separate. |
| Client policy | Separate file outside the database. Contains an expiry, alias, database path and selected project/ID/revision/content hashes. Client secrets stay outside Git. |

A correction retires the previous revision and adds a replacement in a single transaction. A pinned grant loses access to the previous version. Continuous project and library grants follow eligible replacements. See [access](access.md), [automatic intake](automatic.md) and [privacy](privacy.md).
