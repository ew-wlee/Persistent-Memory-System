#Requires -Version 5.1
# Deploy the local runtime only. Client authorization is a separate owner action.
[CmdletBinding()]
param([string]$LocalArchive)
$ErrorActionPreference='Stop'
if ($env:OS -ne 'Windows_NT' -or -not [Environment]::Is64BitOperatingSystem) {throw 'Windows x64 required.'}
if (!$env:LOCALAPPDATA -or $env:LOCALAPPDATA.Contains('#!sandbox')) {throw 'A persistent user profile is required.'}
$name='PMS-1.0.0-win-x64.zip'
$base=Join-Path $env:LOCALAPPDATA 'PMS/runtime'
$dir=Join-Path $base '1.0.0'
$cli=Join-Path $dir 'pms.exe'
function Test-PmsRuntime([string]$Folder) {
    foreach ($file in 'pms.exe','pms-mcp.exe','pms-connect.exe','index.html','onnxruntime.dll','model/model.onnx','model/vocab.txt') {
        if (!(Test-Path -LiteralPath (Join-Path $Folder $file) -PathType Leaf)) {throw "Missing PMS runtime file: $file"}
    }
    $help=& (Join-Path $Folder 'pms.exe') --help
    if ($LASTEXITCODE -or $help[0] -notlike 'PMS 1.0.0 *' -or $help -notcontains 'pms connections') {
        throw 'Cannot start PMS 1.0.0. Check the VC++ x64 runtime.'
    }
}
if (!(Test-Path -LiteralPath $dir)) {
    $null=New-Item -ItemType Directory -Force -Path $base
    $stage=Join-Path $base ([guid]::NewGuid().ToString('N'))
    if ($LocalArchive) {
        $zip=(Resolve-Path -LiteralPath $LocalArchive).Path
        $digest=((Get-Content -LiteralPath "$zip.sha256" -TotalCount 1) -split '\s+')[0]
    } else {
        $repo='ew-wlee/Persistent-Memory-System'
        $release=Invoke-RestMethod "https://api.github.com/repos/$repo/releases/tags/v1.0.0"
        $asset=@($release.assets | Where-Object name -CEQ $name)
        if ($asset.Count -ne 1 -or $asset[0].digest -notmatch '^sha256:([0-9a-f]{64})$') {throw 'Verified v1 runtime unavailable.'}
        $digest=$Matches[1]
        $zip="$stage.zip"
        Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/$repo/releases/download/v1.0.0/$name" -OutFile $zip
    }
    if ($digest -notmatch '^[0-9a-f]{64}$' -or (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $digest) {
        throw 'PMS runtime checksum mismatch.'
    }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory($zip,$stage)
    Test-PmsRuntime $stage
    [IO.Directory]::Move($stage,$dir)
    if (!$LocalArchive) {[IO.File]::Delete($zip)}
} else {
    Test-PmsRuntime $dir
}
# Do not open a browser, initialize a personal library, or issue a grant.
Write-Output $cli
