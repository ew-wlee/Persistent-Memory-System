# Windows PowerShell 5.1 or PowerShell 7. All actions are restricted to the synthetic exercise.
param([ValidateSet('prepare','status','reveal','change','forget','config')][string]$Action='status',
      [string]$Bin="$PSScriptRoot/../dist")
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
$Bin=(Resolve-Path -LiteralPath $Bin).Path
$pms=Join-Path $Bin pms.exe
$server=Join-Path $Bin pms-mcp.exe
$root=Join-Path $Bin 'blind-test'
$db=Join-Path $root 'session.sqlite3'
$trace=Join-Path $root 'calls.jsonl'
function Invoke-Exercise {
    $previous=[Console]::OutputEncoding
    try {
        [Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
        $raw=& $pms @args --db $db
        if($LASTEXITCODE -ne 0){throw "PMS failed: $LASTEXITCODE"}
        ($raw -join "`n") | ConvertFrom-Json
    } finally {
        [Console]::OutputEncoding=$previous
    }
}
function Add-Fixture([string]$Project,[string[]]$Items,[string]$Approved) {
    $i=0
    $rows=foreach($msg in $Items) {
        $i++
        @{project=$Project;id="B$i";kind='note';revision=1;status='proposed';text=$msg;
          source='synthetic';source_ref='local test fixture';visibility='private'}
    }
    $tmp=Join-Path $root "$([guid]::NewGuid()).json"
    try {
        @{format='pms-handoff/1';project=$Project;seed_records=@($rows)} |
           ConvertTo-Json -Depth 5 | Set-Content -Encoding utf8 -LiteralPath $tmp
        $null=Invoke-Exercise import --file $tmp --project $Project --confirm $Approved
    } finally {
        if(Test-Path -LiteralPath $tmp){Remove-Item -LiteralPath $tmp}
    }
}
function Get-Target {
    $r=Invoke-Exercise search --project blind-test --mode exact --query B1
    $r.records | Where-Object id -eq 'B1'
}
if($Action -eq 'config'){
    $config=@{pms=@{transport='stdio';command=$server;args=@('--profile','blind-test');enabled=$true}}
    $config | ConvertTo-Json -Depth 5
    return
}
if($Action -eq 'prepare'){
    if(Test-Path -LiteralPath $db){throw 'Test database already exists. Use status. No changes made.'}
    New-Item -Type Directory -Force -Path $root | Out-Null
    $null=Invoke-Exercise init
    $tag=[guid]::NewGuid().ToString('N').Substring(0,8).ToUpperInvariant()
    $day=Get-Random -Minimum 10 -Maximum 18
    $place=Get-Random -Minimum 201 -Maximum 299
    $reason=Get-Random -InputObject @('展馆电路检测','玻璃展柜延迟到货','会场空调检修','展品运输延期')
    $items=@(
      "上次策划的巡回摄影展因$reason，改在九月$day 号于青榆馆$place 室开幕，内部确认码为 EX-$tag。"
      '户外读书会每月第三个周日举办，雨天改线上。'
      '烘焙课的讲义印刷采用黑白双面。'
      '为避免浪费纸张，志愿者活动改用电子签到表。'
      '周四的桌游聚会因场地冲突改为周五。'
      '暂时猜测巡回摄影展的门票是八十八元，未经确认。'
    )
    Add-Fixture 'blind-test' $items 'B1@1,B2@1,B3@1,B4@1,B5@1'
    Add-Fixture 'different-project' @('巡回摄影展改为十二月举行，代号 OTHER-PROJECT。') 'B1@1'
    Write-Host 'Synthetic exercise ready. Answer hidden until reveal.'
    return
}
if(!(Test-Path -LiteralPath $db)){throw 'Run prepare first'}
switch($Action) {
    'status' {
        if(!(Test-Path -LiteralPath $trace)){Write-Host 'No MCP events yet.';return}
        Get-Content -LiteralPath $trace -Tail 16 | ForEach-Object {
            $e=$_ | ConvertFrom-Json
            $ids=@($e.hits | ForEach-Object { "$($_.id)@$($_.revision)" })
            [pscustomobject]@{Time=[DateTimeOffset]::FromUnixTimeMilliseconds($e.utc_ms).LocalDateTime.ToString('MM-dd HH:mm:ss');Event=$e.event;Hits=$ids -join ' ';Ms=$e.ms}
        } | Format-Table -AutoSize
    }
    'reveal' {
        $row=Get-Target
        if($row){$row | Select-Object id,revision,text | Format-List}
        else {Write-Host 'B1 forgotten. No current exhibit details.'}
    }
    'change' {
        if((Get-Target).revision -ne 1){throw 'Expected first version of B1'}
        $tag=[guid]::NewGuid().ToString('N').Substring(0,8).ToUpperInvariant()
        $day=Get-Random -Minimum 20 -Maximum 29
        $place=Get-Random -Minimum 301 -Maximum 399
        $null=Invoke-Exercise correct --project blind-test --id B1 --revision 1 --yes --text "上次策划的巡回摄影展因展馆更换消防设施，已调整到十月$day 号在澄湖馆$place 室开幕，新内部确认码为 EX-$tag。"
        Write-Host 'B1@2 active. Open a new chat before asking again.'
    }
    'forget' {
        if((Get-Target).revision -ne 2){throw 'Expected second version of B1'}
        $null=Invoke-Exercise forget --project blind-test --id B1 --revision 2 --yes
        Write-Host 'B1 forgotten in synthetic database only.'
    }
}
