# Changelog

## v1.0.0 · Local AI memory plugin

- Add opt-in conversational memory writes, previewed batch intake, correction and confirmed forgetting with version checks.
- Support continuous library and project grants alongside legacy and fixed-version read-only access.
- Deploy from chat without a setup wizard or desktop icon. Grant and revoke in conversation, with a temporary local page for bulk changes and independent recovery.
- Add Apple Silicon packaging and CI alongside Windows x64. The Mac runtime is ad hoc signed. Developer ID signing and notarization are pending.

## v0.6.0 · Stage 4.1–4.3 preview

- Ship a per-user Windows x64 installer with the local model, a Start menu wizard and a GitHub release downloader.
- Discover the previous library or create a new one, save local preferences and add a first note without a terminal.
- Configure an isolated DeepSeek Harness Web profile or add a managed Codex entry. Review and revoke each client's selected revisions independently. Show the latest query timestamp and count for the current grant.
- The desktop workflow is for owner testing. No automatic conversation capture or autonomous handoff claim. v1.0.0 is reserved for completion of Stage 4.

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
