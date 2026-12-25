# Wanderer, Maps module: credits

This module of Wanderer is free software under the GNU General Public License, version 3 or later (see LICENSE).

## Data

- Creatures too strong on your way (DangerData.lua): the CMaNGOS classic database,
  https://github.com/cmangos/classic-db (GNU GPL v3): where they stand and their levels.
- The zones, their explored areas and the continents (WorldData.lua) and the flight masters (Flights.lua): the
  tables of the WoW Forever game client.
- The maps of the dungeons and caves (Underground_Data.lua): the pictures are Blizzard's own, read from the
  game; where each lies comes from the map tables of Burning Crusade Classic and Mists of Pandaria Classic,
  read through wago.tools.

The idea of showing the dungeons and caves came from OpenMap by jigrobbulus
(https://github.com/openmap-world/openmap); none of its code is used.

## Libraries

Fetched when the addon is packaged, each under its own licence:
- HereBeDragons by Nevcairiel (https://github.com/Nevcairiel/HereBeDragons, BSD licence): the pins of the minimap;
- LibStub (public domain);
- CallbackHandler-1.0 (BSD licence).

World of Warcraft and its content are trademarks and copyrights of Blizzard Entertainment.
