# Wanderer, Training module: credits

This module of Wanderer is free software under the GNU General Public License, version 3 or later (see LICENSE).

- What's Training by Sveng, https://www.curseforge.com/wow/addons/whats-training (MIT licence, in
  Data/WhatsTraining/LICENSE): the class spells of World of Warcraft Forever with their levels, prices and
  requirements, the quest spells, the trainers' factions, the demon tomes and the weapon skills with their
  masters (Data/WhatsTraining and Data/Weapons.lua). The Training module began as a different take on it.
- The CMaNGOS classic database, https://github.com/cmangos/classic-db (GNU GPL v3): where the class trainers and
  the weapon masters stand in the world (Data/Places.lua).
- pfQuest by Shagu, https://github.com/shagu/pfQuest (MIT licence, notice below): which side each trainer serves, and where the beasts of the pet page stand (Data/PetBeasts.lua); what they are called comes from Wanderer, which holds the creatures' names for the whole family.
- The CMaNGOS classic database again for the pet page: the tameable beasts, their levels, families and ranks. Which abilities each beast teaches comes from the game's own table CreatureSpellData (classic era client, read through wago.tools); the abilities, their ranks and the families that can learn them from the game's tables of WoW Forever (Data/Pets.lua). All three are built by a script kept with the project's tools (build_pets.js).

World of Warcraft and its content are trademarks and copyrights of Blizzard Entertainment.

## pfQuest licence

MIT License

Copyright (c) 2017-2021 Eric Mauser (Shagu)

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
