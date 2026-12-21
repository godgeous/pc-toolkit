[Back to PC Toolkit](../README.md)

# Problems and questions

**Windows warns me when I open the app.**
PC Toolkit is not code-signed, so Windows doesn't recognise the publisher. Choose **More info**, then **Run anyway**, or [build it yourself](../README.md#build-it-yourself). Only download it from [this project's releases](https://github.com/godgeous/pc-toolkit/releases).

**It says winget is missing.**
Install or update [App Installer](https://apps.microsoft.com/detail/9NBLGGH4NNS1) from the Microsoft Store, then open PC Toolkit again.

**An app failed to install.**
Press **Retry failed or skipped**. If it fails again, close that app if it is open, check your connection, and read the reason in the list.

**A GitHub project can't be added.**
Its latest release may have no Windows installer. GitHub also limits how many lookups each connection can make in an hour, so try again later if you have added several.

**I have an app, but it isn't marked as installed.**
Portable copies often can't be detected. If it was installed normally, please [report it](https://github.com/godgeous/pc-toolkit/issues).

**Where are my settings and logs?**
In `PC Toolkit data`, beside the app. Press **Open data folder** on the first screen. If the app is somewhere it can't write, such as Program Files, the folder is in `%LOCALAPPDATA%` instead.

**Can I change the colours?**
Yes. Press **Use Aurora colours** at the top of the first screen, or **Use Nord blue** to go back. If the app installer is already open, close and reopen it to see the change. SlimBrave Neo keeps its own look.

**How do I update PC Toolkit?**
From version 1.2, PC Toolkit looks for a newer version once a day, when you open it, and tells you if there is one. **Get the update** opens the download page. You can also press **Check for updates**, or untick **Check once a day** to turn the daily check off.

To update, close PC Toolkit, download the new version and replace the old file. Keep the `PC Toolkit data` folder to keep your choices.

**How do I remove it?**
Delete the app and `PC Toolkit data`. Apps you installed stay. If you changed Brave or your screenshot keys, undo that first.

**How do I report a problem?**
[Open an issue](https://github.com/godgeous/pc-toolkit/issues) and say what you pressed and what happened. If you attach a log, remove your user name and PC name first.
