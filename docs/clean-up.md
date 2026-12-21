[Back to PC Toolkit](../README.md)

# Clean up leftovers

Uninstalled apps often leave things behind. This tool looks for:

- shortcuts to programs that no longer exist
- "Open with" entries for missing programs
- file types still linked to an app that has gone

It doesn't delete your documents, and it doesn't look for junk files or temporary files.

## Use it safely

1. Press **Scan**. It changes nothing and saves reports you can open in Excel or Notepad.
2. Press **Preview** to see exactly what a cleanup would remove. This also changes nothing.
3. If the list looks right, press **Clean up**.

Shortcuts to a drive that isn't connected, such as an unplugged USB drive, are left alone.

## Where things are saved

Each run makes a folder in your user folder, named `OrphanCleanup_` plus the date and time:

| Folder | What's in it |
|---|---|
| `Reports` | Lists of what was found |
| `RegistryBackups` | A copy of each registry entry, made before it was removed |
| `RemovedShortcuts` | The shortcuts that were moved out |

## Put something back

- **A registry entry:** double-click its `.reg` file in `RegistryBackups` and confirm.
- **A shortcut:** copy it from `RemovedShortcuts` and rename it so that it ends in `.lnk`. For example, `My App.lnk_1a2b3c.bak` becomes `My App.lnk`.
- **A default app:** choose it again in Windows Settings, under **Apps**, then **Default apps**.

## Fix broken icons

If icons look blank or wrong, **Fix broken icons** rebuilds the Windows icon cache. Windows Explorer restarts, which closes open folder windows.
