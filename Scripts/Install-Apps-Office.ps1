<#
.SYNOPSIS
    One-click Windows App Installer with WPF GUI.
    Handles elevation, execution policy, and everything automatically.
    Includes online app search, popular app catalog, import/export,
    and a "Custom Apps" section so you can add any app by
    Microsoft Store ID, winget ID, or direct download URL.

.DESCRIPTION
    Single-file PowerShell script - use the included BAT launcher or right-click -> Run with PowerShell.
    If that doesn't work, unblock the file first:
      Right-click the .ps1 -> Properties -> check "Unblock" -> OK
    Then right-click -> "Run with PowerShell" again.

    Pre-installed app list:
      See $AppCategories below.

    Find App Online:
      Search Winget or Microsoft Store by app name, select results,
      and add them to the checklist automatically.

    Popular Apps:
      Load common app categories and add selected apps without typing IDs.

    Import/Export:
      Save or load selected apps, custom apps, and Office wizard settings as JSON.

    Office / LTSC Wizard:
      Generate official Office Deployment Tool XML, choose Word/Excel/PowerPoint/etc.,
      preview/save XML, install from CDN, download offline files, or install from local cache.

    Custom Apps:
      Add any app via GitHub project link, winget ID, Microsoft Store ID, or direct download URL.
      Winget/Store IDs are verified when possible before being added.
      As many as you want - each gets its own checkbox and remove option.

.NOTES
    Version: 6.0 - tabs, installed-app detection, remembered selection, stop button, clearer errors
#>

# ====================================================================
# BOOTSTRAP: Self-elevation, STA mode & Execution Policy
# ====================================================================

# Make text output predictable when a console is visible.
try {
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
    $OutputEncoding = [System.Text.Encoding]::UTF8
} catch { }

# Detect script path (robust fallback)
$ScriptFullPath = $PSCommandPath
if (-not $ScriptFullPath) {
    $ScriptFullPath = $MyInvocation.MyCommand.Path
}
if (-not $ScriptFullPath) {
    $ScriptFullPath = [System.IO.Path]::Combine($PWD.Path, $MyInvocation.MyCommand.Name)
}
if (-not $ScriptFullPath -or $ScriptFullPath -eq "" -or -not (Test-Path -LiteralPath $ScriptFullPath)) {
    Add-Type -AssemblyName System.Windows.Forms
    [System.Windows.Forms.MessageBox]::Show(
        "Could not determine the script file path.`n`nPlease open PowerShell as Administrator, navigate to the script folder, and run:`n`n    powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File .\Install-Apps-Office.ps1",
        "Launch Error", "OK", "Error") | Out-Null
    exit 1
}

# WPF requires STA. Elevation is required for machine-wide installs and registry changes.
$isAdmin = ([Security.Principal.WindowsPrincipal]::new(
    [Security.Principal.WindowsIdentity]::GetCurrent()
)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

$isSTA = ([System.Threading.Thread]::CurrentThread.GetApartmentState() -eq [System.Threading.ApartmentState]::STA)

if ((-not $isAdmin) -or (-not $isSTA)) {
    $argList = "-NoProfile -ExecutionPolicy Bypass -STA -File `"$ScriptFullPath`""
    if (-not $isAdmin) {
        Start-Process -FilePath "powershell.exe" -Verb RunAs -ArgumentList $argList
    } else {
        Start-Process -FilePath "powershell.exe" -ArgumentList $argList
    }
    exit 0
}

# Bypass execution policy for this process only. This does not change the user's system policy.
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force

# Global trap - any unhandled error shows a popup instead of silent crash
trap {
    $msg = "UNHANDLED ERROR:`n`n$($_.Exception.Message)`n`n$($_.ScriptStackTrace)"
    Write-Host $msg -ForegroundColor Red
    Add-Type -AssemblyName System.Windows.Forms
    [System.Windows.Forms.MessageBox]::Show($msg, "Script Error", "OK", "Error")
    exit 1
}

# ====================================================================
# APP DEFINITIONS
# Type: winget, store, direct, odt (Office), registry, or github (Id = owner/project).
# Portable: a single .exe with no installer; it gets a folder and a Start menu shortcut.
# ====================================================================
$AppCategories = [ordered]@{
    "Browsers" = @(
        @{ Id = "Vivaldi.Vivaldi"; Name = "Vivaldi"; Type = "winget"; Desc = "Highly customisable, with tab groups and notes" }
        @{ Id = "Waterfox.Waterfox"; Name = "Waterfox"; Type = "winget"; Desc = "Privacy-minded and built for heavy tab users" }
        @{ Id = "Mozilla.Firefox"; Name = "Firefox"; Type = "winget"; Desc = "Independent browser from Mozilla" }
        @{ Id = "Brave.Brave"; Name = "Brave"; Type = "winget"; Desc = "Blocks ads and trackers by default" }
    )
    "Office" = @(
        @{ Id = "OfficeCustom"; Name = "Microsoft Office"; Type = "odt"; Desc = "Choose the edition and apps on the Office setup tab" }
    )
    "Messaging" = @(
        @{ Id = "9NKSQGP7F2NH"; Name = "WhatsApp"; Type = "store"; Desc = "Chats and calls, linked to your phone" }
        @{ Id = "9NBDXK71NK08"; Name = "WhatsApp Beta"; Type = "store"; Desc = "New WhatsApp features early, less stable" }
        @{ Id = "9PJTXX7HN3PK"; Name = "Delta Chat"; Type = "store"; Desc = "Private chat that works over email" }
        @{ Id = "Telegram.TelegramDesktop"; Name = "Telegram"; Type = "winget"; Desc = "Cloud-based chats, groups and channels" }
        @{ Id = "Zoom.Zoom"; Name = "Zoom"; Type = "winget"; Desc = "Video meetings" }
    )
    "Security" = @(
        @{ Id = "AdGuard.AdGuard"; Name = "AdGuard"; Type = "winget"; Desc = "Blocks ads across all your apps (paid, free trial)" }
        @{ Id = "SafeInCloud"; Name = "Safe In Cloud Password Manager"; Type = "direct"; Desc = "Passwords synced through your own cloud" }
    )
    "Open source from GitHub" = @(
        @{ Id = "Koimsurai/Arke"; Name = "Arke"; Type = "github"; Desc = "Fast file explorer" }
        @{ Id = "shadijhade.Glint"; Name = "Glint"; Type = "winget"; Desc = "File explorer with instant search and folder sizes" }
        @{ Id = "LitteRabbit-37/Parla"; Name = "Parla"; Type = "github"; Desc = "Turns your voice into text" }
        @{ Id = "jamesbuckley-source/kept"; Name = "Kept"; Type = "github"; Desc = "Clipboard history manager" }
        @{ Id = "MNardit.Beetroot"; Name = "Beetroot"; Type = "winget"; Desc = "Clipboard history with search and tags" }
        @{ Id = "JasperDevs.OddSnap"; Name = "OddSnap"; Type = "winget"; Desc = "Screenshots and screen recording" }
        @{ Id = "godgeous/sms-sender-pc"; Name = "Simple SMS"; Type = "github"; Portable = $true; Desc = "Text from a PC that has its own SIM" }
    )
    "Media" = @(
        @{ Id = "Daum.PotPlayer"; Name = "PotPlayer"; Type = "winget"; Desc = "Video player with many settings" }
        @{ Id = "9NTSNMSVCB5L"; Name = "Screenbox"; Type = "store"; Desc = "Simple, modern video player" }
        @{ Id = "9PJS1Q8KH61S"; Name = "Cue video player"; Type = "store"; Desc = "Minimal player for video and music" }
        @{ Id = "PhotoViewer"; Name = "Windows Photo Viewer"; Type = "registry"; Desc = "Brings back the classic viewer. You set it as default." }
    )
    "Files and downloads" = @(
        @{ Id = "voidtools.Everything"; Name = "Everything Search"; Type = "winget"; Desc = "Finds files by name instantly" }
        @{ Id = "LocalSend.LocalSend"; Name = "Local Send"; Type = "winget"; Desc = "Send files between devices on your Wi-Fi" }
        @{ Id = "9N5VVVHD710V"; Name = "PeerHop"; Type = "store"; Desc = "Send files directly to another device" }
        @{ Id = "qBittorrent.qBittorrent"; Name = "qBittorrent"; Type = "winget"; Desc = "Torrent client without ads" }
        @{ Id = "Tonec.InternetDownloadManager"; Name = "Internet Download Manager"; Type = "winget"; Desc = "Speeds up downloads (paid, free trial)" }
        @{ Id = "AntibodySoftware.WizTree"; Name = "WizTree"; Type = "winget"; Desc = "Shows what is filling your drive, very quickly" }
        @{ Id = "UderzoSoftware.SpaceSniffer"; Name = "SpaceSniffer"; Type = "winget"; Desc = "Shows drive space as a visual map" }
    )
    "Reading and writing" = @(
        @{ Id = "Notepad++.Notepad++"; Name = "Notepad++"; Type = "winget"; Desc = "Text and code editor" }
        @{ Id = "SumatraPDF.SumatraPDF"; Name = "SumatraPDF"; Type = "winget"; Scope = "machine"; Desc = "Light, fast PDF and e-book reader" }
        @{ Id = "Sigil-Ebook.Sigil"; Name = "Sigil E-Book Editor"; Type = "winget"; Desc = "Create and edit EPUB books" }
    )
    "Windows tools" = @(
        @{ Id = "ShareX.ShareX"; Name = "ShareX"; Type = "winget"; Desc = "Screenshots, recording and sharing" }
        @{ Id = "Microsoft.PowerToys"; Name = "Windows PowerToys"; Type = "winget"; Desc = "Extra Windows features from Microsoft" }
        @{ Id = "mortenn.BrowserPicker"; Name = "Browser Picker"; Type = "winget"; Desc = "Asks which browser should open a link" }
        @{ Id = "EliasFotinis.DeskPins"; Name = "DeskPins"; Type = "winget"; Desc = "Keeps any window on top" }
        @{ Id = "Rufus.Rufus"; Name = "Rufus"; Type = "winget"; Scope = "machine"; Desc = "Makes bootable USB drives" }
    )
}

# Presets
$Presets = @{
    "Full" = @{
        Label = "Full Install"
        Apps  = "ALL"
    }
    "Minimal" = @{
        Label = "Minimal"
        Apps  = @("Vivaldi.Vivaldi", "Mozilla.Firefox", "OfficeCustom", "AdGuard.AdGuard", "SafeInCloud", "PhotoViewer")
    }
}

# Dynamic custom apps list
$script:CustomApps = [System.Collections.ArrayList]::new()

# User-created categories (ordered dictionary: category name → list of app definitions)
$script:UserCategories = [System.Collections.Specialized.OrderedDictionary]::new()

# Maps category name → StackPanel container in the checklist (populated by Build-PredefinedChecklist)
$script:CategoryPanels = @{}

# Maps custom app AppId → metadata including which category/panel it lives in
# (extends $script:CustomCheckboxes entries with Category and Panel fields)

# Popular app catalog. These are known IDs that can be loaded into the search-results picker
# without requiring the user to remember package IDs.
$PopularAppCatalog = [ordered]@{
    "Browsers" = @(
        @{ Id = "Google.Chrome";               Name = "Google Chrome";                Type = "winget"; Source = "winget" }
        @{ Id = "Microsoft.Edge";              Name = "Microsoft Edge";                 Type = "winget"; Source = "winget" }
        @{ Id = "Mozilla.Firefox";             Name = "Firefox";                        Type = "winget"; Source = "winget" }
        @{ Id = "Brave.Brave";                 Name = "Brave Browser";                  Type = "winget"; Source = "winget" }
        @{ Id = "Opera.Opera";                 Name = "Opera Browser";                  Type = "winget"; Source = "winget" }
        @{ Id = "Vivaldi.Vivaldi";             Name = "Vivaldi";                         Type = "winget"; Source = "winget" }
    )
    "Media" = @(
        @{ Id = "VideoLAN.VLC";                Name = "VLC media player";               Type = "winget"; Source = "winget" }
        @{ Id = "Spotify.Spotify";             Name = "Spotify";                         Type = "winget"; Source = "winget" }
        @{ Id = "OBSProject.OBSStudio";        Name = "OBS Studio";                      Type = "winget"; Source = "winget" }
        @{ Id = "Audacity.Audacity";           Name = "Audacity";                        Type = "winget"; Source = "winget" }
        @{ Id = "GIMP.GIMP";                   Name = "GIMP";                            Type = "winget"; Source = "winget" }
        @{ Id = "XP8K17RNMM8MTN";              Name = "Canva";                           Type = "store";  Source = "msstore" }
    )
    "Developer" = @(
        @{ Id = "Microsoft.VisualStudioCode";  Name = "Visual Studio Code";              Type = "winget"; Source = "winget" }
        @{ Id = "Git.Git";                     Name = "Git";                             Type = "winget"; Source = "winget" }
        @{ Id = "Python.Python.3.12";          Name = "Python 3.12";                     Type = "winget"; Source = "winget" }
        @{ Id = "OpenJS.NodeJS.LTS";           Name = "Node.js LTS";                     Type = "winget"; Source = "winget" }
        @{ Id = "Postman.Postman";             Name = "Postman";                         Type = "winget"; Source = "winget" }
        @{ Id = "Docker.DockerDesktop";        Name = "Docker Desktop";                  Type = "winget"; Source = "winget" }
    )
    "Communication" = @(
        @{ Id = "9NKSQGP7F2NH";                Name = "WhatsApp";                        Type = "store";  Source = "msstore" }
        @{ Id = "Telegram.TelegramDesktop";    Name = "Telegram Desktop";                Type = "winget"; Source = "winget" }
        @{ Id = "Discord.Discord";             Name = "Discord";                         Type = "winget"; Source = "winget" }
        @{ Id = "SlackTechnologies.Slack";     Name = "Slack";                           Type = "winget"; Source = "winget" }
        @{ Id = "Zoom.Zoom";                   Name = "Zoom";                            Type = "winget"; Source = "winget" }
        @{ Id = "Microsoft.Teams";             Name = "Microsoft Teams";                 Type = "winget"; Source = "winget" }
    )
    "Utilities" = @(
        @{ Id = "7zip.7zip";                     Name = "7-Zip";                          Type = "winget"; Source = "winget" }
        @{ Id = "Microsoft.PowerToys";           Name = "Windows PowerToys";              Type = "winget"; Source = "winget" }
        @{ Id = "voidtools.Everything";          Name = "Everything Search";              Type = "winget"; Source = "winget" }
        @{ Id = "ShareX.ShareX";                 Name = "ShareX";                         Type = "winget"; Source = "winget" }
        @{ Id = "Notepad++.Notepad++";           Name = "Notepad++";                      Type = "winget"; Source = "winget" }
        @{ Id = "LocalSend.LocalSend";           Name = "LocalSend";                      Type = "winget"; Source = "winget" }
        @{ Id = "9N5VVVHD710V";                  Name = "PeerHop";                        Type = "store";  Source = "msstore" }
        @{ Id = "SumatraPDF.SumatraPDF";         Name = "SumatraPDF (all users)";         Type = "winget"; Source = "winget"; Scope = "machine" }
        @{ Id = "mortenn.BrowserPicker";         Name = "Browser Picker";                 Type = "winget"; Source = "winget" }
        @{ Id = "Rufus.Rufus";                   Name = "Rufus (all users)";              Type = "winget"; Source = "winget"; Scope = "machine" }
        @{ Id = "Daum.PotPlayer";                Name = "PotPlayer";                      Type = "winget"; Source = "winget" }
        @{ Id = "AntibodySoftware.WizTree";      Name = "WizTree";                        Type = "winget"; Source = "winget" }
        @{ Id = "UderzoSoftware.SpaceSniffer";   Name = "SpaceSniffer";                   Type = "winget"; Source = "winget" }
        @{ Id = "EliasFotinis.DeskPins";         Name = "DeskPins";                       Type = "winget"; Source = "winget" }
        @{ Id = "9NTSNMSVCB5L";                  Name = "Screenbox";                      Type = "store";  Source = "msstore" }
    )
}


# Office / LTSC wizard definitions. These use Microsoft's Office Deployment Tool (ODT)
# and do not include unofficial activation, bypass, or license tooling.
$OfficeProducts = [ordered]@{
    "Office LTSC Professional Plus 2024" = @{ ProductId = "ProPlus2024Volume";   Channel = "PerpetualVL2024"; LicenseType = "Volume / perpetual" }
    "Office LTSC Standard 2024"          = @{ ProductId = "Standard2024Volume";  Channel = "PerpetualVL2024"; LicenseType = "Volume / perpetual" }
    "Office LTSC Professional Plus 2021" = @{ ProductId = "ProPlus2021Volume";   Channel = "PerpetualVL2021"; LicenseType = "Volume / perpetual" }
    "Office LTSC Standard 2021"          = @{ ProductId = "Standard2021Volume";  Channel = "PerpetualVL2021"; LicenseType = "Volume / perpetual" }
    "Office Professional Plus 2019"      = @{ ProductId = "ProPlus2019Volume";   Channel = "PerpetualVL2019"; LicenseType = "Volume / perpetual - legacy" }
    "Office Standard 2019"               = @{ ProductId = "Standard2019Volume";  Channel = "PerpetualVL2019"; LicenseType = "Volume / perpetual - legacy" }
    "Microsoft 365 Family / Personal"    = @{ ProductId = "O365HomePremRetail";  Channel = "Current";         LicenseType = "Microsoft 365 subscription" }
    "Microsoft 365 Apps for enterprise"  = @{ ProductId = "O365ProPlusRetail";   Channel = "Current";         LicenseType = "Microsoft 365 subscription" }
    "Microsoft 365 Apps for business"    = @{ ProductId = "O365BusinessRetail";  Channel = "Current";         LicenseType = "Microsoft 365 subscription" }
}

$OfficeSelectableApps = @("Word", "Excel", "PowerPoint", "Outlook", "OneNote", "Access", "Publisher", "Teams", "OneDrive")
$OfficeAlwaysExclude  = @("Groove", "Lync")

$script:OfficeSettings = [ordered]@{
    Enabled            = $true
    ProductDisplayName = "Microsoft 365 Family / Personal"
    ProductId          = "O365HomePremRetail"
    Channel            = "Current"
    Architecture       = "64"
    Language           = "MatchOS"
    IncludeApps        = @("Word", "Excel", "PowerPoint")
    InstallMode        = "Install from Microsoft CDN"
    LocalSourcePath    = ""
    RemoveMSI          = $true
    DisplayLevel       = "Full"
    AcceptEULA         = $true
    LastConfigPath     = ""
}

$script:InstallCompleted = $false
$script:InstallHadFailures = $false
$script:LastSelectedApps = @()
$script:FailedAppIds = @()
$script:CurrentAppMap = @{}
$script:InstallLog = [System.Collections.ArrayList]::new()

# URLs / paths
$script:ScriptDir = if ($PSScriptRoot) { $PSScriptRoot } elseif ($PSCommandPath) { Split-Path -Parent $PSCommandPath } else { (Get-Location).Path }
$SafeInCloudUrl       = "https://www.safe-in-cloud.com/download/SafeInCloudInstaller.exe"
$SafeInCloudInstaller = "$env:TEMP\SafeInCloudInstaller.exe"
$OfficeInstallerUrl   = "https://officecdn.microsoft.com/pr/wsus/setup.exe"
$OdtTempFolder        = "$env:TEMP\OfficeDeploy"
$OdtConfigXml         = "$OdtTempFolder\configuration.xml"
$OdtSetupExe          = "$OdtTempFolder\setup.exe"
$ImageExtensions      = @(".jpg", ".jpeg", ".png", ".bmp", ".gif", ".tiff", ".tif", ".ico")

# ====================================================================
# WPF XAML
# ====================================================================
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
Add-Type -AssemblyName System.Windows.Forms

$xaml = @'
<Window
    xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
    xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
    Title="Windows App Installer"
    Width="1120" Height="760"
    MinWidth="940" MinHeight="650"
    WindowStartupLocation="CenterScreen"
    ResizeMode="CanResize"
    FontFamily="Segoe UI" Background="#2E3440" Foreground="#ECEFF4">
    <Window.Resources>
        <!-- DARK THEME: scroll bars and tooltips -->
        <Style TargetType='Thumb' x:Key='DarkThumb'>
            <Setter Property='Template'><Setter.Value>
                <ControlTemplate TargetType='Thumb'>
                    <Border x:Name='t' Background='#4C566A' CornerRadius='4' Margin='3'/>
                    <ControlTemplate.Triggers>
                        <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='t' Property='Background' Value='#66748C'/></Trigger>
                    </ControlTemplate.Triggers>
                </ControlTemplate>
            </Setter.Value></Setter>
        </Style>
        <Style TargetType='RepeatButton' x:Key='DarkTrack'>
            <Setter Property='Focusable' Value='False'/>
            <Setter Property='Template'><Setter.Value>
                <ControlTemplate TargetType='RepeatButton'><Border Background='Transparent'/></ControlTemplate>
            </Setter.Value></Setter>
        </Style>
        <Style TargetType='ScrollBar'>
            <Setter Property='Width' Value='14'/>
            <Setter Property='MinWidth' Value='14'/>
            <Setter Property='Template'><Setter.Value>
                <ControlTemplate TargetType='ScrollBar'>
                    <Border Background='#272C36'>
                        <Track x:Name='PART_Track' IsDirectionReversed='True'>
                            <Track.DecreaseRepeatButton><RepeatButton Style='{StaticResource DarkTrack}' Command='ScrollBar.PageUpCommand'/></Track.DecreaseRepeatButton>
                            <Track.IncreaseRepeatButton><RepeatButton Style='{StaticResource DarkTrack}' Command='ScrollBar.PageDownCommand'/></Track.IncreaseRepeatButton>
                            <Track.Thumb><Thumb Style='{StaticResource DarkThumb}'/></Track.Thumb>
                        </Track>
                    </Border>
                </ControlTemplate>
            </Setter.Value></Setter>
            <Style.Triggers>
                <Trigger Property='Orientation' Value='Horizontal'>
                    <Setter Property='Width' Value='Auto'/>
                    <Setter Property='Height' Value='14'/>
                    <Setter Property='MinHeight' Value='14'/>
                    <Setter Property='Template'><Setter.Value>
                        <ControlTemplate TargetType='ScrollBar'>
                            <Border Background='#272C36'>
                                <Track x:Name='PART_Track'>
                                    <Track.DecreaseRepeatButton><RepeatButton Style='{StaticResource DarkTrack}' Command='ScrollBar.PageLeftCommand'/></Track.DecreaseRepeatButton>
                                    <Track.IncreaseRepeatButton><RepeatButton Style='{StaticResource DarkTrack}' Command='ScrollBar.PageRightCommand'/></Track.IncreaseRepeatButton>
                                    <Track.Thumb><Thumb Style='{StaticResource DarkThumb}'/></Track.Thumb>
                                </Track>
                            </Border>
                        </ControlTemplate>
                    </Setter.Value></Setter>
                </Trigger>
            </Style.Triggers>
        </Style>
        <Style TargetType='ToolTip'>
            <Setter Property='Background' Value='#434C5E'/>
            <Setter Property='Foreground' Value='#ECEFF4'/>
            <Setter Property='BorderBrush' Value='#4C566A'/>
        </Style>
        <!-- DARK THEME: form controls -->
        <Style TargetType='TextBox'>
            <Setter Property='Background' Value='#272C36'/>
            <Setter Property='Foreground' Value='#ECEFF4'/>
            <Setter Property='CaretBrush' Value='#ECEFF4'/>
            <Setter Property='BorderBrush' Value='#66748C'/>
            <Setter Property='BorderThickness' Value='1'/>
            <Setter Property='Template'><Setter.Value>
                <ControlTemplate TargetType='TextBox'>
                    <Border x:Name='b' Background='{TemplateBinding Background}' BorderBrush='{TemplateBinding BorderBrush}' BorderThickness='{TemplateBinding BorderThickness}' CornerRadius='3'>
                        <ScrollViewer x:Name='PART_ContentHost' Focusable='False' HorizontalScrollBarVisibility='Hidden' VerticalScrollBarVisibility='Hidden'/>
                    </Border>
                    <ControlTemplate.Triggers>
                        <Trigger Property='IsKeyboardFocused' Value='True'><Setter TargetName='b' Property='BorderBrush' Value='#88C0D0'/></Trigger>
                    </ControlTemplate.Triggers>
                </ControlTemplate>
            </Setter.Value></Setter>
        </Style>
        <Style TargetType='ListBox'>
            <Setter Property='Background' Value='#272C36'/>
            <Setter Property='Foreground' Value='#ECEFF4'/>
            <Setter Property='BorderBrush' Value='#434C5E'/>
        </Style>
        <Style TargetType='ListBoxItem'>
            <Setter Property='Foreground' Value='#ECEFF4'/>
            <Setter Property='Template'><Setter.Value>
                <ControlTemplate TargetType='ListBoxItem'>
                    <Border x:Name='b' Background='Transparent' Padding='{TemplateBinding Padding}'><ContentPresenter/></Border>
                    <ControlTemplate.Triggers>
                        <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='b' Property='Background' Value='#3B4252'/></Trigger>
                        <Trigger Property='IsSelected' Value='True'><Setter TargetName='b' Property='Background' Value='#3F5B73'/></Trigger>
                    </ControlTemplate.Triggers>
                </ControlTemplate>
            </Setter.Value></Setter>
        </Style>
        <Style TargetType='ComboBoxItem'>
            <Setter Property='Foreground' Value='#ECEFF4'/>
            <Setter Property='Template'><Setter.Value>
                <ControlTemplate TargetType='ComboBoxItem'>
                    <Border x:Name='b' Background='Transparent' Padding='8,5'><ContentPresenter/></Border>
                    <ControlTemplate.Triggers>
                        <Trigger Property='IsHighlighted' Value='True'><Setter TargetName='b' Property='Background' Value='#3F5B73'/></Trigger>
                    </ControlTemplate.Triggers>
                </ControlTemplate>
            </Setter.Value></Setter>
        </Style>
        <Style TargetType='ComboBox'>
            <Setter Property='Foreground' Value='#ECEFF4'/>
            <Setter Property='Background' Value='#3B4252'/>
            <Setter Property='BorderBrush' Value='#66748C'/>
            <Setter Property='Template'><Setter.Value>
                <ControlTemplate TargetType='ComboBox'>
                    <Grid>
                        <ToggleButton Focusable='False' ClickMode='Press' IsChecked='{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}'>
                            <ToggleButton.Template>
                                <ControlTemplate TargetType='ToggleButton'><Border Background='Transparent'/></ControlTemplate>
                            </ToggleButton.Template>
                        </ToggleButton>
                        <Border x:Name='b' IsHitTestVisible='False' Background='{TemplateBinding Background}' BorderBrush='{TemplateBinding BorderBrush}' BorderThickness='1' CornerRadius='3'>
                            <DockPanel>
                                <Path DockPanel.Dock='Right' Data='M0,0 L4,4 L8,0' Stroke='#ECEFF4' StrokeThickness='1.4' VerticalAlignment='Center' Margin='6,0,9,0'/>
                                <ContentPresenter Content='{TemplateBinding SelectionBoxItem}' ContentTemplate='{TemplateBinding SelectionBoxItemTemplate}' VerticalAlignment='Center' Margin='8,5,0,5'/>
                            </DockPanel>
                        </Border>
                        <Popup x:Name='PART_Popup' IsOpen='{TemplateBinding IsDropDownOpen}' Placement='Bottom' Focusable='False'>
                            <Border Background='#272C36' BorderBrush='#66748C' BorderThickness='1' MinWidth='{TemplateBinding ActualWidth}' MaxHeight='{TemplateBinding MaxDropDownHeight}'>
                                <ScrollViewer><ItemsPresenter KeyboardNavigation.DirectionalNavigation='Contained'/></ScrollViewer>
                            </Border>
                        </Popup>
                    </Grid>
                    <ControlTemplate.Triggers>
                        <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='b' Property='Background' Value='#434C5E'/></Trigger>
                        <Trigger Property='IsKeyboardFocusWithin' Value='True'><Setter TargetName='b' Property='BorderBrush' Value='#88C0D0'/></Trigger>
                    </ControlTemplate.Triggers>
                </ControlTemplate>
            </Setter.Value></Setter>
        </Style>
        <Style TargetType='TabItem'>
            <Setter Property='Foreground' Value='#C3CBD9'/>
            <Setter Property='FontSize' Value='14'/>
            <Setter Property='Padding' Value='18,9'/>
            <Setter Property='Template'><Setter.Value>
                <ControlTemplate TargetType='TabItem'>
                    <Border x:Name='b' Background='Transparent' BorderBrush='Transparent' BorderThickness='0,0,0,3' Padding='{TemplateBinding Padding}'>
                        <ContentPresenter ContentSource='Header'/>
                    </Border>
                    <ControlTemplate.Triggers>
                        <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='b' Property='Background' Value='#3B4252'/></Trigger>
                        <Trigger Property='IsSelected' Value='True'>
                            <Setter TargetName='b' Property='BorderBrush' Value='#88C0D0'/>
                            <Setter Property='Foreground' Value='White'/>
                        </Trigger>
                    </ControlTemplate.Triggers>
                </ControlTemplate>
            </Setter.Value></Setter>
        </Style>
        <!-- PRESET BUTTON STYLE -->
        <Style TargetType="Button" x:Key="PresetBtn">
            <Setter Property="Padding" Value="12,7"/>
            <Setter Property="Margin" Value="4,2"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="Foreground" Value="#ECEFF4"/>
            <Setter Property="Background" Value="#434C5E"/>
            <Setter Property="BorderBrush" Value="#66748C"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="5" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="#4C566A"/>
                </Trigger>
                <Trigger Property="IsEnabled" Value="False">
                    <Setter Property="Opacity" Value="0.45"/>
                </Trigger>
                <Trigger Property="IsKeyboardFocused" Value="True">
                    <Setter Property="BorderBrush" Value="White"/>
                </Trigger>
            </Style.Triggers>
        </Style>

        <!-- SMALL REMOVE BUTTON -->
        <Style TargetType="Button" x:Key="RemoveBtn">
            <Setter Property="Width" Value="22"/>
            <Setter Property="Height" Value="22"/>
            <Setter Property="FontSize" Value="11"/>
            <Setter Property="Foreground" Value="#E6929A"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="ToolTip" Value="Remove this custom app"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border Background="{TemplateBinding Background}" CornerRadius="3">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="#5A404A"/>
                </Trigger>
            </Style.Triggers>
        </Style>

        <!-- PRIMARY INSTALL BUTTON -->
        <Style TargetType="Button" x:Key="PrimaryBtn">
            <Setter Property="Padding" Value="28,10"/>
            <Setter Property="FontSize" Value="15"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Foreground" Value="#272C36"/>
            <Setter Property="Background" Value="#88C0D0"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border Background="{TemplateBinding Background}" CornerRadius="8"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="#9BCEDC"/>
                </Trigger>
                <Trigger Property="IsEnabled" Value="False">
                    <Setter Property="Background" Value="#4A6572"/>
                </Trigger>
            </Style.Triggers>
        </Style>

        <Style TargetType="CheckBox">
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="Margin" Value="0,2"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Setter Property="BorderBrush" Value="#88C0D0"/>
            <Setter Property="Foreground" Value="#ECEFF4"/>
            <Setter Property="Template"><Setter.Value>
                <ControlTemplate TargetType="CheckBox">
                    <DockPanel Background="Transparent">
                        <Border x:Name="box" Width="15" Height="15" Background="#272C36" BorderBrush="#8A96AB" BorderThickness="1" CornerRadius="3" VerticalAlignment="Center" Margin="1,0,6,0">
                            <Path x:Name="tick" Data="M2,6 L5,9.5 L11,2.5" Stroke="#2E3440" StrokeThickness="2" Visibility="Collapsed"/>
                        </Border>
                        <ContentPresenter VerticalAlignment="Center"/>
                    </DockPanel>
                    <ControlTemplate.Triggers>
                        <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="box" Property="BorderBrush" Value="#ECEFF4"/></Trigger>
                        <Trigger Property="IsChecked" Value="True">
                            <Setter TargetName="tick" Property="Visibility" Value="Visible"/>
                            <Setter TargetName="box" Property="Background" Value="{Binding BorderBrush, RelativeSource={RelativeSource TemplatedParent}}"/>
                            <Setter TargetName="box" Property="BorderBrush" Value="{Binding BorderBrush, RelativeSource={RelativeSource TemplatedParent}}"/>
                        </Trigger>
                        <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="box" Property="BorderBrush" Value="White"/></Trigger>
                    </ControlTemplate.Triggers>
                </ControlTemplate>
            </Setter.Value></Setter>
        </Style>

        <Style TargetType="TextBlock" x:Key="CategoryHeader">
            <Setter Property="FontSize" Value="14"/>
            <Setter Property="FontWeight" Value="Bold"/>
            <Setter Property="Foreground" Value="#88C0D0"/>
            <Setter Property="Margin" Value="0,16,0,4"/>
        </Style>

        <Style TargetType="TextBlock" x:Key="SidebarHeader">
            <Setter Property="FontSize" Value="11"/>
            <Setter Property="FontWeight" Value="Bold"/>
            <Setter Property="Foreground" Value="#AEB7C7"/>
            <Setter Property="Margin" Value="6,0,0,6"/>
        </Style>
    </Window.Resources>

    <Grid Background="#2E3440">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <!-- ===== HEADER ===== -->
        <Border x:Name="AuroraRibbon" Grid.Row="0" Height="3" VerticalAlignment="Bottom" Panel.ZIndex="1" Visibility="Collapsed">
            <Border.Background>
                <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
                    <GradientStop Color="#E6929A" Offset="0"/><GradientStop Color="#E3A48E" Offset="0.25"/><GradientStop Color="#EBCB8B" Offset="0.5"/><GradientStop Color="#A3BE8C" Offset="0.75"/><GradientStop Color="#CDA9C7" Offset="1"/>
                </LinearGradientBrush>
            </Border.Background>
        </Border>
        <Border Grid.Row="0" Background="#272C36" Padding="20,14">
            <Grid>
                <TextBlock Text="Windows App Installer" FontSize="22" FontWeight="Bold"
                           Foreground="White" VerticalAlignment="Center"/>
                <TextBlock x:Name="TxtSystemStatus" Text="Checking system status..."
                           FontSize="12" Foreground="#C3CBD9"
                           HorizontalAlignment="Right" VerticalAlignment="Center"/>
            </Grid>
        </Border>

        <!-- ===== MAIN CONTENT ===== -->
        <TabControl x:Name="MainTabs" Grid.Row="1" BorderThickness="0" Padding="0" Background="#2E3440" Foreground="#ECEFF4">

            <!-- TAB 1: CHECKLIST -->
            <TabItem>
                <TabItem.Header><TextBlock Text="Choose apps" ToolTip="Tick the apps you want to install"/></TabItem.Header>
                <DockPanel>
                    <TextBlock DockPanel.Dock="Top" Text="Tick the apps you want, then press Install. Apps you already have are marked &quot;installed&quot;. If you have a different edition, such as a beta, its name is shown." FontSize="13" Foreground="#C3CBD9" TextWrapping="Wrap" Margin="20,12,20,10"/>
                    <Border DockPanel.Dock="Top" Background="#272C36" BorderBrush="#434C5E" BorderThickness="0,1,0,1" Padding="16,8">
                        <DockPanel>
                            <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Top">
                                <Button x:Name="BtnGoToAdd" Content="+ Add another app" Style="{StaticResource PresetBtn}" Background="#3E4F47" BorderBrush="#A3BE8C" ToolTip="Is an app missing from this list? Search for it and add it here"/>
                                <Button x:Name="BtnImportAppList" Content="Load list..." Style="{StaticResource PresetBtn}" ToolTip="Open a list of apps you saved earlier, for example on another PC"/>
                                <Button x:Name="BtnExportAppList" Content="Save list..." Style="{StaticResource PresetBtn}" ToolTip="Save your ticked apps to a file, to share or use on another PC"/>
                            </StackPanel>
                            <WrapPanel VerticalAlignment="Center">
                                <TextBlock Text="Find:" FontSize="13" VerticalAlignment="Center" Margin="0,0,6,0"/>
                                <TextBox x:Name="TxtFilter" Width="150" FontSize="13" Padding="4,4" VerticalAlignment="Center" ToolTip="Show only apps whose name contains this text"/>
                                <CheckBox x:Name="ChkHideInstalled" Content="Hide installed" ToolTip="Show only the apps you do not have yet" Margin="12,0,12,0" VerticalAlignment="Center"/>
                                <Button x:Name="BtnFull" Content="Select all" Style="{StaticResource PresetBtn}" ToolTip="Tick every app you do not already have"/>
                                <Button x:Name="BtnClear" Content="Deselect all" Style="{StaticResource PresetBtn}" ToolTip="Untick every app"/>
                                <Button x:Name="BtnMinimal" Content="Essentials" Style="{StaticResource PresetBtn}" ToolTip="Tick a small starter set: Vivaldi, Firefox, Office, AdGuard, Safe In Cloud and Photo Viewer. Apps you already have are skipped."/>
                                <Button x:Name="BtnUpdates" Content="Updates" Style="{StaticResource PresetBtn}" IsEnabled="False" ToolTipService.ShowOnDisabled="True" ToolTip="Also tick the apps you have that can be updated to a newer version"/>
                            </WrapPanel>
                        </DockPanel>
                    </Border>
                    <ScrollViewer VerticalScrollBarVisibility="Auto">
                        <StackPanel x:Name="CategoryPanel" Margin="20,0,14,14"/>
                    </ScrollViewer>
                </DockPanel>
            </TabItem>

            <!-- TAB 2: FIND AND ADD -->
            <TabItem>
                <TabItem.Header><TextBlock Text="Add more apps" ToolTip="Search for any other app and add it to your list"/></TabItem.Header>
                <DockPanel>
                <TextBlock DockPanel.Dock="Top" Text="Is an app missing from the list? Find it here and add it. It then appears under &quot;Choose apps&quot;, ready to install." FontSize="13" Foreground="#C3CBD9" TextWrapping="Wrap" Margin="24,12,20,0"/>
                <Grid Margin="20,14">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="3*"/>
                        <ColumnDefinition Width="28"/>
                        <ColumnDefinition Width="2*"/>
                    </Grid.ColumnDefinitions>
                    <DockPanel Grid.Column="0">
                        <TextBlock DockPanel.Dock="Top" Text="SEARCH ONLINE" Style="{StaticResource CategoryHeader}" Margin="4,0,0,6"/>
                        <DockPanel DockPanel.Dock="Top">
                            <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
                                <Button x:Name="BtnSearchBoth" Content="Search" Style="{StaticResource PresetBtn}" Background="#3F5B73" BorderBrush="#88C0D0" ToolTip="Search winget and the Microsoft Store"/>
                                <Button x:Name="BtnSearchWinget" Content="winget only" ToolTip="Search only winget, the app catalogue built into Windows" Style="{StaticResource PresetBtn}"/>
                                <Button x:Name="BtnSearchStore" Content="Store only" ToolTip="Search only the Microsoft Store" Style="{StaticResource PresetBtn}"/>
                            </StackPanel>
                            <TextBox x:Name="TxtSearchApp" FontSize="14" Padding="4,5" Margin="4,2" ToolTip="Type an app name, e.g. chrome, vlc, spotify, then press Enter"/>
                        </DockPanel>
                        <DockPanel DockPanel.Dock="Top" Margin="0,4,0,0">
                            <TextBlock Text="Or browse popular apps:" FontSize="12" VerticalAlignment="Center" Margin="6,0,4,0"/>
                            <Button x:Name="BtnLoadPopular" ToolTip="Show well-known apps of this kind" DockPanel.Dock="Right" Content="Show" Style="{StaticResource PresetBtn}"/>
                            <ComboBox x:Name="CboPopularCategory" FontSize="12" Margin="4,2" VerticalContentAlignment="Center"/>
                        </DockPanel>
                        <TextBlock x:Name="TxtSearchStatus" DockPanel.Dock="Top" Text="Results appear below. Hold Ctrl to pick several."
                                   FontSize="12" Foreground="#C3CBD9" Margin="6,6,4,4" TextWrapping="Wrap"/>
                        <StackPanel DockPanel.Dock="Bottom">
                            <TextBox x:Name="TxtSearchNewCategoryName" FontSize="12" Padding="4" Margin="4,4" Visibility="Collapsed" ToolTip="Name for the new category"/>
                            <DockPanel>
                                <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
                                    <Button x:Name="BtnAddSearchSelected" ToolTip="Add the highlighted apps to your list, already ticked" Content="Add selected" Style="{StaticResource PresetBtn}" Background="#3E4F47" BorderBrush="#A3BE8C"/>
                                    <Button x:Name="BtnClearSearchResults" ToolTip="Clear these search results. Your app list is not affected." Content="Clear" Style="{StaticResource PresetBtn}"/>
                                </StackPanel>
                                <TextBlock Text="Add to:" FontSize="12" VerticalAlignment="Center" Margin="6,0,4,0"/>
                                <ComboBox x:Name="CboSearchCategory" ToolTip="The heading these apps will be listed under" FontSize="12" Margin="4,2" VerticalContentAlignment="Center"/>
                            </DockPanel>
                        </StackPanel>
                        <ListBox x:Name="LstSearchResults" Margin="4,2,4,6" SelectionMode="Extended"/>
                    </DockPanel>
                    <StackPanel Grid.Column="2">
                        <TextBlock Text="ADD BY ID OR LINK" Style="{StaticResource CategoryHeader}" Margin="4,0,0,6"/>
                        <TextBlock Text="Paste a GitHub project link and the installer in its latest release is found for you. You can also paste a winget ID, a Store ID, or a direct https link to an .exe or .msi file."
                                   FontSize="12" Foreground="#C3CBD9" Margin="4,0,4,8" TextWrapping="Wrap"/>
                        <TextBox x:Name="TxtCustomId" FontSize="13" Padding="4,5" Margin="4,2"
                                 ToolTip="GitHub project (e.g. https://github.com/ShareX/ShareX)&#x0a;winget ID (e.g. Spotify.Spotify)&#x0a;Store ID (e.g. 9NCBCSZSJRSB)&#x0a;Direct link (e.g. https://example.com/app.exe)"/>
                        <ComboBox x:Name="CboCustomType" ToolTip="Where the ID above comes from. Links are recognised automatically." FontSize="12" Margin="4,4" SelectedIndex="0">
                            <ComboBoxItem Content="winget"/>
                            <ComboBoxItem Content="Microsoft Store"/>
                            <ComboBoxItem Content="Direct Download"/>
                            <ComboBoxItem Content="GitHub project"/>
                        </ComboBox>
                        <TextBlock Text="Add to:" FontSize="12" Margin="6,4,0,2"/>
                        <ComboBox x:Name="CboCustomCategory" ToolTip="The heading this app will be listed under" FontSize="12" Margin="4,0"/>
                        <TextBox x:Name="TxtNewCategoryName" FontSize="12" Padding="4" Margin="4,4" Visibility="Collapsed" ToolTip="Name for the new category"/>
                        <Button x:Name="BtnAddCustom" ToolTip="Add this app to your list" Content="Add app" HorizontalAlignment="Left" Margin="4,8" Style="{StaticResource PresetBtn}" Background="#3E4F47" BorderBrush="#A3BE8C"/>
                    </StackPanel>
                </Grid>
                </DockPanel>
            </TabItem>

            <!-- TAB 3: OFFICE -->
            <TabItem>
                <TabItem.Header><TextBlock Text="Office setup" ToolTip="Choose which edition of Microsoft Office to install, and which of its apps"/></TabItem.Header>
                <ScrollViewer VerticalScrollBarVisibility="Auto">
                    <StackPanel Margin="24,14" MaxWidth="680" HorizontalAlignment="Left">
                        <TextBlock Text="Choose your edition of Microsoft Office and the apps you want, then press &quot;Add Office to my selection&quot;. You need your own Microsoft 365 subscription or Office licence." FontSize="13" Foreground="#C3CBD9" TextWrapping="Wrap" Margin="4,0,4,14"/>
                        <TextBlock Text="OFFICE EDITION" Style="{StaticResource CategoryHeader}" Margin="4,0,0,6"/>
                        <ComboBox x:Name="CboOfficeVersion" FontSize="13" Margin="4,0" Width="400" HorizontalAlignment="Left"/>
                        <TextBlock Text="APPS TO INCLUDE" Style="{StaticResource CategoryHeader}" Margin="4,16,0,6"/>
                        <UniformGrid Columns="3" Margin="4,0,4,4">
                            <CheckBox x:Name="ChkOfficeWord" Content="Word" IsChecked="True"/>
                            <CheckBox x:Name="ChkOfficeExcel" Content="Excel" IsChecked="True"/>
                            <CheckBox x:Name="ChkOfficePowerPoint" Content="PowerPoint" IsChecked="True"/>
                            <CheckBox x:Name="ChkOfficeOutlook" Content="Outlook"/>
                            <CheckBox x:Name="ChkOfficeOneNote" Content="OneNote"/>
                            <CheckBox x:Name="ChkOfficeAccess" Content="Access"/>
                            <CheckBox x:Name="ChkOfficePublisher" Content="Publisher"/>
                            <CheckBox x:Name="ChkOfficeTeams" Content="Teams"/>
                            <CheckBox x:Name="ChkOfficeOneDrive" Content="OneDrive"/>
                        </UniformGrid>
                        <WrapPanel>
                            <Button x:Name="BtnOfficeBasic" Content="Basic" Style="{StaticResource PresetBtn}" ToolTip="Word, Excel, PowerPoint"/>
                            <Button x:Name="BtnOfficeBusiness" Content="Business" Style="{StaticResource PresetBtn}" ToolTip="Word, Excel, PowerPoint, Outlook"/>
                            <Button x:Name="BtnOfficeStudent" Content="Student" Style="{StaticResource PresetBtn}" ToolTip="Word, Excel, PowerPoint, OneNote"/>
                            <Button x:Name="BtnOfficeFull" Content="All" ToolTip="Every Office app" Style="{StaticResource PresetBtn}"/>
                        </WrapPanel>
                        <TextBlock Text="OPTIONS" Style="{StaticResource CategoryHeader}" Margin="4,16,0,6"/>
                        <WrapPanel>
                            <ComboBox x:Name="CboOfficeArch" ToolTip="64-bit suits almost everyone" FontSize="13" Margin="4,2" Width="110" SelectedIndex="0">
                                <ComboBoxItem Content="64-bit"/>
                                <ComboBoxItem Content="32-bit"/>
                            </ComboBox>
                            <ComboBox x:Name="CboOfficeLanguage" FontSize="13" Margin="4,2" Width="220" SelectedIndex="0">
                                <ComboBoxItem Content="Match Windows language"/>
                                <ComboBoxItem Content="English - US"/>
                                <ComboBoxItem Content="English - UK"/>
                            </ComboBox>
                            <ComboBox x:Name="CboOfficeInstallMode" ToolTip="Leave this as it is unless you want to install Office without an internet connection" FontSize="13" Margin="4,2" Width="290" SelectedIndex="0">
                                <ComboBoxItem Content="Install from Microsoft CDN"/>
                                <ComboBoxItem Content="Download Office files for offline reuse"/>
                                <ComboBoxItem Content="Install from local Office cache"/>
                            </ComboBox>
                        </WrapPanel>
                        <TextBlock Text="Folder for offline files (only for the two offline options):" FontSize="12" Foreground="#C3CBD9" Margin="6,8,0,2"/>
                        <TextBox x:Name="TxtOfficeSourcePath" FontSize="13" Padding="4" Margin="4,0" Text=""/>
                        <CheckBox x:Name="ChkOfficeRemoveMSI" ToolTip="Uninstalls older Office versions, such as Office 2016 installed from a disc, while installing the new one" Content="Remove old MSI Office versions if found" Margin="6,10,0,0" IsChecked="True"/>
                        <CheckBox x:Name="ChkOfficeQuiet" Content="Hide the Office setup window" Margin="6,4,0,0"/>
                        <TextBlock x:Name="TxtOfficeStatus" FontSize="12" Foreground="#C3CBD9" Margin="6,12,4,8" TextWrapping="Wrap"/>
                        <WrapPanel>
                            <Button x:Name="BtnOfficeAdd" ToolTip="Tick Office in the app list with these choices" Content="Add Office to my selection" Style="{StaticResource PresetBtn}" Background="#3E4F47" BorderBrush="#A3BE8C"/>
                            <Button x:Name="BtnOfficePreviewXml" ToolTip="For advanced users: see the setup file that will be given to Microsoft's installer" Content="Preview XML" Style="{StaticResource PresetBtn}"/>
                            <Button x:Name="BtnOfficeSaveXml" ToolTip="For advanced users: save that setup file" Content="Save XML..." Style="{StaticResource PresetBtn}"/>
                        </WrapPanel>
                    </StackPanel>
                </ScrollViewer>
            </TabItem>
        </TabControl>

        <!-- ===== PROGRESS OVERLAY (hidden until install) ===== -->
        <Grid x:Name="ProgressOverlay" Grid.Row="1" Background="#2E3440"
              Visibility="Collapsed">
            <ScrollViewer VerticalScrollBarVisibility="Auto">
                <StackPanel Margin="30,20">
                    <TextBlock x:Name="TxtProgressTitle" Text="INSTALLING" FontSize="18"
                               FontWeight="Bold" Foreground="#88C0D0" Margin="0,0,0,8"/>
                    <TextBlock x:Name="TxtProgressSub" FontSize="12" Foreground="#C3CBD9"
                               Margin="0,0,0,16" Text="You can keep using your PC while this runs."/>
                    <ProgressBar x:Name="ProgressMain" Margin="0,0,0,16" Height="12"
                                 Foreground="#88C0D0" Background="#434C5E" BorderThickness="0"/>
                    <TextBlock x:Name="TxtProgressLabel" FontSize="13" Foreground="#ECEFF4"
                               Margin="0,0,0,6" Text="Preparing..."/>
                    <Button x:Name="BtnStopInstall" Content="Stop after this app" HorizontalAlignment="Left" Margin="0,0,0,10" Style="{StaticResource PresetBtn}"
                            ToolTip="Finishes the current app, then skips the rest"/>
                    <StackPanel x:Name="StatusPanel">
                        <!-- Status rows appear here -->
                    </StackPanel>
                    <Separator Margin="0,16,0,10" Background="#434C5E"/>
                    <TextBlock x:Name="TxtInstallSummary" FontSize="12" Foreground="#C3CBD9" TextWrapping="Wrap" Margin="0,0,0,8"/>
                    <WrapPanel x:Name="PanelCompletionActions" Visibility="Collapsed">
                        <Button x:Name="BtnRetryFailed" Content="Retry failed or skipped" Style="{StaticResource PresetBtn}" Background="#544D45" BorderBrush="#EBCB8B"/>
                        <Button x:Name="BtnExportLog" Content="Export Log" Width="96" Style="{StaticResource PresetBtn}"/>
                        <Button x:Name="BtnBackToSelection" Content="Back to Selection" Width="126" Style="{StaticResource PresetBtn}"/>
                        <Button x:Name="BtnCloseApp" Content="Close App" Width="92" Style="{StaticResource PresetBtn}" Background="#3E4F47" BorderBrush="#A3BE8C"/>
                    </WrapPanel>
                </StackPanel>
            </ScrollViewer>
        </Grid>

        <!-- ===== BOTTOM BAR ===== -->
        <Border Grid.Row="2" Background="#272C36" BorderBrush="#434C5E"
                BorderThickness="0,1,0,0" Padding="20,12">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <TextBlock x:Name="TxtBottomStatus" FontSize="12" Foreground="#AEB7C7"
                           VerticalAlignment="Center"
                           Text="Ready"/>
                <Button x:Name="BtnInstall" ToolTip="Shows what will be installed and asks before starting" Grid.Column="1" Content="Install Selected"
                        Style="{StaticResource PrimaryBtn}" IsEnabled="True"/>
            </Grid>
        </Border>
    </Grid>
</Window>
'@

# ====================================================================
# PARSE XAML & FIND CONTROLS
# ====================================================================
# Colours: Nord blue, or the colourful Aurora theme chosen on PC Toolkit's first screen.
$themeFile = Join-Path (Split-Path -Parent $script:ScriptDir) "theme.txt"
$script:Aurora = (Test-Path -LiteralPath $themeFile) -and "$(Get-Content -LiteralPath $themeFile -TotalCount 1)".Trim() -eq "aurora"
$script:Accent = "#88C0D0"
$script:AuroraColours = "#E6929A", "#E3A48E", "#EBCB8B", "#A3BE8C", "#CDA9C7"
if ($script:Aurora) {
    $script:Accent = "#CDA9C7"
    # accent, accent under the mouse, accent when disabled, selected row
    $xaml = $xaml.Replace("#88C0D0", $script:Accent).Replace("#9BCEDC", "#DBC0D6").Replace("#4A6572", "#66586B").Replace("#3F5B73", "#5F4F69")
}
$reader  = [System.Xml.XmlNodeReader]::new([xml]$xaml)
$window  = [Windows.Markup.XamlReader]::Load($reader)
if ($script:Aurora) { $window.FindName("AuroraRibbon").Visibility = "Visible" }

# Dark title bar to match the window (older versions of Windows ignore this).
$window.Add_SourceInitialized({
    try {
        Add-Type -Namespace AppInstaller -Name Dwm -MemberDefinition '[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr h, int attribute, ref int value, int size);'
        $on = 1
        [void][AppInstaller.Dwm]::DwmSetWindowAttribute([Windows.Interop.WindowInteropHelper]::new($window).Handle, 20, [ref]$on, 4)
    } catch { }
})

# Sidebar
$btnFull         = $window.FindName("BtnFull")
$btnMinimal      = $window.FindName("BtnMinimal")
$btnClear        = $window.FindName("BtnClear")
$btnUpdates      = $window.FindName("BtnUpdates")
$txtFilter       = $window.FindName("TxtFilter")
$chkHideInstalled = $window.FindName("ChkHideInstalled")
$txtSystemStatus = $window.FindName("TxtSystemStatus")

# Online search
$txtSearchApp       = $window.FindName("TxtSearchApp")
$btnSearchWinget    = $window.FindName("BtnSearchWinget")
$btnSearchStore     = $window.FindName("BtnSearchStore")
$btnSearchBoth      = $window.FindName("BtnSearchBoth")
$txtSearchStatus    = $window.FindName("TxtSearchStatus")
$lstSearchResults   = $window.FindName("LstSearchResults")
$btnAddSearchSelected = $window.FindName("BtnAddSearchSelected")
$btnClearSearchResults = $window.FindName("BtnClearSearchResults")
$cboSearchCategory      = $window.FindName("CboSearchCategory")
$txtSearchNewCategoryName = $window.FindName("TxtSearchNewCategoryName")

# Office wizard controls
$cboOfficeVersion     = $window.FindName("CboOfficeVersion")
$chkOfficeWord        = $window.FindName("ChkOfficeWord")
$chkOfficeExcel       = $window.FindName("ChkOfficeExcel")
$chkOfficePowerPoint  = $window.FindName("ChkOfficePowerPoint")
$chkOfficeOutlook     = $window.FindName("ChkOfficeOutlook")
$chkOfficeOneNote     = $window.FindName("ChkOfficeOneNote")
$chkOfficeAccess      = $window.FindName("ChkOfficeAccess")
$chkOfficePublisher   = $window.FindName("ChkOfficePublisher")
$chkOfficeTeams       = $window.FindName("ChkOfficeTeams")
$chkOfficeOneDrive    = $window.FindName("ChkOfficeOneDrive")
$btnOfficeBasic       = $window.FindName("BtnOfficeBasic")
$btnOfficeBusiness    = $window.FindName("BtnOfficeBusiness")
$btnOfficeStudent     = $window.FindName("BtnOfficeStudent")
$btnOfficeFull        = $window.FindName("BtnOfficeFull")
$cboOfficeArch        = $window.FindName("CboOfficeArch")
$cboOfficeLanguage    = $window.FindName("CboOfficeLanguage")
$cboOfficeInstallMode = $window.FindName("CboOfficeInstallMode")
$txtOfficeSourcePath  = $window.FindName("TxtOfficeSourcePath")
$chkOfficeRemoveMSI   = $window.FindName("ChkOfficeRemoveMSI")
$chkOfficeQuiet       = $window.FindName("ChkOfficeQuiet")
$txtOfficeStatus      = $window.FindName("TxtOfficeStatus")
$btnOfficePreviewXml  = $window.FindName("BtnOfficePreviewXml")
$btnOfficeSaveXml     = $window.FindName("BtnOfficeSaveXml")
$btnOfficeAdd         = $window.FindName("BtnOfficeAdd")

# Popular apps
$cboPopularCategory = $window.FindName("CboPopularCategory")
$btnLoadPopular     = $window.FindName("BtnLoadPopular")

# Custom app input
$txtCustomId     = $window.FindName("TxtCustomId")
$cboCustomType   = $window.FindName("CboCustomType")
$cboCustomCategory = $window.FindName("CboCustomCategory")
$txtNewCategoryName = $window.FindName("TxtNewCategoryName")
$btnAddCustom    = $window.FindName("BtnAddCustom")

# Import / export
$btnExportAppList = $window.FindName("BtnExportAppList")
$btnImportAppList = $window.FindName("BtnImportAppList")

# Main checklist
$categoryPanel   = $window.FindName("CategoryPanel")
$window.Height   = [math]::Min(860, [Windows.SystemParameters]::WorkArea.Height - 20)   # fit smaller screens

# Progress overlay
$progressOverlay  = $window.FindName("ProgressOverlay")
$progressMain     = $window.FindName("ProgressMain")
$txtProgressLabel = $window.FindName("TxtProgressLabel")
$txtProgressSub   = $window.FindName("TxtProgressSub")
$statusPanel      = $window.FindName("StatusPanel")
$txtProgressTitle = $window.FindName("TxtProgressTitle")
$btnStopInstall   = $window.FindName("BtnStopInstall")
$txtInstallSummary = $window.FindName("TxtInstallSummary")
$panelCompletionActions = $window.FindName("PanelCompletionActions")
$btnRetryFailed = $window.FindName("BtnRetryFailed")
$btnExportLog = $window.FindName("BtnExportLog")
$btnBackToSelection = $window.FindName("BtnBackToSelection")
$btnCloseApp = $window.FindName("BtnCloseApp")

# Bottom bar
$btnInstall      = $window.FindName("BtnInstall")
$txtBottomStatus = $window.FindName("TxtBottomStatus")

# ====================================================================
# DYNAMIC UI: Build predefined category sections
# ====================================================================
$AllCheckboxes = @{}   # Key = AppId, Value = CheckBox control

# We'll track the custom section separately
$script:CustomAppsPanel    = $null
$script:CustomCheckboxes   = @{}   # Key = AppId, Value = row container (StackPanel with CB + remove btn)
$script:SearchResults      = @()   # Last app-search result set

# What winget reports as installed: AppId -> @{ Version; Available }
$script:InstalledApps = @{}
# Listed apps that are not installed, but have another edition that is: AppId -> names
$script:OtherEditions = @{}
# Apps unticked only because they are installed. They still count as chosen when the
# selection is saved, so the same list works on a new PC.
$script:AutoUnticked  = @{}
$script:CheckingInstalled = $false

function Set-AppLabel {
    param($CheckBox)
    $app = $CheckBox.Tag
    $label = [Windows.Controls.TextBlock]::new()
    $label.TextTrimming = "CharacterEllipsis"
    $title = if ($app.Title) { $app.Title } else { $app.Name }
    $label.Inlines.Add([Windows.Documents.Run]::new([string]$title))
    $state = $script:InstalledApps[$app.Id]
    if ($state) {
        $badge = [Windows.Documents.Run]::new()
        $badge.FontSize = 11
        if ($state.Available) {
            $badge.Text = "   update to $($state.Available)"
            $badge.Foreground = "#EBCB8B"
        } else {
            $badge.Text = "   installed"
            if ($state.Products -and ($state.Products -split ",") -notcontains $script:OfficeSettings.ProductId) { $badge.Text = "   you have another edition" }
            $badge.Foreground = "#A3BE8C"
        }
        $label.Inlines.Add($badge)
    } elseif ($script:OtherEditions.ContainsKey($app.Id)) {
        $badge = [Windows.Documents.Run]::new("   you have $($script:OtherEditions[$app.Id] -join ', ')")
        $badge.FontSize = 11
        $badge.Foreground = $script:Accent
        $label.Inlines.Add($badge)
    }
    if ($app.Type -eq "github" -and $AllCheckboxes.ContainsKey($app.Id)) {
        $CheckBox.ToolTip = "$($app.Desc)`nInstalled from its GitHub page: github.com/$($app.Id)"
    }
    if ($AllCheckboxes.ContainsKey($app.Id) -and $app.Type -eq "winget") {
        $CheckBox.ToolTip = if ($script:OtherEditions.ContainsKey($app.Id)) {
            "Already on this PC: $($script:OtherEditions[$app.Id] -join ', ').`nTicking this also installs the standard edition of $($app.Name)."
        } else { $app.Desc }
    }
    $tile = [Windows.Controls.StackPanel]::new()
    $tile.AddChild($label)
    if ($app.Desc) {
        $about = [Windows.Controls.TextBlock]::new()
        $about.Text = $app.Desc
        $about.FontSize = 11.5
        $about.Foreground = "#AEB7C7"
        $about.TextTrimming = "CharacterEllipsis"
        $tile.AddChild($about)
    }
    $CheckBox.Content = $tile
}

function Get-AllAppCheckBoxes {
    foreach ($cb in $AllCheckboxes.Values) { $cb }
    foreach ($entry in $script:CustomCheckboxes.Values) { $entry.CheckBox }
}

# Ticks or unticks an app, but leaves installed apps unticked.
function Set-AppTick {
    param($CheckBox, [bool]$Wanted)
    $id = $CheckBox.Tag.Id
    $script:AutoUnticked.Remove($id)
    if ($Wanted -and $script:InstalledApps.ContainsKey($id)) {
        $script:AutoUnticked[$id] = $true
        $Wanted = $false
    }
    $CheckBox.IsChecked = $Wanted
}

# Applies the Find box and "Hide installed", and hides categories with nothing to show.
function Update-ChecklistView {
    $filter = $txtFilter.Text.Trim()
    $hideInstalled = ($chkHideInstalled.IsChecked -eq $true)
    foreach ($cb in Get-AllAppCheckBoxes) {
        $app = $cb.Tag
        $show = ($filter -eq "" -or "$($app.Name) $($app.Desc)".IndexOf($filter, [StringComparison]::OrdinalIgnoreCase) -ge 0)
        if ($hideInstalled -and $script:InstalledApps.ContainsKey($app.Id)) { $show = $false }
        $element = if ($script:CustomCheckboxes.ContainsKey($app.Id)) { $script:CustomCheckboxes[$app.Id].Row } else { $cb }
        $element.Visibility = if ($show) { "Visible" } else { "Collapsed" }
    }
    foreach ($panel in $script:CategoryPanels.Values) {
        $visible = @($panel.Children | Where-Object { $_.Visibility -eq "Visible" }).Count -gt 0
        $panel.Tag.Visibility = if ($visible) { "Visible" } else { "Collapsed" }
    }
}

# Reads "winget list" output. Only IDs in $Ids are looked for.
function ConvertFrom-WingetList {
    param([string]$Text, [string[]]$Ids)
    $found = @{}
    $lines = $Text -split "`r?`n"
    foreach ($id in $Ids) {
        $pattern = "\s" + [regex]::Escape($id) + "\s+(?<v>(?:[<>] )?\S+)(?:\s+(?<a>\S+))?\s+(?:winget|msstore)\s*$"
        foreach ($line in $lines) {
            $m = [regex]::Match($line, $pattern, "IgnoreCase")
            if ($m.Success) { $found[$id] = @{ Version = $m.Groups["v"].Value; Available = $m.Groups["a"].Value }; break }
        }
    }
    return $found
}

# Editions whose winget ID does not start with the ID of the app they belong to.
$script:RelatedIds = @{ "Brave.Brave" = "Brave.BraveOrigin" }

# Looks for relatives of listed apps that were not found under their own ID.
# Another language of the same app (Mozilla.Firefox.en-GB) counts as installed and is added to $Found.
# Other editions (Brave Beta) are returned as: listed ID -> names.
function Find-OtherEditions {
    param([string]$Text, [string[]]$Ids, [hashtable]$Found)
    $others = @{}
    $lines = $Text -split "`r?`n"
    foreach ($id in $Ids) {
        if ($Found.ContainsKey($id)) { continue }
        $stem = [regex]::Escape($id) + "\.[\w.+-]+"
        if ($script:RelatedIds.ContainsKey($id)) { $stem += "|" + [regex]::Escape($script:RelatedIds[$id]) + "(?:\.[\w.+-]+)?" }
        $names = @()
        foreach ($line in $lines) {
            $m = [regex]::Match($line, "^(?<n>.+?)\s+(?<id>$stem)\s+(?<v>(?:[<>] )?\S+)(?:\s+(?<a>\S+))?\s+winget\s*$")
            if (-not $m.Success) { continue }
            $actualId = $m.Groups["id"].Value
            if ($actualId -cmatch ("^" + [regex]::Escape($id) + "\.[a-z]{2,3}(-[A-Za-z]+)*$")) {
                $Found[$id] = @{ Version = $m.Groups["v"].Value; Available = $m.Groups["a"].Value; ActualId = $actualId }
                $names = @()
                break
            }
            # Some names end in details such as "(x64 en-US)".
            $names += ($m.Groups["n"].Value -replace "\s*\([^)]*\)\s*$", "").Trim()
        }
        if ($names.Count) { $others[$id] = @($names | Select-Object -Unique) }
    }
    return $others
}

# Finds out which listed apps are already on this PC, then unticks and labels them.
function Update-InstalledState {
    if ($script:CheckingInstalled -or $script:ProgressData.Running) { return }
    $script:CheckingInstalled = $true
    try {
        $txtBottomStatus.Text = "Checking which apps you already have..."
        $found = @{}
        $others = @{}
        $ok = $false
        if (Test-WingetAvailable) {
            $result = Invoke-ExternalCommandCapture -FilePath "winget.exe" -Arguments @("list", "--accept-source-agreements", "--disable-interactivity") -TimeoutSeconds 60
            if ($result.ExitCode -eq 0) {
                $ok = $true
                $ids = @(Get-AllAppCheckBoxes | Where-Object { $_.Tag.Type -in @("winget", "store") } | ForEach-Object { $_.Tag.Id })
                $found = ConvertFrom-WingetList -Text $result.Output -Ids $ids
                $wingetIds = @(Get-AllAppCheckBoxes | Where-Object { $_.Tag.Type -eq "winget" } | ForEach-Object { $_.Tag.Id })
                $others = Find-OtherEditions -Text $result.Output -Ids $wingetIds -Found $found
            }
        }
        $office = Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Office\ClickToRun\Configuration" -ErrorAction SilentlyContinue
        if ($office -and $office.ProductReleaseIds) { $found["OfficeCustom"] = @{ Version = [string]$office.VersionToReport; Available = ""; Products = [string]$office.ProductReleaseIds } }
        $viewer = Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows Photo Viewer\Capabilities\FileAssociations" -ErrorAction SilentlyContinue
        if ($viewer -and $viewer.".jpg" -and $viewer.".png") { $found["PhotoViewer"] = @{ Version = ""; Available = "" } }
        # Some apps can also be installed outside winget, so look in the list of installed programs too.
        $programs = @(Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*", "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*", "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue)
        $otherNames = @{ "SafeInCloud" = "^Safe ?In ?Cloud"; "9PJS1Q8KH61S" = "^Cue$" }
        foreach ($cb in Get-AllAppCheckBoxes) {
            if ($cb.Tag.Portable) {
                if (Test-Path -LiteralPath (Get-PortableAppPath $cb.Tag.Name)) { $found[$cb.Tag.Id] = @{ Version = ""; Available = "" } }
            } elseif ($cb.Tag.Type -eq "github") {
                $otherNames[$cb.Tag.Id] = "^(" + [regex]::Escape(($cb.Tag.Id -split "/")[1]) + "|" + [regex]::Escape($cb.Tag.Name) + ")(\s+v?\d.*)?$"
            }
        }
        foreach ($id in @($otherNames.Keys)) {
            if ($found.ContainsKey($id)) { continue }
            $program = $programs | Where-Object { $_.DisplayName -match $otherNames[$id] } | Select-Object -First 1
            if ($program) { $found[$id] = @{ Version = [string]$program.DisplayVersion; Available = "" } }
        }

        # An install may have been started while winget was being read.
        if ($script:ProgressData.Running) { return }
        $script:InstalledApps = $found
        $script:OtherEditions = $others
        foreach ($cb in @(Get-AllAppCheckBoxes)) {
            $wanted = ($cb.IsChecked -eq $true -or $script:AutoUnticked.ContainsKey($cb.Tag.Id))
            Set-AppTick $cb $wanted
            Set-AppLabel $cb
        }
        $updates = @($found.Values | Where-Object { $_.Available }).Count
        $btnUpdates.Content = "Updates ($updates)"
        $btnUpdates.IsEnabled = ($updates -gt 0)
        UpdateSelectedCount
        Update-ChecklistView
        $txtBottomStatus.Text = if ($ok) { "$($found.Count) apps in this list are already installed, $updates with updates available." } else { "Could not check for installed apps through winget." }
    } catch {
        $txtBottomStatus.Text = "Could not check for installed apps: $($_.Exception.Message)"
    } finally {
        $script:CheckingInstalled = $false
    }
}

# A little of one colour mixed into another.
function Get-MixedColour {
    param([string]$Colour, [string]$Into, [double]$Amount)
    $a = [Windows.Media.ColorConverter]::ConvertFromString($Colour)
    $b = [Windows.Media.ColorConverter]::ConvertFromString($Into)
    return "#{0:X2}{1:X2}{2:X2}" -f [int]($a.R * $Amount + $b.R * (1 - $Amount)), [int]($a.G * $Amount + $b.G * (1 - $Amount)), [int]($a.B * $Amount + $b.B * (1 - $Amount))
}

# Adds an empty group to the checklist: a card with a heading, and columns that fill the width.
# Returns the panel for the apps. Its Tag is the card, so the whole group can be hidden or removed.
function Add-CategoryCard {
    param([string]$Name)
    $header = [Windows.Controls.TextBlock]::new()
    $header.Text = $Name
    $header.Style = $window.Resources["CategoryHeader"]
    $header.Margin = [Windows.Thickness]::new(0, 0, 0, 6)

    $panel = [Windows.Controls.Primitives.UniformGrid]::new()
    $panel.Columns = 3
    $panel.Add_SizeChanged({
        param($sender, $e)
        $columns = [math]::Max(1, [math]::Floor($sender.ActualWidth / 290))
        if ($sender.Columns -ne $columns) { $sender.Columns = $columns }
    })

    $stack = [Windows.Controls.StackPanel]::new()
    $stack.AddChild($header)
    $stack.AddChild($panel)
    $card = [Windows.Controls.Border]::new()
    $card.Background = "#3B4252"
    $card.BorderBrush = "#434C5E"
    if ($script:Aurora) {
        $own = $script:AuroraColours[$script:CategoryPanels.Count % $script:AuroraColours.Count]
        $header.Foreground = $own
        $card.Background = Get-MixedColour $own "#3B4252" 0.07
        $card.BorderBrush = Get-MixedColour $own "#3B4252" 0.4
        $panel.Resources["GroupColour"] = [Windows.Media.BrushConverter]::new().ConvertFromString($own)
    }
    $card.BorderThickness = [Windows.Thickness]::new(1)
    $card.CornerRadius = [Windows.CornerRadius]::new(8)
    $card.Padding = [Windows.Thickness]::new(16, 12, 8, 8)
    $card.Margin = [Windows.Thickness]::new(0, 12, 0, 0)
    $card.Child = $stack

    $panel.Tag = $card
    $categoryPanel.AddChild($card)
    $script:CategoryPanels[$Name] = $panel
    return $panel
}

function Build-PredefinedChecklist {
    foreach ($catName in $AppCategories.Keys) {
        $container = Add-CategoryCard -Name $catName

        foreach ($app in $AppCategories[$catName]) {
            $cb = [Windows.Controls.CheckBox]::new()
            if ($script:Aurora) { $cb.SetResourceReference([Windows.Controls.Control]::BorderBrushProperty, "GroupColour") }
            $cb.Tag     = $app
            Set-AppLabel $cb
            $cb.IsChecked = $false   # nothing is chosen until the user chooses it
            $cb.Margin = [Windows.Thickness]::new(0, 5, 12, 5)
            $cb.Add_Checked({ UpdateSelectedCount })
            $cb.Add_Unchecked({ UpdateSelectedCount })
            $cb.Add_Click({ param($sender, $e) $script:AutoUnticked.Remove($sender.Tag.Id) })
            $container.AddChild($cb)
            $AllCheckboxes[$app.Id] = $cb
        }

    }

    # Apps the user adds go here unless they choose another category. Hidden while empty.
    $script:CustomAppsPanel = Add-CategoryCard -Name "Custom Apps"
}

# ====================================================================
# CATEGORY MANAGEMENT FUNCTIONS
# ====================================================================

function Get-AllCategoryNames {
    # Returns all available category names: predefined + user-created + "Custom Apps"
    $names = @()
    foreach ($catName in $AppCategories.Keys) { $names += $catName }
    $names += "Custom Apps"
    foreach ($catName in $script:UserCategories.Keys) { $names += $catName }
    return $names
}

function Initialize-CustomCategoryDropdown {
    $cboCustomCategory.Items.Clear()
    foreach ($catName in Get-AllCategoryNames) {
        [void]$cboCustomCategory.Items.Add($catName)
    }
    [void]$cboCustomCategory.Items.Add("Create New...")
    # Default to "Custom Apps" (the existing flat section) for backward compatibility
    $customAppsIndex = $cboCustomCategory.Items.IndexOf("Custom Apps")
    if ($customAppsIndex -ge 0) {
        $cboCustomCategory.SelectedIndex = $customAppsIndex
    } else {
        $cboCustomCategory.SelectedIndex = 0
    }
}

function Refresh-CustomCategoryDropdown {
    $previousSelection = ""
    if ($cboCustomCategory.SelectedItem) {
        $previousSelection = [string]$cboCustomCategory.SelectedItem
    }
    $cboCustomCategory.Items.Clear()
    foreach ($catName in Get-AllCategoryNames) {
        [void]$cboCustomCategory.Items.Add($catName)
    }
    [void]$cboCustomCategory.Items.Add("Create New...")
    # Restore previous selection if it still exists
    if ($previousSelection) {
        $idx = $cboCustomCategory.Items.IndexOf($previousSelection)
        if ($idx -ge 0) {
            $cboCustomCategory.SelectedIndex = $idx
        } else {
            $cboCustomCategory.SelectedIndex = 0
        }
    } else {
        $cboCustomCategory.SelectedIndex = 0
    }
    # Keep the search category dropdown in sync
    Refresh-SearchCategoryDropdown
}

function Add-UserCategory {
    param(
        [Parameter(Mandatory=$true)][string]$CategoryName
    )
    $name = $CategoryName.Trim()
    if ($name -eq "" -or $name -eq "Create New...") { return $false }

    # Check for duplicates against predefined categories
    if ($AppCategories.Contains($name)) {
        [Windows.MessageBox]::Show("A predefined category named '$name' already exists. Choose a different name.", "Duplicate Category", "OK", "Warning") | Out-Null
        return $false
    }

    # Check for duplicates against existing user categories
    if ($script:UserCategories.Contains($name)) {
        # Already exists, just return success (no-op)
        return $true
    }

    # Check for duplicate against "Custom Apps"
    if ($name -eq "Custom Apps") {
        [Windows.MessageBox]::Show("'Custom Apps' is a reserved category name. Choose a different name.", "Reserved Name", "OK", "Warning") | Out-Null
        return $false
    }

    # Create the user category in the data model
    $script:UserCategories[$name] = [System.Collections.ArrayList]::new()

    [void](Add-CategoryCard -Name $name)

    # Refresh the dropdown to include the new category
    Refresh-CustomCategoryDropdown

    return $true
}

function Update-NewCategoryFieldVisibility {
    if (-not $cboCustomCategory.SelectedItem) { return }
    $selected = [string]$cboCustomCategory.SelectedItem
    if ($selected -eq "Create New...") {
        $txtNewCategoryName.Visibility = "Visible"
    } else {
        $txtNewCategoryName.Visibility = "Collapsed"
        $txtNewCategoryName.Text = ""
    }
}

function Update-SearchNewCategoryFieldVisibility {
    if (-not $cboSearchCategory.SelectedItem) { return }
    $selected = [string]$cboSearchCategory.SelectedItem
    if ($selected -eq "Create New...") {
        $txtSearchNewCategoryName.Visibility = "Visible"
    } else {
        $txtSearchNewCategoryName.Visibility = "Collapsed"
        $txtSearchNewCategoryName.Text = ""
    }
}

function Initialize-SearchCategoryDropdown {
    $cboSearchCategory.Items.Clear()
    foreach ($catName in Get-AllCategoryNames) {
        [void]$cboSearchCategory.Items.Add($catName)
    }
    [void]$cboSearchCategory.Items.Add("Create New...")
    $customAppsIndex = $cboSearchCategory.Items.IndexOf("Custom Apps")
    if ($customAppsIndex -ge 0) {
        $cboSearchCategory.SelectedIndex = $customAppsIndex
    } else {
        $cboSearchCategory.SelectedIndex = 0
    }
}

function Refresh-SearchCategoryDropdown {
    $previousSelection = ""
    if ($cboSearchCategory.SelectedItem) {
        $previousSelection = [string]$cboSearchCategory.SelectedItem
    }
    $cboSearchCategory.Items.Clear()
    foreach ($catName in Get-AllCategoryNames) {
        [void]$cboSearchCategory.Items.Add($catName)
    }
    [void]$cboSearchCategory.Items.Add("Create New...")
    if ($previousSelection) {
        $idx = $cboSearchCategory.Items.IndexOf($previousSelection)
        if ($idx -ge 0) {
            $cboSearchCategory.SelectedIndex = $idx
        } else {
            $cboSearchCategory.SelectedIndex = 0
        }
    } else {
        $cboSearchCategory.SelectedIndex = 0
    }
}

function UpdateSelectedCount {
    $count = 0
    foreach ($cb in $AllCheckboxes.Values) {
        if ($cb.IsChecked -eq $true) { $count++ }
    }
    foreach ($row in $script:CustomCheckboxes.Values) {
        if ($row.CheckBox.IsChecked -eq $true) { $count++ }
    }
    if ($script:ProgressData.Running) {
        $btnInstall.Content = "Installing..."
    } elseif ($script:InstallCompleted -and -not $script:InstallHadFailures) {
        $btnInstall.Content = "Close App"
    } elseif ($script:InstallCompleted -and $script:InstallHadFailures) {
        $btnInstall.Content = "Review Failed Items"
    } elseif ($count -eq 0) {
        $btnInstall.Content = "Select Apps to Continue"
    } else {
        $btnInstall.Content = "Install $count Selected"
    }
}

# ====================================================================
# POPULAR APPS, CUSTOM APP ADD/REMOVE, IMPORT/EXPORT HELPERS
# ====================================================================

function Normalize-AppType {
    param([string]$Type)
    if (-not $Type) { return "winget" }
    switch -Regex ($Type.Trim().ToLowerInvariant()) {
        "^store$|^msstore$|microsoft" { return "store" }
        "^direct|url|download"          { return "direct" }
        "^github"                       { return "github" }
        default                         { return "winget" }
    }
}

function Get-AppDisplayType {
    param([string]$Type)
    switch (Normalize-AppType $Type) {
        "store"  { return "Microsoft Store" }
        "direct" { return "Direct Download" }
        "github" { return "GitHub project" }
        default  { return "Winget" }
    }
}


function Initialize-SystemStatus {
    try {
        $internet = [System.Net.NetworkInformation.NetworkInterface]::GetIsNetworkAvailable()
    } catch { $internet = $false }
    $winget = Test-WingetAvailable
    $adminText = if ($isAdmin) { "Admin: Yes" } else { "Admin: No" }
    $netText = if ($internet) { "Internet: Online" } else { "Internet: Offline" }
    $wingetText = if ($winget) { "Winget: Available" } else { "Winget: Missing" }
    $txtSystemStatus.Text = "$adminText  |  $netText  |  $wingetText"
}

function Initialize-PopularCategories {
    $cboPopularCategory.Items.Clear()
    foreach ($catName in $PopularAppCatalog.Keys) {
        [void]$cboPopularCategory.Items.Add($catName)
    }
    if ($cboPopularCategory.Items.Count -gt 0) {
        $cboPopularCategory.SelectedIndex = 0
    }
}


function Get-ComboItemText {
    param($Combo)
    if (-not $Combo -or -not $Combo.SelectedItem) { return "" }
    if ($Combo.SelectedItem.Content) { return [string]$Combo.SelectedItem.Content }
    return [string]$Combo.SelectedItem
}

function Initialize-OfficeWizard {
    $cboOfficeVersion.Items.Clear()
    foreach ($name in $OfficeProducts.Keys) { [void]$cboOfficeVersion.Items.Add($name) }
    $defaultIndex = 0
    for ($i = 0; $i -lt $cboOfficeVersion.Items.Count; $i++) {
        if ([string]$cboOfficeVersion.Items[$i] -eq $script:OfficeSettings.ProductDisplayName) { $defaultIndex = $i; break }
    }
    $cboOfficeVersion.SelectedIndex = $defaultIndex
    Set-OfficeSelectedApps -Apps $script:OfficeSettings.IncludeApps
    Update-OfficeStatusAndCheckbox
}

function Get-OfficeSelectedAppsFromUi {
    $items = @()
    if ($chkOfficeWord.IsChecked -eq $true)       { $items += "Word" }
    if ($chkOfficeExcel.IsChecked -eq $true)      { $items += "Excel" }
    if ($chkOfficePowerPoint.IsChecked -eq $true) { $items += "PowerPoint" }
    if ($chkOfficeOutlook.IsChecked -eq $true)    { $items += "Outlook" }
    if ($chkOfficeOneNote.IsChecked -eq $true)    { $items += "OneNote" }
    if ($chkOfficeAccess.IsChecked -eq $true)     { $items += "Access" }
    if ($chkOfficePublisher.IsChecked -eq $true)  { $items += "Publisher" }
    if ($chkOfficeTeams.IsChecked -eq $true)      { $items += "Teams" }
    if ($chkOfficeOneDrive.IsChecked -eq $true)   { $items += "OneDrive" }
    return $items
}

function Set-OfficeSelectedApps {
    param([string[]]$Apps)
    $set = @{}
    foreach ($a in @($Apps)) { $set[$a] = $true }
    $chkOfficeWord.IsChecked       = $set.ContainsKey("Word")
    $chkOfficeExcel.IsChecked      = $set.ContainsKey("Excel")
    $chkOfficePowerPoint.IsChecked = $set.ContainsKey("PowerPoint")
    $chkOfficeOutlook.IsChecked    = $set.ContainsKey("Outlook")
    $chkOfficeOneNote.IsChecked    = $set.ContainsKey("OneNote")
    $chkOfficeAccess.IsChecked     = $set.ContainsKey("Access")
    $chkOfficePublisher.IsChecked  = $set.ContainsKey("Publisher")
    $chkOfficeTeams.IsChecked      = $set.ContainsKey("Teams")
    $chkOfficeOneDrive.IsChecked   = $set.ContainsKey("OneDrive")
    Update-OfficeStatusAndCheckbox
}

function Update-OfficeSettingsFromUi {
    $productName = [string]$cboOfficeVersion.SelectedItem
    if (-not $productName -or -not $OfficeProducts.Contains($productName)) {
        $productName = "Microsoft 365 Family / Personal"
    }
    $product = $OfficeProducts[$productName]
    $languageText = Get-ComboItemText $cboOfficeLanguage
    $language = switch ($languageText) {
        "English - US" { "en-us" }
        "English - UK" { "en-gb" }
        default        { "MatchOS" }
    }
    $archText = Get-ComboItemText $cboOfficeArch
    $arch = if ($archText -match "32") { "32" } else { "64" }
    $displayLevel = if ($chkOfficeQuiet.IsChecked -eq $true) { "None" } else { "Full" }

    $script:OfficeSettings.ProductDisplayName = $productName
    $script:OfficeSettings.ProductId          = $product.ProductId
    $script:OfficeSettings.Channel            = $product.Channel
    $script:OfficeSettings.Architecture       = $arch
    $script:OfficeSettings.Language           = $language
    $script:OfficeSettings.IncludeApps        = @(Get-OfficeSelectedAppsFromUi)
    $script:OfficeSettings.InstallMode        = Get-ComboItemText $cboOfficeInstallMode
    $script:OfficeSettings.LocalSourcePath    = $txtOfficeSourcePath.Text.Trim()
    $script:OfficeSettings.RemoveMSI          = [bool]$chkOfficeRemoveMSI.IsChecked
    $script:OfficeSettings.DisplayLevel       = $displayLevel
    $script:OfficeSettings.AcceptEULA         = $true
}

function Get-OfficeSummaryText {
    Update-OfficeSettingsFromUi
    $apps = @($script:OfficeSettings.IncludeApps)
    $appsText = if ($apps.Count -gt 0) { $apps -join ", " } else { "No apps selected" }
    return "$($script:OfficeSettings.ProductDisplayName) — $appsText — $($script:OfficeSettings.Architecture)-bit — $($script:OfficeSettings.Language)"
}

function Update-OfficeStatusAndCheckbox {
    Update-OfficeSettingsFromUi
    $summary = Get-OfficeSummaryText
    $txtOfficeStatus.Text = "Will install: $summary"
    if ($AllCheckboxes.ContainsKey("OfficeCustom")) {
        $AllCheckboxes["OfficeCustom"].Tag["Name"] = "$($script:OfficeSettings.ProductDisplayName): $($script:OfficeSettings.IncludeApps -join ', ')"
        $AllCheckboxes["OfficeCustom"].Tag["Title"] = $script:OfficeSettings.ProductDisplayName
        $AllCheckboxes["OfficeCustom"].Tag["Desc"] = "$($script:OfficeSettings.IncludeApps -join ', ')"
        $AllCheckboxes["OfficeCustom"].ToolTip = "$summary`nChange this on the Office setup tab"
        Set-AppLabel $AllCheckboxes["OfficeCustom"]
    }
}

function New-OfficeConfigXml {
    param([ValidateSet("configure","download")][string]$Action = "configure")
    Update-OfficeSettingsFromUi
    $include = @($script:OfficeSettings.IncludeApps)
    if ($include.Count -eq 0) {
        throw "Select at least one Office app to include."
    }

    $exclude = @()
    foreach ($app in $OfficeSelectableApps) {
        if ($app -notin $include) { $exclude += $app }
    }
    foreach ($app in $OfficeAlwaysExclude) {
        if ($app -notin $exclude) { $exclude += $app }
    }

    $sourcePath = ""
    if ($script:OfficeSettings.InstallMode -eq "Install from local Office cache") {
        $sourcePath = Resolve-OfficeFolderPath $script:OfficeSettings.LocalSourcePath
        if ([string]::IsNullOrWhiteSpace($sourcePath)) {
            throw "Local-cache Office install mode is selected, but no local Office cache folder was entered. Either choose 'Install from Microsoft CDN' or enter the folder that already contains the downloaded Office files."
        }
    } elseif ($script:OfficeSettings.InstallMode -eq "Download Office files for offline reuse") {
        $sourcePath = Resolve-OfficeFolderPath $script:OfficeSettings.LocalSourcePath
        if ([string]::IsNullOrWhiteSpace($sourcePath)) {
            $sourcePath = Get-DefaultOfficeCacheFolder
        }
    }

    $addAttributes = "OfficeClientEdition=`"$($script:OfficeSettings.Architecture)`" Channel=`"$($script:OfficeSettings.Channel)`""
    if ($sourcePath) {
        $escapedSource = [System.Security.SecurityElement]::Escape($sourcePath)
        $addAttributes += " SourcePath=`"$escapedSource`""
    }

    $languageId = [System.Security.SecurityElement]::Escape($script:OfficeSettings.Language)
    $productId = [System.Security.SecurityElement]::Escape($script:OfficeSettings.ProductId)
    $displayLevel = [System.Security.SecurityElement]::Escape($script:OfficeSettings.DisplayLevel)
    $sb = [System.Text.StringBuilder]::new()
    [void]$sb.AppendLine("<Configuration>")
    [void]$sb.AppendLine("  <Add $addAttributes>")
    [void]$sb.AppendLine("    <Product ID=`"$productId`">")
    [void]$sb.AppendLine("      <Language ID=`"$languageId`" />")
    foreach ($app in $exclude) {
        $safeApp = [System.Security.SecurityElement]::Escape($app)
        [void]$sb.AppendLine("      <ExcludeApp ID=`"$safeApp`" />")
    }
    [void]$sb.AppendLine("    </Product>")
    [void]$sb.AppendLine("  </Add>")
    if ($script:OfficeSettings.RemoveMSI) {
        [void]$sb.AppendLine("  <RemoveMSI />")
    }
    [void]$sb.AppendLine("  <Display Level=`"$displayLevel`" AcceptEULA=`"TRUE`" />")
    [void]$sb.AppendLine("  <Property Name=`"AUTOACTIVATE`" Value=`"0`" />")
    [void]$sb.AppendLine("</Configuration>")
    return $sb.ToString()
}

function Save-OfficeConfigXml {
    param([switch]$Silent, [string]$TargetPath, [ValidateSet("configure","download")][string]$Action = "configure")
    try {
        $xml = New-OfficeConfigXml -Action $Action
        if (-not $TargetPath) {
            $dialog = [System.Windows.Forms.SaveFileDialog]::new()
            $dialog.Filter = "Office configuration XML (*.xml)|*.xml|All files (*.*)|*.*"
            $dialog.Title = "Save Office configuration XML"
            $dialog.FileName = "configuration-office.xml"
            if ($dialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return $null }
            $TargetPath = $dialog.FileName
        }
        $folder = Split-Path -Parent $TargetPath
        if ($folder -and -not (Test-Path -LiteralPath $folder)) { New-Item -ItemType Directory -Path $folder -Force | Out-Null }
        Set-Content -Path $TargetPath -Value $xml -Encoding UTF8
        $script:OfficeSettings.LastConfigPath = $TargetPath
        if (-not $Silent) {
            $txtBottomStatus.Text = "Saved Office XML: $TargetPath"
            [Windows.MessageBox]::Show("Office configuration XML saved successfully.`n`n$TargetPath", "Office XML Saved", "OK", "Information") | Out-Null
        }
        return $TargetPath
    } catch {
        if (-not $Silent) { [Windows.MessageBox]::Show("Could not save Office XML:`n`n$($_.Exception.Message)", "Office XML Error", "OK", "Error") | Out-Null }
        return $null
    }
}

function Preview-OfficeConfigXml {
    try {
        $xml = New-OfficeConfigXml -Action "configure"
        [Windows.MessageBox]::Show($xml, "Generated Office configuration.xml", "OK", "Information") | Out-Null
    } catch {
        [Windows.MessageBox]::Show($_.Exception.Message, "Office XML Error", "OK", "Warning") | Out-Null
    }
}

function Add-OrUpdateOfficeSelection {
    try {
        Update-OfficeSettingsFromUi
        if (@($script:OfficeSettings.IncludeApps).Count -eq 0) {
            [Windows.MessageBox]::Show("Please select at least one Office app.", "Office Apps Required", "OK", "Warning") | Out-Null
            return
        }
        if ($AllCheckboxes.ContainsKey("OfficeCustom")) {
            $script:AutoUnticked.Remove("OfficeCustom")
            $AllCheckboxes["OfficeCustom"].IsChecked = $true
        }
        Update-OfficeStatusAndCheckbox
        UpdateSelectedCount
        $txtBottomStatus.Text = "Office configuration added/updated."
    } catch {
        [Windows.MessageBox]::Show("Office configuration could not be updated:`n`n$($_.Exception.Message)", "Office Error", "OK", "Error") | Out-Null
    }
}

function Get-ExistingOfficeSummary {
    $details = @()
    try {
        $ctr = "HKLM:\SOFTWARE\Microsoft\Office\ClickToRun\Configuration"
        if (Test-Path $ctr) {
            $cfg = Get-ItemProperty -Path $ctr -ErrorAction SilentlyContinue
            if ($cfg.ProductReleaseIds) { $details += "Click-to-Run: $($cfg.ProductReleaseIds)" }
            if ($cfg.VersionToReport) { $details += "Version: $($cfg.VersionToReport)" }
        }
        $uninstallRoots = @(
            "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
            "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
        )
        foreach ($root in $uninstallRoots) {
            Get-ItemProperty -Path $root -ErrorAction SilentlyContinue |
                Where-Object { $_.DisplayName -match "Microsoft (Office|365|Project|Visio)" } |
                Select-Object -First 8 |
                ForEach-Object { $details += $_.DisplayName }
        }
    } catch { }
    $details = @($details | Where-Object { $_ } | Select-Object -Unique)
    if ($details.Count -eq 0) { return "No existing Office installation was detected through common registry locations." }
    return ($details -join "`n")
}


function Apply-OfficeSettingsToUi {
    param($Settings)
    if (-not $Settings) { return }
    try {
        if ($Settings.ProductDisplayName) {
            for ($i = 0; $i -lt $cboOfficeVersion.Items.Count; $i++) {
                if ([string]$cboOfficeVersion.Items[$i] -eq [string]$Settings.ProductDisplayName) { $cboOfficeVersion.SelectedIndex = $i; break }
            }
        }
        if ($Settings.IncludeApps) { Set-OfficeSelectedApps -Apps @($Settings.IncludeApps) }
        if ($Settings.Architecture -eq "32") { $cboOfficeArch.SelectedIndex = 1 } else { $cboOfficeArch.SelectedIndex = 0 }
        switch ([string]$Settings.Language) {
            "en-us" { $cboOfficeLanguage.SelectedIndex = 1 }
            "en-gb" { $cboOfficeLanguage.SelectedIndex = 2 }
            default { $cboOfficeLanguage.SelectedIndex = 0 }
        }
        if ($Settings.InstallMode) {
            for ($i = 0; $i -lt $cboOfficeInstallMode.Items.Count; $i++) {
                $itemText = if ($cboOfficeInstallMode.Items[$i].Content) { [string]$cboOfficeInstallMode.Items[$i].Content } else { [string]$cboOfficeInstallMode.Items[$i] }
                if ($itemText -eq [string]$Settings.InstallMode) { $cboOfficeInstallMode.SelectedIndex = $i; break }
            }
        }
        if ($Settings.LocalSourcePath) { $txtOfficeSourcePath.Text = [string]$Settings.LocalSourcePath }
        if ($null -ne $Settings.RemoveMSI) { $chkOfficeRemoveMSI.IsChecked = [bool]$Settings.RemoveMSI }
        if ($Settings.DisplayLevel -eq "None") { $chkOfficeQuiet.IsChecked = $true } else { $chkOfficeQuiet.IsChecked = $false }
        Update-OfficeStatusAndCheckbox
    } catch { }
}

function Resolve-OfficeFolderPath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return "" }
    $clean = $Path.Trim().Trim('"')
    try { $clean = [Environment]::ExpandEnvironmentVariables($clean) } catch { }
    return $clean
}

function Get-DefaultOfficeTempFolder {
    $base = $env:TEMP
    if ([string]::IsNullOrWhiteSpace($base)) { $base = $env:LOCALAPPDATA }
    if (-not [string]::IsNullOrWhiteSpace($base) -and (Split-Path -Leaf $base) -ne "Temp") {
        $candidate = Join-Path $base "Temp"
        if (Test-Path -LiteralPath $candidate) { $base = $candidate }
    }
    if ([string]::IsNullOrWhiteSpace($base)) { $base = Join-Path $script:ScriptDir "Temp" }
    return (Join-Path $base "OfficeDeploy")
}

function Get-DefaultOfficeCacheFolder {
    $base = $env:USERPROFILE
    if ([string]::IsNullOrWhiteSpace($base)) { $base = $script:ScriptDir }
    return (Join-Path $base "Downloads\OfficeODTCache")
}

function Get-OfficeWorkingFolder {
    Update-OfficeSettingsFromUi
    $mode = [string]$script:OfficeSettings.InstallMode
    if ([string]::IsNullOrWhiteSpace($mode)) {
        $mode = "Install from Microsoft CDN"
        $script:OfficeSettings.InstallMode = $mode
    }

    if ($mode -eq "Install from local Office cache") {
        $localPath = Resolve-OfficeFolderPath $script:OfficeSettings.LocalSourcePath
        if ([string]::IsNullOrWhiteSpace($localPath)) {
            throw "Local-cache Office install mode is selected, but no local Office cache folder was entered. Either choose 'Install from Microsoft CDN' or enter the folder that already contains the downloaded Office files."
        }
        return $localPath
    }

    if ($mode -eq "Download Office files for offline reuse") {
        $downloadPath = Resolve-OfficeFolderPath $script:OfficeSettings.LocalSourcePath
        if (-not [string]::IsNullOrWhiteSpace($downloadPath)) { return $downloadPath }
        return (Get-DefaultOfficeCacheFolder)
    }

    return (Get-DefaultOfficeTempFolder)
}

function Test-WingetPackageExists {
    param(
        [Parameter(Mandatory=$true)][string]$Id,
        [Parameter(Mandatory=$true)][string]$Type
    )

    $normalType = Normalize-AppType $Type
    if ($normalType -notin @("winget", "store")) {
        return [pscustomobject]@{ Ok = $true; Message = "Not a Winget/Store package." }
    }

    if (-not (Test-WingetAvailable)) {
        return [pscustomobject]@{ Ok = $false; Message = "winget is not available on this PC." }
    }

    $source = if ($normalType -eq "store") { "msstore" } else { "winget" }
    $args = @(
        "search", "--id", $Id,
        "--exact",
        "--source", $source,
        "--accept-source-agreements",
        "--disable-interactivity"
    )

    $result = Invoke-ExternalCommandCapture -FilePath "winget.exe" -Arguments $args -TimeoutSeconds 35
    $combinedOutput = (($result.Output + "`n" + $result.Error) -join "`n")

    if ($result.ExitCode -eq 0 -and $combinedOutput -match [regex]::Escape($Id)) {
        return [pscustomobject]@{ Ok = $true; Message = "Verified in $source." }
    }

    $msg = if ($combinedOutput.Trim()) { $combinedOutput.Trim() } else { "winget returned exit code $($result.ExitCode)." }
    if ($msg.Length -gt 260) { $msg = $msg.Substring(0, 260) + "..." }
    return [pscustomobject]@{ Ok = $false; Message = $msg }
}

function Add-CustomAppDefinition {
    param(
        [Parameter(Mandatory=$true)][string]$Id,
        [string]$Name,
        [Parameter(Mandatory=$true)][string]$Type,
        [bool]$Selected = $true,
        [string]$Scope,
        [string]$Category = "Custom Apps",
        [switch]$Validate,
        [switch]$Quiet
    )

    $rawId = $Id.Trim()
    $type = Normalize-AppType $Type
    if ($rawId -eq "") {
        if (-not $Quiet) { [Windows.MessageBox]::Show("Please enter an app ID, Store ID, or URL.", "Missing Input", "OK", "Warning") | Out-Null }
        return $false
    }

    if (-not $Name -or $Name.Trim() -eq "") {
        if ($type -eq "direct") { $Name = "Custom Download" } else { $Name = $rawId }
    }
    $Name = $Name.Trim()

    # Prevent duplicates. If the app already exists, just select it.
    if ($AllCheckboxes.ContainsKey($rawId)) {
        $AllCheckboxes[$rawId].IsChecked = $true
        if (-not $Quiet) { [Windows.MessageBox]::Show("This app is already in the built-in list and has been selected.", "Already Listed", "OK", "Information") | Out-Null }
        $txtBottomStatus.Text = "Already listed - selected: $Name"
        UpdateSelectedCount
        return $true
    }

    if ($script:CustomCheckboxes.ContainsKey($rawId)) {
        $script:CustomCheckboxes[$rawId].CheckBox.IsChecked = $true
        if (-not $Quiet) { [Windows.MessageBox]::Show("This app is already in the custom list and has been selected.", "Already Listed", "OK", "Information") | Out-Null }
        $txtBottomStatus.Text = "Already in custom apps - selected: $Name"
        UpdateSelectedCount
        return $true
    }

    if ($type -eq "direct") {
        $urlProblem = Test-SafeDirectUrl -Url $rawId
        if ($urlProblem) {
            if (-not $Quiet) { [Windows.MessageBox]::Show($urlProblem, "Unsafe Direct Download", "OK", "Warning") | Out-Null }
            return $false
        }
        if ($Validate) {
            $confirmDirect = [Windows.MessageBox]::Show(
                "Direct-download apps are downloaded and run as administrator.`n`nOnly continue if you trust this source:`n`n$rawId`n`nAdd this app?",
                "Confirm Direct Download", "YesNo", "Warning")
            if ($confirmDirect -ne "Yes") { return $false }
        }
    }

    if ($Validate -and $type -in @("winget", "store")) {
        $txtBottomStatus.Text = "Verifying $Name..."
        [System.Windows.Threading.Dispatcher]::CurrentDispatcher.Invoke([action]{}, [System.Windows.Threading.DispatcherPriority]::Background)
        $check = Test-WingetPackageExists -Id $rawId -Type $type
        if (-not $check.Ok) {
            $choice = [Windows.MessageBox]::Show(
                "I could not verify this package automatically.`n`nID: $rawId`nSource: $(Get-AppDisplayType $type)`n`nReason:`n$($check.Message)`n`nAdd it anyway?",
                "Package Not Verified", "YesNo", "Warning")
            if ($choice -ne "Yes") {
                $txtBottomStatus.Text = "Not added - package could not be verified"
                return $false
            }
        }
    }

    if ($type -eq "github" -and (ConvertTo-GitHubRepo $rawId) -ne $rawId) { return $false }

    # Store definition
    $appDef = @{ Id = $rawId; Name = $Name; Type = $type; Desc = "$(Get-AppDisplayType $type): $rawId" }
    if ($Scope -and $Scope.Trim() -ne "") { $appDef.Scope = $Scope.Trim() }
    [void]$script:CustomApps.Add($appDef)

    # Determine target panel based on category
    $targetCategory = if ($Category -and $Category.Trim() -ne "") { $Category.Trim() } else { "Custom Apps" }
    $targetPanel = $null

    if ($script:CategoryPanels.ContainsKey($targetCategory)) {
        $targetPanel = $script:CategoryPanels[$targetCategory]
    } elseif ($targetCategory -ne "Custom Apps") {
        # Category doesn't exist yet — create it as a user category
        $created = Add-UserCategory -CategoryName $targetCategory
        if ($created -and $script:CategoryPanels.ContainsKey($targetCategory)) {
            $targetPanel = $script:CategoryPanels[$targetCategory]
        }
    }

    # Fallback to flat custom apps section
    if (-not $targetPanel) {
        $targetPanel = $script:CustomAppsPanel
        $targetCategory = "Custom Apps"
    }

    # Build a row: [Checkbox] [X Remove]
    $row = [Windows.Controls.DockPanel]::new()
    $row.Margin = [Windows.Thickness]::new(0, 5, 12, 5)

    $cb = [Windows.Controls.CheckBox]::new()
    if ($script:Aurora) { $cb.SetResourceReference([Windows.Controls.Control]::BorderBrushProperty, "GroupColour") }
    $cb.ToolTip = "$(Get-AppDisplayType $type): $rawId"
    $cb.Tag     = $appDef
    $cb.IsChecked = $Selected
    Set-AppLabel $cb
    $cb.Add_Click({ param($sender, $e) $script:AutoUnticked.Remove($sender.Tag.Id) })
    $cb.Add_Checked({ UpdateSelectedCount })
    $cb.Add_Unchecked({ UpdateSelectedCount })
    $rmBtn = [Windows.Controls.Button]::new()
    $rmBtn.Content = "X"
    $rmBtn.Style   = $window.Resources["RemoveBtn"]
    $rmBtn.Tag     = $rawId
    $rmBtn.Add_Click({
        param($sender, $e)
        Remove-CustomApp -AppId $sender.Tag
    })
    [Windows.Controls.DockPanel]::SetDock($rmBtn, "Right")
    $row.AddChild($rmBtn)
    $row.AddChild($cb)

    $targetPanel.AddChild($row)
    if ($script:UserCategories.Contains($targetCategory)) { [void]$script:UserCategories[$targetCategory].Add($appDef) }

    # Track it (including category and panel info for later removal)
    $script:CustomCheckboxes[$rawId] = @{
        Row      = $row
        CheckBox = $cb
        RemoveBtn = $rmBtn
        AppDef   = $appDef
        Category = $targetCategory
        Panel    = $targetPanel
    }

    UpdateSelectedCount
    Update-ChecklistView
    $txtBottomStatus.Text = "Added: $Name to $targetCategory"
    return $true
}

# ---------- GitHub projects ----------

# Returns "owner/repo" for a GitHub project link (or plain owner/repo), otherwise nothing.
function ConvertTo-GitHubRepo {
    param([string]$Text)
    $name = "(?<o>[A-Za-z0-9][A-Za-z0-9-]{0,38})/(?<r>[A-Za-z0-9._-]+?)"
    if ($Text -match "^(?:https?://)?(?:www\.)?github\.com/$name(?:\.git)?(?:[/?#].*)?$" -or $Text -match "^$name$") {
        if ($Matches.r -notin @(".", "..")) { return "$($Matches.o)/$($Matches.r)" }
    }
}

function Get-GitHubData {
    param([string]$Path)
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $client = [System.Net.WebClient]::new()
    try {
        $client.Encoding = [Text.Encoding]::UTF8
        $client.Headers.Add("User-Agent", "PC-Toolkit")
        $client.Headers.Add("Accept", "application/vnd.github+json")
        $task = $client.DownloadStringTaskAsync("https://api.github.com/repos/$Path")
        $clock = [System.Diagnostics.Stopwatch]::StartNew()
        while (-not $task.IsCompleted) {
            if ($clock.Elapsed.TotalSeconds -gt 30) { $client.CancelAsync(); throw "GitHub did not answer in time. Check your internet connection." }
            Update-Ui
            Start-Sleep -Milliseconds 30
        }
        if ($task.IsFaulted) {
            $problem = $task.Exception.GetBaseException()
            $code = if ($problem -is [System.Net.WebException] -and $problem.Response) { [int]$problem.Response.StatusCode } else { 0 }
            if ($code -eq 404) { return $null }
            if ($code -in @(403, 429)) { throw "GitHub is limiting requests from your connection. Try again in an hour." }
            throw "Could not reach GitHub: $($problem.Message)"
        }
        return ($task.Result | ConvertFrom-Json)
    } finally {
        $client.Dispose()
    }
}

# Picks the file in a release that best suits this PC, or nothing if there is no Windows installer.
function Select-GitHubInstaller {
    param($Assets, [bool]$IsArm = ($env:PROCESSOR_ARCHITECTURE -eq "ARM64" -or $env:PROCESSOR_ARCHITEW6432 -eq "ARM64"))
    $best = $null
    $bestScore = -1000
    foreach ($asset in @($Assets)) {
        $file = [string]$asset.name
        if ($file -notmatch "\.(exe|msi|msix|msixbundle|appx|appxbundle)$" -or $file -match "portable") { continue }
        $score = 0
        if ($file -match "(?<![a-z])(arm|aarch)") {
            if (-not $IsArm) { continue }
            $score += 5
        } elseif ($file -match "x64|x86[-_]64|amd64|win64|64-?bit") { $score += 3 }
        elseif ($file -match "x86|ia32|i[36]86|win32|32-?bit") { $score -= 3 }
        if ($file -match "setup|install") { $score += 10 }
        if ($file -match "\.msi$") { $score += 2 }
        if ($file -match "\.(msix|appx)") { $score += 1 }
        if ($file -match "(?<![a-z])cli(?![a-z])|debug|symbols|uninstall") { $score -= 20 }
        if ($file -match "user-?(setup|install)") { $score -= 1 }
        # Between equals, the plain name is the standard build ("x64-setup" over "x64-directml-setup").
        if ($score -gt $bestScore -or ($score -eq $bestScore -and $file.Length -lt $best.name.Length)) { $best = $asset; $bestScore = $score }
    }
    return $best
}

# Finds the installer in a project's latest release. Throws a readable reason if there is none.
function Get-GitHubInstaller {
    param([string]$Repo)
    $release = Get-GitHubData "$Repo/releases/latest"
    if (-not $release) {
        # "latest" leaves out test versions, so some projects only have those.
        $release = @(Get-GitHubData "$Repo/releases?per_page=10" | ForEach-Object { $_ } | Where-Object { $_ -and -not $_.draft })[0]
    }
    if (-not $release) { throw "$Repo has not published any releases, so there is nothing to install." }
    $asset = Select-GitHubInstaller -Assets $release.assets
    if (-not $asset) { throw "The latest release of $Repo ($($release.tag_name)) has no Windows installer that suits this PC." }
    $url = [string]$asset.browser_download_url
    if ($url -notmatch "^https://github\.com/") { throw "GitHub gave an unexpected download address." }
    return [pscustomobject]@{
        Version    = [string]$release.tag_name
        Date       = ([datetime]$release.published_at).ToString("d MMMM yyyy")
        PreRelease = [bool]$release.prerelease
        File       = [string]$asset.name
        SizeMB     = [math]::Round($asset.size / 1MB, 1)
        Url        = $url
        Sha256     = if ([string]$asset.digest -match "^sha256:([0-9a-fA-F]{64})$") { $Matches[1] } else { "" }
        # An .exe that is not named as a setup file is often the app itself.
        MaybeNotInstaller = ($asset.name -match "\.exe$" -and $asset.name -notmatch "setup|install")
    }
}

# Looks a project up and asks before adding it. Returns its proper owner/name, or nothing.
function Confirm-GitHubProject {
    param([string]$Repo)
    $txtBottomStatus.Text = "Looking up $Repo on GitHub..."
    try {
        $project = Get-GitHubData $Repo
        if (-not $project) { throw "There is no public GitHub project called $Repo. Check the link." }
        $found = Get-GitHubInstaller -Repo $project.full_name
    } catch {
        $txtBottomStatus.Text = "Not added"
        [Windows.MessageBox]::Show($_.Exception.Message, "Cannot Add This Project", "OK", "Warning") | Out-Null
        return
    }
    $about = [string]$project.description
    if ($about.Length -gt 200) { $about = $about.Substring(0, 200) + "..." }
    $text  = "$($project.full_name)`n$about`n`n"
    $text += "Version:  $($found.Version), $($found.Date)$(if ($found.PreRelease) { ' (test version)' })`n"
    $text += "File:  $($found.File) ($($found.SizeMB) MB)`n"
    $text += "Stars on GitHub:  $($project.stargazers_count)`n`n"
    if ($project.archived) { $text += "The owner has archived this project, so it no longer gets updates.`n`n" }
    if ($found.MaybeNotInstaller) { $text += "This file may be the app itself instead of an installer. If so, it will just open, and the next app waits until you close it.`n`n" }
    $text += "Anyone can publish on GitHub, and the installer runs as administrator. Only continue if you trust this project.`n`nAdd it to your list?"
    $answer = [Windows.MessageBox]::Show($text, "Add From GitHub", "YesNo", "Warning")
    if ($answer -ne "Yes") {
        $txtBottomStatus.Text = "Not added"
        return
    }
    return [string]$project.full_name
}

function Invoke-GitHubInstall {
    param($Repo, $AppName, [bool]$Portable)
    try {
        # Looked up again here, so a saved list installs the version that is current now.
        $found = Get-GitHubInstaller -Repo $Repo
    } catch {
        Write-ProgressStatus -AppId $Repo -AppName $AppName -Status "Failed" -ErrorDetail $_.Exception.Message
        return
    }
    Write-Host "GitHub: $Repo $($found.Version), $($found.Url)"
    Invoke-DirectInstall -Url $found.Url -AppName $AppName -AppId $Repo -Sha256 $found.Sha256 -Portable $Portable
}

function Add-CustomApp {
    if (-not $btnAddCustom.IsEnabled) { return }
    $btnAddCustom.IsEnabled = $false   # the window stays usable while looking things up
    try { Add-CustomAppFromBox } finally { $btnAddCustom.IsEnabled = $true }
}

function Add-CustomAppFromBox {
    $rawId   = $txtCustomId.Text.Trim()
    $typeIdx = $cboCustomType.SelectedIndex
    $typeNames = @("winget", "store", "direct", "github")
    $type      = $typeNames[$typeIdx]

    if ($rawId -eq "") {
        [Windows.MessageBox]::Show("Please enter a GitHub link, an app ID, a Store ID or a direct link.", "Missing Input", "OK", "Warning") | Out-Null
        return
    }

    # Links are recognised whatever type is chosen. A link straight to an installer file stays a direct download.
    $repo = ConvertTo-GitHubRepo $rawId
    if ($rawId -match "^https?://" -and -not (Test-SafeDirectUrl -Url $rawId)) { $type = "direct" }
    elseif ($repo) { $type = "github" }
    elseif ($rawId -match "^https?://") { $type = "direct" }
    if ($type -eq "github") {
        if (-not $repo) {
            [Windows.MessageBox]::Show("That does not look like a GitHub project. Use a link such as https://github.com/ShareX/ShareX", "Check the Link", "OK", "Warning") | Out-Null
            return
        }
        $rawId = Confirm-GitHubProject -Repo $repo
        if (-not $rawId) { return }
    }

    # Determine target category from dropdown
    $targetCategory = "Custom Apps"
    if ($cboCustomCategory.SelectedItem) {
        $selectedCat = [string]$cboCustomCategory.SelectedItem
        if ($selectedCat -eq "Create New...") {
            $newCatName = $txtNewCategoryName.Text.Trim()
            if ($newCatName -eq "") {
                [Windows.MessageBox]::Show("Enter a name for the new category.", "Missing Category Name", "OK", "Warning") | Out-Null
                return
            }
            # Validate the new category name
            $validations = @("Custom Apps", "Create New...")
            foreach ($predef in $AppCategories.Keys) { $validations += $predef }
            foreach ($userCat in $script:UserCategories.Keys) { $validations += $userCat }
            if ($newCatName -in $validations) {
                [Windows.MessageBox]::Show("A category named '$newCatName' already exists. Choose a different name.", "Duplicate Category", "OK", "Warning") | Out-Null
                return
            }
            $created = Add-UserCategory -CategoryName $newCatName
            if (-not $created) { return }
            $targetCategory = $newCatName
        } else {
            $targetCategory = $selectedCat
        }
    }

    # Try to create a readable name for manual entries.
    $name = if ($type -eq "direct") {
        try {
            $uri = [System.Uri]::new($rawId)
            [System.IO.Path]::GetFileNameWithoutExtension($uri.AbsolutePath)
        } catch { "Custom Download" }
    } elseif ($type -eq "github") {
        ($rawId -split "/")[1]
    } else {
        $rawId
    }
    if (-not $name -or $name.Trim() -eq "") { $name = $rawId }

    $added = Add-CustomAppDefinition -Id $rawId -Name $name -Type $type -Selected $true -Category $targetCategory -Validate
    if ($added) { $txtCustomId.Text = "" }
}

function Remove-CustomApp {
    param([string]$AppId)
    $entry = $script:CustomCheckboxes[$AppId]
    if (-not $entry) { return }

    # Remove from UI (use stored Panel reference if available, fallback to flat panel)
    $targetPanel = if ($entry.Panel) { $entry.Panel } else { $script:CustomAppsPanel }
    [void]$targetPanel.Children.Remove($entry.Row)

    # Remove from tracking
    $appCategory = if ($entry.Category) { $entry.Category } else { "Custom Apps" }
    $script:CustomCheckboxes.Remove($AppId)
    $toRemove = @($script:CustomApps | Where-Object { $_.Id -eq $AppId })
    foreach ($item in $toRemove) { [void]$script:CustomApps.Remove($item) }

    # Also remove from user categories data if applicable
    if ($script:UserCategories.Contains($appCategory)) {
        $userCatApps = $script:UserCategories[$appCategory]
        $toRemoveUser = @($userCatApps | Where-Object { $_.Id -eq $AppId })
        foreach ($item in $toRemoveUser) { [void]$userCatApps.Remove($item) }

        # If the user category is now empty, remove its section from the checklist
        if ($userCatApps.Count -eq 0) {
            Remove-UserCategorySection -CategoryName $appCategory
        }
    }

    $script:AutoUnticked.Remove($AppId)
    UpdateSelectedCount
    Update-ChecklistView
    $txtBottomStatus.Text = "Removed custom app"
}

function Remove-UserCategorySection {
    param([string]$CategoryName)
    # Remove the header, container, and spacer from the checklist panel
    $panel = $script:CategoryPanels[$CategoryName]
    if (-not $panel) { return }

    $categoryPanel.Children.Remove($panel.Tag)
    $script:CategoryPanels.Remove($CategoryName)
    $script:UserCategories.Remove($CategoryName)

    # Refresh the dropdown
    Refresh-CustomCategoryDropdown
}

function Clear-CustomApps {
    $ids = @($script:CustomCheckboxes.Keys)
    foreach ($id in $ids) { Remove-CustomApp -AppId $id }
}

function Get-AppListData {
    $predefined = @()
    foreach ($kv in $AllCheckboxes.GetEnumerator()) {
        if ($kv.Value.IsChecked -eq $true -or $script:AutoUnticked.ContainsKey($kv.Key)) { $predefined += $kv.Key }
    }

    $custom = @()
    foreach ($kv in $script:CustomCheckboxes.GetEnumerator()) {
        $app = $kv.Value.AppDef
        $cat = if ($kv.Value.Category) { $kv.Value.Category } else { "Custom Apps" }
        $custom += [pscustomobject]@{
            Id        = $app.Id
            Name      = $app.Name
            Type      = $app.Type
            Scope     = $app.Scope
            Category  = $cat
            IsChecked = ($kv.Value.CheckBox.IsChecked -eq $true -or $script:AutoUnticked.ContainsKey($app.Id))
        }
    }

    # Collect user-created category definitions (names and their app lists)
    $userCatDefs = @{}
    foreach ($kv in $script:UserCategories.GetEnumerator()) {
        $apps = @()
        foreach ($appDef in $kv.Value) {
            $apps += [pscustomobject]@{
                Id   = $appDef.Id
                Name = $appDef.Name
                Type = $appDef.Type
            }
        }
        $userCatDefs[$kv.Key] = $apps
    }

    Update-OfficeSettingsFromUi
    return [pscustomobject]@{
        Format                = "Install-Apps-Safe.AppList"
        Version               = "2.1"
        ExportedAt            = (Get-Date).ToString("s")
        PredefinedSelectedIds = $predefined
        CustomApps            = $custom
        UserCategories        = $userCatDefs
        OfficeSettings        = [pscustomobject]$script:OfficeSettings
    }
}

function Set-AppListData {
    param($data)
    foreach ($cb in $AllCheckboxes.Values) { Set-AppTick $cb $false }
    foreach ($id in @($data.PredefinedSelectedIds)) {
        if ($AllCheckboxes.ContainsKey([string]$id)) { Set-AppTick $AllCheckboxes[[string]$id] $true }
    }

    if ($data.OfficeSettings) { Apply-OfficeSettingsToUi -Settings $data.OfficeSettings }

    Clear-CustomApps

    # Recreate user categories first (so custom apps can be placed into them)
    if ($data.UserCategories) {
        foreach ($catName in $data.UserCategories.PSObject.Properties.Name) {
            [void](Add-UserCategory -CategoryName $catName)
        }
    }

    # Import custom apps with their category assignments
    foreach ($app in @($data.CustomApps)) {
        $id = [string]$app.Id
        if (-not $id) { continue }
        $name = if ($app.Name) { [string]$app.Name } else { $id }
        $type = if ($app.Type) { [string]$app.Type } else { "winget" }
        $checked = if ($null -ne $app.IsChecked) { [bool]$app.IsChecked } else { $true }
        $scope = if ($app.Scope) { [string]$app.Scope } else { "" }
        $category = if ($app.Category) { [string]$app.Category } else { "Custom Apps" }
        [void](Add-CustomAppDefinition -Id $id -Name $name -Type $type -Selected $checked -Scope $scope -Category $category -Quiet)
    }
}

# The selection is remembered next to this script, so it travels with the folder.
$script:SelectionFile = Join-Path $script:ScriptDir "Install-Apps.selection.json"

function Save-Selection {
    try {
        Get-AppListData | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $script:SelectionFile -Encoding UTF8
    } catch {
        Write-Host "Could not save the selection: $($_.Exception.Message)"
    }
}

function Restore-Selection {
    if (-not (Test-Path -LiteralPath $script:SelectionFile)) { return }
    try {
        Set-AppListData (Get-Content -LiteralPath $script:SelectionFile -Raw -Encoding UTF8 | ConvertFrom-Json)
        Refresh-CustomCategoryDropdown
    } catch {
        Write-Host "Could not restore the last selection: $($_.Exception.Message)"
    }
}

function Export-AppList {
    try {
        $dialog = [System.Windows.Forms.SaveFileDialog]::new()
        $dialog.Filter = "Installer app list (*.json)|*.json|All files (*.*)|*.*"
        $dialog.Title = "Export selected app list"
        $dialog.FileName = "Install-Apps-List.json"
        if ($dialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }

        $data = Get-AppListData
        $data | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $dialog.FileName -Encoding UTF8
        $txtBottomStatus.Text = "Exported app list: $($dialog.FileName)"
        [Windows.MessageBox]::Show("App list exported successfully.", "Export Complete", "OK", "Information") | Out-Null
    } catch {
        [Windows.MessageBox]::Show("Export failed:`n`n$($_.Exception.Message)", "Export Error", "OK", "Error") | Out-Null
    }
}

function Import-AppList {
    try {
        $dialog = [System.Windows.Forms.OpenFileDialog]::new()
        $dialog.Filter = "Installer app list (*.json)|*.json|All files (*.*)|*.*"
        $dialog.Title = "Import app list"
        if ($dialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }

        $data = Get-Content -LiteralPath $dialog.FileName -Raw -Encoding UTF8 | ConvertFrom-Json
        if (-not $data.PredefinedSelectedIds -and -not $data.CustomApps) {
            [Windows.MessageBox]::Show("This does not look like a valid exported app list.", "Import Error", "OK", "Warning") | Out-Null
            return
        }

        $choice = [Windows.MessageBox]::Show(
            "Import this app list?`n`nThis will replace the current custom-app list and update selected built-in apps.",
            "Confirm Import", "YesNo", "Question")
        if ($choice -ne "Yes") { return }

        Set-AppListData $data

        # Refresh the category dropdown to reflect imported categories
        Refresh-CustomCategoryDropdown

        UpdateSelectedCount
        $txtBottomStatus.Text = "Loaded app list: $($dialog.FileName)"
        Update-InstalledState
    } catch {
        [Windows.MessageBox]::Show("Import failed:`n`n$($_.Exception.Message)", "Import Error", "OK", "Error") | Out-Null
    }
}

# ====================================================================
# INSTALLATION FUNCTIONS
# ====================================================================

function Test-WingetAvailable {
    return [bool](Get-Command winget.exe -ErrorAction SilentlyContinue)
}

function ConvertTo-CommandLineArgument {
    param([string]$Argument)
    if ($null -eq $Argument) { return '""' }
    if ($Argument -match '[\s"]') {
        return '"' + ($Argument -replace '"', '\"') + '"'
    }
    return $Argument
}

# Lets the window repaint and respond while an install or download is running.
function Update-Ui {
    [System.Windows.Threading.Dispatcher]::CurrentDispatcher.Invoke([action]{}, [System.Windows.Threading.DispatcherPriority]::Background)
}

function Invoke-ResponsiveDownload {
    param([string]$Uri, [string]$OutFile)
    $client = [System.Net.WebClient]::new()
    try {
        $client.Headers.Add("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64)")
        $task = $client.DownloadFileTaskAsync($Uri, $OutFile)
        while (-not $task.IsCompleted) { Update-Ui; Start-Sleep -Milliseconds 50 }
        if ($task.IsFaulted) { throw $task.Exception.GetBaseException().Message }
    } catch {
        # Never leave a partial installer behind.
        Remove-Item -LiteralPath $OutFile -Force -ErrorAction SilentlyContinue
        throw
    } finally {
        $client.Dispose()
    }
}

# Picks the line of winget output that explains a failure.
function Get-WingetFailureText {
    param($Result)
    $code = "0x{0:X8}" -f [int]$Result.ExitCode
    $lines = @(("$($Result.Output)`n$($Result.Error)" -split "`r?`n") | ForEach-Object { $_.Trim() } | Where-Object { $_ -match "[A-Za-z]{3}" -and $_ -notmatch "\d\s*[KMG]?B\s*/|log is available" })
    $reason = $lines | Where-Object { $_ -match "fail|error|not |no |cancel|abort|block|denied|unable|0x" } | Select-Object -Last 1
    if (-not $reason) { $reason = $lines | Select-Object -Last 1 }
    if (-not $reason) { return "Exit code $code" }
    return "$reason ($code)"
}

# Some non-zero installer codes are not failures.
function Get-InstallSuccessText {
    param([int]$ExitCode)
    switch ($ExitCode) {
        0           { return "Done" }
        3010        { return "Done - restart Windows to finish" }
        -1978334967 { return "Done - restart Windows to finish" }     # 0x8A150109
        -1978335189 { return "Already installed and up to date" }     # 0x8A15002B
        -1978335135 { return "Already installed" }                    # 0x8A150061
    }
    return $null
}

function Invoke-ExternalCommand {
    param(
        [Parameter(Mandatory=$true)][string]$FilePath,
        [Parameter(Mandatory=$true)][string[]]$Arguments,
        [string]$WorkingDirectory = ""
    )

    try {
        $psi = [System.Diagnostics.ProcessStartInfo]::new()
        $psi.FileName = $FilePath
        $psi.Arguments = ($Arguments | ForEach-Object { ConvertTo-CommandLineArgument $_ }) -join " "
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        if (-not [string]::IsNullOrWhiteSpace($WorkingDirectory)) {
            $resolvedWorkingDirectory = Resolve-OfficeFolderPath $WorkingDirectory
            if (-not [string]::IsNullOrWhiteSpace($resolvedWorkingDirectory)) {
                $psi.WorkingDirectory = $resolvedWorkingDirectory
            }
        }

        # Do not redirect output. Some installers and winget can produce enough output to deadlock
        # if stdout/stderr are not drained perfectly. Exit code is the reliable signal here.
        $p = [System.Diagnostics.Process]::Start($psi)
        while (-not $p.WaitForExit(50)) { Update-Ui }
        return [pscustomobject]@{
            ExitCode = $p.ExitCode
            Output   = ""
        }
    } catch {
        return [pscustomobject]@{
            ExitCode = 9999
            Output   = $_.Exception.Message
        }
    }
}

function Invoke-ExternalCommandCapture {
    param(
        [Parameter(Mandatory=$true)][string]$FilePath,
        [Parameter(Mandatory=$true)][string[]]$Arguments,
        [int]$TimeoutSeconds = 45
    )

    try {
        $psi = [System.Diagnostics.ProcessStartInfo]::new()
        $psi.FileName = $FilePath
        $psi.Arguments = ($Arguments | ForEach-Object { ConvertTo-CommandLineArgument $_ }) -join " "
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        try {
            $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
            $psi.StandardErrorEncoding  = [System.Text.Encoding]::UTF8
        } catch { }

        $p = [System.Diagnostics.Process]::Start($psi)
        $stdoutTask = $p.StandardOutput.ReadToEndAsync()
        $stderrTask = $p.StandardError.ReadToEndAsync()

        $clock = [System.Diagnostics.Stopwatch]::StartNew()
        while (-not $p.WaitForExit(50)) {
            Update-Ui
            if ($clock.Elapsed.TotalSeconds -gt $TimeoutSeconds) {
                try { $p.Kill() } catch { }
                return [pscustomobject]@{
                    ExitCode = 408
                    Output   = ""
                    Error    = "Timed out after $TimeoutSeconds seconds."
                }
            }
        }

        # An app started by an installer can keep these streams open, so do not wait for ever.
        $clock.Restart()
        while (-not ($stdoutTask.IsCompleted -and $stderrTask.IsCompleted) -and $clock.Elapsed.TotalSeconds -lt 3) {
            Update-Ui
            Start-Sleep -Milliseconds 20
        }
        return [pscustomobject]@{
            ExitCode = $p.ExitCode
            Output   = if ($stdoutTask.IsCompleted) { $stdoutTask.Result } else { "" }
            Error    = if ($stderrTask.IsCompleted) { $stderrTask.Result } else { "" }
        }
    } catch {
        return [pscustomobject]@{
            ExitCode = 9999
            Output   = ""
            Error    = $_.Exception.Message
        }
    }
}

# ====================================================================
# ONLINE SEARCH FUNCTIONS
# ====================================================================

function ConvertFrom-WingetTableSearchOutput {
    param(
        [string]$Text,
        [string]$DefaultSource
    )

    $results = @()
    if (-not $Text) { return $results }
    $lines = $Text -split "`r?`n" | Where-Object { $_.Trim() -ne "" }
    if ($lines.Count -eq 0) { return $results }

    $headerIndex = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match "\bName\b" -and $lines[$i] -match "\bId\b") {
            $headerIndex = $i
            break
        }
    }
    if ($headerIndex -lt 0) { return $results }

    $header = $lines[$headerIndex]
    $idStart = $header.IndexOf("Id")
    $versionStart = $header.IndexOf("Version")
    $sourceStart = $header.IndexOf("Source")

    for ($i = $headerIndex + 1; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line.Trim() -match "^-+$") { continue }
        if ($line -match "No package found|No installed package|No matching package") { continue }
        if ($line.Length -lt ($idStart + 1)) { continue }

        $name = ""
        $id = ""
        $version = ""
        $source = $DefaultSource

        try {
            if ($versionStart -gt $idStart) {
                $name = $line.Substring(0, [Math]::Min($idStart, $line.Length)).Trim()
                $idEnd = [Math]::Min($versionStart, $line.Length)
                if ($idEnd -gt $idStart) { $id = $line.Substring($idStart, $idEnd - $idStart).Trim() }

                if ($sourceStart -gt $versionStart -and $line.Length -gt $versionStart) {
                    $versionEnd = [Math]::Min($sourceStart, $line.Length)
                    $version = $line.Substring($versionStart, $versionEnd - $versionStart).Trim()
                } elseif ($line.Length -gt $versionStart) {
                    $version = $line.Substring($versionStart).Trim()
                }

                if ($sourceStart -ge 0 -and $line.Length -gt $sourceStart) {
                    $source = $line.Substring($sourceStart).Trim()
                    if ($source -match "\s") { $source = ($source -split "\s+")[-1] }
                }
            } else {
                # Fallback: IDs rarely contain spaces; split from the right-looking package ID.
                $m = [regex]::Match($line.Trim(), "^(?<Name>.+?)\s{2,}(?<Id>\S+)\s+(?<Rest>.*)$")
                if ($m.Success) {
                    $name = $m.Groups["Name"].Value.Trim()
                    $id = $m.Groups["Id"].Value.Trim()
                    $rest = $m.Groups["Rest"].Value.Trim()
                    if ($rest) {
                        $parts = $rest -split "\s+"
                        $version = $parts[0]
                        $source = $parts[-1]
                    }
                }
            }
        } catch { continue }

        if ($id -and $id -notmatch "^[-]+$" -and $id -notmatch "^Id$") {
            $type = if ([string]$source -match "msstore|store") { "store" } else { "winget" }
            $results += [pscustomobject]@{
                Name    = if ($name) { $name } else { $id }
                Id      = $id
                Version = $version
                Source  = if ($source) { $source } else { $DefaultSource }
                Type    = $type
            }
        }
    }

    return @($results | Select-Object -First 50)
}

function Search-WingetApps {
    param(
        [Parameter(Mandatory=$true)][string]$Query,
        [Parameter(Mandatory=$true)][ValidateSet("winget", "msstore")][string]$Source
    )

    if (-not (Test-WingetAvailable)) {
        [Windows.MessageBox]::Show("winget was not found on this PC.`n`nInstall or update 'App Installer' from Microsoft Store, then try again.", "Winget Not Available", "OK", "Warning") | Out-Null
        return @()
    }

    $baseArgs = @(
        "search", $Query,
        "--source", $Source,
        "--accept-source-agreements",
        "--disable-interactivity"
    )

    $tableResult = Invoke-ExternalCommandCapture -FilePath "winget.exe" -Arguments $baseArgs -TimeoutSeconds 45
    $tableResults = ConvertFrom-WingetTableSearchOutput -Text ($tableResult.Output + "`n" + $tableResult.Error) -DefaultSource $Source
    return $tableResults
}

function Add-SearchResultItem {
    param($Result)

    $item = [Windows.Controls.ListBoxItem]::new()
    $item.Tag = $Result
    $item.Padding = [Windows.Thickness]::new(4)

    $stack = [Windows.Controls.StackPanel]::new()
    $title = [Windows.Controls.TextBlock]::new()
    $title.Text = $Result.Name
    $title.FontWeight = "SemiBold"
    $title.FontSize = 12
    $title.TextTrimming = "CharacterEllipsis"
    $title.ToolTip = $Result.Name

    $meta = [Windows.Controls.TextBlock]::new()
    $meta.Text = "ID: $($Result.Id)  |  $($Result.Source)"
    if ($Result.Version) { $meta.Text += "  |  $($Result.Version)" }
    if ($Result.Scope) { $meta.Text += "  |  scope: $($Result.Scope)" }
    $meta.FontSize = 10
    $meta.Foreground = "#C3CBD9"
    $meta.TextTrimming = "CharacterEllipsis"
    $meta.ToolTip = $meta.Text

    $stack.AddChild($title)
    $stack.AddChild($meta)
    $item.Content = $stack
    [void]$lstSearchResults.Items.Add($item)
}

function Show-AppSearchResults {
    param(
        [object[]]$Results,
        [string]$StatusPrefix = "Search"
    )

    $lstSearchResults.Items.Clear()
    # Keep the order winget returned, which puts the best matches first.
    $seen = @{}
    $script:SearchResults = @($Results | Where-Object { $_.Id -and -not $seen.ContainsKey($_.Id) -and ($seen[$_.Id] = $true) } | Select-Object -First 50)

    foreach ($r in $script:SearchResults) { Add-SearchResultItem -Result $r }

    if ($script:SearchResults.Count -eq 0) {
        $txtSearchStatus.Text = "$StatusPrefix complete: no matching apps found. Try a shorter search term."
    } else {
        $txtSearchStatus.Text = "$StatusPrefix complete: $($script:SearchResults.Count) result(s). Select one or more, then add."
    }
}

function Start-AppSearch {
    param([ValidateSet("winget", "msstore", "both")][string]$Mode)

    if (-not $btnSearchBoth.IsEnabled) { return }
    $query = $txtSearchApp.Text.Trim()
    if ($query -eq "") {
        [Windows.MessageBox]::Show("Type an app name first, for example: chrome, vlc, spotify, vscode.", "Missing Search Term", "OK", "Warning") | Out-Null
        return
    }

    # A GitHub link pasted into the search box is added as a project.
    if ($query -match "github\.com/" -and (ConvertTo-GitHubRepo $query)) {
        $txtCustomId.Text = $query
        $txtSearchApp.Text = ""
        Add-CustomApp
        return
    }

    $txtSearchStatus.Text = "Searching $Mode for '$query'..."
    $txtBottomStatus.Text = "Searching online app sources..."
    $lstSearchResults.Items.Clear()
    [System.Windows.Threading.Dispatcher]::CurrentDispatcher.Invoke([action]{}, [System.Windows.Threading.DispatcherPriority]::Background)

    # The window stays usable while searching, so block a second search until this one ends.
    foreach ($b in $btnSearchBoth, $btnSearchWinget, $btnSearchStore) { $b.IsEnabled = $false }
    $results = @()
    if ($Mode -eq "winget" -or $Mode -eq "both") { $results += Search-WingetApps -Query $query -Source "winget" }
    if ($Mode -eq "msstore" -or $Mode -eq "both") { $results += Search-WingetApps -Query $query -Source "msstore" }

    foreach ($b in $btnSearchBoth, $btnSearchWinget, $btnSearchStore) { $b.IsEnabled = $true }
    Show-AppSearchResults -Results $results -StatusPrefix "Search"
    $txtBottomStatus.Text = "Search complete"
}

function Add-SelectedSearchResults {
    $items = @($lstSearchResults.SelectedItems)
    if ($items.Count -eq 0) {
        [Windows.MessageBox]::Show("Select one or more search results first.", "Nothing Selected", "OK", "Warning") | Out-Null
        return
    }

    # Determine target category from search dropdown
    $targetCategory = "Custom Apps"
    if ($cboSearchCategory.SelectedItem) {
        $selectedCat = [string]$cboSearchCategory.SelectedItem
        if ($selectedCat -eq "Create New...") {
            $newCatName = $txtSearchNewCategoryName.Text.Trim()
            if ($newCatName -eq "") {
                [Windows.MessageBox]::Show("Enter a name for the new category.", "Missing Category Name", "OK", "Warning") | Out-Null
                return
            }
            # Validate the new category name
            $validations = @("Custom Apps", "Create New...")
            foreach ($predef in $AppCategories.Keys) { $validations += $predef }
            foreach ($userCat in $script:UserCategories.Keys) { $validations += $userCat }
            if ($newCatName -in $validations) {
                [Windows.MessageBox]::Show("A category named '$newCatName' already exists. Choose a different name.", "Duplicate Category", "OK", "Warning") | Out-Null
                return
            }
            $created = Add-UserCategory -CategoryName $newCatName
            if (-not $created) { return }
            $targetCategory = $newCatName
        } else {
            $targetCategory = $selectedCat
        }
    }

    $added = 0
    foreach ($item in $items) {
        $r = $item.Tag
        if ($r) {
            $ok = Add-CustomAppDefinition -Id $r.Id -Name $r.Name -Type $r.Type -Selected $true -Scope $r.Scope -Category $targetCategory -Quiet
            if ($ok) { $added++ }
        }
    }

    UpdateSelectedCount
    $txtBottomStatus.Text = "Added/selected $added app(s) from results to $targetCategory"
}

function Load-PopularCategory {
    $catName = [string]$cboPopularCategory.SelectedItem
    if (-not $catName -or -not $PopularAppCatalog.Contains($catName)) {
        [Windows.MessageBox]::Show("Choose a popular-app category first.", "No Category", "OK", "Warning") | Out-Null
        return
    }

    $results = @()
    foreach ($app in $PopularAppCatalog[$catName]) {
        $results += [pscustomobject]@{
            Name    = $app.Name
            Id      = $app.Id
            Version = ""
            Source  = $app.Source
            Type    = $app.Type
            Scope   = $app.Scope
        }
    }
    Show-AppSearchResults -Results $results -StatusPrefix "Loaded $catName"
    $txtBottomStatus.Text = "Loaded popular category: $catName"
}

function Invoke-WingetInstall {
    param($AppId, $AppName, $Scope)

    if (-not (Test-WingetAvailable)) {
        Write-ProgressStatus -AppId $AppId -AppName $AppName -Status "Failed" -ErrorDetail "winget not found. Install/update App Installer from Microsoft Store."
        return
    }

    Write-ProgressStatus -AppId $AppId -AppName $AppName -Status "Installing"
    # If another language of this app is installed, update that one.
    $installed = $script:InstalledApps[$AppId]
    $packageId = if ($installed -and $installed.ActualId) { $installed.ActualId } else { $AppId }
    $args = @(
        "install", "--id", $packageId,
        "--source", "winget",
        "--exact",
        "--accept-package-agreements",
        "--accept-source-agreements",
        "--disable-interactivity"
    )
    if ($Scope -and $Scope.Trim() -ne "") {
        $args += @("--scope", $Scope.Trim())
    }
    $result = Invoke-ExternalCommandCapture -FilePath "winget.exe" -Arguments $args -TimeoutSeconds 3600
    $successText = Get-InstallSuccessText -ExitCode $result.ExitCode
    if ($successText) {
        Write-ProgressStatus -AppId $AppId -AppName $AppName -Status "Done" -ErrorDetail $successText
    } else {
        $detail = Get-WingetFailureText $result
        if ($detail.Length -gt 180) { $detail = $detail.Substring(0, 180) + "..." }
        Write-ProgressStatus -AppId $AppId -AppName $AppName -Status "Failed" -ErrorDetail $detail
    }
}

function Invoke-StoreInstall {
    param($StoreId, $AppName)

    if (-not (Test-WingetAvailable)) {
        Write-ProgressStatus -AppId $StoreId -AppName $AppName -Status "Failed" -ErrorDetail "winget not found. Install/update App Installer from Microsoft Store."
        return
    }

    Write-ProgressStatus -AppId $StoreId -AppName $AppName -Status "Installing"
    $args = @(
        "install", "--id", $StoreId,
        "--source", "msstore",
        "--exact",
        "--accept-package-agreements",
        "--accept-source-agreements",
        "--disable-interactivity"
    )
    $result = Invoke-ExternalCommandCapture -FilePath "winget.exe" -Arguments $args -TimeoutSeconds 3600
    $successText = Get-InstallSuccessText -ExitCode $result.ExitCode
    if ($successText) {
        Write-ProgressStatus -AppId $StoreId -AppName $AppName -Status "Done" -ErrorDetail $successText
    } else {
        $detail = Get-WingetFailureText $result
        if ($detail.Length -gt 180) { $detail = $detail.Substring(0, 180) + "..." }
        Write-ProgressStatus -AppId $StoreId -AppName $AppName -Status "Failed" -ErrorDetail $detail
    }
}

function Test-SafeDirectUrl {
    param([string]$Url)
    try {
        $uri = [System.Uri]::new($Url)
        if ($uri.Scheme -ne "https") { return "Only HTTPS direct-download URLs are allowed." }
        $allowedExtensions = @(".exe", ".msi", ".msix", ".msixbundle", ".appx", ".appxbundle")
        $ext = [System.IO.Path]::GetExtension($uri.AbsolutePath).ToLowerInvariant()
        if ($ext -notin $allowedExtensions) {
            return "Only direct installer links ending in .exe, .msi, .msix, .msixbundle, .appx, or .appxbundle are allowed."
        }
        return $null
    } catch {
        return "The direct-download URL is not valid."
    }
}

# Where single-file apps are kept.
function Get-PortableAppPath {
    param([string]$AppName)
    return (Join-Path ([Environment]::GetFolderPath("LocalApplicationData")) "Programs\$AppName\$AppName.exe")
}

function Invoke-DirectInstall {
    param($Url, $AppName, $AppId = $Url, [string]$Sha256, [bool]$Portable)

    $urlProblem = Test-SafeDirectUrl -Url $Url
    if ($urlProblem) {
        Write-ProgressStatus -AppId $AppId -AppName $AppName -Status "Failed" -ErrorDetail $urlProblem
        return
    }

    Write-ProgressStatus -AppId $AppId -AppName $AppName -Status "Installing"
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor [Net.SecurityProtocolType]::Tls13
    } catch {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    }

    try {
        $uri = [System.Uri]::new($Url)
        $ext = [System.IO.Path]::GetExtension($uri.AbsolutePath).ToLowerInvariant()
        $tempFile = Join-Path $env:TEMP ("Installer_" + [System.Guid]::NewGuid().ToString("N") + $ext)
        Invoke-ResponsiveDownload -Uri $Url -OutFile $tempFile

        # Stop if the file is not the one that was published, or was changed after it was signed.
        $damaged = ($Sha256 -and (Get-FileHash -LiteralPath $tempFile -Algorithm SHA256).Hash -ne $Sha256)
        if ($damaged -or (Get-AuthenticodeSignature -LiteralPath $tempFile).Status -eq "HashMismatch") {
            Remove-Item -LiteralPath $tempFile -Force -ErrorAction SilentlyContinue
            throw "The downloaded file is damaged or has been altered, so it was not run."
        }

        if ($Portable) {
            $target = Get-PortableAppPath $AppName
            New-Item -ItemType Directory -Path (Split-Path $target) -Force | Out-Null
            Copy-Item -LiteralPath $tempFile -Destination $target -Force
            Remove-Item -LiteralPath $tempFile -Force -ErrorAction SilentlyContinue
            $shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path ([Environment]::GetFolderPath("Programs")) "$AppName.lnk"))
            $shortcut.TargetPath = $target
            $shortcut.WorkingDirectory = Split-Path $target
            $shortcut.Save()
            Write-ProgressStatus -AppId $AppId -AppName $AppName -Status "Done" -ErrorDetail "Done - added to the Start menu"
            return
        }

        if ($ext -eq ".msi") {
            $result = Invoke-ExternalCommand -FilePath "msiexec.exe" -Arguments @("/i", $tempFile, "/qn", "/norestart")
        } elseif ($ext -in @(".msix", ".msixbundle", ".appx", ".appxbundle")) {
            Add-AppxPackage -Path $tempFile -ErrorAction Stop
            $result = [pscustomobject]@{ ExitCode = 0; Output = "" }
        } else {
            # Common silent switches. Some installers ignore these; such apps may fail and should be installed through winget when possible.
            $result = Invoke-ExternalCommand -FilePath $tempFile -Arguments @("/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART", "/S", "/silent")
        }

        Remove-Item -Path $tempFile -Force -ErrorAction SilentlyContinue
        if ($result.ExitCode -in @(0, 3010)) {
            Write-ProgressStatus -AppId $AppId -AppName $AppName -Status "Done" -ErrorDetail (Get-InstallSuccessText -ExitCode $result.ExitCode)
        } else {
            $detail = if ($result.Output) { $result.Output } else { "Exit code: $($result.ExitCode)" }
            if ($detail.Length -gt 180) { $detail = $detail.Substring(0, 180) + "..." }
            Write-ProgressStatus -AppId $AppId -AppName $AppName -Status "Failed" -ErrorDetail $detail
        }
    } catch {
        Write-ProgressStatus -AppId $AppId -AppName $AppName -Status "Failed" -ErrorDetail $_.Exception.Message
    }
}

function Invoke-SafeInCloudInstall {
    param($AppId, $AppName)
    Invoke-DirectInstall -Url $SafeInCloudUrl -AppName $AppName -AppId $AppId
}

function Invoke-OfficeInstall {
    param($AppId, $AppName)
    Write-ProgressStatus -AppId $AppId -AppName $AppName -Status "Installing"

    try {
        Update-OfficeSettingsFromUi
        $workingFolder = Get-OfficeWorkingFolder
        if ([string]::IsNullOrWhiteSpace($workingFolder)) {
            throw "Could not determine an Office working folder. Choose 'Install from Microsoft CDN', choose 'Download Office files for offline reuse', or enter a valid local Office cache folder."
        }

        $isLocalCacheInstall = ($script:OfficeSettings.InstallMode -eq "Install from local Office cache")
        if ($isLocalCacheInstall) {
            if (-not (Test-Path -LiteralPath $workingFolder)) {
                throw "The local Office cache folder does not exist: $workingFolder"
            }
        } else {
            if (-not (Test-Path -LiteralPath $workingFolder)) {
                New-Item -ItemType Directory -Path $workingFolder -Force | Out-Null
            }
        }

        $setupPath  = Join-Path $workingFolder "setup.exe"
        $configPath = Join-Path $workingFolder "configuration.xml"

        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor [Net.SecurityProtocolType]::Tls13
        } catch {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        }

        if (-not (Test-Path -LiteralPath $setupPath)) {
            Invoke-ResponsiveDownload -Uri $OfficeInstallerUrl -OutFile $setupPath
        }

        $action = if ($script:OfficeSettings.InstallMode -eq "Download Office files for offline reuse") { "download" } else { "configure" }
        $saved = Save-OfficeConfigXml -Silent -TargetPath $configPath -Action $action
        if (-not $saved) { throw "Could not generate Office configuration XML." }

        $existingOffice = Get-ExistingOfficeSummary
        Add-InstallLog -AppId $AppId -AppName $AppName -Status "Info" -Detail "Office settings: $(Get-OfficeSummaryText). Existing Office: $existingOffice"

        if ($action -eq "download") {
            $result = Invoke-ExternalCommand -FilePath $setupPath -Arguments @("/download", $configPath) -WorkingDirectory $workingFolder
        } else {
            if ($isLocalCacheInstall -and -not (Test-Path -LiteralPath $workingFolder)) {
                throw "The local Office cache folder does not exist: $workingFolder"
            }
            $result = Invoke-ExternalCommand -FilePath $setupPath -Arguments @("/configure", $configPath) -WorkingDirectory $workingFolder
        }

        if ($result.ExitCode -eq 0) {
            $doneText = if ($action -eq "download") { "Downloaded Office files to $workingFolder" } else { "Done" }
            Write-ProgressStatus -AppId $AppId -AppName $AppName -Status "Done" -ErrorDetail $doneText
        } else {
            $detail = if ($result.Output) { $result.Output } else { "ODT exit code: $($result.ExitCode)" }
            if ($detail.Length -gt 180) { $detail = $detail.Substring(0, 180) + "..." }
            Write-ProgressStatus -AppId $AppId -AppName $AppName -Status "Failed" -ErrorDetail $detail
        }
    } catch {
        Write-ProgressStatus -AppId $AppId -AppName $AppName -Status "Failed" -ErrorDetail $_.Exception.Message
    }
}

function Invoke-PhotoViewerSetup {
    param($AppId, $AppName)
    Write-ProgressStatus -AppId $AppId -AppName $AppName -Status "Installing"
    try {
        $capPath = "HKLM:\SOFTWARE\Microsoft\Windows Photo Viewer\Capabilities\FileAssociations"
        if (-not (Test-Path $capPath)) { New-Item -Path $capPath -Force | Out-Null }
        foreach ($ext in $ImageExtensions) {
            Set-ItemProperty -Path $capPath -Name $ext -Value "PhotoViewer.FileAssoc.Tiff" -Force
        }
        Write-ProgressStatus -AppId $AppId -AppName $AppName -Status "Done"
        Start-Process "ms-settings:defaultapps" -ErrorAction SilentlyContinue
    } catch {
        Write-ProgressStatus -AppId $AppId -AppName $AppName -Status "Failed" -ErrorDetail $_.Exception.Message
    }
}

# ====================================================================
# PROGRESS TRACKING
# ====================================================================
$script:ProgressData = [hashtable]::Synchronized(@{
    Total     = 0
    Completed = 0
    Failed    = 0
    Skipped   = 0
    Statuses  = @{}
    Running   = $false
})
$script:StatusControls = @{}


function Add-InstallLog {
    param(
        [string]$AppId,
        [string]$AppName,
        [string]$Status,
        [string]$Detail
    )
    try {
        [void]$script:InstallLog.Add([pscustomobject]@{
            Timestamp = (Get-Date).ToString("s")
            AppId     = $AppId
            AppName   = $AppName
            Status    = $Status
            Detail    = $Detail
        })
    } catch { }
}

function Export-InstallLog {
    try {
        if ($script:InstallLog.Count -eq 0) {
            [Windows.MessageBox]::Show("There is no install log to export yet.", "No Log", "OK", "Information") | Out-Null
            return
        }
        $dialog = [System.Windows.Forms.SaveFileDialog]::new()
        $dialog.Filter = "CSV log (*.csv)|*.csv|Text log (*.txt)|*.txt|All files (*.*)|*.*"
        $dialog.Title = "Export installation log"
        $dialog.FileName = "Install-Apps-Log.csv"
        if ($dialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
        if ($dialog.FileName.ToLowerInvariant().EndsWith(".txt")) {
            $lines = $script:InstallLog | ForEach-Object { "[$($_.Timestamp)] $($_.Status) - $($_.AppName) ($($_.AppId)) - $($_.Detail)" }
            $lines | Set-Content -LiteralPath $dialog.FileName -Encoding UTF8
        } else {
            $script:InstallLog | Export-Csv -LiteralPath $dialog.FileName -NoTypeInformation -Encoding UTF8
        }
        $txtBottomStatus.Text = "Exported install log: $($dialog.FileName)"
        [Windows.MessageBox]::Show("Installation log exported successfully.", "Log Exported", "OK", "Information") | Out-Null
    } catch {
        [Windows.MessageBox]::Show("Could not export the installation log:`n`n$($_.Exception.Message)", "Export Log Error", "OK", "Error") | Out-Null
    }
}

function Show-CompletionActions {
    $panelCompletionActions.Visibility = "Visible"
    $btnExportLog.IsEnabled = ($script:InstallLog.Count -gt 0)
    $btnRetryFailed.IsEnabled = (($script:ProgressData.Failed + $script:ProgressData.Skipped) -gt 0)
    $txtInstallSummary.Text = ""
}

function Reset-CompletionState {
    $script:InstallCompleted = $false
    $script:InstallHadFailures = $false
    $script:FailedAppIds = @()
    $panelCompletionActions.Visibility = "Collapsed"
    $txtInstallSummary.Text = ""
}

function Retry-FailedApps {
    $apps = @($script:LastSelectedApps | Where-Object { $_.Id -in $script:FailedAppIds })
    if ($apps.Count -eq 0) { return }
    Reset-CompletionState
    Start-Installation -Apps $apps
}

function Write-ProgressStatus {
    param($AppId, $AppName, $Status, $ErrorDetail)
    $script:ProgressData.Statuses[$AppId] = @{
        AppName = $AppName
        Status  = $Status
        Error   = $ErrorDetail
    }
    Add-InstallLog -AppId $AppId -AppName $AppName -Status $Status -Detail $ErrorDetail
    # Also goes to the launcher's log file.
    if ($Status -ne "Pending") { Write-Host "$(Get-Date -Format 'HH:mm:ss')  $Status  $AppName  $ErrorDetail" }
    $window.Dispatcher.Invoke([action]{
        UpdateProgressUI -AppId $AppId -AppName $AppName -Status $Status -ErrorDetail $ErrorDetail
    }, "Normal")
}

function UpdateProgressUI {
    param($AppId, $AppName, $Status, $ErrorDetail)
    if (-not $script:StatusControls.ContainsKey($AppId)) {
        $row = [Windows.Controls.StackPanel]::new()
        $row.Orientation = "Horizontal"
        $row.Margin = [Windows.Thickness]::new(0, 3, 0, 3)

        $icon = [Windows.Controls.TextBlock]::new()
        $icon.Width = 72
        $icon.FontSize = 14
        $icon.Text = "  "

        $label = [Windows.Controls.TextBlock]::new()
        $label.FontSize = 13
        $label.Width = 340
        $label.TextTrimming = "CharacterEllipsis"

        $detail = [Windows.Controls.TextBlock]::new()
        $detail.FontSize = 11
        $detail.Foreground = "#C3CBD9"

        $row.AddChild($icon)
        $row.AddChild($label)
        $row.AddChild($detail)
        $statusPanel.AddChild($row)

        $script:StatusControls[$AppId] = @{
            Row    = $row
            Icon   = $icon
            Label  = $label
            Detail = $detail
        }
    }

    $ctrl = $script:StatusControls[$AppId]
    $ctrl.Label.Text = $AppName

    switch ($Status) {
        "Pending"    { $ctrl.Icon.Text = "[WAIT]"; $ctrl.Icon.Foreground = "#AEB7C7";     $ctrl.Detail.Text = "Waiting..." }
        "Installing" { $ctrl.Icon.Text = "[...]"; $ctrl.Icon.Foreground = "#EBCB8B"; $ctrl.Detail.Text = "Installing..."; $ctrl.Row.BringIntoView() }
        "Skipped"    { $ctrl.Icon.Text = "[SKIPPED]"; $ctrl.Icon.Foreground = "#AEB7C7"; $ctrl.Detail.Text = "Skipped"; $script:ProgressData.Skipped++ }
        "Done"       { $ctrl.Icon.Text = "[OK]"; $ctrl.Icon.Foreground = "#A3BE8C"; $ctrl.Detail.Text = if ($ErrorDetail) { $ErrorDetail } else { "Done" }; $script:ProgressData.Completed++ }
        "Failed"     { $ctrl.Icon.Text = "[FAILED]"; $ctrl.Icon.Foreground = "#E6929A"; $ctrl.Detail.Text = if ($ErrorDetail) { $ErrorDetail } else { "Failed" }; $script:ProgressData.Failed++ }
    }

    $total = $script:ProgressData.Total
    $done  = $script:ProgressData.Completed + $script:ProgressData.Failed + $script:ProgressData.Skipped
    $unfinished = $script:ProgressData.Failed + $script:ProgressData.Skipped
    if ($total -gt 0) {
        $progressMain.Value = ($done / $total) * 100
        $txtProgressLabel.Text = "$done of $total completed"
    }
    if ($done -ge $total -and $total -gt 0) {
        $script:ProgressData.Running = $false
        $script:InstallCompleted = $true
        $script:InstallHadFailures = ($unfinished -gt 0)
        $txtProgressTitle.Text = "FINISHED"
        $btnStopInstall.Visibility = "Collapsed"
        $script:FailedAppIds = @($script:ProgressData.Statuses.Keys | Where-Object { $script:ProgressData.Statuses[$_].Status -in @("Failed", "Skipped") })
        $txtProgressLabel.Text = "$($script:ProgressData.Completed) succeeded, $($script:ProgressData.Failed) failed, $($script:ProgressData.Skipped) skipped."
        $txtProgressLabel.Foreground = if ($script:ProgressData.Failed -eq 0) { "#A3BE8C" } else { "#E6929A" }
        $txtProgressSub.Text = if ($unfinished -eq 0) { "Installation completed successfully." } else { "Some apps were not installed. The reason is shown beside each one." }
        Show-CompletionActions
        $btnInstall.IsEnabled = $true
        $btnInstall.Content = if ($unfinished -eq 0) { "Close App" } else { "Review Failed Items" }
    }
}

# ====================================================================
# INSTALL ORCHESTRATOR
# ====================================================================
function Start-Installation {
    param([object[]]$Apps)   # set when retrying; otherwise the ticked apps are used

    if ($script:ProgressData.Running) { return }
    if ($script:InstallCompleted -and -not $script:ProgressData.Running) {
        if (-not $script:InstallHadFailures) {
            $window.Close()
            return
        } else {
            $progressOverlay.Visibility = "Visible"
            return
        }
    }

    Reset-CompletionState
    Update-OfficeSettingsFromUi
    $selectedApps = @($Apps | Where-Object { $_ })
    if (-not $Apps) {
        # Collect the ticked apps
        # Follow the on-screen order (a plain hashtable has no reliable order).
        foreach ($catName in $AppCategories.Keys) {
            foreach ($app in $AppCategories[$catName]) {
                if ($AllCheckboxes[$app.Id].IsChecked -eq $true) { $selectedApps += $app }
            }
        }
        # Collect custom selected apps
        foreach ($kv in $script:CustomCheckboxes.GetEnumerator()) {
            if ($kv.Value.CheckBox.IsChecked -eq $true) {
                $selectedApps += $kv.Value.AppDef
            }
        }
    }

    if ($selectedApps.Count -eq 0) {
        [Windows.MessageBox]::Show("No apps selected. Please check the apps you want to install.", "Nothing Selected", "OK", "Warning")
        return
    }

    $officeSelected = @($selectedApps | Where-Object { $_.Type -eq "odt" })
    $officeSummary = ""
    if ($officeSelected.Count -gt 0) {
        $existing = Get-ExistingOfficeSummary
        $officeSummary = "`n`nOffice configuration:`n  - $(Get-OfficeSummaryText)`n  - Mode: $($script:OfficeSettings.InstallMode)`n  - Existing Office check:`n    $($existing -replace "`n", "`n    ")"
    }
    $appNames = ($selectedApps | ForEach-Object { "  - " + $_.Name }) -join "`n"
    if (-not $Apps) {
        $confirm = [Windows.MessageBox]::Show("The following apps will be installed:`n`n$appNames$officeSummary`n`nProceed?", "Confirm Installation", "YesNo", "Question")
        if ($confirm -ne "Yes") { return }
        Save-Selection
    }

    # Reset progress
    $script:ProgressData.Total     = $selectedApps.Count
    $script:ProgressData.Completed = 0
    $script:ProgressData.Failed    = 0
    $script:ProgressData.Skipped   = 0
    $script:ProgressData.Statuses.Clear()
    $script:ProgressData.Running   = $true
    $script:StatusControls.Clear()
    $script:CurrentAppMap = @{}
    foreach ($app in $selectedApps) { $script:CurrentAppMap[$app.Id] = $app }
    $script:LastSelectedApps = @($selectedApps)
    [void]$script:InstallLog.Clear()
    $statusPanel.Children.Clear()
    $progressMain.Value = 0
    $txtProgressLabel.Text = "Starting..."
    $txtProgressLabel.Foreground = "#ECEFF4"
    $txtProgressSub.Text = "You can keep using your PC while this runs."
    $txtProgressTitle.Text = "INSTALLING"
    $btnStopInstall.Visibility = "Visible"
    $btnStopInstall.IsEnabled = $true
    $btnStopInstall.Content = "Stop after this app"
    $txtInstallSummary.Text = ""
    $panelCompletionActions.Visibility = "Collapsed"

    $progressOverlay.Visibility = "Visible"
    $btnInstall.IsEnabled = $false
    $btnInstall.Content = "Installing..."

    foreach ($app in $selectedApps) {
        Write-ProgressStatus -AppId $app.Id -AppName $app.Name -Status "Pending"
    }

    # Run installation sequentially in the current STA session. The helpers call Update-Ui while
    # waiting, so the window stays responsive without needing a separate runspace.
    $script:CancelRequested = $false
    foreach ($app in $selectedApps) {
        if ($script:CancelRequested) {
            Write-ProgressStatus -AppId $app.Id -AppName $app.Name -Status "Skipped"
            continue
        }
        switch ($app.Type) {
            "winget"   { Invoke-WingetInstall   -AppId $app.Id -AppName $app.Name -Scope $app.Scope }
            "store"    { Invoke-StoreInstall    -StoreId $app.Id -AppName $app.Name }
            "direct"   {
                if ($app.Id -eq "SafeInCloud") {
                    Invoke-SafeInCloudInstall -AppId $app.Id -AppName $app.Name
                } else {
                    Invoke-DirectInstall -Url $app.Id -AppName $app.Name
                }
            }
            "github"   { Invoke-GitHubInstall   -Repo $app.Id -AppName $app.Name -Portable ([bool]$app.Portable) }
            "odt"      { Invoke-OfficeInstall    -AppId $app.Id -AppName $app.Name }
            "registry" { Invoke-PhotoViewerSetup -AppId $app.Id -AppName $app.Name }
            default    { Write-ProgressStatus -AppId $app.Id -AppName $app.Name -Status "Failed" -ErrorDetail "Unknown app type: $($app.Type)" }
        }
        [System.Windows.Threading.Dispatcher]::CurrentDispatcher.Invoke([action]{}, [System.Windows.Threading.DispatcherPriority]::Background)
    }

}

# ====================================================================
# EVENT HANDLERS
# ====================================================================
$btnFull.Add_Click({
    foreach ($cb in @(Get-AllAppCheckBoxes)) { Set-AppTick $cb $true }
    $txtBottomStatus.Text = "Selected every app you do not already have"
})

$btnMinimal.Add_Click({
    $minIds = $Presets["Minimal"].Apps
    foreach ($cb in @(Get-AllAppCheckBoxes)) { Set-AppTick $cb ($cb.Tag.Id -in $minIds) }
    $txtBottomStatus.Text = "Selected the essentials, except apps you already have"
})

$btnUpdates.Add_Click({
    foreach ($cb in @(Get-AllAppCheckBoxes)) {
        $state = $script:InstalledApps[$cb.Tag.Id]
        if ($state -and $state.Available) { $cb.IsChecked = $true }
    }
    $txtBottomStatus.Text = "Ticked installed apps that have an update"
})

$btnClear.Add_Click({
    foreach ($cb in @(Get-AllAppCheckBoxes)) { Set-AppTick $cb $false }
    $txtBottomStatus.Text = "Nothing selected"
})

$window.FindName("BtnGoToAdd").Add_Click({
    $window.FindName("MainTabs").SelectedIndex = 1
    [void]$txtSearchApp.Focus()
})

$txtFilter.Add_TextChanged({ Update-ChecklistView })
$chkHideInstalled.Add_Click({ Update-ChecklistView })

# Office wizard handlers
$btnOfficeBasic.Add_Click({ Set-OfficeSelectedApps -Apps @("Word", "Excel", "PowerPoint") })
$btnOfficeBusiness.Add_Click({ Set-OfficeSelectedApps -Apps @("Word", "Excel", "PowerPoint", "Outlook") })
$btnOfficeStudent.Add_Click({ Set-OfficeSelectedApps -Apps @("Word", "Excel", "PowerPoint", "OneNote") })
$btnOfficeFull.Add_Click({ Set-OfficeSelectedApps -Apps $OfficeSelectableApps })
$btnOfficePreviewXml.Add_Click({ Preview-OfficeConfigXml })
$btnOfficeSaveXml.Add_Click({ [void](Save-OfficeConfigXml) })
$btnOfficeAdd.Add_Click({ Add-OrUpdateOfficeSelection })
$cboOfficeVersion.Add_SelectionChanged({ Update-OfficeStatusAndCheckbox })
$cboOfficeArch.Add_SelectionChanged({ Update-OfficeStatusAndCheckbox })
$cboOfficeLanguage.Add_SelectionChanged({ Update-OfficeStatusAndCheckbox })
$cboOfficeInstallMode.Add_SelectionChanged({ Update-OfficeStatusAndCheckbox })
$chkOfficeRemoveMSI.Add_Checked({ Update-OfficeStatusAndCheckbox })
$chkOfficeRemoveMSI.Add_Unchecked({ Update-OfficeStatusAndCheckbox })
$chkOfficeQuiet.Add_Checked({ Update-OfficeStatusAndCheckbox })
$chkOfficeQuiet.Add_Unchecked({ Update-OfficeStatusAndCheckbox })
foreach ($officeCb in @($chkOfficeWord,$chkOfficeExcel,$chkOfficePowerPoint,$chkOfficeOutlook,$chkOfficeOneNote,$chkOfficeAccess,$chkOfficePublisher,$chkOfficeTeams,$chkOfficeOneDrive)) {
    $officeCb.Add_Checked({ Update-OfficeStatusAndCheckbox })
    $officeCb.Add_Unchecked({ Update-OfficeStatusAndCheckbox })
}

# Online search handlers
$btnSearchWinget.Add_Click({ Start-AppSearch -Mode "winget" })
$btnSearchStore.Add_Click({ Start-AppSearch -Mode "msstore" })
$btnSearchBoth.Add_Click({ Start-AppSearch -Mode "both" })
$btnAddSearchSelected.Add_Click({ Add-SelectedSearchResults })
$btnClearSearchResults.Add_Click({
    $lstSearchResults.Items.Clear()
    $script:SearchResults = @()
    $txtSearchStatus.Text = "Search results cleared."
})

$txtSearchApp.Add_KeyDown({
    param($sender, $e)
    if ($e.Key -eq "Return") {
        Start-AppSearch -Mode "both"
        $e.Handled = $true
    }
})

# Popular app handlers
$btnLoadPopular.Add_Click({ Load-PopularCategory })

# Advanced/custom add handlers
$btnAddCustom.Add_Click({ Add-CustomApp })

# Category dropdown — show/hide new category name field
$cboCustomCategory.Add_SelectionChanged({ Update-NewCategoryFieldVisibility })

# Search category dropdown — show/hide new category name field
$cboSearchCategory.Add_SelectionChanged({ Update-SearchNewCategoryFieldVisibility })

# Allow pressing Enter in the textbox to add
$txtCustomId.Add_KeyDown({
    param($sender, $e)
    if ($e.Key -eq "Return") {
        Add-CustomApp
        $e.Handled = $true
    }
})

# Import/export handlers
$btnExportAppList.Add_Click({ Export-AppList })
$btnImportAppList.Add_Click({ Import-AppList })

$btnInstall.Add_Click({ Start-Installation })
$btnExportLog.Add_Click({ Export-InstallLog })
$btnRetryFailed.Add_Click({ Retry-FailedApps })
$btnStopInstall.Add_Click({
    $script:CancelRequested = $true
    $btnStopInstall.IsEnabled = $false
    $btnStopInstall.Content = "Stopping after this app..."
})
$btnBackToSelection.Add_Click({
    $progressOverlay.Visibility = "Collapsed"
    Reset-CompletionState
    UpdateSelectedCount
    Update-InstalledState
})
$btnCloseApp.Add_Click({ $window.Close() })

$window.Add_Closing({
    param($sender, $e)
    if (-not $script:ProgressData.Running) { Save-Selection; return }
    $answer = [Windows.MessageBox]::Show("Apps are still being installed.`n`nClose anyway? The current installer will finish, and the remaining apps will be skipped.", "Installation in Progress", "YesNo", "Warning")
    if ($answer -eq "Yes") { $script:CancelRequested = $true } else { $e.Cancel = $true }
})

# ====================================================================
# LAUNCH
# ====================================================================
Build-PredefinedChecklist
Initialize-SystemStatus
Initialize-PopularCategories
Initialize-OfficeWizard
Initialize-CustomCategoryDropdown
Initialize-SearchCategoryDropdown
Restore-Selection
UpdateSelectedCount
Update-ChecklistView
$window.Add_ContentRendered({ Update-InstalledState })
$window.ShowDialog() | Out-Null