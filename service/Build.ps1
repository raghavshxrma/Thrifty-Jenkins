# Compiles the service with the C# compiler included in Windows.
param([Parameter(Mandatory=$true)][string]$Output)
$ErrorActionPreference='Stop'
$csc=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (!(Test-Path -LiteralPath $csc)) {$csc=Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe'}
if (!(Test-Path -LiteralPath $csc)) {throw '.NET Framework 4 is required.'}
& $csc /nologo /optimize+ /warn:4 /target:exe "/out:$Output" /r:System.ServiceProcess.dll /r:System.Web.Extensions.dll (Join-Path $PSScriptRoot 'ThriftyJenkinsService.cs')
if ($LASTEXITCODE -ne 0) {throw 'The service did not compile.'}
