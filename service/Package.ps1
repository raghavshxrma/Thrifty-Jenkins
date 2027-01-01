# Makes the files of a release: ThriftyJenkins-<version>.zip, and update.txt, which tells installed services about it.
# The version is the one .github/version.sh prints, such as 2026.1226.5. The release date is taken from it.
param([Parameter(Mandatory=$true)][string]$Output,[Parameter(Mandatory=$true)][string]$Version)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.IO.Compression
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')) # Resolve-Path keeps the .. on network paths
if ($Version -notmatch '^(\d{4})\.(\d{1,2})(\d{2})\.\d+$') {throw "The version must look like 2026.1226.5, not $Version"}
$date=(New-Object DateTime ([int]$Matches[1]),([int]$Matches[2]),([int]$Matches[3])).ToString('MMM d, yyyy',[Globalization.CultureInfo]::InvariantCulture)
[void][IO.Directory]::CreateDirectory($Output)
$Output=(Resolve-Path -LiteralPath $Output).ProviderPath
$zip=Join-Path $Output "ThriftyJenkins-$version.zip"
$exe=Join-Path $Output 'ThriftyJenkinsService.exe'
& (Join-Path $PSScriptRoot 'Build.ps1') -Output $exe -Version $version -Strict

$stamp="-- Written by service/Package.ps1.`nlocal _,S=...`nS.version=`"$version`"`nS.released=`"$date`"`n"
$tocName='addon\ThriftyJenkins\ThriftyJenkins.toc'
$toc=[IO.File]::ReadAllText((Join-Path $root $tocName)) -replace '(?m)^## Version: 0\.0\.0(?=\r?$)',"## Version: $version"
if (!$toc.Contains("## Version: $version")) {throw 'ThriftyJenkins.toc must have "## Version: 0.0.0".'}

# Compress-Archive in Windows PowerShell writes backslashes, which other programs read as part of the name.
$files=[ordered]@{}
foreach ($f in 'Install.cmd','Uninstall.cmd','README.md','service\Install.ps1','service\Build.ps1','service\ThriftyJenkinsService.cs','service\Updater.cs','service\Alerts.cs') {$files[$f]=Join-Path $root $f}
foreach ($f in Get-ChildItem -LiteralPath (Join-Path $root 'addon\ThriftyJenkins') -File -Recurse) {$files[$f.FullName.Substring($root.Length+1)]=$f.FullName}
$files['service\ThriftyJenkinsService.exe']=$exe
if (Test-Path -LiteralPath $zip) {Remove-Item -LiteralPath $zip}
$stream=[IO.File]::Create($zip)
try {
    $archive=New-Object IO.Compression.ZipArchive $stream,([IO.Compression.ZipArchiveMode]::Create)
    foreach ($name in $files.Keys) {
        $bytes=if ($name -eq 'addon\ThriftyJenkins\Version.lua') {[Text.Encoding]::UTF8.GetBytes($stamp)}
            elseif ($name -eq $tocName) {[Text.Encoding]::UTF8.GetBytes($toc)} else {[IO.File]::ReadAllBytes($files[$name])}
        $to=$archive.CreateEntry($name.Replace('\','/')).Open()
        try {$to.Write($bytes,0,$bytes.Length)} finally {$to.Dispose()}
    }
    $archive.Dispose()
} finally {$stream.Dispose()}
Remove-Item -LiteralPath $exe
$hash=(Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
[IO.File]::WriteAllText((Join-Path $Output 'update.txt'),"version=$version`nsha256=$hash`n")
Write-Host "Packaged $version, $date"
