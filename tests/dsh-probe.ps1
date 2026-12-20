# Optional integration test with the official DeepSeek Harness Windows installation.
# No user account, prompts, credentials or user DSH configuration are needed.
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
$repo=Split-Path $PSScriptRoot
$log=Join-Path $repo 'dist/blind-test/calls.jsonl'
$launcher=Join-Path $repo 'stage2/start.ps1'
$here=New-Item -ItemType Directory -Path (Join-Path $env:TEMP "dsh-probe-$([guid]::NewGuid())")
$previous=$env:LOCALAPPDATA
try {
    $env:LOCALAPPDATA=$here.FullName
    foreach($mode in 'baseline','connected'){
        $start=[datetimeoffset]::UtcNow.ToUnixTimeMilliseconds()
        $out=Join-Path $here.FullName "$mode.out"
        $err=Join-Path $here.FullName "$mode.err"
        $run=Start-Process -FilePath powershell.exe -ArgumentList @('-NoProfile','-File',('"' + $launcher + '"'),'-Mode',$mode,'-NoOpen') -WorkingDirectory $here.FullName -WindowStyle Hidden -RedirectStandardOutput $out -RedirectStandardError $err -PassThru
        try{
            for($i=0;$i -lt 40 -and !$run.HasExited;$i++){
                Start-Sleep -Milliseconds 400
                if((Get-Content $out -Raw) -match '127\.0\.0\.1:'){break}
            }
            if($run.HasExited -or (Get-Content $out -Raw) -notmatch '127\.0\.0\.1:'){throw 'DSH did not start'}
            Start-Sleep -Seconds $(if($mode -eq 'baseline'){3}else{10})
            $events=@(if(Test-Path $log){Get-Content $log | ConvertFrom-Json | Where-Object utc_ms -ge $start})
            if($mode -eq 'baseline'){
                if($events.Count){throw 'PMS was contacted during baseline'}
                Write-Host 'PASS: baseline with no calls'
            }else{
                $listed=@($events | Where-Object event -eq 'tools/list')
                if($listed.Count -ne 1){throw 'Missing discovery or reconnect loop'}
                if((Get-Process -Id $listed[0].pid).ProcessName -ne 'pms-mcp'){throw 'MCP disconnected'}
                Write-Host 'PASS: DSH discovered PMS once and remained connected for 10 seconds'
            }
        } finally {
            if(!$run.HasExited){$run.Kill($true);$null=$run.WaitForExit(5000)}
            foreach($f in $out,$err){if(Test-Path -LiteralPath $f){Remove-Item -LiteralPath $f}}
        }
    }
} finally {
    $env:LOCALAPPDATA=$previous
    $target=(Resolve-Path -LiteralPath $here.FullName).Path
    if((Split-Path $target) -eq (Resolve-Path -LiteralPath $env:TEMP).Path.TrimEnd('\') -and
       (Split-Path $target -Leaf) -match '^dsh-probe-[0-9a-f-]{36}$'){
        Remove-Item -LiteralPath $target -Recurse -Force
    }
}
