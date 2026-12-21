#Requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory,Position=0)][ValidateSet('grant','revoke','status')][string]$Action,
    [Parameter(Mandatory)][ValidatePattern('^[a-z0-9_-]{1,32}$')][string]$Client,
    [string]$Database, [System.Collections.IDictionary]$Scopes,
    [ValidateRange(1,2160)][int]$Hours=24,
    [string]$Root=(Join-Path $env:LOCALAPPDATA 'PMS/access'),
    [string]$Bin=$PSScriptRoot
)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if($Client -cnotmatch '^[a-z0-9_-]{1,32}$' -or $Client -match '^(con|prn|aux|nul|com\d|lpt\d)$'){throw 'Invalid client alias'}
$dir=Join-Path ([IO.Path]::GetFullPath($Root)) $Client
function Get-Digest([string]$Text){
    [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($Text))).ToLowerInvariant()
}
if($Action -ne 'grant'){
    $files=@(Get-ChildItem -LiteralPath $dir -File | Where-Object Name -CMatch '^[0-9a-f]{64}\.json$')
    foreach($file in $files){
        $g=Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json
        if($g.client -cne $Client -or $g.format -cne 'pms-access/1'){throw 'Unexpected grant'}
        if($Action -eq 'revoke'){
            $g.enabled=$false
            $g | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $file.FullName
        }
        $until=[DateTimeOffset]::FromUnixTimeSeconds($g.expires)
        [pscustomobject]@{client=$Client;active=($g.enabled -and $until -gt [DateTimeOffset]::UtcNow)
            expires=$until;projects=$g.scopes.Count;records=@($g.scopes.records).Count}
    }
    return
}
if(!$Database -or !$Scopes -or $Scopes.Count -gt 8){throw 'Provide a database and 1 to 8 projects'}
$db=(Resolve-Path -LiteralPath $Database).Path
$server=(Resolve-Path -LiteralPath (Join-Path $Bin 'pms-mcp.exe')).Path
$cli=(Resolve-Path -LiteralPath (Join-Path $Bin 'pms.exe')).Path
$groups=foreach($project in $Scopes.Keys){
    $entries=@($Scopes[$project])
    if(!$entries.Count -or $entries.Count -gt 256){throw 'Select 1 to 256 revisions per project'}
    $seen=[Collections.Generic.HashSet[string]]::new()
    $rows=foreach($entry in $entries){
        if($entry -notmatch '^([^@,]+)@([1-9][0-9]*)$'){throw 'Use ID@revision'}
        $id=$Matches[1]
        $rev=[int]$Matches[2]
        if(!$seen.Add($id)){throw 'Duplicate ID'}
        $result=& $cli read --db $db --project $project --id $id | ConvertFrom-Json
        if($result.records.Count -ne 1 -or $result.records[0].revision -ne $rev){throw 'Revision unavailable'}
        $record=$result.records[0]
        [ordered]@{id=$id;revision=$rev;sha256=(Get-Digest $record.text)}
    }
    [ordered]@{project=$project;records=@($rows)}
}
$token=[Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32)).ToLowerInvariant()
$hash=Get-Digest $token
$expires=[DateTimeOffset]::UtcNow.AddHours($Hours).ToUnixTimeSeconds()
$grant=[ordered]@{format='pms-access/1';client=$Client;enabled=$true;expires=$expires;database=$db;scopes=@($groups)}
# Keep credentials out of argv, logs and the checkout. Refuse overlapping grants.
$null=New-Item -ItemType Directory -Force -Path $dir
foreach($file in Get-ChildItem -LiteralPath $dir -File | Where-Object Name -CMatch '^[0-9a-f]{64}\.json$'){
    $old=Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json
    if($old.enabled -and $old.expires -gt [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()){throw 'Revoke existing grant first'}
}
$command=$server.Replace('\','/')
$path=$dir.Replace('\','/')
$definition=[ordered]@{command=$command;args=@('--access',$path);env=@{PMS_ACCESS_TOKEN=$token}}
@{mcpServers=@{pms=$definition}} | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath "$dir/mcp.json"
@(
    '[mcp_servers.pms]'
    "command = $(ConvertTo-Json $command -Compress)"
    "args = [""--access"", $(ConvertTo-Json $path -Compress)]"
    "env = { PMS_ACCESS_TOKEN = ""$token"" }"
) | Set-Content -LiteralPath "$dir/codex.toml"
$yaml=@(
    '  config:'
    '    servers:'
    '      pms:'
    '        transport: stdio'
    "        command: '$($command.Replace("'","''"))'"
    "        args: ['--access', '$($path.Replace("'","''"))']"
    '        env:'
    "          PMS_ACCESS_TOKEN: '$token'"
    '        enabled: true'
)
@('- id: mcp-manager';$yaml) | Set-Content -LiteralPath "$dir/web.yml"
@('- id: credentials'; '  disabled: false'; '- insert:'; '    - id: mcp-manager'; "      name: '@deepseek-ai/dsh-mcp-manager'"; '      inject: [credentials]'
    $yaml | ForEach-Object {"    $_"}) | Set-Content -LiteralPath "$dir/headless.yml"
$grant | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath "$dir/$hash.json"
[pscustomobject]@{client=$Client;directory=$dir;expires=[DateTimeOffset]::FromUnixTimeSeconds($expires)}
