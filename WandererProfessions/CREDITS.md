# Wanderer, Professions module: credits

This module of Wanderer is free software under the GNU General Public License, version 3 or later (see LICENSE).

Its recipe data (Data/Recipes.lua) is generated from:

- The tables of the WoW Forever game client: the recipes, their reagents, products and skill thresholds.
- The CMaNGOS classic database, https://github.com/cmangos/classic-db (GNU GPL v3): who teaches or sells each
  recipe, what drops it, and where those stand.
- pfQuest by Shagu, https://github.com/shagu/pfQuest (MIT licence): only to tell which zone a place belongs to.

Its gathering places (GatherData.lua) are generated from:

- pfQuest by Shagu, https://github.com/shagu/pfQuest (MIT licence, Copyright (c) 2017-2021 Eric Mauser): where each herb and vein grows.
- NorgannonDB, https://github.com/zmarotrix/NorgannonDB (GNU GPL v3): the places WoW Forever added or moved.
- The CMaNGOS classic database, https://github.com/cmangos/classic-db (GNU GPL v3): which herb or ore each node gives.

The merchants' rare stock (RareData.lua) is generated from:

- EG Link by Efficient Games, https://github.com/JIVESCORP/eg-link-output-wowf: what the merchants of WoW Forever sell, for how much.
  Data from Efficient Games (https://efficient.games), licensed under CC BY 4.0
  (https://creativecommons.org/licenses/by/4.0/). Changed: only the limited stock kept.
- The CMaNGOS classic database, https://github.com/cmangos/classic-db (GNU GPL v3): how many each merchant has, how long one takes to
  come back, and the merchants nobody recorded.
- pfQuest by Shagu, https://github.com/shagu/pfQuest (MIT licence): their side and their zone.

The fishing book (FishData.lua) is generated from:

- The CMaNGOS classic database, https://github.com/cmangos/classic-db (GNU GPL v3): what bites in each water, how often, the skill it
  asks, and where the schools come up.
- pfQuest by Shagu, https://github.com/shagu/pfQuest (MIT licence): the zone of these schools.
- The tables of the WoW Forever game client: which fish, areas and maps exist.
