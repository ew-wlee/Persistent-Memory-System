# Privacy boundaries

## Local storage

Keep original exports, reviewed records, personal databases, vectors, client configuration and traces outside the checkout. The default CLI database is a plaintext SQLite file under `%LOCALAPPDATA%\PMS\database`. Project selection limits queries within PMS. Anyone with direct file access can read the file.

A handoff may contain a `visibility` field. The current importer does not enforce it as an access policy. Legacy handoffs require explicit confirmation for activation through import. Corrections preserve history. Forgetting removes stored bodies and vectors for the selected ID and retains its project, ID and deterministic body digests to block accidental re-import. It leaves independent sources, snapshots, terminal history and backups untouched.

## Local ingestion

The CLI reads the specified files. Automatic ingestion and explicit migration can activate statements without review. Source labels are trusted input. Use `ingest --manual` to stage proposals instead. Quotes, references, old revisions, restricted items and dates are plaintext. Management snapshots can contain complete histories from all selected projects. Treat them and terminal output as private. No cloud extraction service is used. Sensitive data detection is heuristic. Remove secrets before ingestion. See the [automatic memory guide](automatic.md).

An expired record is excluded from normal retrieval but remains in storage. Ingestion IDs include a deterministic digest of the quote and can reveal matches to known phrases. Replacing a different ID retains a marker for the old candidate ID to prevent replay. See the [ingestion guide](ingestion.md) for the schema upgrade and review workflow.

## Authorized MCP

A [client grant](access.md) shares current and future eligible content across all or selected projects, or pins individual versions. Write access includes correction and deletion. Conversation confirmation depends on an honest client. The server binds each confirmation to an in-memory preview and rechecks scope and versions before committing. The local owner page can manage all shareable records independently of the invoking client. Its URL is private. Local activation alone does not authorize sharing. The generated JSON, TOML and YAML contain a bearer token. Keep them in a private user directory. Tool output can include personal data even when paths and provenance are omitted. Client or provider logs can persist after revocation and forgetting. A process able to read the database or edit policy files can bypass application-level restrictions. Do not give untrusted agents filesystem or shell access.

## MCP exercise

With no flags or `--profile blind-test`, the server is bound to `dist/blind-test/session.sqlite3` under the standard installation. Only use generated fixtures here. Never replace that file with a personal database. The exercise trace includes timestamps, process IDs, record IDs, revisions and latency.

## Before pushing

1. Stage specific paths. Only the reviewed garden fixture is allowed as JSON.
2. Run `.\tests\repository.ps1` locally. It checks indexed paths, ignore rules, selected credential patterns and common Windows profile paths.
3. Review `git diff --cached` and any commits that have not been pushed. Check examples and prose for personal details the automated checks cannot identify.
4. Use fictional data for bug reports, screenshots, demos and tests. Keep distribution archives and dependency downloads out of Git.

CI runs after upload. It cannot prevent a first disclosure. If a credential is shared, revoke it and investigate the exposure before attempting to remove the history.
