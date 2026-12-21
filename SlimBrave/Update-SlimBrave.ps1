# Updates SlimBrave.ps1 from its GitHub project: shows what changed, asks first,
# and keeps the previous version.
param([switch]$NoRun)   # loads the functions only, for testing
$ErrorActionPreference = "Stop"

function Get-PlainText([string]$Text) { return ($Text -replace '[^\x20-\x7E]', '?') }

function Update-SlimBrave {
    Write-Host "SlimBrave Neo update" -ForegroundColor Cyan
    Write-Host ""
    $folder     = $PSScriptRoot
    $current    = Join-Path $folder "SlimBrave.ps1"
    $sourcePath = Join-Path $folder "source.json"
    $temp       = Join-Path ([IO.Path]::GetTempPath()) ("SlimBrave_" + [Guid]::NewGuid().ToString("N"))
    try {
        $source = Get-Content -LiteralPath $sourcePath -Raw -Encoding UTF8 | ConvertFrom-Json
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Write-Host "Checking github.com/$($source.repository) ..."
        $response = Invoke-RestMethod -UseBasicParsing -TimeoutSec 30 -Uri "https://api.github.com/repos/$($source.repository)/commits?path=SlimBrave.ps1&per_page=50"
        $commits = @($response | ForEach-Object { $_ })
        $latest = [string]$commits[0].sha
        if ($latest -notmatch '^[0-9a-f]{40}$') { throw "GitHub returned an unexpected answer." }
        if ($latest -eq $source.commit) {
            Write-Host "SlimBrave is up to date." -ForegroundColor Green
            return
        }

        New-Item -ItemType Directory -Path $temp | Out-Null
        foreach ($name in "SlimBrave.ps1", "LICENSE") {
            Invoke-WebRequest -UseBasicParsing -TimeoutSec 60 -Uri "https://raw.githubusercontent.com/$($source.repository)/$latest/$name" -OutFile (Join-Path $temp $name)
        }
        $new = Join-Path $temp "SlimBrave.ps1"
        $tokens = $null; $parseErrors = $null
        [void][Management.Automation.Language.Parser]::ParseFile($new, [ref]$tokens, [ref]$parseErrors)
        if (@($parseErrors).Count -gt 0 -or (Get-Item -LiteralPath $new).Length -lt 10KB) { throw "The downloaded script is incomplete or damaged." }

        Write-Host ""
        Write-Host "New version available. Changes since yours:" -ForegroundColor White
        foreach ($commit in $commits) {
            if ($commit.sha -eq $source.commit) { break }
            $subject = Get-PlainText (([string]$commit.commit.message -split "`n")[0])
            Write-Host ("  {0}  {1}" -f ([string]$commit.commit.committer.date).Substring(0, 10), $subject)
        }
        Write-Host ""
        Write-Host "Full comparison: https://github.com/$($source.repository)/compare/$($source.commit)...$latest"
        if ((Get-FileHash -LiteralPath $current -Algorithm SHA256).Hash -ne $source.sha256) {
            Write-Host "Your SlimBrave.ps1 has been edited. Updating replaces those edits (a copy is kept)." -ForegroundColor Yellow
        }
        Write-Host "SlimBrave runs as administrator, so only update if you trust the changes." -ForegroundColor Yellow
        if ((Read-Host "`nInstall this version? [y/N]") -notmatch '^[Yy]') { return }

        $previous = Join-Path $folder "Previous"
        New-Item -ItemType Directory -Path $previous -Force | Out-Null
        $backup = Join-Path $previous ("SlimBrave_{0}.ps1" -f (Get-Date -Format "yyyy-MM-dd_HH-mm-ss"))
        Copy-Item -LiteralPath $current -Destination $backup
        Copy-Item -LiteralPath $new -Destination $current -Force
        Copy-Item -LiteralPath (Join-Path $temp "LICENSE") -Destination (Join-Path $folder "LICENSE") -Force
        [pscustomobject]@{
            repository = $source.repository
            commit     = $latest
            sha256     = (Get-FileHash -LiteralPath $current -Algorithm SHA256).Hash
        } | ConvertTo-Json | Set-Content -LiteralPath $sourcePath -Encoding UTF8
        Write-Host "Updated. The previous version is in SlimBrave\Previous." -ForegroundColor Green
    } catch {
        Write-Host "Update stopped: $($_.Exception.Message)" -ForegroundColor Red
    } finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
    }
}

if (-not $NoRun) { Update-SlimBrave }
