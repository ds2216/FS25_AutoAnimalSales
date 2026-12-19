# FS25 Auto Animal Sales

Farming Simulator 25 mod: sells animals automatically after births, once the number of animals of
one type reaches a configurable share of the capacity of all husbandries of that type owned by the farm.

## Features

- Trigger: births (monthly period change). No sale happens without births.
- Settings per animal type on an **own page in the in-game menu** (ESC, tab right after the animals page), stored per savegame:
  - on/off (default: off)
  - *sell from*: percent of total capacity, default 95 %
  - *reduce to*: percent of total capacity, default 85 %
  - which animals: oldest, youngest, or half/half
  - each section header shows the current stock and total capacity
- Offspring that would be lost because a single husbandry is full are sold at the newborn price.
- Info popup for every sale.
- Multiplayer: logic runs on the server, settings can only be changed by admins.

Do not combine with *FS25_ExcessAnimalsSold*: lost offspring would be paid twice.

## Console commands (developer console)

- `aasStatus` – stock, capacity and settings per animal type of your farm
- `aasCheck` – run the sell check now for all enabled animal types (ignores the birth trigger)

## Development

```
FS25_AutoAnimalSales/   mod folder (zip contents)
deploy.ps1              build zip into dist/ and copy to the FS25 mods folder
tools/make_icon.ps1     placeholder icon generator (mod icon + menu tab icon)
```

Texts are in `FS25_AutoAnimalSales/translations/translation_<lang>.xml`.
Currently only German; `translation_en.xml` is a copy until translations are added.
