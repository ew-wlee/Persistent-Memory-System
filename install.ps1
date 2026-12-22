#Requires -Version 5.1
# Interactive installation only. Uses the current GitHub CLI login, never a token pasted into chat.
$ErrorActionPreference='Stop'
$repo='ew-wlee/Persistent-Memory-System'
$tag='v0.6.0'
$name='PMS-Setup-0.6.0-win-x64.exe'
$page="https://github.com/$repo/releases/tag/$tag"
if (-not [Environment]::Is64BitOperatingSystem -or $env:OS -ne 'Windows_NT') {throw 'Windows x64 required.'}
if (-not (Get-Command gh.exe -ErrorAction SilentlyContinue)) {
    Write-Host "Open this release in your signed-in browser and run $name"
    Start-Process -FilePath $page
    return
}
$download=New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) "pms-download-$([guid]::NewGuid())")
$release=gh.exe api "repos/$repo/releases/tags/$tag" | ConvertFrom-Json
if ($LASTEXITCODE -ne 0) {throw "Sign in to GitHub with access to the private repository or download manually at $page"}
$asset=@($release.assets | Where-Object name -CEQ $name)
if ($asset.Count -ne 1 -or $asset[0].digest -notmatch '^sha256:[a-f0-9]{64}$') {throw 'Release asset or digest unavailable.'}
gh.exe release download $tag --repo $repo --pattern $name --dir $download.FullName
if ($LASTEXITCODE -ne 0) {throw 'Download failed.'}
$file=Join-Path $download.FullName $name
if ("sha256:$((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash)" -ne $asset[0].digest) {throw 'Download checksum mismatch.'}
Start-Process -FilePath $file -WorkingDirectory $download.FullName
