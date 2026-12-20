# Raid Auditor setup and troubleshooting

[Back to the quick start](README.md)

**[Download SavagesRaidAuditor.zip](https://github.com/AurumTitanos/SavagesRaidAuditor/releases/latest/download/SavagesRaidAuditor.zip)** · [Upload a raid](https://savagesraids.com/?view=upload)

## Install once

1. Close WoW Forever and download the ZIP above.
2. Extract it into `World of Warcraft/_forever_/Interface/AddOns/`. Check that `SavagesRaidAuditor/SavagesRaidAuditor.toc` sits directly inside `AddOns`.
3. Start WoW. At character select, open **AddOns** and check **SAVAGES Raid Auditor**.

Recording starts automatically in raid instances, including Barrow Deeps and Hyjal Summit. Look for **Recording** in the RAID window. The timer on the RAID button only runs during a boss encounter. It clears after a kill or wipe. Dungeons are skipped.

## After each raid

1. Wait for loot awards, click **RAID → Export raid** out of combat, let the interface reload, then log out.
2. Open [Upload a raid](https://savagesraids.com/?view=upload) in desktop Chrome or Edge. First time, check **Remember folder on this device** if desired and choose `World of Warcraft/_forever_`. Next time, click **Make latest raid ZIP**.
3. Check Team 2, the raid date and bosses. Enter the Team 2 password and click **Publish raid**.

WoW saves the files. The site creates a ZIP locally and previews it automatically. Download the ZIP only if you want a copy. The reviewed report becomes public. Raw game files and your password stay out of the ZIP. Enter the team password only on the SAVAGES upload page after reviewing the preview.

## If the folder shortcut is unavailable

Open **Choose individual files instead**. Pick the raid’s `Logs/WoWCombatLog*.txt` file and `WTF/Account/<your account>/SavedVariables/SavagesRaidAuditor.lua`. If logging restarted, pick all logs from that raid together. Keep your account folder private. Skip the `.bak` copy.

## If WoW does not list the add-on

Check for an extra folder after unzipping. The file should be at `World of Warcraft/_forever_/Interface/AddOns/SavagesRaidAuditor/SavagesRaidAuditor.toc`. Restart WoW after moving it.

## Boss loot

In Barrow Deeps and Hyjal, open the boss corpse if you can. The add-on records items WoW reports for the encounter or identifies on that boss. If nobody running the recorder sees an item, it can be missing from the report. The player who picked it up may be the master looter.

For award names, run the recorder on the master looter’s client or a client receiving Gargul awards. Keep the interface loaded through distribution. Only one clearly matched item and raider can receive an award label. Auctionator prices are optional per-item snapshots. Bind-on-pickup gear has no auction estimate.

## What’s included

Four readable Lua files and one WoW manifest. No installer, desktop software, bundled logs or automatic uploads. The add-on saves inspection, gear and buff observations alongside encounter history and available WoW meter readings. It depends on the client’s encounter events, inspection range and available data. Missing readings stay unknown. This edition reports observed item levels. It does not estimate BiS scores or simulated DPS.

For updates, replace only the `SavagesRaidAuditor` folder under `AddOns` with the latest release while WoW is closed. Keep your `WTF` folder intact. The [release page](https://github.com/AurumTitanos/SavagesRaidAuditor/releases/latest) includes a SHA-256 checksum for the ZIP.
