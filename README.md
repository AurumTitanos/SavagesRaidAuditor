# SAVAGES Raid Auditor

**[Download SavagesRaidAuditor.zip](https://github.com/AurumTitanos/SavagesRaidAuditor/releases/latest/download/SavagesRaidAuditor.zip)** · [Upload a raid](https://savagesraids.com/?view=upload)

## Install once

1. Close WoW Forever and download the ZIP above.
2. Extract it into `World of Warcraft/_forever_/Interface/AddOns/`. Check that `SavagesRaidAuditor/SavagesRaidAuditor.toc` sits directly inside `AddOns`.
3. Start WoW. At character select, open **AddOns** and check **SAVAGES Raid Auditor**.

**No start or stop button needed.** Logging starts when you enter a raid instance, including Barrow Deeps and Hyjal Summit. Look for **Recording** in the RAID window. The timer on the RAID button only runs during a boss encounter. It clears after a kill or wipe. Dungeons are skipped.

## After each raid

1. Out of combat, click **RAID → Export raid**. Wait for the interface to reload. Log out to finish writing the files.
2. Go to **[Upload a raid](https://savagesraids.com/?view=upload)**. Select the combat log and the raid scans below from `_forever_`.
3. Enter the upload password from your raid lead, review the selected raid and publish it. Published reports are public.

| File | Where to find it |
| --- | --- |
| Combat log for that raid | `Logs/WoWCombatLog*.txt` |
| Raid scans | `WTF/Account/<your account>/SavedVariables/SavagesRaidAuditor.lua` |

One combat log is enough if it covers every fight. If the raid spans multiple logs, select all of them together (up to 12). Include the **WTF** file for gear and readiness. Skip the `.bak` copy and the add-on source files. Keep your account folder and upload password private.

## What’s included

Four readable Lua files and one WoW manifest. No installer, desktop software, bundled logs or automatic uploads. The add-on saves inspection, gear and buff observations alongside encounter history and available WoW meter readings. It depends on the client’s encounter events, inspection range and available data. Missing readings stay unknown. This edition reports observed item levels. It does not estimate BiS scores or simulated DPS.

For updates, replace only the `SavagesRaidAuditor` folder under `AddOns` with the latest release while WoW is closed. Keep your `WTF` folder intact. The [release page](https://github.com/AurumTitanos/SavagesRaidAuditor/releases/latest) includes a SHA-256 checksum for the ZIP.
