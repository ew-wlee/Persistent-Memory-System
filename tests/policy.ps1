#Requires -Version 7.4
param([string]$Exe="$PSScriptRoot/../dist/pms.exe")
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$false
$root=Join-Path ([IO.Path]::GetTempPath()) "pms-policy-$([guid]::NewGuid())"
New-Item -ItemType Directory $root | Out-Null
$db=Join-Path $root 'policy.sqlite3'
$file=Join-Path $root 'sample.json'
function Invoke-Memory {
    $out=& $Exe @args --db $db
    if ($LASTEXITCODE) {throw "Failed: $args"}
    $out | ConvertFrom-Json -Depth 30
}
function Assert-Error {
    & $Exe @args --db $db 2>$null | Out-Null
    if($LASTEXITCODE -ne 1){throw "Expected refusal: $args"}
}
function Assert-Policy($check,$case) {
    if(!$check){throw "Failed: $case"}
    Write-Host "PASS: $case"
}
function Write-Sample($rows,$project='garden'){
    @{format='pms-sources/1';project=$project;records=@($rows)} | ConvertTo-Json -Depth 15 | Set-Content $file
}
function New-Quote($ref,$body,$when=$null){
    @{role='user';source='local';source_ref=$ref;text=$body;observed_at=$when}
}
try {
    $null=Invoke-Memory init
    $mint=New-Quote a '我喜欢柠檬薄荷'
    Write-Sample @($mint,(New-Quote b '我曾在柠檬薄荷农场实习'),(New-Quote c '我正在整理旧花盆' '2020-01-01'),
        (New-Quote d '我喜欢使用邮箱 demo@example.org'),(New-Quote e '我的密码是样例'),
        @{role='inference';kind='preference';source='model';source_ref='hint';text='可能喜欢玫瑰'},
        @{role='document';kind='experience';source='report';source_ref='doc';text='种植园志愿者'})
    $a=Invoke-Memory ingest --project garden --file $file
    Assert-Policy ($a.inserted -eq 5 -and $a.skipped_sensitive -eq 1 -and $a.skipped_secrets -eq 1) 'automatic processing and sensitive input exclusion'
    $all=(Invoke-Memory manage --project garden).records
    $infer=$all | Where-Object use -eq restricted
    Assert-Policy ($all.Count -eq 5 -and $infer.metadata.basis -eq 'inference' -and ($all | Where-Object use -eq expired).metadata.valid_until -eq '2020-01-07') 'stored inference and source-based expiry'
    $c=Invoke-Memory context --project garden --query '玫瑰' --include-pending
    Assert-Policy (!$c.pending_review -and $c.records.id -notcontains $infer.id -and !(Invoke-Memory read --project garden --id $infer.id).records.Count) 'no inference in pending, context or read'
    $null=Invoke-Memory reindex --yes
    $v=Invoke-Memory search --project garden --mode vector --query '玫瑰' --limit 10
    Assert-Policy ($v.records.Count -eq 3 -and $v.records.id -notcontains $infer.id) 'rebuild excludes held and expired'
    Write-Sample @($mint,(New-Quote f $mint.text))
    $add=Invoke-Memory ingest --project garden --file $file
    $dup=Invoke-Memory ingest --project garden --file $file
    $m=(Invoke-Memory search --project garden --query $mint.text --mode exact).records[0]
    Assert-Policy ($add.reinforced -eq 1 -and !$dup.reinforced -and $m.metadata.support -eq 2 -and $m.metadata.confidence -gt 0.9 -and !$m.metadata.observations) 'distinct observations only'
    Assert-Error rectify --project garden --text '把「柠檬薄荷」改为「苹果薄荷」'
    $fixed=Invoke-Memory rectify --project garden --text '把「柠檬薄荷」改为「苹果薄荷」' --yes
    $h=(Invoke-Memory review --project garden --id $m.id).records
    Assert-Policy ($fixed.corrected.Count -eq 2 -and $h[0].revision -eq 2 -and $h[1].status -eq 'superseded' -and !$h[0].metadata.evidence) 'one correction updates both records and retains evidence in history'
    Write-Sample @($mint,(New-Quote g '我喜欢柠檬薄荷和鲜花'))
    $stale=Invoke-Memory ingest --project garden --file $file
    Assert-Policy ($stale.processed[0].use -eq 'outdated' -and !(Invoke-Memory search --project garden --mode exact --query '柠檬薄荷').records.Count) 'correction persists across imports'
    $null=Invoke-Memory forget --project garden --id $m.id --revision 2 --yes
    Write-Sample @($mint,(New-Quote h '我喜欢苹果薄荷'))
    Assert-Policy ((Invoke-Memory ingest --project garden --file $file).blocked -eq 2) 'forget blocks all revisions'
    Write-Sample @((New-Quote a '我的职业方向是园艺师'),(New-Quote b '我的职业方向是插画师')) jobs
    $batch=Invoke-Memory ingest --project jobs --file $file
    Assert-Policy (@($batch.processed | Where-Object use -eq 'conflict').Count -eq 2) 'batch includes revised decisions for earlier rows'
    $conflict=Invoke-Memory context --project jobs --query '求职'
    Assert-Policy ($conflict.clarification.topic -eq 'career' -and !$conflict.records.Count -and !(Invoke-Memory context --project jobs --query '绿茶').clarification) 'silence ambiguous facts and clarify only in context'
    $id=(Invoke-Memory manage --project jobs).records[0].id
    $null=Invoke-Memory correct --project jobs --id $id --revision 1 --text '我的职业方向是教师' --yes
    $solved=Invoke-Memory context --project jobs --query '职业方向'
    Assert-Policy (!$solved.clarification -and $solved.records.Count -eq 1 -and $solved.records[0].text -match '教师') 'explicit correction resolves group'
    Write-Sample @((New-Quote a '我的专业是设计' '2023-01-01'),(New-Quote b '我的专业改为园艺' '2025-01-01'),(New-Quote c '我的专业是艺术' '2024-01-01')) study
    $null=Invoke-Memory ingest --project study --file $file
    $res=Invoke-Memory context --project study --query '专业'
    Assert-Policy ($res.records.Count -eq 1 -and $res.records[0].text -match '园艺' -and !$res.clarification) 'observation time wins over input order'
    Write-Sample @($mint) demo
    $null=Invoke-Memory ingest --manual --project demo --file $file
    $row=(Invoke-Memory review --project demo).records[0]
    @{demo=@($row);other=@($row)} | ConvertTo-Json -Depth 15 | Set-Content $file
    Assert-Error migrate --file $file --yes
    Assert-Policy ((Invoke-Memory review --project demo).records.Count -eq 1) 'cross-project migration rollback'
    @{demo=@($row)} | ConvertTo-Json -Depth 15 | Set-Content $file
    $null=Invoke-Memory migrate --file $file --yes
    Assert-Policy ((Invoke-Memory migrate --file $file --yes).projects.demo[0].unchanged) 'snapshot replay is inert'
    Write-Sample @((New-Quote a '我喜欢茉莉茶'),(New-Quote b '我不再喜欢茉莉茶'),(New-Quote c '我喜欢绿茶')) tea
    $null=Invoke-Memory ingest --project tea --file $file
    $tea=Invoke-Memory search --mode exact --project tea --query '茶'
    Assert-Policy ($tea.records.Count -eq 2 -and $tea.records.text -contains '我不再喜欢茉莉茶' -and $tea.records.text -contains '我喜欢绿茶') 'preference changes only affect the same object'
    Write-Sample @(@{role='inference';kind='preference';source='model';source_ref='hint';text='我喜欢红茶'},(New-Quote d '我喜欢红茶')) tea
    $null=Invoke-Memory ingest --project tea --file $file
    $red=(Invoke-Memory search --mode exact --project tea --query '红茶').records
    Assert-Policy ($red.Count -eq 1 -and $red[0].revision -eq 2 -and $red[0].metadata.basis -eq 'user_statement') 'direct evidence can substantiate inference'
} finally {
    if ((Split-Path -Leaf $root) -like 'pms-policy-*' -and (Split-Path $root) -eq [IO.Path]::GetTempPath().TrimEnd('\')) {
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}
