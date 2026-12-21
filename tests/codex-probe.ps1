#Requires -Version 7.4
# Optional local app-server test. Uses no model turns and writes no permanent client settings.
param([Parameter(Mandatory)][string]$Config,[Parameter(Mandatory)][string]$Query)
$ErrorActionPreference='Stop'
$homeDir=New-Item -ItemType Directory -Path (Join-Path $env:TEMP "pms-codex-$([guid]::NewGuid())")
try {
    Copy-Item -LiteralPath $Config -Destination "$homeDir/config.toml"
    $start=[Diagnostics.ProcessStartInfo]::new((Get-Command codex.exe).Source,'app-server')
    $start.Environment['CODEX_HOME']=$homeDir.FullName
    $start.WorkingDirectory=$homeDir.FullName
    $start.UseShellExecute=$false
    $start.CreateNoWindow=$true
    $start.RedirectStandardInput=$start.RedirectStandardOutput=$start.RedirectStandardError=$true
    $start.StandardInputEncoding=$start.StandardOutputEncoding=[Text.UTF8Encoding]::new($false)
    $proc=[Diagnostics.Process]::Start($start)
    $null=$proc.StandardError.ReadToEndAsync()
    function Invoke-LocalAppServer($method,$params){
        $id=[guid]::NewGuid().ToString()
        $proc.StandardInput.WriteLine((@{id=$id;method=$method;params=$params} | ConvertTo-Json -Depth 10 -Compress))
        do{
            $task=$proc.StandardOutput.ReadLineAsync()
            if(!$task.Wait(25000) -or !$task.Result){throw "Timeout $method"}
            $reply=$task.Result | ConvertFrom-Json -Depth 50
        }until($reply.id -eq $id)
        if($reply.error){throw "Failed $method ($($reply.error.code))"}
        $reply.result
    }
    $null=Invoke-LocalAppServer initialize @{clientInfo=@{name='pms_probe';version='1'};capabilities=@{experimentalApi=$true}}
    $proc.StandardInput.WriteLine('{"method":"initialized"}')
    $thread=(Invoke-LocalAppServer 'thread/start' @{ephemeral=$true;cwd=$homeDir.FullName;sandbox='read-only'}).thread.id
    $inventory=Invoke-LocalAppServer 'mcpServerStatus/list' @{threadId=$thread;serverName='pms'}
    $pms=$inventory.data | Where-Object name -eq pms
    if(!$pms.tools.get_current_context){throw 'PMS missing'}
    $result=Invoke-LocalAppServer 'mcpServer/tool/call' @{threadId=$thread;server='pms';tool='get_current_context';arguments=@{task=$Query}}
    if($result.isError -or !$result.structuredContent.records.Count){throw 'No hits'}
    [pscustomobject]@{server=$pms.name;tools=@($pms.tools.psobject.Properties).Count;hits=$result.structuredContent.records.Count
        first=$result.structuredContent.records[0].id}
} finally {
    if($proc -and !$proc.HasExited){
        $proc.StandardInput.Close()
        if(!$proc.WaitForExit(4000)){$proc.Kill($true)}
    }
    $target=(Resolve-Path -LiteralPath $homeDir.FullName).Path
    if((Split-Path $target) -eq (Resolve-Path $env:TEMP).Path.TrimEnd('\') -and
       (Split-Path $target -Leaf) -match '^pms-codex-[0-9a-f-]{36}$'){
        Remove-Item -Recurse -Force -LiteralPath $target
    }
}
