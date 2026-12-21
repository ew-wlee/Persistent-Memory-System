#Requires -Version 7.4
param([string]$Exe="$PSScriptRoot/../dist/pms.exe")
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$false
$Exe=(Resolve-Path -LiteralPath $Exe).Path
$root=Join-Path ([IO.Path]::GetTempPath()) "pms-intake-$([guid]::NewGuid())"
New-Item -ItemType Directory $root | Out-Null
$db=Join-Path $root '合成.sqlite3'
$file=Join-Path $root '来源.json'
function Invoke-TestCommand {
    $out=& $Exe @args --db $db
    if ($LASTEXITCODE) {throw "Failed: $args"}
    $out | ConvertFrom-Json -Depth 30
}
function Assert-Failure {
    & $Exe @args --db $db 2>$null | Out-Null
    if($LASTEXITCODE -ne 1){throw "Expected refusal: $args"}
}
function Assert-Result($test,$name) {
    if (!$test) {throw "Failed: $name"}
    Write-Host "PASS: $name"
}
function Write-InputFile($data) {
    ConvertTo-Json -InputObject $data -Depth 30 | Set-Content -LiteralPath $file -Encoding utf8
}
function Write-Decisions($actions) {
    Write-InputFile @{format='pms-review/1';project='garden';decisions=@($actions)}
}
function New-Node($parent,$role,$body) {
    @{parent=$parent;message=@{author=@{role=$role};create_time=1700000000;content=@{parts=@($body)}}}
}
function Get-Pending { (Invoke-TestCommand review --project garden).records }
function Get-History($key) { (Invoke-TestCommand review --project garden --id $key).records }
try {
    $null=Invoke-TestCommand init
    $seed=@{id='old';revision=1;project='garden';kind='preference';text='我喜欢在阳台种薄荷';source='fixture';source_ref='doc';status='proposed'}
    Write-InputFile @{format='pms-handoff/1';project='garden';seed_records=@($seed)}
    $null=Invoke-TestCommand import --project garden --file $file
    Assert-Result ((Get-Pending).id -eq 'old') 'read v1 proposals before migration'
    $null=Invoke-TestCommand import --project garden --file $file --confirm 'old@1'
    $nodes=@{
        root=@{parent=$null;message=$null}
        first=New-Node root user '我叫林小禾。我喜欢在阳台种薄荷。我曾在苗圃实习。我计划学习插花。如果下雨，我计划去博物馆。我的同事更喜欢夜跑。你觉得，我喜欢看书吗？'
        ai=New-Node first assistant '我喜欢在阳台种玫瑰。'
        branch=New-Node ai user '我喜欢错误分支。'
        leaf=New-Node ai user '我现在更喜欢在阳台种罗勒。我的项目叫花园。我决定使用陶盆。我认为排水很重要。我正在搭花架。我喜欢露营吗？我的密码是虚构内容。'
    }
    $chat=@{id='c1';mapping=$nodes;current_node='leaf'}
    Write-InputFile @($chat,@{id='malformed';mapping=@{};current_node='missing'})
    Assert-Failure ingest --manual --project garden --file $file
    Assert-Result (@(Get-Pending).Count -eq 0) 'malformed second conversation rolls back first and schema'
    Write-InputFile @($chat)
    $first=Invoke-TestCommand ingest --manual --project garden --file $file
    Assert-Result ($first.inserted -eq 8 -and $first.skipped_secrets -eq 1 -and $first.unchanged -eq 1) 'current branch, roles, question, secret and exact duplicate'
    $again=Invoke-TestCommand ingest --manual --project garden --file $file
    Assert-Result ($again.inserted -eq 0 -and $again.unchanged -eq 9) 'idempotent ingest'
    $page=Invoke-TestCommand review --project garden --limit 2 --offset 1
    Assert-Result ($page.has_more -and $page.records.Count -eq 2) 'pagination'
    $pending=@(Get-Pending)
    Assert-Result (($pending.kind | Sort-Object -Unique).Count -eq 8) 'eight categories'
    $pref=$pending | Where-Object kind -eq preference
    Assert-Result ($pref.metadata.observed_at -eq 1700000000 -and $pref.source_ref -like 'c1/leaf/*' -and
        $pref.metadata.visibility -eq 'private' -and $pref.related.id -contains 'old') 'provenance and similar active alternative'
    $goal=$pending | Where-Object kind -eq goal
    $insight=$pending | Where-Object kind -eq insight
    $state=$pending | Where-Object kind -eq state
    $read=Invoke-TestCommand search --project garden --query '花架'
    Assert-Result ($read.records.Count -eq 1 -and $read.records[0].id -eq 'old') 'pending excluded from exact and vector search'
    $replace=@{id=$pref.id;revision=1;action='replace';target_id='old';target_revision=1}
    Write-Decisions @($replace,@{id=$state.id;revision=9;action='approve'})
    Assert-Failure decide --project garden --file $file --yes
    $read=Invoke-TestCommand search --project garden --mode vector --query '阳台'
    Assert-Result ($read.records[0].revision -eq 1 -and @(Get-Pending).Count -eq 8) 'rollback restores vector, prior version and queue'
    Write-Decisions @($replace,@{id=$state.id;revision=1;action='approve'},
        @{id=$goal.id;revision=1;action='edit';text='我计划学习春季插花';valid_until='2035-01-01'},
        @{id=$insight.id;revision=1;action='reject'})
    Assert-Failure decide --project garden --file $file
    Assert-Failure decide --project garden --file $file --yes --model (Join-Path $root missing)
    Assert-Result ((Get-History old).status -eq 'active' -and @(Get-Pending).Count -eq 8) 'failed model load preserves existing version and all proposals'
    $batch=Invoke-TestCommand decide --project garden --file $file --yes
    Assert-Result ($batch.applied.Count -eq 4 -and $batch.applied[0].revision -eq 2) 'atomic batch decisions'
    Assert-Failure decide --project garden --file $file --yes
    $history=Get-History old
    Assert-Result ($history[0].text -like '*罗勒*' -and $history[1].status -eq 'superseded') 'explicit replacement retains old evidence'
    $history=Get-History $goal.id
    Assert-Result ($history[0].revision -eq 2 -and $history[0].status -eq 'proposed' -and
        $history[0].metadata.evidence -eq $goal.text) 'edit needs fresh review and keeps quote'
    Assert-Result ((Get-History $insight.id).status -eq 'rejected') 'rejection recorded'
    Write-Decisions @(@{id=$goal.id;revision=2;action='approve'})
    $null=Invoke-TestCommand decide --project garden --file $file --yes
    $read=Invoke-TestCommand context --project garden --query '春季'
    Assert-Result ($read.records[0].revision -eq 2 -and !$read.records[0].metadata.evidence -and
        $read.records.id -notcontains $insight.id) 'only approved edit visible without evidence'
    $excerpt=@{source='resume';source_ref='p1';role='document';kind='experience';text='春季插花班的助教';valid_until='2020-02-30'}
    $sources=@{format='pms-sources/1';project='garden';records=@($excerpt,
        @{source='cursor';source_ref='t1';role='assistant';text='I like tulips.'},
        @{source='cursor';source_ref='t2';role='user';text='I prefer short notes.'})}
    Write-InputFile $sources
    Assert-Failure ingest --manual --project garden --file $file
    $excerpt.valid_until='2020-02-29'
    Write-InputFile $sources
    Assert-Failure ingest --manual --project other --file $file
    $added=Invoke-TestCommand ingest --manual --project garden --file $file
    Assert-Result ($added.inserted -eq 2) 'document and Cursor excerpts'
    $expired=Get-Pending | Where-Object expired
    Write-Decisions @(@{id=$expired.id;revision=1;action='approve'})
    $null=Invoke-TestCommand decide --project garden --file $file --yes
    $null=Invoke-TestCommand reindex --yes
    $read=Invoke-TestCommand search --project garden --query '助教' --mode exact
    $knn=Invoke-TestCommand search --project garden --query $excerpt.text --mode vector --limit 1
    Assert-Result (!$read.records.Count -and $knn.records.Count -eq 1 -and $knn.records.id -notcontains $expired.id) 'expiry before exact and KNN limits'
    $null=Invoke-TestCommand forget --project garden --id $goal.id --revision 2 --yes
    Write-InputFile @($chat)
    $again=Invoke-TestCommand ingest --manual --project garden --file $file
    Assert-Result ($again.inserted -eq 0 -and $again.blocked -eq 2 -and @(Get-History $goal.id).Count -eq 0) 'no revival after replacement, rejection or forget'
    Assert-Result (!(Invoke-TestCommand review --project other).records.Count) 'project isolation'
    Write-InputFile @{format='pms-sources/1';project='time';records=@(
        @{source='cursor';source_ref='old';role='user';text='我以前想做园艺师，现在更想做插画师。'}
    )}
    $null=Invoke-TestCommand ingest --manual --project time --file $file
    $timed=(Invoke-TestCommand review --project time).records
    Assert-Result ($timed.Count -eq 2 -and $timed[0].metadata.time_scope -eq 'current' -and
        $timed[1].metadata.time_scope -eq 'historical') 'historical and current goals separated'
} finally {
    if ((Split-Path -Leaf $root) -like 'pms-intake-*' -and (Split-Path $root) -eq [IO.Path]::GetTempPath().TrimEnd('\')) {
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}
