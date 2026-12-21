#Requires -Version 5.1

<#
.SYNOPSIS
    Scans and optionally removes Windows orphaned Open With registry entries,
    stale UserChoice mappings, and orphaned shortcuts.

.DESCRIPTION
    This script performs a conservative orphan-cleanup sweep for:
      - Application registrations behind HKCR / HKCU / HKLM class hives
      - OpenWithList values under FileExts
      - OpenWithProgids values under FileExts
      - Stale UserChoice file association mappings
      - Orphaned .lnk shortcuts in common Start Menu / AppData Roaming locations

    By default it only scans and writes CSV reports.
    Use -Apply to make changes.

.PARAMETER ScanAll
    Scan Open With, shortcuts, and UserChoice.

.PARAMETER OpenWith
    Scan Open With / application registration orphans.

.PARAMETER Shortcuts
    Scan orphaned shortcuts.

.PARAMETER UserChoice
    Scan stale UserChoice association mappings.

.PARAMETER IconCache
    Rebuild icon cache. Requires -Apply.

.PARAMETER Apply
    Make changes. Without this switch, the script only scans.

.PARAMETER NoBackup
    Skip automatic registry backups. Not recommended.

.PARAMETER IncludeBrokenProgIds
    Treat UserChoice entries as stale even if the ProgID exists,
    but its open command appears broken.

.PARAMETER IncludeNetworkShortcuts
    Include UNC/network shortcut targets in orphan evaluation.

.PARAMETER AllAppDataRoaming
    Scan the entire %APPDATA% tree for shortcuts. Slower and noisier.

.PARAMETER OutputDir
    Output folder for reports, backups, and quarantined shortcuts.

.EXAMPLE
    .\OrphanCleanup.ps1
    Scan all supported categories and write reports only.

.EXAMPLE
    .\OrphanCleanup.ps1 -OpenWith -Apply -WhatIf
    Preview Open With cleanup without making changes.

.EXAMPLE
    .\OrphanCleanup.ps1 -OpenWith -Apply
    Apply Open With cleanup.

.EXAMPLE
    .\OrphanCleanup.ps1 -Shortcuts -Apply
    Apply shortcut cleanup.

.EXAMPLE
    .\OrphanCleanup.ps1 -UserChoice -Apply
    Remove stale UserChoice mappings.

.EXAMPLE
    .\OrphanCleanup.ps1 -UserChoice -IncludeBrokenProgIds -Apply
    Also flag UserChoice entries whose ProgID exists but has a broken open command.

.EXAMPLE
    .\OrphanCleanup.ps1 -IconCache -Apply
    Stop Explorer, delete icon cache databases, and restart Explorer.

.NOTES
    Run from an elevated 64-bit PowerShell session for best results.
    HKCR is a merged view. This script targets the underlying physical hives:
      - HKCU\Software\Classes
      - HKLM\SOFTWARE\Classes
      - WOW6432Node class views
#>

[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
param(
    [switch]$ScanAll,
    [switch]$OpenWith,
    [switch]$Shortcuts,
    [switch]$UserChoice,
    [switch]$IconCache,
    [switch]$Apply,
    [switch]$NoBackup,
    [switch]$IncludeBrokenProgIds,
    [switch]$IncludeNetworkShortcuts,
    [switch]$AllAppDataRoaming,
    [string]$OutputDir = (Join-Path $env:USERPROFILE ("OrphanCleanup_" + (Get-Date -Format 'yyyyMMdd_HHmmss')))
)

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)

if (-not $isAdmin) {
    Write-Warning 'This session is not elevated. HKLM and all-user Start Menu cleanup may fail.'
}

# ------------------------------------------------------------
# Output folders
# ------------------------------------------------------------
$null = New-Item -Path $OutputDir -ItemType Directory -Force -WhatIf:$false
$reportDir = Join-Path $OutputDir 'Reports'
$backupDir = Join-Path $OutputDir 'RegistryBackups'
$shortcutBackupDir = Join-Path $OutputDir 'RemovedShortcuts'

foreach ($d in @($reportDir, $backupDir, $shortcutBackupDir)) {
    $null = New-Item -Path $d -ItemType Directory -Force -WhatIf:$false
}

if (-not ($ScanAll -or $OpenWith -or $Shortcuts -or $UserChoice -or $IconCache)) {
    $ScanAll = $true
}

if ($ScanAll) {
    $OpenWith = $true
    $Shortcuts = $true
    $UserChoice = $true
}

# ------------------------------------------------------------
# Result containers
# ------------------------------------------------------------
$openWithAppRows = @()
$openWithListRows = @()
$openWithProgIdRows = @()
$userChoiceRows = @()
$shortcutRows = @()
$orphanShortcuts = @()

# ------------------------------------------------------------
# Helper functions
# ------------------------------------------------------------

function Test-PathSafe {
    param(
        [string]$Path,
        [ValidateSet('Leaf', 'Container', 'Any')]
        [string]$PathType = 'Leaf'
    )

    if ([string]::IsNullOrWhiteSpace($Path)) {
        return $false
    }

    try {
        return [bool](Test-Path -LiteralPath $Path -PathType $PathType -ErrorAction Stop)
    } catch {
        return $false
    }
}

function ConvertTo-RegExportPath {
    param([string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) {
        return ''
    }

    $p = $Path -replace '^Microsoft\.PowerShell\.Core\\Registry::', ''
    $p = $p -replace '^HKCU:', 'HKEY_CURRENT_USER'
    $p = $p -replace '^HKLM:', 'HKEY_LOCAL_MACHINE'
    $p = $p -replace '^HKCR:', 'HKEY_CLASSES_ROOT'

    return $p
}

function Backup-RegistryPath {
    param(
        [string]$Path,
        [string]$Label = 'key'
    )

    if ($NoBackup) {
        return
    }

    if ([string]::IsNullOrWhiteSpace($Path)) {
        return
    }

    if (-not (Test-Path -LiteralPath $Path)) {
        return
    }

    $regPath = ConvertTo-RegExportPath $Path
    $safeName = ($Label + '_' + $regPath) -replace '[^A-Za-z0-9_\-]', '_'
    $file = Join-Path $backupDir ($safeName + '.reg')

    try {
        $output = & reg.exe export $regPath $file /y 2>&1
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "Registry backup failed for ${regPath}: $output"
        }
    } catch {
        Write-Warning "Registry backup failed for ${regPath}: $($_.Exception.Message)"
    }
}

# True when a path is on a drive that is not connected (for example an unplugged USB drive).
# Those targets cannot be checked, so they must never be reported as orphans.
function Test-DriveMissing {
    param([string]$Path)

    if ($Path -match '^([A-Za-z]):\\') {
        return -not (Test-Path -LiteralPath ($Matches[1] + ':\'))
    }

    return $false
}

function Test-AppExecutable {
    param([string]$Name)

    if ([string]::IsNullOrWhiteSpace($Name)) {
        return $false
    }

    $name = $Name.Trim().Trim('"')

    # Do not treat packaged AppX identifiers as missing file executables.
    if ($name -match '^AppX' -or $name -match '!') {
        return $true
    }

    $expanded = [Environment]::ExpandEnvironmentVariables($name)

    if ([System.IO.Path]::IsPathRooted($expanded)) {
        if (Test-DriveMissing $expanded) {
            return $true
        }
        return Test-PathSafe -Path $expanded -PathType Leaf
    }

    # Check App Paths registration.
    $appPathHives = @(
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\App Paths',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\App Paths'
    )

    foreach ($hive in $appPathHives) {
        $keyPath = Join-Path $hive $name

        if (Test-Path -LiteralPath $keyPath) {
            try {
                $props = Get-ItemProperty -LiteralPath $keyPath -ErrorAction Stop

                if ($props.'(default)') {
                    $defaultExpanded = [Environment]::ExpandEnvironmentVariables($props.'(default)')
                    if (Test-PathSafe -Path $defaultExpanded -PathType Leaf) {
                        return $true
                    }
                }

                if ($props.Path) {
                    $pathExpanded = [Environment]::ExpandEnvironmentVariables($props.Path)
                    if (Test-PathSafe -Path $pathExpanded -PathType Leaf) {
                        return $true
                    }
                }
            } catch {
                # Ignore and continue.
            }
        }
    }

    # Check PATH.
    try {
        $cmd = Get-Command -Name $name -CommandType Application -ErrorAction Stop
        if ($cmd.Source) {
            return Test-PathSafe -Path $cmd.Source -PathType Leaf
        }
    } catch {
        # Ignore.
    }

    return $false
}

function Test-CommandTarget {
    param([string]$CommandLine)

    if ([string]::IsNullOrWhiteSpace($CommandLine)) {
        return $false
    }

    $line = [Environment]::ExpandEnvironmentVariables($CommandLine.Trim())

    # Conservative: do not classify these as orphaned automatically.
    if ($line -match '(?i)^\s*(msiexec|@|shell:|::)') {
        return $true
    }

    $first = $null

    if ($line -match '^"([^"]+)"') {
        $first = $Matches[1]
    } else {
        $first = ($line -split '\s+')[0]
    }

    if ([string]::IsNullOrWhiteSpace($first)) {
        return $false
    }

    # If we cannot recognize a common executable extension, be conservative.
    if ($first -notmatch '\.(exe|com|bat|cmd|dll|cpl|msi|scr)$') {
        return $true
    }

    # Special-case rundll32 so we can check the DLL argument when possible.
    if ($first -match '(?i)(^|\\)rundll32\.exe$') {
        $dllMatch = [regex]::Match(
            $line,
            '(?i)(?:"([^"]+\.dll)")|([A-Za-z]:\\[^",\s]+\.dll)'
        )

        if ($dllMatch.Success) {
            $dllPath = $null

            if ($dllMatch.Groups[1].Success) {
                $dllPath = $dllMatch.Groups[1].Value
            } else {
                $dllPath = $dllMatch.Groups[2].Value
            }

            return Test-AppExecutable -Name $dllPath
        }

        return $true
    }

    return Test-AppExecutable -Name $first
}

function Test-ProgIdExists {
    param([string]$ProgId)

    if ([string]::IsNullOrWhiteSpace($ProgId)) {
        return $false
    }

    # Direct registry calls: Test-Path takes up to a second per missing key here.
    $candidates = @(
        @([Microsoft.Win32.Registry]::CurrentUser, "Software\Classes\$ProgId"),
        @([Microsoft.Win32.Registry]::LocalMachine, "SOFTWARE\Classes\$ProgId"),
        @([Microsoft.Win32.Registry]::LocalMachine, "SOFTWARE\WOW6432Node\Classes\$ProgId"),
        @([Microsoft.Win32.Registry]::ClassesRoot, $ProgId)
    )

    foreach ($candidate in $candidates) {
        try {
            $key = $candidate[0].OpenSubKey($candidate[1])
            if ($key) {
                $key.Close()
                return $true
            }
        } catch {
            # The key exists but cannot be read, so do not call it an orphan.
            return $true
        }
    }

    return $false
}

function Test-ProgIdHasUsableCommand {
    param([string]$ProgId)

    if ([string]::IsNullOrWhiteSpace($ProgId)) {
        return $false
    }

    $baseCandidates = @(
        "HKCU:\Software\Classes\$ProgId",
        "HKLM:\SOFTWARE\Classes\$ProgId",
        "HKLM:\SOFTWARE\WOW6432Node\Classes\$ProgId",
        "Registry::HKEY_CLASSES_ROOT\$ProgId"
    )

    # If CurVer exists, the ProgID may be indirect but still valid.
    foreach ($base in $baseCandidates) {
        if (Test-Path -LiteralPath "$base\CurVer") {
            return $true
        }
    }

    $commandCandidates = @(
        "HKCU:\Software\Classes\$ProgId\shell\open\command",
        "HKLM:\SOFTWARE\Classes\$ProgId\shell\open\command",
        "HKLM:\SOFTWARE\WOW6432Node\Classes\$ProgId\shell\open\command",
        "Registry::HKEY_CLASSES_ROOT\$ProgId\shell\open\command"
    )

    foreach ($commandPath in $commandCandidates) {
        if (Test-Path -LiteralPath $commandPath) {
            try {
                $props = Get-ItemProperty -LiteralPath $commandPath -ErrorAction Stop

                if ($props.DelegateExecute) {
                    return $true
                }

                if ($props.DDEApplication) {
                    return $true
                }

                if ($props.'(default)' -and (Test-CommandTarget $props.'(default)')) {
                    return $true
                }
            } catch {
                # Ignore.
            }
        }
    }

    return $false
}

function Get-ApplicationOrphans {
    param(
        [string]$BasePath,
        [string]$HiveName
    )

    $appsPath = "$BasePath\Applications"

    if (-not (Test-Path -LiteralPath $appsPath)) {
        return
    }

    Get-ChildItem -LiteralPath $appsPath -ErrorAction SilentlyContinue | ForEach-Object {
        $appKey = $_.PSPath
        $appName = $_.PSChildName

        $commandKeys = @(
            Get-ChildItem -LiteralPath $appKey -Recurse -ErrorAction SilentlyContinue |
                Where-Object { $_.PSChildName -eq 'command' }
        )

        $hasDelegate = $false
        $validCommandFound = $false
        $missingCommands = @()

        foreach ($commandKey in $commandKeys) {
            try {
                $props = Get-ItemProperty -LiteralPath $commandKey.PSPath -ErrorAction SilentlyContinue

                if ($props.DelegateExecute) {
                    $hasDelegate = $true
                }

                $commandLine = $props.'(default)'

                if ($commandLine) {
                    if (Test-CommandTarget $commandLine) {
                        $validCommandFound = $true
                    } else {
                        $missingCommands += $commandLine
                    }
                }
            } catch {
                # Ignore inaccessible command keys.
            }
        }

        # Only report as orphaned if it has command keys, no delegate handlers,
        # and no valid command target was found.
        if ($commandKeys.Count -gt 0 -and -not $hasDelegate -and -not $validCommandFound) {
            [PSCustomObject]@{
                Hive            = $HiveName
                Application     = $appName
                Key             = ConvertTo-RegExportPath $appKey
                PowerShellPath  = $appKey
                Reason          = 'All command targets missing'
                MissingCommands = ($missingCommands -join '; ')
            }
        }
    }
}

function Remove-UserChoiceKey {
    param([string]$UserChoicePath)

    if (-not (Test-Path -LiteralPath $UserChoicePath)) {
        return
    }

    # First try direct removal.
    try {
        Remove-Item -LiteralPath $UserChoicePath -Force -ErrorAction Stop
        return
    } catch {
        Write-Warning "Direct UserChoice delete failed. Attempting permission adjustment. $($_.Exception.Message)"
    }

    # Try to take ownership and grant full control, then delete.
    try {
        $me = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
        $account = New-Object System.Security.Principal.NTAccount($me)

        $acl = Get-Acl -LiteralPath $UserChoicePath

        try {
            $acl.SetOwner($account)
            Set-Acl -LiteralPath $UserChoicePath -AclObject $acl
        } catch {
            Write-Warning "Could not set owner on UserChoice key: $($_.Exception.Message)"
        }

        $acl = Get-Acl -LiteralPath $UserChoicePath
        $rule = New-Object System.Security.AccessControl.RegistryAccessRule(
            $account,
            'FullControl',
            'ContainerInherit,ObjectInherit',
            'None',
            'Allow'
        )

        $acl.AddAccessRule($rule)
        Set-Acl -LiteralPath $UserChoicePath -AclObject $acl

        Remove-Item -LiteralPath $UserChoicePath -Force -ErrorAction Stop
    } catch {
        Write-Warning "Could not remove UserChoice key automatically: $UserChoicePath. Error: $($_.Exception.Message)"
        Write-Warning 'You may need to stop Explorer, take ownership manually, or reset the default app via Settings.'
    }
}

function Invoke-IconCacheRebuild {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    if ($PSCmdlet.ShouldProcess('Windows Explorer icon cache', 'Stop Explorer, delete icon cache databases, restart Explorer')) {
        Write-Warning 'Stopping Explorer...'
        Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 2

        Remove-Item -Path "$env:LocalAppData\IconCache.db" -Force -ErrorAction SilentlyContinue

        Get-ChildItem -Path "$env:LocalAppData\Microsoft\Windows\Explorer" -Filter 'iconcache*.db' -Force -ErrorAction SilentlyContinue |
            Remove-Item -Force -ErrorAction SilentlyContinue

        Write-Host 'Restarting Explorer...'
        Start-Process -FilePath explorer.exe

        Write-Host 'Icon cache rebuild initiated. If icons still look stale, sign out/in or reboot.'
    }
}

# ------------------------------------------------------------
# Main scan logic
# ------------------------------------------------------------

$fileExtsPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts'

if ($OpenWith) {
    Write-Host ''
    Write-Host '=== Scanning Open With / application registrations ===' -ForegroundColor Cyan

    # HKCR is a merged view. These are the physical hives behind it.
    $appBases = @(
        @{ Path = 'HKCU:\Software\Classes'; Hive = 'HKCU\Software\Classes' },
        @{ Path = 'HKCU:\Software\Classes\WOW6432Node\Classes'; Hive = 'HKCU\Software\Classes\WOW6432Node\Classes' },
        @{ Path = 'HKLM:\SOFTWARE\Classes'; Hive = 'HKLM\SOFTWARE\Classes' },
        @{ Path = 'HKLM:\SOFTWARE\WOW6432Node\Classes'; Hive = 'HKLM\SOFTWARE\WOW6432Node\Classes' }
    )

    foreach ($base in $appBases) {
        if (Test-Path -LiteralPath $base.Path) {
            Write-Host "Scanning $($base.Path)\Applications"
            $openWithAppRows += Get-ApplicationOrphans -BasePath $base.Path -HiveName $base.Hive
        }
    }

    $openWithAppRows |
        Export-Csv -Path (Join-Path $reportDir 'OpenWith_ApplicationOrphans.csv') -NoTypeInformation -Encoding UTF8 -Force -WhatIf:$false

    Write-Host ''
    Write-Host '=== Scanning HKCU FileExts OpenWithList and OpenWithProgids ===' -ForegroundColor Cyan

    if (Test-Path -LiteralPath $fileExtsPath) {
        foreach ($extKey in Get-ChildItem -LiteralPath $fileExtsPath -ErrorAction SilentlyContinue) {
            $extension = $extKey.PSChildName

            $openWithListPath = "$($extKey.PSPath)\OpenWithList"
            if (Test-Path -LiteralPath $openWithListPath) {
                try {
                    $key = Get-Item -LiteralPath $openWithListPath -ErrorAction Stop

                    foreach ($valueName in $key.GetValueNames()) {
                        if ([string]::IsNullOrEmpty($valueName)) {
                            continue
                        }

                        $appName = [string]$key.GetValue($valueName)

                        if ([string]::IsNullOrWhiteSpace($appName) -or -not (Test-AppExecutable $appName)) {
                            $openWithListRows += [PSCustomObject]@{
                                Extension      = $extension
                                ValueName      = $valueName
                                Application    = $appName
                                Key            = ConvertTo-RegExportPath $openWithListPath
                                PowerShellPath = $openWithListPath
                                Reason         = if ([string]::IsNullOrWhiteSpace($appName)) {
                                    'Empty application value'
                                } else {
                                    'Executable not found'
                                }
                            }
                        }
                    }
                } catch {
                    Write-Warning "Could not read OpenWithList for $extension. $($_.Exception.Message)"
                }
            }

            $openWithProgidsPath = "$($extKey.PSPath)\OpenWithProgids"
            if (Test-Path -LiteralPath $openWithProgidsPath) {
                try {
                    $key = Get-Item -LiteralPath $openWithProgidsPath -ErrorAction Stop

                    foreach ($valueName in $key.GetValueNames()) {
                        if ([string]::IsNullOrEmpty($valueName)) {
                            continue
                        }

                        if (-not (Test-ProgIdExists $valueName)) {
                            $openWithProgIdRows += [PSCustomObject]@{
                                Extension      = $extension
                                ProgId         = $valueName
                                Key            = ConvertTo-RegExportPath $openWithProgidsPath
                                PowerShellPath = $openWithProgidsPath
                                Reason         = 'ProgID not registered'
                            }
                        }
                    }
                } catch {
                    Write-Warning "Could not read OpenWithProgids for $extension. $($_.Exception.Message)"
                }
            }
        }
    }

    $openWithListRows |
        Export-Csv -Path (Join-Path $reportDir 'OpenWith_ListOrphans.csv') -NoTypeInformation -Encoding UTF8 -Force -WhatIf:$false

    $openWithProgIdRows |
        Export-Csv -Path (Join-Path $reportDir 'OpenWith_ProgIdOrphans.csv') -NoTypeInformation -Encoding UTF8 -Force -WhatIf:$false
}

if ($Shortcuts) {
    Write-Host ''
    Write-Host '=== Scanning shortcut files ===' -ForegroundColor Cyan

    $roots = @()

    if ($AllAppDataRoaming) {
        $roots += $env:APPDATA
        $roots += "$env:ProgramData\Microsoft\Windows\Start Menu"
    } else {
        $roots += @(
            "$env:APPDATA\Microsoft\Windows\Start Menu",
            "$env:ProgramData\Microsoft\Windows\Start Menu",
            "$env:APPDATA\Microsoft\Internet Explorer\Quick Launch",
            "$env:APPDATA\Microsoft\Internet Explorer\Quick Launch\User Pinned",
            "$env:APPDATA\Microsoft\Windows\Recent",
            "$env:APPDATA\Microsoft\Windows\SendTo"
        )
    }

    $roots = $roots | Select-Object -Unique | Where-Object { $_ -and (Test-Path -LiteralPath $_) }

    $shell = New-Object -ComObject WScript.Shell

    foreach ($root in $roots) {
        Write-Host "Scanning: $root"

        Get-ChildItem -LiteralPath $root -Recurse -Force -Filter *.lnk -ErrorAction SilentlyContinue | ForEach-Object {
            $file = $_
            $target = ''
            $arguments = ''
            $workingDirectory = ''

            try {
                $shortcut = $shell.CreateShortcut($file.FullName)
                $target = [string]$shortcut.TargetPath
                $arguments = [string]$shortcut.Arguments
                $workingDirectory = [string]$shortcut.WorkingDirectory
            } catch {
                $shortcutRows += [PSCustomObject]@{
                    Path             = $file.FullName
                    Root             = $root
                    Target           = ''
                    Arguments        = ''
                    WorkingDirectory = ''
                    Status           = 'ReadError'
                    Reason           = $_.Exception.Message
                }
                return
            }

            $status = 'Unknown'
            $reason = ''

            if ([string]::IsNullOrWhiteSpace($target)) {
                $status = 'SkipNoTarget'
                $reason = 'No target path; likely shell object'
            }
            elseif ($target -match '^(?i)(shell:|::|http:|https:|ftp:|mailto:)') {
                $status = 'SkipNonFile'
                $reason = 'Non-file target'
            }
            elseif ($target.StartsWith('\\')) {
                if (-not $IncludeNetworkShortcuts) {
                    $status = 'SkipNetwork'
                    $reason = 'UNC target skipped'
                } else {
                    if (Test-PathSafe -Path $target -PathType Any) {
                        $status = 'OK'
                    } else {
                        $status = 'Orphan'
                        $reason = 'UNC target missing'
                    }
                }
            }
            else {
                $expandedTarget = [Environment]::ExpandEnvironmentVariables($target)

                if (Test-DriveMissing $expandedTarget) {
                    $status = 'SkipDriveMissing'
                    $reason = 'Target drive is not connected'
                }
                elseif (Test-PathSafe -Path $expandedTarget -PathType Leaf) {
                    $status = 'OK'
                }
                elseif (Test-PathSafe -Path $expandedTarget -PathType Container) {
                    $status = 'SkipFolderTarget'
                    $reason = 'Target is a folder'
                }
                else {
                    $status = 'Orphan'
                    $reason = 'Local target missing'
                }
            }

            $shortcutRows += [PSCustomObject]@{
                Path             = $file.FullName
                Root             = $root
                Target           = $target
                Arguments        = $arguments
                WorkingDirectory = $workingDirectory
                Status           = $status
                Reason           = $reason
            }
        }
    }

    $shortcutRows |
        Export-Csv -Path (Join-Path $reportDir 'Shortcuts.csv') -NoTypeInformation -Encoding UTF8 -Force -WhatIf:$false

    $orphanShortcuts = @($shortcutRows | Where-Object { $_.Status -eq 'Orphan' })
}

if ($UserChoice) {
    Write-Host ''
    Write-Host '=== Scanning UserChoice associations ===' -ForegroundColor Cyan

    if (Test-Path -LiteralPath $fileExtsPath) {
        foreach ($extKey in Get-ChildItem -LiteralPath $fileExtsPath -ErrorAction SilentlyContinue) {
            $extension = $extKey.PSChildName
            $userChoicePath = "$($extKey.PSPath)\UserChoice"

            if (Test-Path -LiteralPath $userChoicePath) {
                try {
                    $props = Get-ItemProperty -LiteralPath $userChoicePath -ErrorAction Stop
                    $progId = [string]$props.ProgId

                    $exists = Test-ProgIdExists $progId
                    $brokenCommand = $false

                    if ($IncludeBrokenProgIds -and $exists) {
                        $brokenCommand = -not (Test-ProgIdHasUsableCommand $progId)
                    }

                    if ((-not $exists) -or $brokenCommand) {
                        $reason = if (-not $exists) {
                            'ProgID not registered'
                        } else {
                            'ProgID registered but open command appears broken'
                        }

                        $userChoiceRows += [PSCustomObject]@{
                            Extension      = $extension
                            ProgId         = $progId
                            Key            = ConvertTo-RegExportPath $userChoicePath
                            PowerShellPath = $userChoicePath
                            Reason         = $reason
                        }
                    }
                } catch {
                    Write-Warning "Could not read UserChoice for $extension. $($_.Exception.Message)"
                }
            }
        }
    }

    $userChoiceRows |
        Export-Csv -Path (Join-Path $reportDir 'UserChoice_Stale.csv') -NoTypeInformation -Encoding UTF8 -Force -WhatIf:$false
}

# ------------------------------------------------------------
# Apply changes
# ------------------------------------------------------------

if ($Apply) {
    Write-Host ''
    Write-Host '=== Applying changes ===' -ForegroundColor Yellow

    if ($OpenWith) {
        Write-Host ''
        Write-Host '--- Applying Open With cleanup ---' -ForegroundColor Cyan

        foreach ($row in $openWithAppRows) {
            if ($PSCmdlet.ShouldProcess($row.Key, 'Remove orphan application registration')) {
                Backup-RegistryPath -Path $row.PowerShellPath -Label ("App_" + $row.Application)

                try {
                    Remove-Item -LiteralPath $row.PowerShellPath -Recurse -Force -ErrorAction Stop
                    Write-Host "Removed: $($row.Key)"
                } catch {
                    Write-Warning "Failed to remove $($row.Key). $($_.Exception.Message)"
                }
            }
        }

        foreach ($group in $openWithListRows | Group-Object PowerShellPath) {
            if ($PSCmdlet.ShouldProcess($group.Name, 'Remove orphan OpenWithList entries')) {
                Backup-RegistryPath -Path $group.Name -Label 'OpenWithList'

                $mru = $null
                try {
                    $mru = (Get-ItemProperty -LiteralPath $group.Name -Name MRUList -ErrorAction Stop).MRUList
                } catch {
                    $mru = $null
                }

                $removedLetters = @()

                foreach ($row in $group.Group) {
                    try {
                        $escapedName = [WildcardPattern]::Escape($row.ValueName)
                        Remove-ItemProperty -LiteralPath $group.Name -Name $escapedName -Force -ErrorAction Stop
                        $removedLetters += $row.ValueName
                        Write-Host "Removed OpenWithList value $($row.ValueName) for $($row.Extension)"
                    } catch {
                        Write-Warning "Failed to remove OpenWithList value $($row.ValueName) for $($row.Extension). $($_.Exception.Message)"
                    }
                }

                if ($mru -and $removedLetters.Count -gt 0) {
                    $newMru = [string]$mru
                    foreach ($letter in $removedLetters) {
                        $newMru = $newMru.Replace($letter, '')
                    }

                    try {
                        Set-ItemProperty -LiteralPath $group.Name -Name MRUList -Value $newMru -Force
                    } catch {
                        Write-Warning "Could not update MRUList for $($group.Name). $($_.Exception.Message)"
                    }
                }
            }
        }

        foreach ($group in $openWithProgIdRows | Group-Object PowerShellPath) {
            if ($PSCmdlet.ShouldProcess($group.Name, 'Remove orphan OpenWithProgids entries')) {
                Backup-RegistryPath -Path $group.Name -Label 'OpenWithProgids'

                foreach ($row in $group.Group) {
                    try {
                        $escapedName = [WildcardPattern]::Escape($row.ProgId)
                        Remove-ItemProperty -LiteralPath $group.Name -Name $escapedName -Force -ErrorAction Stop
                        Write-Host "Removed OpenWithProgids value $($row.ProgId) for $($row.Extension)"
                    } catch {
                        Write-Warning "Failed to remove OpenWithProgids value $($row.ProgId) for $($row.Extension). $($_.Exception.Message)"
                    }
                }
            }
        }
    }

    if ($Shortcuts) {
        Write-Host ''
        Write-Host '--- Applying shortcut cleanup ---' -ForegroundColor Cyan

        foreach ($row in $orphanShortcuts) {
            if ($PSCmdlet.ShouldProcess($row.Path, 'Move orphan shortcut to backup folder')) {
                try {
                    $fileName = Split-Path -Path $row.Path -Leaf
                    $destName = ($fileName + '_' + [Guid]::NewGuid().ToString('N') + '.bak')
                    $dest = Join-Path $shortcutBackupDir $destName

                    Move-Item -LiteralPath $row.Path -Destination $dest -Force -ErrorAction Stop
                    Write-Host "Moved orphan shortcut: $($row.Path)"
                } catch {
                    Write-Warning "Failed to move orphan shortcut $($row.Path). $($_.Exception.Message)"
                }
            }
        }
    }

    if ($UserChoice) {
        Write-Host ''
        Write-Host '--- Applying UserChoice cleanup ---' -ForegroundColor Cyan

        foreach ($row in $userChoiceRows) {
            if ($PSCmdlet.ShouldProcess($row.Key, 'Remove stale UserChoice mapping')) {
                $extensionKeyPath = $row.PowerShellPath -replace '\\UserChoice$', ''

                Backup-RegistryPath -Path $extensionKeyPath -Label ("UserChoice_" + $row.Extension)
                Backup-RegistryPath -Path $row.PowerShellPath -Label ("UserChoiceKey_" + $row.Extension)

                Remove-UserChoiceKey -UserChoicePath $row.PowerShellPath
                Write-Host "Processed UserChoice for $($row.Extension)"
            }
        }
    }

    if ($IconCache) {
        Write-Host ''
        Write-Host '--- Rebuilding icon cache ---' -ForegroundColor Cyan
        Invoke-IconCacheRebuild
    }
} else {
    Write-Host ''
    Write-Host 'Scan-only mode completed. Add -Apply to make changes.' -ForegroundColor Green
}

# ------------------------------------------------------------
# Summary
# ------------------------------------------------------------

$summary = [PSCustomObject]@{
    RunTimeUtc                  = [DateTime]::UtcNow.ToString('yyyy-MM-dd HH:mm:ss')
    OutputDirectory             = $OutputDir
    ApplicationOrphans          = $openWithAppRows.Count
    OpenWithListOrphans         = $openWithListRows.Count
    OpenWithProgIdOrphans       = $openWithProgIdRows.Count
    UserChoiceStale             = $userChoiceRows.Count
    ShortcutScanRows            = $shortcutRows.Count
    ShortcutOrphans             = $orphanShortcuts.Count
    AppliedChanges              = [bool]$Apply
    BackupsEnabled              = (-not $NoBackup)
    IncludeBrokenProgIds        = [bool]$IncludeBrokenProgIds
    IncludeNetworkShortcuts     = [bool]$IncludeNetworkShortcuts
    AllAppDataRoaming           = [bool]$AllAppDataRoaming
}

$summary |
    Export-Csv -Path (Join-Path $reportDir 'Summary.csv') -NoTypeInformation -Encoding UTF8 -Force -WhatIf:$false

Write-Host ''
Write-Host '=== Summary ===' -ForegroundColor Cyan
Write-Host "Output directory: $OutputDir"
Write-Host "Application orphan candidates : $($openWithAppRows.Count)"
Write-Host "OpenWithList orphan values    : $($openWithListRows.Count)"
Write-Host "OpenWithProgids orphan values : $($openWithProgIdRows.Count)"
Write-Host "Stale UserChoice entries      : $($userChoiceRows.Count)"
Write-Host "Shortcut orphans              : $($orphanShortcuts.Count)"
Write-Host ''
Write-Host 'Review CSV reports before applying changes.' -ForegroundColor Yellow