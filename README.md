# FS25 Auto Animal Sales

Farming Simulator 25 mod: sells animals automatically after births, once the number of animals in an
animal pen reaches a configurable number.

## Features

- Trigger: births (monthly period change). No sale happens without births.
- Settings per animal pen on an **own page in the in-game menu** (ESC, tab right after the animals page), stored per savegame:
  - on/off (default: off, also for newly bought pens)
  - *sell from*: number of animals, default about 95 % of the capacity
  - *reduce to*: number of animals, default about 85 % of the capacity
  - the arrows step by 1 to 50 animals depending on the capacity; hold left Shift for single steps
  - which animals: oldest, youngest, or half/half
  - each section header shows the current number of animals and the capacity
- Newborns that would be lost because the pen is full are sold at the newborn price.
- Notification for every sale, shown like the game's money changes.
- Multiplayer: logic runs on the server; settings can be changed by admins and members of the owning farm.

Do not combine with *FS25_ExcessAnimalsSold*: lost newborns would be paid twice.

## Installation

1. Download `FS25_AutoAnimalSales.zip` from the [latest release](../../releases/latest). **Do not unzip it.**
2. Put the zip file into your mods folder: `Documents\My Games\FarmingSimulator2025\mods`
3. Start the game and activate *Auto Animal Sales* in the mod selection when loading your savegame.
4. In the game press ESC: the page *Auto Animal Sales* is right after the animals page. Switch on the auto sale for the animal pens you want and set the numbers.

Multiplayer: the mod must be installed on the server and on every client (the game does this automatically when joining).

### Installation (Deutsch)

1. `FS25_AutoAnimalSales.zip` aus dem [neuesten Release](../../releases/latest) herunterladen. **Nicht entpacken.**
2. Die Zip-Datei in den Mods-Ordner legen: `Dokumente\My Games\FarmingSimulator2025\mods`
3. Das Spiel starten und beim Laden des Spielstands *Automatischer Tierverkauf* in der Mod-Auswahl aktivieren.
4. Im Spiel ESC drücken: Die Seite *Automatischer Tierverkauf* liegt direkt nach der Tier-Seite. Dort den Auto-Verkauf für die gewünschten Ställe einschalten und die Werte einstellen.

Mehrspieler: Die Mod muss auf dem Server und bei jedem Mitspieler installiert sein (das Spiel lädt sie beim Beitreten automatisch herunter).

## Console commands (developer console)

- `aasStatus` – number of animals, capacity and settings of your farm's animal pens
- `aasCheck` – run the sell check now for all enabled animal pens of your farm (ignores the birth trigger)

## Development

```
FS25_AutoAnimalSales/   mod folder (zip contents)
deploy.ps1              build zip into dist/ and copy to the FS25 mods folder
tools/make_icon.ps1     icon generator (menu tab icon; mod icon on the GIANTS ModHub background tools/FS25_ModHub_BG512.png, not in the repo, place it there yourself; converted with the GIANTS Texture Tool; -PreviewDir writes PNG previews)
```

Settings are saved in `autoAnimalSales.xml` in the savegame folder, keyed by the `uniqueId` of the animal pen (husbandry placeable). Save version 3 stores absolute numbers; version 2 percent values from 0.4.x are converted on load.
In multiplayer the setting is synced with the husbandry placeable's network stream on join and with
`AutoAnimalSalesSettingsEvent` on changes.

Before a release run the GIANTS TestRunner on `dist/FS25_AutoAnimalSales.zip` (must report PASS).

For detailed log output (menu page, sell checks) set `AutoAnimalSales.DEBUG = true` in `scripts/AutoAnimalSales.lua`.

Texts are in `FS25_AutoAnimalSales/translations/translation_<lang>.xml`.
German, English and French. The texts use the game's terms (animal pen / enclos, newborns / nouveau-nés).

## License

Copyright (c) 2026 detsc

Licensed under [Creative Commons Attribution-NonCommercial-ShareAlike 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/) (CC BY-NC-SA 4.0), see [LICENSE](LICENSE):

- you may copy, share and modify the mod and its source code,
- you must credit the author and link to the license,
- you may not use it for commercial purposes (no selling, no paid downloads, no ads),
- modified versions must be shared under the same license.
