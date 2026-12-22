# Test real stdio pipes, no cloud credentials or external clients.
param([string]$Bin="$PSScriptRoot/../dist")
$ErrorActionPreference='Stop'
$root=Join-Path ([IO.Path]::GetTempPath()) "PMS MCP 中文 $([guid]::NewGuid())"
New-Item -ItemType Directory -Path "$root/model" | Out-Null
$files=@('pms.exe','pms-mcp.exe','onnxruntime.dll','model/model.onnx','model/vocab.txt')
$exercise="$PSScriptRoot/../stage2/blind.ps1"
$proc=$null
function Assert-Check($ok,$why){
    if(!$ok){throw $why}
    Write-Host "PASS: $why"
}
function Send-Mcp($request){
    $proc.StandardInput.WriteLine(($request | ConvertTo-Json -Depth 12 -Compress))
    $proc.StandardInput.Flush()
}
function Read-Mcp {
    $read=$proc.StandardOutput.ReadLineAsync()
    if(!$read.Wait(8000)){throw 'MCP timeout'}
    if(!$read.Result){throw 'Missing response'}
    $read.Result | ConvertFrom-Json
}
function Invoke-Rpc($method,$params=@{},[switch]$Legacy){
    if(!$Legacy){
        $params['_meta']=@{'io.modelcontextprotocol/protocolVersion'='2026-07-28'
            'io.modelcontextprotocol/clientInfo'=@{name='pms-test';version='1'}
            'io.modelcontextprotocol/clientCapabilities'=@{}}
    }
    $id=[guid]::NewGuid().ToString()
    Send-Mcp @{id=$id;jsonrpc='2.0';method=$method;params=$params}
    $r=Read-Mcp
    if($r.id -ne $id){throw 'Unexpected response or stdout pollution'}
    return $r
}
function Invoke-Memory($tool,$arguments){
    Invoke-Rpc 'tools/call' @{name=$tool;arguments=$arguments}
}
try{
    foreach($f in $files){Copy-Item -LiteralPath (Join-Path $Bin $f) -Destination (Join-Path $root $f)}
    & $exercise prepare -Bin $root
    $db=Join-Path $root 'blind-test/session.sqlite3'
    $before=(Get-FileHash -LiteralPath $db).Hash
    $info=[Diagnostics.ProcessStartInfo]::new()
    $info.FileName=Join-Path $root pms-mcp.exe
    $info.Arguments='--profile blind-test'
    $info.UseShellExecute=$false
    $info.CreateNoWindow=$true
    $info.RedirectStandardInput=$true
    $info.RedirectStandardOutput=$true
    $info.StandardInputEncoding=[Text.UTF8Encoding]::new($false)
    $info.StandardOutputEncoding=[Text.UTF8Encoding]::new($false)
    $proc=[Diagnostics.Process]::Start($info)
    $proc.StandardInput.WriteLine('bad {')
    Assert-Check ((Read-Mcp).error.code -eq -32700) 'malformed input rejected'
    $discovery=Invoke-Rpc 'server/discover'
    Assert-Check ($discovery.result.supportedVersions -contains '2026-07-28') 'modern discovery'
    $listed=Invoke-Rpc 'tools/list'
    Assert-Check ($listed.result.tools.Count -eq 3 -and $listed.result.resultType -eq 'complete') 'three tool definitions'
    foreach($answer in $discovery,$listed){
        Assert-Check ($answer.result.ttlMs -eq 60000 -and $answer.result.cacheScope -eq 'private') 'discovery metadata for DSH'
    }
    $init=Invoke-Rpc 'initialize' @{protocolVersion='2025-11-25';capabilities=@{};clientInfo=@{name='test';version='1'}} -Legacy
    Assert-Check ($init.result.protocolVersion -eq '2025-11-25') 'legacy initialization'
    Send-Mcp @{jsonrpc='2.0';method='notifications/initialized'}
    $old=Invoke-Rpc 'tools/list' @{} -Legacy
    Assert-Check ($old.result.tools.Count -eq 3) 'legacy list and silent notification'
    $prompt='巡回摄影展延期原因、时间地点和内部确认码是什么？'
    foreach($t in 'search_memory','get_current_context','read_memory'){
        $a=switch($t){'search_memory'{@{query=$prompt}} 'get_current_context'{@{task=$prompt}} 'read_memory'{@{id='B1'}}}
        $r=Invoke-Memory $t $a
        $raw=$r.result.content[0].text
        $first=$r.result.structuredContent.records[0]
        Assert-Check ($first.id -eq 'B1' -and $first.revision -eq 1 -and $first.text -match 'EX-[A-Z0-9]{8}' -and
            $r.result.structuredContent.records.id -notcontains 'B6' -and
            $raw -notmatch 'source_ref|八十八元|OTHER-PROJECT|session.sqlite|confirmed_by') "scoped $t"
    }
    foreach($id in 'B6','missing','B'){
        $r=Invoke-Memory read_memory @{id=$id}
        Assert-Check ($r.result.structuredContent.records.Count -eq 0) "no partial or pending match: $id"
    }
    foreach($key in 'db','project','include-pending','mode','file','limit'){
        $a=@{query='摄影展'}; $a[$key]='different-project'
        Assert-Check ((Invoke-Memory search_memory $a).error.code -eq -32602) "reject $key override"
    }
    Assert-Check ((Invoke-Memory forget @{id='B1'}).error.code -eq -32602) 'no mutation'
    Assert-Check ((Get-FileHash $db).Hash -eq $before) 'database unchanged'
    & $exercise change -Bin $root
    $r=Invoke-Memory search_memory @{query=$prompt}
    Assert-Check ($r.result.structuredContent.records[0].revision -eq 2 -and
        $r.result.content[0].text -notmatch '青榆馆') 'fresh revision in running server'
    & $exercise forget -Bin $root
    $r=Invoke-Memory get_current_context @{task=$prompt}
    Assert-Check ($r.result.content[0].text -notmatch 'EX-|青榆馆|澄湖馆|OTHER-PROJECT|八十八元') 'deletion visible without restart'
    $log=Get-Content "$root/blind-test/calls.jsonl" -Raw
    Assert-Check ($log -match 'get_current_context' -and $log -notmatch '摄影展|EX-|different-project|session.sqlite') 'trace omits text and args'
    $proc.StandardInput.Close()
    Assert-Check ($proc.WaitForExit(3000) -and $proc.ExitCode -eq 0) 'exit on EOF'
} finally {
    if($proc -and !$proc.HasExited){$proc.Kill();$proc.WaitForExit()}
    foreach($f in ($files+@('blind-test/session.sqlite3','blind-test/calls.jsonl','blind-test','model'))){
        $path=Join-Path $root $f
        if(Test-Path -LiteralPath $path){Remove-Item -LiteralPath $path}
    }
    Remove-Item -LiteralPath $root
}
