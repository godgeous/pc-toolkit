[Back to PC Toolkit](../README.md)

# Slim down Brave

**Open SlimBrave Neo** starts a separate open source tool, [SlimBrave Neo](https://github.com/ChaoticSi1ence/SlimBrave-Neo), that turns off Brave features you don't use. PC Toolkit includes it unchanged.

## Use it

1. Press **Open SlimBrave Neo** and allow administrator permission.
2. Look through the options and choose what to turn off. Rest the mouse on an option to read about it.
3. Apply your choices, then close and reopen Brave.

To see what is in force, open `brave://policy` in Brave. Brave may say it is "managed by your organisation". That is normal, because SlimBrave uses the same settings that companies use.

## Start from the recommended settings

Choose **Import** in SlimBrave and pick `RecommendedSettings.json` from `PC Toolkit data\SlimBrave`.

**These settings are strict.** Besides Rewards, Wallet, VPN, Leo, News, Talk and usage reports, they also:

- turn off **Brave Sync**, so bookmarks and tabs stop syncing between devices
- turn off the **built-in password manager** and autofill, so make sure your passwords are saved somewhere else first
- turn off **Tor windows**
- force **Google SafeSearch** on

Change anything you want to keep before you apply them.

## Undo it

Open SlimBrave again and use **Reset**, then restart Brave.

## Update SlimBrave

**Check for a SlimBrave update** looks for a newer version on GitHub, shows what changed and asks before updating. It keeps the previous version.
