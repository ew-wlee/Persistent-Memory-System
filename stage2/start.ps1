# Launch the official desktop installation's bundled CLI with a separate local web profile.
param([ValidateSet('baseline','connected')][string]$Mode='baseline',[switch]$Check,[switch]$NoOpen)
$ErrorActionPreference='Stop'
$dsh=Join-Path $HOME 'AppData\Local\Programs\DeepSeek Harness\resources\runtime\cli\bin\dsh.cmd'
if(!(Test-Path -LiteralPath $dsh)){throw 'DeepSeek Harness desktop not found at the per-user install path.'}
$server=(Resolve-Path "$PSScriptRoot\..\dist\pms-mcp.exe").Path.Replace('\','/').Replace("'","''")
if(!(Test-Path "$PSScriptRoot\..\dist\blind-test\session.sqlite3")){throw 'Run blind.ps1 prepare first.'}
$previous=$env:DSH_HOME
$env:DSH_HOME=Join-Path $env:LOCALAPPDATA 'PMS\DshExercise'
$empty=New-Item -ItemType Directory -Force -Path "$env:DSH_HOME\empty"
$patch=Join-Path $env:DSH_HOME "pms-$Mode.yml"
$enabled=if($Mode -eq 'connected'){'true'}else{'false'}
$yaml=@"
- id: mcp-manager
  config:
    servers:
      pms:
        transport: stdio
        command: '$server'
        args: ['--profile','blind-test']
        enabled: $enabled
"@
[IO.File]::WriteAllText($patch,$yaml,[Text.UTF8Encoding]::new($false))
Push-Location $empty.FullName
try {
    if($Check){
        $config=& $dsh web --patch $patch --dump-config
        if($LASTEXITCODE -or !($config -match 'pms-mcp.exe') -or !($config -match "enabled: $enabled")){throw 'Bad DSH profile'}
        Write-Host "Verified: pms enabled=$enabled"
    }else{
        $options=@('--host','127.0.0.1','--port','0')
        if($NoOpen){$options+='--no-open'}
        Write-Host "DeepSeek Harness / $Mode. Keep this window open. Stop with Ctrl+C before changing mode."
        & $dsh web --patch $patch @options
        if($LASTEXITCODE){throw "DSH exited with code $LASTEXITCODE"}
    }
} finally {
    Pop-Location
    $env:DSH_HOME=$previous
}
