# Changelog

## Unreleased · Stage 3.0

- Separate the CLI, core, embedding and MCP build targets and source directories.
- Check the Git index for unexpected files and run the Windows build and synthetic tests in GitHub Actions.
- Support a separate verification install while a running client holds the standard executable open.
- Include project and MinGW runtime notices in new builds and document privacy boundaries.

## [v0.2.0](https://github.com/ew-wlee/Persistent-Memory-System/tree/v0.2.0)

First tracked source snapshot. Includes the Windows CLI, versioned SQLite storage, local Chinese vector retrieval, read-only MCP exercise and synthetic tests. The tag records the source baseline before modularization.
