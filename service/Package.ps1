# Makes the files of a release: ThriftyJenkins-<version>.zip, and update.txt, which tells installed services about it.
# The version comes from the .toc, the date is today (UTC).
param([Parameter(Mandatory=$true)][string]$Output)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.IO.Compression
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')) # Resolve-Path keeps the .. on network paths
$version=(Select-String -LiteralPath (Join-Path $root 'addon\ThriftyJenkins\ThriftyJenkins.toc') -Pattern '^## Version:\s*(\S+)').Matches[0].Groups[1].Value
[void][IO.Directory]::CreateDirectory($Output)
$Output=(Resolve-Path -LiteralPath $Output).ProviderPath
$zip=Join-Path $Output "ThriftyJenkins-$version.zip"
$exe=Join-Path $Output 'ThriftyJenkinsService.exe'
& (Join-Path $PSScriptRoot 'Build.ps1') -Output $exe -Version $version -Strict

$date=[DateTime]::UtcNow.ToString('MMM d, yyyy',[Globalization.CultureInfo]::InvariantCulture)
$stamp="-- Written by service/Package.ps1.`nlocal _,S=...`nS.version=`"$version`"`nS.released=`"$date`"`n"

# Compress-Archive in Windows PowerShell writes backslashes, which other programs read as part of the name.
$files=[ordered]@{}
foreach ($f in 'Install.cmd','Uninstall.cmd','README.md','service\Install.ps1','service\Build.ps1','service\ThriftyJenkinsService.cs','service\Updater.cs') {$files[$f]=Join-Path $root $f}
foreach ($f in Get-ChildItem -LiteralPath (Join-Path $root 'addon\ThriftyJenkins') -File -Recurse) {$files[$f.FullName.Substring($root.Length+1)]=$f.FullName}
$files['service\ThriftyJenkinsService.exe']=$exe
if (Test-Path -LiteralPath $zip) {Remove-Item -LiteralPath $zip}
$stream=[IO.File]::Create($zip)
try {
    $archive=New-Object IO.Compression.ZipArchive $stream,([IO.Compression.ZipArchiveMode]::Create)
    foreach ($name in $files.Keys) {
        $bytes=if ($name -eq 'addon\ThriftyJenkins\Version.lua') {[Text.Encoding]::UTF8.GetBytes($stamp)} else {[IO.File]::ReadAllBytes($files[$name])}
        $to=$archive.CreateEntry($name.Replace('\','/')).Open()
        try {$to.Write($bytes,0,$bytes.Length)} finally {$to.Dispose()}
    }
    $archive.Dispose()
} finally {$stream.Dispose()}
Remove-Item -LiteralPath $exe
$hash=(Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
[IO.File]::WriteAllText((Join-Path $Output 'update.txt'),"version=$version`nsha256=$hash`n")
Write-Host "Packaged $version, $date"
