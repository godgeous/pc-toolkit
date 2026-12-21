# Used by PC Toolkit.exe and Launcher.ps1. Runs one script in its own window and logs its output.
# Names are prefixed because the script being run can see variables set here.
param(
    [Parameter(Mandatory = $true)][string]$RunnerScriptPath,
    [Parameter(Mandatory = $true)][string]$RunnerLogPath,
    [string]$RunnerArgs = "",
    [switch]$RunnerKeepOpen,
    [switch]$RunnerGui   # the script has its own window and this console is hidden
)

$runnerCode = 0
$runnerError = ""
$runnerSplat = @{}
if ($RunnerArgs) {
    $runnerJson = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($RunnerArgs))
    foreach ($runnerProp in ($runnerJson | ConvertFrom-Json).PSObject.Properties) {
        $runnerSplat[$runnerProp.Name] = $runnerProp.Value
    }
}

try { $Host.UI.RawUI.WindowTitle = [IO.Path]::GetFileNameWithoutExtension($RunnerScriptPath) } catch { }
try { Start-Transcript -LiteralPath $RunnerLogPath | Out-Null } catch { Write-Warning "Logging is off: $($_.Exception.Message)" }

if ($RunnerGui) {
    # Windows applies "start hidden" to the first window a program shows, which would hide the
    # script's own window. Use it up on an invisible throwaway window instead.
    try {
        Add-Type -Namespace Runner -Name Native -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr CreateWindowEx(int ex, string cls, string name, int style, int x, int y, int w, int h, IntPtr parent, IntPtr menu, IntPtr inst, IntPtr param);
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
[DllImport("user32.dll")] public static extern bool DestroyWindow(IntPtr h);
'@
        $runnerWindow = [Runner.Native]::CreateWindowEx(0x80, "STATIC", "", 0, -32000, -32000, 1, 1, [IntPtr]::Zero, [IntPtr]::Zero, [IntPtr]::Zero, [IntPtr]::Zero)
        [void][Runner.Native]::ShowWindow($runnerWindow, 1)
        [void][Runner.Native]::DestroyWindow($runnerWindow)
    } catch { Write-Warning $_.Exception.Message }
}

try {
    $global:LASTEXITCODE = 0
    & $RunnerScriptPath @runnerSplat
    if ($null -ne $global:LASTEXITCODE) { $runnerCode = $global:LASTEXITCODE }
} catch {
    $runnerCode = 1
    $runnerError = $_.Exception.Message
    Write-Host ""
    Write-Host "The script stopped with an error:" -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red
    Write-Host $_.ScriptStackTrace
}

Write-Host "Exit code: $runnerCode"
try { Stop-Transcript | Out-Null } catch { }

if ($RunnerGui) {
    if ($runnerError) {
        Add-Type -AssemblyName System.Windows.Forms
        [void][System.Windows.Forms.MessageBox]::Show("The script stopped with an error:`n`n$runnerError", [IO.Path]::GetFileNameWithoutExtension($RunnerScriptPath), "OK", "Error")
    }
} elseif ($RunnerKeepOpen -or $runnerCode -ne 0) {
    Write-Host ""
    [void](Read-Host "Press Enter to close this window")
}
exit $runnerCode
