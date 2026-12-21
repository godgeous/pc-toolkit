[Back to PC Toolkit](../README.md)

# Install apps and Office

Press **Choose apps to install** on the first screen. Windows asks for administrator permission, because many installers need it.

You need an internet connection and [winget](https://learn.microsoft.com/windows/package-manager/winget/), which most up-to-date PCs already have as "App Installer".

## Choose your apps

![The app list](images/choose-apps.png)

1. Tick the apps you want. Type in **Find** to search names and descriptions.
2. Press **Install**. You see what will be installed and confirm it before anything starts.

The words beside an app tell you about your PC:

| Label | Meaning |
|---|---|
| installed | You already have it |
| update to 7.0 | You have it, and a newer version is available |
| you have Brave Beta | You have a different edition. Ticking the app also installs the standard one |

The buttons above the list save time:

- **Select all** ticks every app you don't already have. **Deselect all** clears the ticks.
- **Essentials** ticks a small starter set: Vivaldi, Firefox, Office, AdGuard, Safe In Cloud and Photo Viewer.
- **Updates** adds the apps you have that can be updated.
- **Save list** and **Load list** move your choices to another PC.

## While it installs

![Five apps being installed, with three finished](images/progress.png)

You can keep using your PC. **Stop after this app** finishes the current app and skips the rest. At the end you can retry anything that failed or was skipped, and save a log.

## Add an app that isn't listed

Open the **Add more apps** tab.

![Searching for an app](images/add-apps.png)

- **Search:** type a name, press Enter, pick one or more results, then press **Add selected**.
- **GitHub link:** paste a project's address, such as `https://github.com/ShareX/ShareX`, and press **Add app**. PC Toolkit finds the installer in the latest release, shows you the file and asks before adding it. The project must publish an `.exe`, `.msi` or `.msix` file.
- **Direct link:** paste an `https` link to an `.exe` or `.msi` file.

Anyone can publish on GitHub, so only add projects you trust. When GitHub lists a fingerprint for the file, PC Toolkit checks that the download matches it. That shows the file arrived intact, not that the project is safe.

## Set up Microsoft Office

Open the **Office setup** tab.

![Choosing an Office edition and its apps](images/office.png)

1. Choose your edition and tick the apps you want, such as Word and Excel.
2. Press **Add Office to my selection**, then **Install**.

- You need your own Microsoft 365 subscription or Office licence. PC Toolkit uses Microsoft's own setup tool and does not activate Office.
- **Remove old MSI Office versions if found** is ticked to begin with. It uninstalls older versions, such as Office 2016 installed from a disc. Untick it if you want to keep them.

## Where the apps come from

Most come from winget or the Microsoft Store. These don't:

- **Office** and **Safe In Cloud** come straight from their makers.
- **Arke, Parla, Kept** and **Simple SMS** come from their latest GitHub release.
- **Windows Photo Viewer** is already part of Windows. PC Toolkit switches it back on, and you then set it as your default.

Simple SMS has no installer, so it is saved in `%LOCALAPPDATA%\Programs\Simple SMS` with a Start menu shortcut. To remove it, delete both. It is made by the author of PC Toolkit.
