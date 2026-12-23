#Requires -Version 7.4
# A small independent stdio client. Each request is @{name=...;arguments=@{...}}.
param([Parameter(Mandatory)][string]$Config,
      [Parameter(Mandatory)][object[]]$Requests,
      [switch]$Modern)
$ErrorActionPreference='Stop'
$server=(Get-Content -LiteralPath $Config -Raw | ConvertFrom-Json).mcpServers.pms
$start=[Diagnostics.ProcessStartInfo]::new($server.command)
foreach($arg in $server.args){$start.ArgumentList.Add($arg)}
$start.Environment['PMS_ACCESS_TOKEN']=$server.env.PMS_ACCESS_TOKEN
$start.UseShellExecute=$false
$start.CreateNoWindow=$true
$start.RedirectStandardInput=$true
$start.RedirectStandardOutput=$true
$start.StandardInputEncoding=$start.StandardOutputEncoding=[Text.UTF8Encoding]::new($false)
$proc=[Diagnostics.Process]::Start($start)
function Invoke-PmsRpc([string]$method,$params){
    $id=[guid]::NewGuid().ToString()
    if($Modern){$params['_meta']=@{'io.modelcontextprotocol/protocolVersion'='2026-07-28'}}
    $frame=@{id=$id;method=$method;params=$params;jsonrpc='2.0'}
    $proc.StandardInput.WriteLine(($frame | ConvertTo-Json -Depth 12 -Compress))
    $line=$proc.StandardOutput.ReadLineAsync()
    if(!$line.Wait(15000) -or !$line.Result){throw 'No MCP response'}
    $reply=$line.Result | ConvertFrom-Json -Depth 20
    if($reply.id -ne $id){throw 'Unexpected response ID'}
    return $reply
}
try {
    if($Modern){
        $hello=Invoke-PmsRpc 'server/discover' @{}
    }else{
        $hello=Invoke-PmsRpc 'initialize' @{protocolVersion='2025-11-25';capabilities=@{};clientInfo=@{name='pms-ps';version='1'}}
        $proc.StandardInput.WriteLine('{"jsonrpc":"2.0","method":"notifications/initialized"}')
    }
    $list=Invoke-PmsRpc 'tools/list' @{}
    if($hello.error -or $list.result.tools.Count -lt 3){throw 'Discovery failed'}
    foreach($request in $Requests){
        if($request -is [scriptblock]){& $request;continue}
        Invoke-PmsRpc 'tools/call' $request
    }
} finally {
    if(!$proc.HasExited){
        $proc.StandardInput.Close()
        if(!$proc.WaitForExit(4000)){$proc.Kill()}
    }
    $proc.Dispose()
}
