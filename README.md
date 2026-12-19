# FS25 Auto Animal Sales

Farming Simulator 25 mod: sells animals automatically after births, once the number of animals in a
husbandry reaches a configurable number.

## Features

- Trigger: births (monthly period change). No sale happens without births.
- Settings per husbandry on an **own page in the in-game menu** (ESC, tab right after the animals page), stored per savegame:
  - on/off (default: off, also for newly bought husbandries)
  - *sell from*: number of animals, default about 95 % of the capacity
  - *reduce to*: number of animals, default about 85 % of the capacity
  - the arrows step by 1 to 50 animals depending on the capacity; hold left shift for single steps
  - which animals: oldest, youngest, or half/half
  - each section header shows the current stock and capacity
- Offspring that would be lost because the husbandry is full are sold at the newborn price.
- Info popup for every sale.
- Multiplayer: logic runs on the server; settings can be changed by admins and members of the owning farm.

Do not combine with *FS25_ExcessAnimalsSold*: lost offspring would be paid twice.

## Console commands (developer console)

- `aasStatus` – stock, capacity and settings of the husbandries of your farm
- `aasCheck` – run the sell check now for all enabled husbandries of your farm (ignores the birth trigger)

## Development

```
FS25_AutoAnimalSales/   mod folder (zip contents)
deploy.ps1              build zip into dist/ and copy to the FS25 mods folder
tools/make_icon.ps1     placeholder icon generator (mod icon + menu tab icon)
```

Settings are saved in `autoAnimalSales.xml` in the savegame folder, keyed by the husbandry's `uniqueId` (save version 3: absolute numbers; version 2 percent values from 0.4.x are converted on load).
In multiplayer the setting is synced with the husbandry's network stream on join and with
`AutoAnimalSalesSettingsEvent` on changes.

Texts are in `FS25_AutoAnimalSales/translations/translation_<lang>.xml`.
Currently only German; `translation_en.xml` is a copy until translations are added.
