# Requires PowerShell 7.4+. Read-only. Do not include query text or record bodies in the result.
param(
    [Parameter(Mandatory)][string] $Database,
    [Parameter(Mandatory)][string] $Project,
    [Parameter(Mandatory)][string] $Query,
    [string] $Exe="$PSScriptRoot/../dist/pms.exe",
    [ValidateRange(3,100)][int] $ColdRuns=10,
    [ValidateRange(5,1000)][int] $WarmRuns=50
)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
$Exe=(Resolve-Path -LiteralPath $Exe).Path
$root=Split-Path $Exe
$files=Get-ChildItem -File -Recurse -LiteralPath $root
$timer=[Diagnostics.Stopwatch]::new()
$elapsed=foreach($i in 1..$ColdRuns){
    $timer.Restart()
    $raw=& $Exe search --db $Database --project $Project --query $Query --mode vector
    $timer.Stop()
    $q=$raw | ConvertFrom-Json
    if(!$q.records.Count){throw 'Choose a project with active records.'}
    $timer.Elapsed.TotalMilliseconds
}
$sorted=@($elapsed | Sort-Object)
$warm=& $Exe benchmark --db $Database --project $Project --query $Query --runs $WarmRuns | ConvertFrom-Json
[ordered]@{
    executable_sha256=(Get-FileHash -LiteralPath $Exe).Hash
    model=$warm.model.name
    mode=$warm.mode
    process_runs=$ColdRuns
    process_median_ms=[Math]::Round(($sorted[[int][math]::Floor(($ColdRuns-1)/2)]+$sorted[[int][math]::Floor($ColdRuns/2)])/2,2)
    process_range_ms=@($sorted[0],$sorted[-1])
    warm_runs=$warm.runs
    warm_p50_ms=$warm.p50_ms
    warm_p95_ms=$warm.p95_ms
    resident_bytes=$warm.resident_bytes
    peak_bytes=$warm.peak_bytes
    exe_bytes=(Get-Item -LiteralPath $Exe).Length
    runtime_bytes=($files | Where-Object Extension -eq '.dll' | Measure-Object -Property Length -Sum).Sum
    model_with_vocab_bytes=(Get-ChildItem -File -LiteralPath "$root/model" | Measure-Object -Property Length -Sum).Sum
    package_bytes=($files | Measure-Object -Property Length -Sum).Sum
} | ConvertTo-Json
