<#
PowerShell script launcher. Start it with "Start Launcher.bat".

The menu comes from scripts.json. For each script:
  name, description   shown in the menu
  path                relative to this folder, so it works from any drive
  admin               true = run as administrator
  keepOpen            true = leave the window open when the script ends
  engine              optional: "pwsh" to use PowerShell 7 (default is 5.1)
  actions             optional submenu; each has a name and args, and may have
                      confirm, or its own path / admin / keepOpen
  gui                 used by PC Toolkit.exe: true = the script has its own window
Any other .ps1 placed in the Scripts folder appears in the menu by itself.
#>
param([switch]$NoMenu)   # -NoMenu loads the functions only, for testing

Set-StrictMode -Version 2.0
$ErrorActionPreference = "Stop"

$script:Root    = $PSScriptRoot
$script:LogRoot = Join-Path $script:Root "Logs"
$script:LastRun = $null

function Get-Prop($Object, [string]$Name, $Default = $null) {
    if ($null -ne $Object -and $Object.PSObject.Properties[$Name]) { return $Object.$Name }
    return $Default
}

function Wait-Enter { [void](Read-Host "`nPress Enter to continue") }

function Show-Header([string]$Title) {
    Clear-Host
    Write-Host "============================================================" -ForegroundColor DarkCyan
    Write-Host " $Title" -ForegroundColor Cyan
    Write-Host "============================================================" -ForegroundColor DarkCyan
    Write-Host ""
}

function Get-MenuEntries {
    $entries = @()
    $listed = @()
    $manifest = Get-Content -LiteralPath (Join-Path $script:Root "scripts.json") -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($item in @($manifest.scripts)) {
        $full = Join-Path $script:Root $item.path
        $listed += $full
        $entries += [pscustomobject]@{
            Name        = $item.name
            Description = Get-Prop $item "description" ""
            FullPath    = $full
            Admin       = [bool](Get-Prop $item "admin" $false)
            AskAdmin    = $false
            KeepOpen    = [bool](Get-Prop $item "keepOpen" $false)
            Engine      = Get-Prop $item "engine" "powershell"
            Actions     = @(Get-Prop $item "actions" @())
        }
    }
    $scriptsFolder = Join-Path $script:Root "Scripts"
    if (Test-Path -LiteralPath $scriptsFolder) {
        foreach ($file in @(Get-ChildItem -LiteralPath $scriptsFolder -Filter "*.ps1" -File | Sort-Object Name)) {
            if ($listed -notcontains $file.FullName) { $entries += New-AdHocEntry $file.FullName "Not in scripts.json yet" }
        }
    }
    return $entries
}

function New-AdHocEntry([string]$FullPath, [string]$Description) {
    return [pscustomobject]@{
        Name = [IO.Path]::GetFileNameWithoutExtension($FullPath); Description = $Description; FullPath = $FullPath
        Admin = $false; AskAdmin = $true; KeepOpen = $true; Engine = "powershell"; Actions = @()
    }
}

function Get-EnginePath([string]$Engine) {
    if ($Engine -eq "pwsh") {
        $cmd = Get-Command pwsh.exe -ErrorAction SilentlyContinue
        if (-not $cmd) { throw "This script needs PowerShell 7, which is not installed." }
        return $cmd.Source
    }
    return (Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe")
}

function ConvertTo-RunnerArgs($ArgsObject) {
    if ($null -eq $ArgsObject) { return "" }
    $values = @{}
    foreach ($prop in $ArgsObject.PSObject.Properties) {
        $value = $prop.Value
        if ($value -is [string]) {
            $value = $value.Replace("{LocalAppData}", $env:LOCALAPPDATA)
            $value = $value.Replace("{UserSid}", [Security.Principal.WindowsIdentity]::GetCurrent().User.Value)
        }
        $values[$prop.Name] = $value
    }
    $json = $values | ConvertTo-Json -Compress -Depth 5
    return [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($json))
}

function Invoke-Entry($Entry, $Action) {
    $scriptPath = $Entry.FullPath
    $actionPath = Get-Prop $Action "path"
    if ($actionPath) { $scriptPath = Join-Path $script:Root $actionPath }

    if (-not (Test-Path -LiteralPath $scriptPath -PathType Leaf)) {
        Write-Host "Script not found: $scriptPath" -ForegroundColor Red
        Wait-Enter
        return
    }

    $title = $Entry.Name
    if ($Action) { $title = "$title - $($Action.name)" }

    $confirm = Get-Prop $Action "confirm"
    if ($confirm) {
        Write-Host ""
        Write-Host $confirm -ForegroundColor Yellow
        if ((Read-Host "Continue? [y/N]") -notmatch '^[Yy]') { return }
    }

    $admin = [bool](Get-Prop $Action "admin" $Entry.Admin)
    if ($Entry.AskAdmin) { $admin = (Read-Host "Run as administrator? [y/N]") -match '^[Yy]' }
    $keepOpen = [bool](Get-Prop $Action "keepOpen" $Entry.KeepOpen)

    New-Item -ItemType Directory -Path $script:LogRoot -Force | Out-Null
    $safeName = [IO.Path]::GetFileNameWithoutExtension($scriptPath) -replace '[^A-Za-z0-9._-]', '_'
    $logPath = Join-Path $script:LogRoot ("{0}_{1}.log" -f (Get-Date -Format "yyyy-MM-dd_HH-mm-ss"), $safeName)

    $argLine = '-NoProfile -ExecutionPolicy Bypass -STA -File "{0}" -RunnerScriptPath "{1}" -RunnerLogPath "{2}"' -f `
        (Join-Path $script:Root "Launcher-Runner.ps1"), $scriptPath, $logPath
    $encoded = ConvertTo-RunnerArgs (Get-Prop $Action "args")
    if ($encoded) { $argLine += " -RunnerArgs $encoded" }
    if ($keepOpen) { $argLine += " -RunnerKeepOpen" }

    $start = @{ FilePath = (Get-EnginePath $Entry.Engine); ArgumentList = $argLine; PassThru = $true }
    if ($admin) { $start.Verb = "RunAs" }

    Show-Header $title
    Write-Host "Running in its own window. This menu returns when it closes."
    try {
        $process = Start-Process @start
    } catch {
        Write-Host "Not started: $($_.Exception.Message)" -ForegroundColor Yellow
        Wait-Enter
        return
    }
    # Not "Start-Process -Wait": that also waits for anything the script started, such as Explorer.
    $null = $process.Handle
    $process.WaitForExit()

    $script:LastRun = [pscustomobject]@{ Entry = $Entry; Action = $Action; Title = $title; ExitCode = $process.ExitCode; Log = $logPath }
}

function Show-ActionMenu($Entry) {
    while ($true) {
        Show-Header $Entry.Name
        Write-Host $Entry.Description
        Write-Host ""
        for ($i = 0; $i -lt $Entry.Actions.Count; $i++) { Write-Host ("  {0}. {1}" -f ($i + 1), $Entry.Actions[$i].name) }
        Write-Host "  B. Back"
        $choice = (Read-Host "`nChoose").Trim()
        if ($choice -match '^[Bb]?$') { return }
        $number = 0
        if ([int]::TryParse($choice, [ref]$number) -and $number -ge 1 -and $number -le $Entry.Actions.Count) {
            Invoke-Entry $Entry $Entry.Actions[$number - 1]
            return
        }
    }
}

function Show-MainMenu {
    while ($true) {
        $entries = @(Get-MenuEntries)
        Show-Header "PowerShell Script Launcher"
        for ($i = 0; $i -lt $entries.Count; $i++) {
            $tag = ""
            if ($entries[$i].Admin) { $tag = "  [admin]" }
            Write-Host ("  {0}. {1}{2}" -f ($i + 1), $entries[$i].Name, $tag) -ForegroundColor White
            Write-Host ("     {0}" -f $entries[$i].Description) -ForegroundColor Gray
        }
        Write-Host ""
        Write-Host "  F. Run another .ps1 file    O. Open this folder    L. Open logs"
        if ($script:LastRun) {
            Write-Host "  R. Run again: $($script:LastRun.Title)    V. View its log"
        }
        Write-Host "  0. Exit"
        if ($script:LastRun) {
            $colour = "Green"
            if ($script:LastRun.ExitCode -ne 0) { $colour = "Yellow" }
            Write-Host ("`nLast run: {0} (exit code {1})" -f $script:LastRun.Title, $script:LastRun.ExitCode) -ForegroundColor $colour
        }

        $choice = (Read-Host "`nChoose").Trim()
        $number = 0
        if ($choice -eq "0") { return }
        elseif ([int]::TryParse($choice, [ref]$number)) {
            if ($number -ge 1 -and $number -le $entries.Count) {
                $entry = $entries[$number - 1]
                if ($entry.Actions.Count -gt 0) { Show-ActionMenu $entry } else { Invoke-Entry $entry $null }
            }
        }
        elseif ($choice -eq "F") {
            $path = (Read-Host "Paste or drag in the .ps1 file").Trim().Trim('&').Trim().Trim('"', "'")
            if ($path) {
                if ($path -like "*.ps1" -and (Test-Path -LiteralPath $path -PathType Leaf)) {
                    Write-Host "Only run scripts from sources you trust." -ForegroundColor Yellow
                    Invoke-Entry (New-AdHocEntry (Resolve-Path -LiteralPath $path).ProviderPath "") $null
                } else {
                    Write-Host "That is not a .ps1 file I can find." -ForegroundColor Red
                    Wait-Enter
                }
            }
        }
        elseif ($choice -eq "O") { Invoke-Item -LiteralPath $script:Root }
        elseif ($choice -eq "L") {
            New-Item -ItemType Directory -Path $script:LogRoot -Force | Out-Null
            Invoke-Item -LiteralPath $script:LogRoot
        }
        elseif ($choice -eq "R" -and $script:LastRun) { Invoke-Entry $script:LastRun.Entry $script:LastRun.Action }
        elseif ($choice -eq "V" -and $script:LastRun -and (Test-Path -LiteralPath $script:LastRun.Log)) {
            Start-Process notepad.exe -ArgumentList ('"{0}"' -f $script:LastRun.Log)
        }
    }
}

if ($NoMenu) { return }

try {
    Show-MainMenu
} catch {
    Write-Host "The launcher stopped: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host $_.ScriptStackTrace
    Wait-Enter
    exit 1
}
