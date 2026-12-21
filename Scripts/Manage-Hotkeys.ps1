<#
.SYNOPSIS
  Manage Windows hotkeys that may conflict with ShareX.

.DESCRIPTION
  Interactive PowerShell tool that can:
    - Show whether Win+Shift+T is available.
    - Release or restore the built-in Win+Shift+T shortcut.
    - Show whether the Print Screen key is assigned to Windows Snipping Tool.
    - Release the Print Screen key from Snipping Tool so ShareX can use it.
    - Restore Print Screen to Snipping Tool.

  Run this from the launcher, or from a PowerShell window. It only changes
  settings for the current user, so it does not need administrator rights.

#>

param(
    # Do one job and stop, instead of showing the menu.
    [ValidateSet('ShareX', 'Windows')][string]$SetUpFor
)

$ErrorActionPreference = 'Stop'

$explorerPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
$disabledName = 'DisabledHotkeys'

$keyboardPath = 'HKCU:\Control Panel\Keyboard'
$printScreenName = 'PrintScreenKeyForSnippingEnabled'

Add-Type -Namespace HotkeyTools -Name Native -MemberDefinition @'
[DllImport("user32.dll", SetLastError = true)]
public static extern bool RegisterHotKey(IntPtr hWnd, int id, uint modifiers, uint virtualKey);

[DllImport("user32.dll", SetLastError = true)]
public static extern bool UnregisterHotKey(IntPtr hWnd, int id);
'@

function Pause-ForUser {
    Write-Host ""
    Write-Host "Press Enter to return to the menu..."
    Read-Host | Out-Null
}

function Get-DisabledHotkeys {
    if (-not (Test-Path $explorerPath)) {
        return @()
    }

    $value = Get-ItemProperty -Path $explorerPath -Name $disabledName -ErrorAction SilentlyContinue

    if (-not $value -or [string]::IsNullOrWhiteSpace($value.$disabledName)) {
        return @()
    }

    return $value.$disabledName.ToCharArray() | ForEach-Object { $_.ToString() }
}

function Test-WinShiftKey {
    param([string]$Letter)

    $vk = [int][char]$Letter.ToUpper()
    $modifiers = 0x0008 -bor 0x0004  # MOD_WIN | MOD_SHIFT

    $registered = [HotkeyTools.Native]::RegisterHotKey(
        [IntPtr]::Zero,
        0,
        $modifiers,
        $vk
    )

    if ($registered) {
        [void][HotkeyTools.Native]::UnregisterHotKey([IntPtr]::Zero, 0)
        return $true
    }

    return $false
}

function Restart-Explorer {
    Write-Host ""
    Write-Host "Restarting Windows Explorer..."

    try {
        Stop-Process -Name explorer -Force -ErrorAction Stop
        Start-Sleep -Seconds 2

        if (-not (Get-Process -Name explorer -ErrorAction SilentlyContinue)) {
            Start-Process explorer.exe
        }

        Write-Host "Explorer restarted."
    }
    catch {
        Write-Warning "Could not restart Explorer automatically."
        Write-Warning "Sign out and back in, or restart Explorer manually from Task Manager."
    }
}

function Show-Status {
    Clear-Host

    Write-Host "=============================================="
    Write-Host " Windows / ShareX Hotkey Manager"
    Write-Host "=============================================="
    Write-Host ""

    $disabled = Get-DisabledHotkeys

    Write-Host "Built-in Win shortcuts released by Explorer:"
    if ($disabled.Count -eq 0) {
        Write-Host "  None"
    }
    else {
        Write-Host ("  {0}" -f ($disabled -join ', '))
    }

    Write-Host ""

    $printScreen = Get-ItemProperty -Path $keyboardPath -Name $printScreenName -ErrorAction SilentlyContinue

    if (-not $printScreen -or $printScreen.$printScreenName -ne 0) {
        Write-Host "Print Screen key: currently assigned to Windows Snipping Tool."
        Write-Host "  ShareX may not be able to use the Print Screen key until it is released."
    }
    else {
        Write-Host "Print Screen key: released from Windows Snipping Tool."
        Write-Host "  You can assign it in ShareX."
    }

    Write-Host ""

    $tAvailable = Test-WinShiftKey -Letter 'T'

    if ($tAvailable) {
        Write-Host "Win+Shift+T: AVAILABLE for ShareX or another application."
    }
    else {
        Write-Host "Win+Shift+T: currently IN USE by an application or Windows component."
        Write-Host "  Windows cannot reliably identify the owning program."
    }

    if ($disabled -contains 'T') {
        Write-Host "  Explorer has released the built-in Win+Shift+T shortcut."
    }

    Write-Host ""
    Write-Host "Important:"
    Write-Host "  Releasing T also disables the built-in Win+T taskbar-cycling shortcut."
    Write-Host ""
}

function Set-PrintScreenForSnippingTool {
    param([bool]$Enable)

    if (-not (Test-Path $keyboardPath)) {
        New-Item -Path $keyboardPath -Force | Out-Null
    }

    if ($Enable) {
        Set-ItemProperty -Path $keyboardPath -Name $printScreenName -Value 1 -Type DWord
        Write-Host "Print Screen has been restored to Windows Snipping Tool."
    }
    else {
        Set-ItemProperty -Path $keyboardPath -Name $printScreenName -Value 0 -Type DWord
        Write-Host "Print Screen has been released from Windows Snipping Tool."
        Write-Host "You can now assign Print Screen in ShareX."
    }

    Write-Host ""
    Write-Host "Sign out and back in if the change does not take effect immediately."
}

function Set-ExplorerHotkey {
    param(
        [string]$Letter,
        [bool]$Disable
    )

    $letter = $Letter.Trim().ToUpper()

    if ($letter.Length -ne 1 -or $letter -notmatch '^[A-Z0-9]$') {
        Write-Warning "Please enter one letter or digit, such as T or 1."
        return
    }

    if (-not (Test-Path $explorerPath)) {
        New-Item -Path $explorerPath -Force | Out-Null
    }

    $current = Get-DisabledHotkeys

    if ($Disable) {
        if ($current -contains $letter) {
            Write-Host "Win+Shift+$letter is already released."
            return
        }

        $newValue = (($current + $letter) | Sort-Object -Unique) -join ''
        Set-ItemProperty -Path $explorerPath -Name $disabledName -Value $newValue -Type String

        Write-Host "Released built-in Win+$letter and Win+Shift+$letter."
        Write-Host "Updated DisabledHotkeys: $newValue"
    }
    else {
        if ($current -notcontains $letter) {
            Write-Host "Win+Shift+$letter is already enabled."
            return
        }

        if ($current.Count -gt 1) {
            Write-Warning "DisabledHotkeys contains more than one key: $($current -join ', ')."
            $confirm = Read-Host "Remove only '$letter'? (Y/N)"

            if ($confirm -notmatch '^[Yy]$') {
                Write-Host "Cancelled. No changes were made."
                return
            }
        }

        $newValue = ($current | Where-Object { $_ -ne $letter }) -join ''
        Set-ItemProperty -Path $explorerPath -Name $disabledName -Value $newValue -Type String

        Write-Host "Restored built-in Win+$letter and Win+Shift+$letter."
        Write-Host "Updated DisabledHotkeys: $newValue"
    }

    Restart-Explorer
}

if ($SetUpFor) {
    $forShareX = ($SetUpFor -eq 'ShareX')
    Set-PrintScreenForSnippingTool -Enable (-not $forShareX)
    Set-ExplorerHotkey -Letter 'T' -Disable $forShareX
    exit 0
}

while ($true) {
    Show-Status

    Write-Host "Choose an option:"
    Write-Host "  1. Release Win+Shift+T for ShareX"
    Write-Host "  2. Restore built-in Win+Shift+T"
    Write-Host "  3. Release Print Screen from Snipping Tool for ShareX"
    Write-Host "  4. Restore Print Screen to Snipping Tool"
    Write-Host "  5. Release another Win+Shift+<key> shortcut"
    Write-Host "  6. Restore another Win+Shift+<key> shortcut"
    Write-Host "  7. Refresh status"
    Write-Host "  8. Set up ShareX (release Win+Shift+T and Print Screen together)"
    Write-Host "  0. Exit"
    Write-Host ""

    $choice = Read-Host "Enter a number"

    switch ($choice) {
        '1' {
            Set-ExplorerHotkey -Letter 'T' -Disable $true
            Pause-ForUser
        }
        '2' {
            Set-ExplorerHotkey -Letter 'T' -Disable $false
            Pause-ForUser
        }
        '3' {
            Set-PrintScreenForSnippingTool -Enable $false
            Pause-ForUser
        }
        '4' {
            Set-PrintScreenForSnippingTool -Enable $true
            Pause-ForUser
        }
        '5' {
            $key = Read-Host "Enter one letter or digit to release, such as T or 1"
            Set-ExplorerHotkey -Letter $key -Disable $true
            Pause-ForUser
        }
        '6' {
            $key = Read-Host "Enter one letter or digit to restore, such as T or 1"
            Set-ExplorerHotkey -Letter $key -Disable $false
            Pause-ForUser
        }
        '7' {
            continue
        }
        '8' {
            Set-PrintScreenForSnippingTool -Enable $false
            Set-ExplorerHotkey -Letter 'T' -Disable $true
            Pause-ForUser
        }
        '0' {
            exit 0
        }
        default {
            Write-Host "Invalid option."
            Start-Sleep -Seconds 1
        }
    }
}
