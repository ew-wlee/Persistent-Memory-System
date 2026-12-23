# Run from any directory after staging files. Inspect the Git index, not local data.
#Requires -Version 7.4
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
Push-Location (Split-Path $PSScriptRoot)
try {
    $allowed = @(
        '^(\.gitignore|\.gitattributes|LICENSE|README(\.zh-CN)?\.md|CHANGELOG\.md)$'
        '^(CMakeLists\.txt|COMPONENTS\.txt|build\.ps1|dependencies\.lock)$'
        '^\.github/workflows/[a-z0-9_-]+\.ya?ml$'
        '^src/([a-z0-9_-]+/)*[a-z0-9_-]+\.(cpp|hpp)$'
        '^src/cli/(center|access|client)\.ps1$'
        '^src/setup/[a-z-]+\.(cs|manifest)$'
        '^src/connect/index\.html$'
        '^(build|install)-mac\.sh$'
        '^install\.ps1$'
        '^tests/plugin\.py$'
        '^tests/setup\.cs$'
        '^(tests|benchmarks)/[a-z0-9_-]+\.ps1$'
        '^docs/([a-z0-9_-]+/)*[a-z0-9_-]+\.md$'
        '^stage2/(README\.md|start\.ps1|blind\.ps1|pms\.cmd)$'
        '^examples/garden\.json$'
    ) -join '|'

    $files = @(git ls-files --stage)
    if ($LASTEXITCODE -ne 0 -or !$files.Count) { throw 'No Git index found.' }
    foreach ($entry in $files) {
        $info, $path = $entry -split "\t", 2
        if ($info -notmatch '^100(644|755) [0-9a-f]+ 0$' -or $path -cnotmatch $allowed) {
            throw "Unexpected path or file type in the index. Review locally before sharing."
        }
    }
    $ignored = @(git ls-files --cached --ignored --exclude-standard)
    if ($LASTEXITCODE -ne 0 -or $ignored.Count) { throw 'Check tracked files matching ignore rules.' }

    # Avoid printing matched paths, lines or credentials to CI logs.
    $sensitive = @(
        '[A-Z]:[\\/]+(Users|Documents and Settings)[\\/]'
        '-----BEGIN ([A-Z0-9 ]+ )?PRIVATE KEY-----'
        '(gh[pousr]_|github_pat_|sk-)[a-z0-9_-]{20,}'
        '[?&](access_token|token)=[a-z0-9_.-]{12,}'
        'PMS_ACCESS_TOKEN[^[:alnum:]]{1,12}[0-9a-f]{64}'
    ) -join '|'
    git grep --cached -qiE -e $sensitive -- .
    if ($LASTEXITCODE -eq 0) { throw 'Possible credentials or personal paths in the index.' }
    if ($LASTEXITCODE -ne 1) { throw 'Unable to scan the index.' }
    $probes = @('conversations.json', 'exports/chat.html', 'examples/personal.json',
        'dist/blind-test/calls.jsonl', '.env.local', 'src/private/data.cpp',
        'docs/history.sqlite3-wal', 'tests/session.jsonl', 'model.onnx', 'release.zip',
        'tests/first/codex.toml','src/headless.yml','docs/client/web.yml','tests/demo/mcp.json')
    $blocked = @(git check-ignore --no-index -- $probes)
    if ($LASTEXITCODE -ne 0 -or $blocked.Count -ne $probes.Count) {
        throw 'Ignore rules no longer cover expected local data.'
    }
    Write-Host "PASS: $($files.Count) staged or tracked files and $($probes.Count) exclusion checks."
} finally {
    Pop-Location
}
