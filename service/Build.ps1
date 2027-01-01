# Compiles the service with the C# compiler included in Windows. Its version is the addon's, from the .toc.
param([Parameter(Mandatory=$true)][string]$Output,[string]$Version='',[switch]$Strict)
$ErrorActionPreference='Stop'
if (!$Version) {
    $toc=Join-Path $PSScriptRoot '..\addon\ThriftyJenkins\ThriftyJenkins.toc'
    $Version=(Select-String -LiteralPath $toc -Pattern '^## Version:\s*(\S+)').Matches[0].Groups[1].Value
}
if ($Version -notmatch '^\d+\.\d+\.\d+$') {throw "The version must look like 1.2.3, not $Version"}
$csc=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (!(Test-Path -LiteralPath $csc)) {$csc=Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe'}
if (!(Test-Path -LiteralPath $csc)) {throw '.NET Framework 4.5 or later is required.'}
$stamp=Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('N')+'.cs')
$more=@();if ($Strict) {$more+='/warnaserror+'}
try {
    [IO.File]::WriteAllText($stamp,"[assembly: System.Reflection.AssemblyVersion(""$Version.0"")]")
    & $csc /nologo /optimize+ /warn:4 $more /target:exe "/out:$Output" /r:System.ServiceProcess.dll /r:System.Web.Extensions.dll /r:System.IO.Compression.dll `
        (Join-Path $PSScriptRoot 'ThriftyJenkinsService.cs') (Join-Path $PSScriptRoot 'Updater.cs') (Join-Path $PSScriptRoot 'Alerts.cs') $stamp
    if ($LASTEXITCODE -ne 0) {throw 'The service did not compile.'}
} finally {Remove-Item -LiteralPath $stamp -Force -ErrorAction SilentlyContinue}
