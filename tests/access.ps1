#Requires -Version 7.4
param([string]$Bin="$PSScriptRoot/../dist")
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
$root=New-Item -ItemType Directory -Path (Join-Path $env:TEMP "pms-access-$([guid]::NewGuid())")
$db="$root/garden.sqlite3"
$grantScript="$Bin/access.ps1"
$reader="$Bin/client.ps1"
$cli="$Bin/pms.exe"
function Assert-Access($ok,$message){
    if(!$ok){throw "Failed: $message"}
    Write-Host "PASS: $message"
}
function New-Call($id){@{name='read_memory';arguments=@{id=$id}}}
function Assert-Blocked($config,$case){
    $blocked=$false
    try{$null=& $reader -Config $config -Requests @((New-Call '1/F1'))}catch{$blocked=$true}
    Assert-Access $blocked $case
}
try {
    $null=& $cli init --db $db
    $seed=Get-Content "$PSScriptRoot/../examples/garden.json" -Raw | ConvertFrom-Json
    $seed.seed_records+=@{project='garden-demo';id='F4';revision=1;kind='note';text='电话 10000000000'
        source='hidden';source_ref='sensitive';status='active'}
    $seed | ConvertTo-Json -Depth 8 | Set-Content "$root/import.json"
    $null=& $cli import --file "$root/import.json" --db $db --project garden-demo --confirm 'F1@1,F2@1,F4@1'
    $seed.project='other'
    $seed.seed_records[0].text='周日的植物园在南城开放。'
    $seed.seed_records[1].text='NEVER-SHARED'
    foreach($row in $seed.seed_records){$row.project='other'}
    $seed | ConvertTo-Json -Depth 8 | Set-Content "$root/import.json"
    $null=& $cli import --file "$root/import.json" --db $db --project other --confirm 'F1@1,F2@1'
    $common=@{Database=$db;Root=$root.FullName}
    $a=& $grantScript grant @common -Client first -Scopes ([ordered]@{'garden-demo'=@('F1@1','F4@1');other='F1@1'})
    $b=& $grantScript grant @common -Client second -Scopes @{'garden-demo'='F2@1'}
    $first="$($a.directory)/mcp.json"
    $second="$($b.directory)/mcp.json"
    $policy=(Get-ChildItem $a.directory -Filter '*.json' | Where-Object BaseName -Match '^[0-9a-f]{64}$').FullName
    $backup=Get-Content $policy -Raw
    $bad=Get-Content $first -Raw | ConvertFrom-Json
    $bad.mcpServers.pms.env.PMS_ACCESS_TOKEN=(Get-Content $second -Raw | ConvertFrom-Json).mcpServers.pms.env.PMS_ACCESS_TOKEN
    $bad | ConvertTo-Json -Depth 7 | Set-Content "$root/bad.json"
    Assert-Blocked "$root/bad.json" 'another client token cannot select this grant'
    $expired=$backup | ConvertFrom-Json
    $expired.expires=1
    $expired | ConvertTo-Json -Depth 8 | Set-Content $policy
    Assert-Blocked $first 'expired grant refused at startup'
    'invalid' | Set-Content $policy
    Assert-Blocked $first 'invalid policy fails closed'
    $backup | Set-Content $policy
    $before=(Get-FileHash $db).Hash
    $calls=@(
        @{name='search_memory';arguments=@{query='现场刷卡'}}
        @{name='get_current_context';arguments=@{task='周日'}}
        New-Call '1/F1'
        New-Call '2/F1'
        New-Call '1/F2'
        New-Call '1/F3'
        New-Call '1/F4'
        New-Call '2/F2'
        New-Call 'F1'
        @{name='read_memory';arguments=@{id='1/F1';project='other'}}
        @{name='propose_update';arguments=@{text='overwrite'}}
    )
    foreach($mode in $true,$false){
        $r=@(& $reader -Config $first -Requests $calls -Modern:$mode)
        $raw=$r | ConvertTo-Json -Depth 12 -Compress
        Assert-Access ($r.Count -eq 11 -and $raw -notmatch 'NEVER-SHARED|现场刷卡|10000000000|fictional-example|source_ref|metadata|confirmed_by|garden-demo') "redaction on both response formats, modern=$mode"
        Assert-Access ($r[0].result.structuredContent.records.Count -eq 2 -and $r[1].result.structuredContent.records.Count -eq 2) 'scoped vector and exact results'
        Assert-Access ($r[2].result.structuredContent.records[0].text -match '温室' -and $r[3].result.structuredContent.records[0].text -match '南城') 'duplicate IDs across projects remain distinct'
        foreach($i in 4..8){Assert-Access ($r[$i].result.structuredContent -and !$r[$i].result.structuredContent.records.Count) "ineligible read $i"}
        Assert-Access ($r[9].error.code -eq -32602 -and $r[10].error.code -eq -32602) 'no project overrides or writes'
    }
    $one=& $reader -Config $second -Requests @((New-Call '1/F2'))
    Assert-Access ($one.result.structuredContent.records[0].text -match '现场刷卡') 'independent client grants'
    Assert-Access ((Get-FileHash $db).Hash -eq $before) 'personal adapter read only'
    $events=Get-Content "$($a.directory)/audit.jsonl" -Raw
    Assert-Access ($events -match 'search_memory' -and $events -match 'rejected' -and $events -notmatch '现场刷卡|温室|F1|NEVER|sqlite|[a-f0-9]{64}') 'audit excludes IDs, queries, bodies, paths and secrets'
    $steps=@(
        New-Call '1/F1'
        { $null=& $cli correct --db $db --project garden-demo --id F1 --revision 1 --text '改在露台' --yes }.GetNewClosure()
        New-Call '1/F1'
        { $null=& $cli forget --db $db --project other --id F1 --revision 1 --yes }.GetNewClosure()
        New-Call '2/F1'
        { $null=& $grantScript revoke -Root $root.FullName -Client first }.GetNewClosure()
        New-Call '1/F1'
    )
    $r=@(& $reader -Config $first -Requests $steps)
    Assert-Access ($r[0].result.structuredContent.records.Count -eq 1 -and $r[1].result.structuredContent.records.Count -eq 0 -and $r[2].result.structuredContent.records.Count -eq 0) 'correction and forgetting with a live connection'
    Assert-Access ($r[3].result.isError -and !$r[3].result.structuredContent) 'live grant revocation'
    Assert-Blocked $first 'revoked grant refused after restart'
} finally {
    $target=(Resolve-Path -LiteralPath $root.FullName).Path
    if((Split-Path $target) -eq (Resolve-Path $env:TEMP).Path.TrimEnd('\') -and
       (Split-Path $target -Leaf) -match '^pms-access-[0-9a-f-]{36}$'){
        Remove-Item -Recurse -Force -LiteralPath $target
    }
}
