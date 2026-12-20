param([switch]$Test, [switch]$CleanBuild)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
Push-Location $PSScriptRoot
$originalPath=$env:PATH
try {
    $d = (New-Item -Force -ItemType Directory .deps).FullName
    foreach($line in Get-Content dependencies.lock) {
        $hash,$name,$url=$line.Split(' ')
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
    cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_C_COMPILER=clang -DCMAKE_CXX_COMPILER=clang++ "-DCMAKE_INSTALL_PREFIX=$PSScriptRoot/dist"
    if($CleanBuild){cmake --build build --target clean}
    $timer=[Diagnostics.Stopwatch]::StartNew()
    cmake --build build --parallel 4
    Write-Host "Build ms: $($timer.ElapsedMilliseconds)"
    cmake --install build
    if($Test){ctest --test-dir build --output-on-failure}
} finally {
    $env:PATH=$originalPath
    Pop-Location
}
