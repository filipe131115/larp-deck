$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$framework = Join-Path $env:windir 'Microsoft.NET\Framework64\v4.0.30319'
$gac = Join-Path $env:windir 'Microsoft.NET\assembly\GAC_MSIL\System.Management.Automation'
$automation = Get-ChildItem -LiteralPath $gac -Recurse -Filter 'System.Management.Automation.dll' | Select-Object -First 1
if (!$automation) { throw 'Windows PowerShell 5.1 não está disponível.' }
$args = @(
    '/nologo', '/codepage:65001', '/target:winexe',
    "/out:$project\Larp Deck.exe",
    "/win32icon:$project\art\larp-deck-vice.ico",
    "/reference:$($automation.FullName)",
    "/reference:$framework\WPF\PresentationFramework.dll",
    "/reference:$framework\WPF\PresentationCore.dll",
    "/reference:$framework\WPF\WindowsBase.dll",
    "/reference:$framework\System.Xaml.dll",
    (Join-Path $PSScriptRoot 'LarpDeckBootstrap.cs')
)
& (Join-Path $framework 'csc.exe') @args
if ($LASTEXITCODE -ne 0) { throw 'A compilação falhou.' }
