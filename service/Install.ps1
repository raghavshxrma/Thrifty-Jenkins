# Installs the Thrifty Jenkins addon and its Windows service. Run Install.cmd.
param([string]$WowPath='',[string]$Markets='',[switch]$Uninstall)
$ErrorActionPreference='Stop'
$service='ThriftyJenkins'
$program=Join-Path $env:ProgramFiles 'ThriftyJenkins'
$state=Join-Path $env:ProgramData 'ThriftyJenkins'

$me=New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (!$me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host 'Windows will ask for permission to install the service.'
    $line='-NoProfile -ExecutionPolicy Bypass -File "'+$PSCommandPath+'"'
    if ($WowPath) {$line+=' -WowPath "'+$WowPath.TrimEnd('\')+'"'}
    if ($Markets) {$line+=' -Markets "'+$Markets+'"'}
    if ($Uninstall) {$line+=' -Uninstall'}
    $p=Start-Process (Join-Path $PSHOME 'powershell.exe') -Verb RunAs -ArgumentList $line -PassThru -Wait
    exit $p.ExitCode
}

function Remove-Existing {
    if (Get-Service -Name $service -ErrorAction SilentlyContinue) {
        Stop-Service -Name $service -Force
        & sc.exe delete $service | Out-Null
        for ($i=0;$i -lt 20 -and (Get-Service -Name $service -ErrorAction SilentlyContinue);$i++) {Start-Sleep -Milliseconds 500}
        if (Get-Service -Name $service -ErrorAction SilentlyContinue) {throw 'The old service is still closing. Close the Services window and run this again.'}
    }
}

try {
    if ($Uninstall) {
        Remove-Existing
        foreach ($d in $program,$state) {if (Test-Path -LiteralPath $d) {Remove-Item -LiteralPath $d -Recurse -Force}}
        Write-Host 'Service removed. Delete Interface\AddOns\ThriftyJenkins to remove the addon too.'
        return
    }

    # 1. Find the Forever client.
    if (!$WowPath) {
        $found=@()
        foreach ($k in 'HKLM:\SOFTWARE\WOW6432Node\Blizzard Entertainment\World of Warcraft','HKLM:\SOFTWARE\Blizzard Entertainment\World of Warcraft') {
            $v=(Get-ItemProperty -Path $k -ErrorAction SilentlyContinue).InstallPath
            if ($v) {$found+=$v; $found+=(Split-Path -Parent $v.TrimEnd('\'))}
        }
        $found+=(Join-Path ${env:ProgramFiles(x86)} 'World of Warcraft')
        $WowPath=$found | Where-Object {Test-Path -LiteralPath (Join-Path $_ '_forever_')} | Select-Object -First 1
        if (!$WowPath) {$WowPath=(Read-Host 'World of Warcraft folder (the one that contains _forever_)').Trim('"',' ')}
    }
    $client=Join-Path $WowPath '_forever_'
    if (!(Test-Path -LiteralPath $client)) {throw "No _forever_ folder in $WowPath"}
    Write-Host "WoW Forever: $client" -ForegroundColor Green

    # 2. Choose auction houses.
    $list=@()
    foreach ($r in 'us','eu') {
        foreach ($g in @('PvP',110,113,116),@('Normal',111,114,117),@('RP',119,120,121),@('RP-PvP',123,124,125)) {
            for ($i=0;$i -lt 3;$i++) {
                $list+=[pscustomobject]@{Key="$r-2-$($g[$i+1])";Title="$($r.ToUpper()) $($g[0]) $(@('Alliance','Horde','Blackwater (neutral)')[$i])"}
            }
        }
    }
    if (!$Markets) {
        Write-Host "`nWhich auction houses should be tracked?"
        for ($i=0;$i -lt $list.Count;$i++) {Write-Host ('{0,3}  {1}' -f ($i+1),$list[$i].Title)}
        $numbers=(Read-Host 'Numbers separated by commas, for example 1,2') -split '[,\s]+' | Where-Object {$_}
        $Markets=($numbers | ForEach-Object {
            if ($_ -notmatch '^\d{1,2}$' -or [int]$_ -lt 1 -or [int]$_ -gt $list.Count) {throw "Unknown number $_"}
            $list[[int]$_-1].Key
        }) -join ','
    }
    $keys=@($Markets.ToLowerInvariant() -split '[,\s]+' | Where-Object {$_} | Select-Object -Unique)
    if (!$keys.Count) {throw 'Choose at least one auction house.'}
    foreach ($k in $keys) {if ($k -notin $list.Key) {throw "Unknown auction house $k"}}

    # 3. Addon. Existing price files are kept.
    $source=Join-Path $PSScriptRoot '..\addon\ThriftyJenkins'
    $addon=Join-Path $client 'Interface\AddOns\ThriftyJenkins'
    $data=Join-Path $addon 'Data'
    [void][IO.Directory]::CreateDirectory($data)
    Get-ChildItem -LiteralPath $source -File | Copy-Item -Destination $addon -Force
    foreach ($f in Get-ChildItem -LiteralPath (Join-Path $source 'Data') -File) {
        $to=Join-Path $data $f.Name
        if (!(Test-Path -LiteralPath $to)) {Copy-Item -LiteralPath $f.FullName -Destination $to}
    }

    # 4. Service. It runs as LocalService, which may only write its own state and the price files.
    Remove-Existing
    [void][IO.Directory]::CreateDirectory($program)
    [void][IO.Directory]::CreateDirectory($state)
    $exe=Join-Path $program 'ThriftyJenkinsService.exe'
    & (Join-Path $PSScriptRoot 'Build.ps1') -Output $exe
    [IO.File]::WriteAllLines((Join-Path $state 'config.ini'),[string[]]@(
        '# Restart the ThriftyJenkins service after editing.',"data=$data","markets=$($keys -join ',')",'poll=600'))
    & icacls.exe $state /inheritance:r /grant '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-18:(OI)(CI)F' '*S-1-5-19:(OI)(CI)M' '*S-1-5-32-545:(OI)(CI)RX' /Q | Out-Null
    if ($LASTEXITCODE -ne 0) {throw 'Could not set permissions on the state folder.'}
    & icacls.exe $data /grant '*S-1-5-19:(OI)(CI)M' /T /Q | Out-Null
    if ($LASTEXITCODE -ne 0) {throw 'Could not give the service access to the addon Data folder.'}
    [void](New-Service -Name $service -BinaryPathName ('"'+$exe+'"') -DisplayName 'Thrifty Jenkins market data' -Description 'Keeps auction prices current for the Thrifty Jenkins addon.' -StartupType Automatic)
    & sc.exe config $service start= delayed-auto obj= 'NT AUTHORITY\LocalService' | Out-Null
    if ($LASTEXITCODE -ne 0) {Remove-Existing;throw 'Windows could not set up the service account.'}
    & sc.exe failure $service reset= 86400 actions= restart/60000/restart/300000/restart/900000 | Out-Null
    Start-Service -Name $service

    # 5. Wait for the first prices.
    Write-Host 'Service started. Waiting for the first prices...'
    $missing=$keys
    for ($i=0;$i -lt 45 -and $missing.Count;$i++) {
        Start-Sleep -Seconds 1
        $missing=@($keys | Where-Object {(Get-Content -LiteralPath (Join-Path $data "$_.lua") -TotalCount 1 -ErrorAction SilentlyContinue) -notmatch '^-- [1-9]\d+$'})
    }
    if ($missing.Count) {Write-Warning "Still waiting for $($missing -join ', '). See $state\service.log"}
    else {Write-Host 'Prices are in. Restart WoW once, then type /thrifty.' -ForegroundColor Green}
} catch {
    Write-Host "Not finished: $_" -ForegroundColor Red
    $global:LASTEXITCODE=1
    [void](Read-Host 'Press Enter to close')
    exit 1
}
[void](Read-Host 'Press Enter to close')
