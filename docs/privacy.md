# Privacy boundaries

## Local storage

Keep original exports, reviewed records, personal databases, vectors, client configuration and traces outside the checkout. The default CLI database is a plaintext SQLite file under `%LOCALAPPDATA%\PMS\database`. Project selection limits queries within PMS. Anyone with direct file access can read the file.

A handoff may contain a `visibility` field. The current importer does not enforce it as an access policy. Only explicit approval activates a revision. Corrections preserve history. Forgetting removes stored bodies and vectors for the selected ID and retains its project and ID to block accidental re-import. It leaves independent sources, exports, terminal history and backups untouched.

## MCP exercise

The server is bound to `dist/blind-test/session.sqlite3` under the standard installation. Only use generated fixtures here. Never replace that file with a personal database. The trace includes timestamps, process IDs, record IDs, revisions and latency. Other tools enabled in an AI client may have separate access to local files. Disable them during blind comparisons.

## Before pushing

1. Stage specific paths. Only the reviewed garden fixture is allowed as JSON.
2. Run `.\tests\repository.ps1` locally. It checks indexed paths, ignore rules, selected credential patterns and common Windows profile paths.
3. Review `git diff --cached` and any commits that have not been pushed. Check examples and prose for personal details the automated checks cannot identify.
4. Use fictional data for bug reports, screenshots, demos and tests. Keep distribution archives and dependency downloads out of Git.

CI runs after upload. It cannot prevent a first disclosure. If a credential is shared, revoke it and investigate the exposure before attempting to remove the history.
