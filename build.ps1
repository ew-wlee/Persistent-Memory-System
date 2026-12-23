#Requires -Version 7.4
param([switch]$Test, [switch]$CleanBuild, [switch]$Isolated)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
Push-Location $PSScriptRoot
$originalPath=$env:PATH
try {
    $install = if ($Isolated) { "$PSScriptRoot/build/verified" } else { "$PSScriptRoot/dist" }
    foreach ($binary in 'pms.exe','pms-mcp.exe','pms-connect.exe','onnxruntime.dll') {
        $path = Join-Path $install $binary
        if (Test-Path -LiteralPath $path) {
            try {
                $handle = [IO.File]::Open($path, 'Open', 'ReadWrite', 'None')
                $handle.Dispose()
            } catch {
                throw "Cannot replace $binary in $install. Close the application or run build.ps1 -Isolated -Test."
            }
        }
    }
    $d = (New-Item -Force -ItemType Directory .deps).FullName
    foreach($line in Get-Content dependencies.lock) {
        $hash,$name,$url=$line.Split(' ')
        if ($name -like 'ort-mac*.tgz') {continue}
        $file=Join-Path $d $name
        if(!(Test-Path -LiteralPath $file)) {
            curl.exe -fsSL --retry 2 -o "$file.part" $url
            if((Get-FileHash "$file.part").Hash -ne $hash){throw "Download mismatch: $name"}
            Move-Item -LiteralPath "$file.part" -Destination $file
        }
        if((Get-FileHash -LiteralPath $file).Hash -ne $hash){throw "Checksum mismatch: $name"}
        if($name.EndsWith('.zip') -and !(Test-Path "$d/$hash.ok")) {
            tar.exe -xf $file -C $d
            New-Item -ItemType File "$d/$hash.ok" | Out-Null
        }
    }
    $env:PATH="$d\llvm-mingw-20250613-ucrt-x86_64\bin;$d\cmake-3.31.6-windows-x86_64\bin;$d;$originalPath"
    cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_C_COMPILER=clang -DCMAKE_CXX_COMPILER=clang++ "-DCMAKE_INSTALL_PREFIX=$install"
    if($CleanBuild){cmake --build build --target clean}
    $timer=[Diagnostics.Stopwatch]::StartNew()
    cmake --build build --parallel 4
    Write-Host "Build ms: $($timer.ElapsedMilliseconds)"
    cmake --install build
    if($Test){ctest --test-dir build --no-tests=error --output-on-failure}
} finally {
    $env:PATH=$originalPath
    Pop-Location
}
