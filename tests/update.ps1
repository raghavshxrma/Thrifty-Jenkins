# Updates an old installation from the files that service/Package.ps1 made, in a temporary folder.
# Needs no administrator rights and does not touch an installed service.
param([Parameter(Mandatory=$true)][string]$Package)
$ErrorActionPreference='Stop'
$root=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath
$Package=(Resolve-Path -LiteralPath $Package).ProviderPath
$version=(Select-String -LiteralPath (Join-Path $Package 'update.txt') -Pattern '^version=(.+)$').Matches[0].Groups[1].Value
$tmp=Join-Path ([IO.Path]::GetTempPath()) ('ThriftyJenkins-'+[Guid]::NewGuid().ToString('N'))
$state=Join-Path $tmp 'state';$client=Join-Path $tmp '_forever_';$addon=Join-Path $client 'Interface\AddOns\ThriftyJenkins'
$exe=Join-Path $tmp 'program\ThriftyJenkinsService.exe';$old=Join-Path $tmp 'old.exe';$releases=Join-Path $tmp 'releases'
$script:failed=0
function Check($name,$ok) {if ($ok) {Write-Host "ok    $name"} else {Write-Host "FAIL  $name" -ForegroundColor Red;$script:failed++}}
function Reset($updates='on') {
    foreach ($d in $state,$addon,(Split-Path $exe),(Join-Path $client 'WTF')) {if (Test-Path -LiteralPath $d) {Remove-Item -LiteralPath $d -Recurse -Force};[void][IO.Directory]::CreateDirectory($d)}
    Copy-Item -Path (Join-Path $root 'addon\ThriftyJenkins\*') -Destination $addon -Recurse
    $toc=Join-Path $addon 'ThriftyJenkins.toc'
    [IO.File]::WriteAllText($toc,([IO.File]::ReadAllText($toc) -replace '## Version: \S+','## Version: 0.0.1'))
    [IO.File]::WriteAllText((Join-Path $addon 'Core.lua'),'-- old')
    [IO.File]::WriteAllText((Join-Path $addon 'Data\us-2-110.lua'),'-- 123')
    Remove-Item -LiteralPath (Join-Path $addon 'Data\us-2-111.lua')
    Copy-Item -LiteralPath $old -Destination $exe
    [IO.File]::WriteAllLines((Join-Path $state 'config.ini'),[string[]]("data=$addon\Data",'markets=us-2-110',"updates=$updates"))
}
# What WoW saves for one game account.
function Save($account,$value) {
    $d=Join-Path $client "WTF\Account\$account\SavedVariables";[void][IO.Directory]::CreateDirectory($d)
    [IO.File]::WriteAllText((Join-Path $d 'ThriftyJenkins.lua'),"`r`nThriftyJenkinsDB = {`r`n[`"settings`"] = {`r`n[`"autoUpdate`"] = $value,`r`n[`"msgOffer`"] = `"[\`"autoUpdate\`"] = false,`",`r`n},`r`n}`r`n")
}
function Update {
    & $exe --update --home $state --releases ('file:///'+$releases.Replace('\','/')) | Out-Host
    $script:code=$LASTEXITCODE
}
function Text($name) {[IO.File]::ReadAllText((Join-Path $addon $name))}
function Untouched {(Text 'Core.lua') -eq '-- old' -and (Text 'ThriftyJenkins.toc') -match '## Version: 0\.0\.1' -and (& $exe --version) -eq '0.0.1'}

try {
    [void][IO.Directory]::CreateDirectory($tmp)
    & (Join-Path $root 'service\Build.ps1') -Output $old -Version 0.0.1
    $latest=Join-Path $releases 'latest\download';$download=Join-Path $releases "download\v$version"
    foreach ($d in $latest,$download) {[void][IO.Directory]::CreateDirectory($d)}
    Copy-Item -LiteralPath (Join-Path $Package 'update.txt') -Destination $latest
    Copy-Item -LiteralPath (Join-Path $Package "ThriftyJenkins-$version.zip") -Destination $download

    Reset 'off';Update
    Check 'updates=off changes nothing' (Untouched)

    Reset;Save 'ONE' 'true';Save 'TWO' 'false';Update
    Check 'Enable Auto-Update off in the addon changes nothing' ($code -eq 0 -and (Untouched))
    Check 'and downloads nothing' (!(Select-String -LiteralPath (Join-Path $state 'service.log') -Pattern 'downloaded' -Quiet))
    Check 'and the log says why' ((Get-Content -LiteralPath (Join-Path $state 'service.log') -Tail 1) -match "turned off in the addon's settings")

    Reset;Save 'ONE' 'true';[void][IO.Directory]::CreateDirectory((Join-Path $client 'WTF\Account\NEW'))
    $game=Join-Path $client 'ThriftyFakeWow.exe'
    Copy-Item -LiteralPath (Join-Path $env:WINDIR 'System32\PING.EXE') -Destination $game
    $p=Start-Process $game '-n 120 127.0.0.1' -PassThru -WindowStyle Hidden
    try {Update;Check 'waits while WoW is open' ((Untouched) -and !$p.HasExited)} finally {$p.Kill();$p.WaitForExit()}

    Update
    Check 'updates once WoW is closed' ($code -eq 0 -and (Text 'ThriftyJenkins.toc') -match ('## Version: '+[regex]::Escape($version)))
    Check 'addon files are replaced' ((Text 'Core.lua') -ne '-- old')
    Check 'version and date are stamped' ((Text 'Version.lua') -match ('S\.version="'+[regex]::Escape($version)+'"') -and (Text 'Version.lua') -match 'S\.released="\w{3} \d{1,2}, \d{4}"')
    Check 'downloaded prices are kept' ((Text 'Data\us-2-110.lua') -eq '-- 123')
    Check 'new price files are added' (Test-Path -LiteralPath (Join-Path $addon 'Data\us-2-111.lua'))
    Check 'service is replaced' ((& $exe --version) -eq $version)
    Update
    Check 'and stays as it is' ($code -eq 0 -and (Get-Content -LiteralPath (Join-Path $state 'service.log') -Tail 1) -match 'is the latest release and is installed')
    Check 'nothing is left behind' (!(Get-ChildItem -LiteralPath $addon,(Split-Path $exe) -Recurse | Where-Object {$_.Name -match '\.(tmp|old)$|\.new\.'}))

    [IO.File]::WriteAllText((Join-Path $latest 'update.txt'),"version=$version`nsha256=$('0'*64)`n")
    Reset;Update
    Check 'a damaged download changes nothing' ($code -eq 1 -and (Untouched))

    # A release whose service does not run: the addon is updated, the service stays.
    $zip=Join-Path $download "ThriftyJenkins-$version.zip"
    Add-Type -AssemblyName System.IO.Compression,System.IO.Compression.FileSystem
    $z=[IO.Compression.ZipFile]::Open($zip,'Update')
    $z.GetEntry('service/ThriftyJenkinsService.exe').Delete()
    $s=$z.CreateEntry('service/ThriftyJenkinsService.exe').Open();$b=[IO.File]::ReadAllBytes($old);$s.Write($b,0,$b.Length);$s.Dispose();$z.Dispose()
    [IO.File]::WriteAllText((Join-Path $latest 'update.txt'),"version=$version`nsha256=$((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash)`n")
    Reset;Update
    Check 'a service that does not start is not installed' ($code -eq 1 -and (& $exe --version) -eq '0.0.1')
} finally {Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue}
if ($failed) {Write-Host "$failed failed" -ForegroundColor Red;exit 1}
Write-Host 'All passed'
exit 0
