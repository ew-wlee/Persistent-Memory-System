#Requires -Version 7.4
# Reproducible stdio demo. Never opens the default database or uses a model API.
param([string]$Bin=$PSScriptRoot,[ValidateRange(1,50)][int]$Rounds=5)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if(!(Test-Path "$Bin/pms.exe")){$Bin="$PSScriptRoot/../dist"}
$sample=if(Test-Path "$Bin/examples/garden.json"){"$Bin/examples/garden.json"}else{"$PSScriptRoot/../examples/garden.json"}
$dir=New-Item -ItemType Directory -Path (Join-Path $env:TEMP "pms-demo-$([guid]::NewGuid())")
try {
    $db="$dir/demo.sqlite3"
    $null=& "$Bin/pms.exe" init --db $db
    $null=& "$Bin/pms.exe" import --db $db --project garden-demo --file $sample --confirm 'F1@1,F2@1'
    $grant=& "$Bin/access.ps1" grant -Root $dir.FullName -Database $db -Client demo -Scopes @{'garden-demo'=@('F1@1','F2@1')}
    $cases=@(
        @('周末去哪里上花艺课？','1/F1'),
        @('活动地点为什么变了？','1/F1'),
        @('报名费要怎么交？','1/F2'),
        @('付款可以刷卡吗？','1/F2')
    )
    $requests=foreach($i in 1..$Rounds){
        foreach($case in $cases){@{name='get_current_context';arguments=@{task=$case[0]}}}
    }
    $r=@(& "$Bin/client.ps1" -Config "$($grant.directory)/mcp.json" -Requests $requests)
    $times=@(Get-Content "$($grant.directory)/audit.jsonl" | ConvertFrom-Json | Where-Object event -eq get_current_context | ForEach-Object ms)
    if($times.Count -ne $requests.Count -or $r.Count -ne $requests.Count){throw 'Incomplete measurements'}
    $correct=0
    foreach($i in 0..($r.Count-1)){
        $item=$cases[$i % $cases.Count]
        $records=$r[$i].result.structuredContent.records
        if(!$records.Count -or $records.id -contains '1/F3'){throw 'Unexpected retrieval result'}
        if($records[0].id -eq $item[1]){$correct++}
        if($i -lt $cases.Count){
            Write-Host "$($item[0])  expected $($item[1])"
            foreach($candidate in $records){Write-Host "  $($candidate.id)  $($candidate.text)"}
        }
    }
    $warm=@($times | Select-Object -Skip 1 | Sort-Object)
    [pscustomobject]@{queries=$cases.Count;rounds=$Rounds;top1=$correct;calls=$r.Count;first_ms=$times[0]
        warm_p50_ms=$warm[[math]::Ceiling($warm.Count*0.5)-1];warm_p95_ms=$warm[[math]::Ceiling($warm.Count*0.95)-1]}
} finally {
    $target=(Resolve-Path -LiteralPath $dir.FullName).Path
    if((Split-Path $target) -eq (Resolve-Path $env:TEMP).Path.TrimEnd('\') -and
       (Split-Path $target -Leaf) -match '^pms-demo-[0-9a-f-]{36}$'){
        Remove-Item -Recurse -Force -LiteralPath $target
    }
}
