param([string] $Exe="$PSScriptRoot/../dist/pms.exe")
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$false
$Exe=(Resolve-Path -LiteralPath $Exe).Path
$root=Join-Path ([IO.Path]::GetTempPath()) "pms-中文-$([guid]::NewGuid())"
New-Item -ItemType Directory $root | Out-Null
$db=Join-Path $root test.sqlite3
$source=Join-Path $root input.json
function Invoke-PmsTest {
    $stdout=& $Exe @args --db $db
    if($LASTEXITCODE){throw "PMS returned $LASTEXITCODE at $args"}
    $stdout | ConvertFrom-Json
}
function Assert-Rejected {
    & $Exe @args --db $db 2>$null | Out-Null
    if($LASTEXITCODE -ne 1){throw "Expected rejection: $args"}
}
function Assert-Pms($ok,$label){
    if(!$ok){throw "FAILED: $label"}
    Write-Host "PASS: $label"
}
function Write-Sample($project,$items){
    $i=0
    $records=foreach($msg in $items){
        $i++
        @{id="T$i"; project=$project;revision=1;kind="note";text=$msg;source="sample";source_ref="fixture";status="active";visibility="private"}
    }
    @{format='pms-handoff/1';project=$project;seed_records=@($records);ignored="Never import me"} |
        ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $source -Encoding utf8
}
try {
    $items=@('由于下雨，周五的集合地点从操场改为图书馆。','早餐偏好豆浆配油条。','夜间发布前需备份数据库。','单车维修店周一休息。','推断喜欢红色，不得当成事实。')
    Write-Sample demo $items
    $null=Invoke-PmsTest init
    $null=Invoke-PmsTest init
    $first=Invoke-PmsTest import --project demo --file $source
    Assert-Pms ($first.active -eq 0 -and $first.proposed -eq 5) 'JSON active alone grants no confirmation'
    $confirm='T1@1,T2@1,T3@1,T4@1'
    $approved=Invoke-PmsTest import --project demo --file $source --confirm $confirm
    Assert-Pms ($approved.active -eq 4 -and $approved.proposed -eq 1) 'only reviewed versions active'
    $again=Invoke-PmsTest import --project demo --file $source --confirm $confirm
    Assert-Pms ($again.unchanged -eq 5) 'idempotent'
    Write-Sample demo @('冲突内容')
    Assert-Rejected import --project demo --file $source --confirm T1@1
    Write-Sample rollback @('这条临时记录应被回滚')
    Assert-Rejected import --project rollback --file $source --confirm 'T1@1,T2@1'
    $q=Invoke-PmsTest search --project rollback --query T1 --mode exact
    Assert-Pms ($q.records.Count -eq 0) 'atomic rollback on confirmation mismatch'
    Assert-Rejected search --project demo --mode vector --query '坏模型' --model $root
    $q=Invoke-PmsTest search --project demo --mode exact --query '豆浆' --model $root
    Assert-Pms ($q.records[0].id -eq 'T2') 'exact mode works without model files'
    Write-Sample other @('碰头改到哪里，原因是什么？')
    Assert-Rejected import --project demo --file $source --confirm T1@1
    $null=Invoke-PmsTest import --project other --file $source --confirm T1@1
    Remove-Item -LiteralPath $source
    $queries=@('碰头改到哪里，原因是什么？','清晨喜欢吃点什么？','上线前怎样保存数据？','哪天不能修自行车？')
    $hits=0
    for($i=0;$i -lt 4;$i++){
        $q=Invoke-PmsTest search --project demo --query $queries[$i] --mode vector --limit 3
        Write-Host "$($queries[$i]) -> $($q.records.id)"
        if($q.records.id -contains "T$($i+1)"){$hits++}
        Assert-Pms ($q.records.Count -eq 3 -and $q.records[0].via -eq 'vector' -and $q.records.text -notcontains $queries[0]) 'KNN restricted to project'
    }
    Assert-Pms ($hits -eq 4) "synthetic Recall@3 $hits/4"
    $q=Invoke-PmsTest context --project demo --query '集合地点'
    Assert-Pms ($q.records[0].id -eq 'T1' -and $q.records.id -notcontains 'T5' -and !$q.pending_review) 'default context excludes suggestions'
    $q=Invoke-PmsTest context --project demo --query '红色' --include-pending
    Assert-Pms ($q.pending_review[0].status -eq 'proposed' -and $q.records.id -notcontains 'T5') 'separate pending section'
    $q=Invoke-PmsTest search --project empty --query '集合地点' --mode vector
    Assert-Pms ($q.records.Count -eq 0) 'empty scope'
    Assert-Rejected correct --project demo --id T2 --revision 1 --text 'bad' --yes --model $root
    $q=Invoke-PmsTest search --project demo --query '早餐' --mode vector
    Assert-Pms ($q.records[0].id -eq 'T2' -and $q.records[0].revision -eq 1) 'failed correction restores vector and text'
    Assert-Rejected correct --project demo --id T2 --revision 2 --text 'test' --yes
    $null=Invoke-PmsTest correct --project demo --id T2 --revision 1 --text '早饭改成了酸奶。' --yes
    $q=Invoke-PmsTest search --project demo --query '豆浆' --mode exact
    Assert-Pms ($q.records.Count -eq 0) 'old body no longer matches'
    $q=Invoke-PmsTest search --project demo --query '早餐' --mode vector --limit 10
    Assert-Pms (($q.records | Where-Object id -eq T2).revision -eq 2 -and $q.records.Count -eq 4) 'only new revision indexed'
    $rebuilt=Invoke-PmsTest reindex --yes
    Assert-Pms ($rebuilt.indexed -eq 5) 'reindex active rows only'
    Assert-Rejected forget --project demo --id T2 --revision 1 --yes
    Assert-Rejected forget --project demo --id T2 --revision 2
    $null=Invoke-PmsTest forget --project demo --id T2 --revision 2 --yes
    Write-Sample demo $items
    $q=Invoke-PmsTest import --project demo --file $source --confirm $confirm
    Assert-Pms ($q.blocked -eq 1 -and $q.active -eq 3) 'no resurrection on reimport'
    foreach($term in @('T2','酸奶','豆浆')){
        $q=Invoke-PmsTest search --project demo --query $term --mode exact
        Assert-Pms ($q.records.Count -eq 0) "forgot by exact $term"
    }
    $q=Invoke-PmsTest search --project demo --query '早餐' --mode vector --limit 10
    Assert-Pms ($q.records.id -notcontains 'T2' -and $q.records.Count -eq 3) 'forgot by vector'
    $raw=[Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($db))
    Assert-Pms (!$raw.Contains('酸奶') -and !$raw.Contains('豆浆')) 'deleted bodies absent from database bytes'
    # Cross two vec0 chunk boundaries; the last row should still win.
    $many=@(1..128 | ForEach-Object {"第 $_ 号温室种植花卉，要按时施肥。"})
    Write-Sample orchard ($many + @('跨城出差的高铁车票可以报销。'))
    $allow=(1..129 | ForEach-Object {"T$_@1"}) -join ','
    $bulk=Invoke-PmsTest import --project orchard --file $source --confirm $allow
    $q=Invoke-PmsTest search --project orchard --mode vector --query '坐火车去外地办公，交通费能报吗？'
    Assert-Pms ($bulk.active -eq 129 -and $q.records[0].id -eq 'T129') 'pure vector match across 3 chunks'
    Write-Sample orchard @('新提议改种香草')
    $doc=Get-Content -LiteralPath $source -Raw | ConvertFrom-Json
    $doc.seed_records[0].revision=2
    $doc | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $source -Encoding utf8
    $pending=Invoke-PmsTest import --project orchard --file $source
    $q=Invoke-PmsTest search --project orchard --mode exact --query T1
    Assert-Pms ($pending.proposed -eq 1 -and $q.records[0].revision -eq 1) 'unconfirmed changes cannot overwrite'
    $null=Invoke-PmsTest import --project orchard --file $source --confirm T1@2
    $q=Invoke-PmsTest search --project orchard --mode exact --query T1
    Assert-Pms ($q.records[0].revision -eq 2) 'confirmed revision replaces original'
} finally {
    foreach($name in 'input.json','test.sqlite3','test.sqlite3-journal'){
        $path=Join-Path $root $name
        if(Test-Path -LiteralPath $path){Remove-Item -LiteralPath $path}
    }
    Remove-Item -LiteralPath $root
}
