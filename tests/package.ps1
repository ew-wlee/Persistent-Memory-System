#Requires -Version 7.4
param([switch]$CheckOnly)
# Run after build.ps1 -Test. Install from the configured CMake tree, never zip a live installation.
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
Push-Location (Split-Path $PSScriptRoot)
try {
    $version=[regex]::Match((Get-Content CMakeLists.txt -Raw),'project\(pms VERSION ([0-9.]+) ').Groups[1].Value
    if(!$version){throw 'Missing project version'}
    $zip="PMS-$version-win-x64.zip"
    $setup="PMS-Setup-$version-win-x64.exe"
    if(!$CheckOnly -and ((Test-Path $zip) -or (Test-Path $setup))){throw 'Move the previous package or run -CheckOnly'}
    $stage=New-Item -ItemType Directory -Path "build/package-$([guid]::NewGuid())"
    $check=New-Item -ItemType Directory -Path "build/check-$([guid]::NewGuid())"
    & ./.deps/cmake-3.31.6-windows-x86_64/bin/cmake.exe --install build --prefix $stage.FullName
    $expected=@(
        'pms.exe','pms-mcp.exe','onnxruntime.dll','access.ps1','center.ps1','client.ps1','demo.ps1',
        'examples/garden.json','model/model.onnx','model/vocab.txt','LICENSE','CHANGELOG.md',
        'notices/COMPONENTS.txt','notices/json.LICENSE','notices/vec.LICENSE','notices/LICENSE.TXT',
        'notices/onnxruntime/LICENSE','notices/onnxruntime/ThirdPartyNotices.txt',
        'notices/mingw-w64/COPYING','notices/mingw-w64/COPYING.MinGW-w64-runtime.txt',
        'notices/mingw-w64/COPYING.MinGW-w64.txt','notices/mingw-w64/COPYING.winpthreads.txt',
        'notices/mingw-w64/COPYING.winstorecompat.txt','docs/access.md','docs/privacy.md',
        'docs/automatic.md','docs/ingestion.md','docs/architecture.md','docs/evaluation.md','docs/product.md','docs/start.md'
    )
    $actual=Get-ChildItem -LiteralPath $stage.FullName -Force -File -Recurse | ForEach-Object {
        [IO.Path]::GetRelativePath($stage.FullName,$_.FullName).Replace('\','/')
    }
    if(Compare-Object $expected $actual -CaseSensitive){throw 'Unreviewed package contents'}
    $candidate=Join-Path $check.FullName $zip
    [IO.Compression.ZipFile]::CreateFromDirectory($stage.FullName,$candidate)
    $extract=Join-Path $check.FullName 'extracted'
    [IO.Compression.ZipFile]::ExtractToDirectory($candidate,$extract)
    foreach($path in $expected){
        if((Get-FileHash "$stage/$path").Hash -ne (Get-FileHash "$extract/$path").Hash){throw "Mismatch $path"}
    }
    if((& "$extract/pms.exe" --help | Select-Object -First 1) -notlike "PMS $version *"){throw 'Stale binary'}
    & "$extract/demo.ps1" -Rounds 1
    & "$PSScriptRoot/access.ps1" -Bin $extract
    & "$PSScriptRoot/setup.ps1" -Stage $stage.FullName -OutputDir $check.FullName -Version $version
    if($CheckOnly){return}
    Copy-Item -LiteralPath "$check/$setup","$check/$setup.sha256" -Destination .
    Copy-Item -LiteralPath $candidate -Destination $zip
    "$((Get-FileHash $zip).Hash.ToLowerInvariant())  $zip" | Set-Content "$zip.sha256" -Encoding ascii
    Get-Content "$zip.sha256"
} finally {
    Pop-Location
}
