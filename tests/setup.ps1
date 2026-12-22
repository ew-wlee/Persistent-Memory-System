#Requires -Version 7.4
param([Parameter(Mandatory)][string]$Stage,[Parameter(Mandatory)][string]$OutputDir,[string]$Version='0.6.0')
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
$base=Split-Path $PSScriptRoot
$csc=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$src=Join-Path $base 'src/setup'
$common=@('/nologo','/target:winexe','/platform:x64','/optimize+','/codepage:65001',"/win32manifest:$src\app.manifest")
$appSources=@("$src\store.cs","$src\clients.cs","$src\home.cs",'/r:System.Web.Extensions.dll')
$installer=@("$src\installer.cs",'/r:System.IO.Compression.dll')
$path=Join-Path $OutputDir "PMS-Setup-$Version-win-x64.exe"
$payload=Join-Path $OutputDir 'payload.zip'
& $csc @common "/out:$Stage\PMS-Home.exe" @appSources
[IO.Compression.ZipFile]::CreateFromDirectory($Stage,$payload)
& $csc @common "/out:$path" "/resource:$payload,payload.zip" @installer
& $csc @common /target:exe /main:PmsSetup.SetupTest "/out:$OutputDir\assert.exe" @installer @appSources "$PSScriptRoot\setup.cs"
$scratch=(Resolve-Path -LiteralPath (Join-Path $base 'build')).Path
$root=Join-Path $scratch "pms-wizard 中文 &$([guid]::NewGuid())"
$null=New-Item -ItemType Directory -Path $root
try {
    & "$OutputDir\assert.exe" $path $root
    foreach($client in 'deepseek','codex'){
        $dir=Join-Path $root "connections/$client"
        $json=Join-Path $dir mcp.json
        $pms=(Get-Content -LiteralPath $json -Raw | ConvertFrom-Json).mcpServers.pms
        $config=if($client -eq 'deepseek'){"$dir/web.yml"}else{"$root/codex/config.toml"}
        $raw=Get-Content -LiteralPath $config -Raw
        if(!$raw.Contains($pms.env.PMS_ACCESS_TOKEN) -or !$raw.Contains('--access')){throw 'Adapter mismatch'}
        $results=& "$Stage/client.ps1" -Config $json -Modern -Requests @(@{name='search_memory';arguments=@{query='周日花艺课'}})
        $records=$results.result.structuredContent.records
        $expected=if($client -eq 'deepseek'){'温室'}else{'产品体验'}
        if($records.Count -ne 1 -or $records[0].text -notmatch $expected){throw 'Unexpected visibility'}
        Write-Host "PASS: wizard $client grant on real stdio with synthetic data"
    }
} finally {
    $resolved=(Resolve-Path -LiteralPath $root).Path
    if((Split-Path $resolved) -eq $scratch -and
       (Split-Path $resolved -Leaf) -match '^pms-wizard 中文 &[a-f0-9-]{36}$'){
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
"$((Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant())  $(Split-Path $path -Leaf)" | Set-Content "$path.sha256" -Encoding ascii
