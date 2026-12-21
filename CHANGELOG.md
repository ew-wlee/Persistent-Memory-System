# Changelog

## v0.5.0 · Stage 3.4–3.6

- Add local, expiring MCP grants for selected revisions across projects. Enforce access before retrieval and support live revocation. Keep the original exercise separate.
- Ship grant management, client configuration templates, an independent stdio client and a reproducible offline demo. Reuse encoder weights across authorized calls.
- Document the [three-session comparison](docs/evaluation.md), architecture, privacy limits and product decisions.
- Include the 0.3.x intake and correction work below. Back up existing databases before upgrading to schema 3. No background monitoring or MCP writes.

## v0.3.3 · Stage 3.3

- Automatically classify new intake by provenance, confidence, time and sensitivity. Preserve the previous workflow with `ingest --manual`.
- Migrate selected snapshots in one transaction. Separate stored inferences from retrieval, resolve dated changes and surface important conflicts in context.
- Add management snapshots and project-scoped phrase corrections. Automatic writes upgrade to schema 3.

## v0.3.0 · Stage 3.2

- Read the selected ChatGPT branch or explicit local excerpts into a project-specific review queue.
- Show supporting quotes, dates and related records. Apply approvals, edits, rejections and replacements atomically.
- Exclude expired records before retrieval limits. Upgrade schema 1 transactionally on the first successful ingestion or decision batch.

### Stage 3.0

- Separate the CLI, core, embedding and MCP build targets and source directories.
- Check the Git index for unexpected files and run the Windows build and synthetic tests in GitHub Actions.
- Support a separate verification install while a running client holds the standard executable open.
- Include project and MinGW runtime notices in new builds and document privacy boundaries.

## [v0.2.0](https://github.com/ew-wlee/Persistent-Memory-System/tree/v0.2.0)

First tracked source snapshot. Includes the Windows CLI, versioned SQLite storage, local Chinese vector retrieval, read-only MCP exercise and synthetic tests. The tag records the source baseline before modularization.
