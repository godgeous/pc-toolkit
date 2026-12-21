# Builds "PC Toolkit.exe" from this folder. Run it again after changing any script.
# Uses the C# compiler included with Windows, so nothing needs installing.
param(
    [string]$Root = (Split-Path -Parent $PSScriptRoot),
    [string]$Output = (Join-Path (Split-Path -Parent $PSScriptRoot) "PC Toolkit.exe")
)
$ErrorActionPreference = "Stop"

$framework = Join-Path $env:WINDIR "Microsoft.NET\Framework64\v4.0.30319"
$payload = @("scripts.json", "Launcher-Runner.ps1", "LICENSE")
$payload += Get-ChildItem -LiteralPath (Join-Path $Root "Scripts") -Filter *.ps1 -File | ForEach-Object { "Scripts\$($_.Name)" }
$payload += "SlimBrave.ps1", "Update-SlimBrave.ps1", "RecommendedSettings.json", "source.json", "LICENSE" | ForEach-Object { "SlimBrave\$_" }

# Catch a broken script here rather than when it is run.
foreach ($file in $payload | Where-Object { $_ -like "*.ps1" }) {
    $tokens = $null; $problems = $null
    [void][Management.Automation.Language.Parser]::ParseFile((Join-Path $Root $file), [ref]$tokens, [ref]$problems)
    if (@($problems).Count) { throw "$file has an error on line $($problems[0].Extent.StartLineNumber): $($problems[0].Message)" }
}
$menu = Get-Content -LiteralPath (Join-Path $Root "scripts.json") -Raw | ConvertFrom-Json
if (-not $menu -or @($menu.scripts).Count -eq 0) { throw "scripts.json has no tools in it." }

# Windows cannot replace an app while it is running.
if (Test-Path -LiteralPath $Output) {
    try { [IO.File]::Open($Output, "Open", "ReadWrite", "None").Dispose() }
    catch { throw "PC Toolkit is open. Close it, then build again." }
}

$options = @(
    "/nologo", "/target:winexe", "/optimize+", "/platform:anycpu", "/codepage:65001",
    "/out:`"$Output`"",
    "/win32icon:`"$(Join-Path $PSScriptRoot 'App.ico')`"",
    "/win32manifest:`"$(Join-Path $PSScriptRoot 'App.manifest')`"",
    "/lib:`"$framework`",`"$framework\WPF`"",
    "/r:System.dll,System.Core.dll,System.Xaml.dll,System.Web.Extensions.dll,WindowsBase.dll,PresentationCore.dll,PresentationFramework.dll,UIAutomationTypes.dll,UIAutomationProvider.dll"
)
foreach ($file in $payload) { $options += "/resource:`"$(Join-Path $Root $file)`",`"payload/$($file.Replace('\', '/'))`"" }
$options += "`"$(Join-Path $PSScriptRoot 'App.cs')`""

$response = [IO.Path]::GetTempFileName()
try {
    Set-Content -LiteralPath $response -Value $options -Encoding UTF8
    & "$framework\csc.exe" /noconfig "@$response"
    if ($LASTEXITCODE -ne 0) { throw "The app could not be built." }
} finally {
    Remove-Item -LiteralPath $response -Force
}
Write-Host "Built $Output ($([math]::Round((Get-Item -LiteralPath $Output).Length / 1KB)) KB, $($payload.Count) files inside)"
