![PC Toolkit: set up, tidy and fine-tune your Windows PC. Free and open source.](docs/images/cover.png)

# PC Toolkit

One small Windows app that installs your programs, trims the Brave browser, frees up your screenshot keys and clears out what uninstalled apps leave behind.

**[Download PC Toolkit](https://github.com/godgeous/pc-toolkit/releases/latest/download/PC-Toolkit.exe)** (under 1 MB, for Windows 10 and 11) · [Guides](#guides) · [About](docs/about.md)

> ⭐ **Did it save you some clicks?** Please give it a star. It's the only *star-tup* item your PC will thank you for.

![The first screen, with a box for each of the four tools](docs/images/first-screen.png)

## Get started

1. [Download `PC-Toolkit.exe`](https://github.com/godgeous/pc-toolkit/releases/latest) and put it in a folder of its own.
2. Double-click it and pick a tool. Rest the mouse on any button to see what it does.

There is nothing to install. The first run creates a folder called `PC Toolkit data` beside the app for your settings, logs and the scripts it runs. To remove PC Toolkit, delete the app and that folder.

**"Windows protected your PC"?** The app is not code-signed, so Windows may warn about an unknown publisher. To run it anyway, choose **More info**, then **Run anyway**. If you would rather not, read the source and [build it yourself](#build-it-yourself).

## What it does

### Install apps and Office

Tick the apps you want and they are installed one after another. Apps you already have are marked, and so are updates and other editions, such as Brave Beta.

![The app list, with a few apps ticked and some marked as installed](docs/images/choose-apps.png)

Something missing? Search winget and the Microsoft Store, or paste a GitHub link and PC Toolkit finds the installer in the project's latest release.

![Searching for an app, with a box for pasting a GitHub link](docs/images/add-apps.png)

[Read the guide to installing apps](docs/install-apps.md)

### Slim down the Brave browser

Opens [SlimBrave Neo](https://github.com/ChaoticSi1ence/SlimBrave-Neo), which turns off Brave features you don't use, such as Rewards, Wallet and VPN. [Read the Brave guide](docs/slim-brave.md)

### Free your screenshot keys

Windows keeps Print Screen and Win+Shift+T for itself. One button frees them for an app such as [ShareX](https://getsharex.com/), and another gives them back. [Read the screenshot keys guide](docs/screenshot-keys.md)

### Clean up leftovers

Finds shortcuts that go nowhere, dead "Open with" entries and broken file types. You can scan and preview without changing anything, and a cleanup makes backups first. [Read the cleanup guide](docs/clean-up.md)

### Pick your colours

PC Toolkit starts in calm Nord blue. Prefer more colour? Press **Use Aurora colours** at the top of the first screen, and the app installer changes to match the next time you open it.

![The first screen in Aurora colours, with a different colour for each tool](docs/images/aurora-first-screen.png)

![The app list in Aurora colours](docs/images/aurora-choose-apps.png)

## Guides

- [Install apps and Office](docs/install-apps.md)
- [Slim down Brave](docs/slim-brave.md)
- [Screenshot keys](docs/screenshot-keys.md)
- [Clean up leftovers](docs/clean-up.md)
- [Problems and questions](docs/help.md)
- [About PC Toolkit](docs/about.md)

## Safety and privacy

- **Administrator permission:** buttons with a shield need it. Windows asks each time.
- **Privacy:** PC Toolkit has no accounts, ads or usage tracking. It goes online to search for, install and update apps, and to check for a SlimBrave update. It also asks GitHub once a day whether there is a newer PC Toolkit. To stop that, untick **Check once a day** at the bottom of the first screen.
- **Other people's apps:** each app belongs to its maker and has its own terms and privacy policy. Some come from small GitHub projects, so look at a project's page before installing it.
- **Logs:** files in `PC Toolkit data\Logs` include your Windows user name and PC name. Remove those before sharing a log.

## Build it yourself

The build uses the C# compiler that comes with Windows, so there is nothing extra to install. In the source folder, run:

```powershell
powershell -ExecutionPolicy Bypass -File .\App\Build.ps1
```

This creates `PC Toolkit.exe` in the same folder.

| Path | What it is |
|---|---|
| `scripts.json` | The boxes, buttons and tooltips on the first screen |
| `Scripts\` | The app installer, screenshot keys and cleanup scripts |
| `SlimBrave\` | SlimBrave Neo, unchanged, with its update script and recommended settings |
| `App\` | The window and the build script |
| `Launcher-Runner.ps1` | Runs each script and saves its log |
| `Start Launcher.bat` | The same tools as a text menu, without the exe |

You can also add a tool without building anything: put a `.ps1` file in `PC Toolkit data\Scripts` and it gets its own box the next time you open the app. Don't edit the built-in scripts there, because the app restores them.

## A note on AI

The PowerShell scripts behind PC Toolkit came first. I built some by hand and sourced others from elsewhere, and I was already using them before AI was involved.

I then used AI (Claude) to bring them together in a clearer form. It helped build the app window, rework and extend the scripts, and write these guides. [More about how it was made](docs/about.md#how-ai-was-used)

## Licence and credits

PC Toolkit is free software under the [GNU General Public License v3.0](LICENSE). It comes with no warranty.

It includes [SlimBrave Neo](https://github.com/ChaoticSi1ence/SlimBrave-Neo) by ChaoticSi1ence and contributors, also under GPL-3.0. The exact version is recorded in `SlimBrave\source.json`. The colours are based on [Nord](https://www.nordtheme.com/).

PC Toolkit is not affiliated with Microsoft, Brave or the makers of the apps it can install.
