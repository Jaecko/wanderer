# Wanderer, Quests module: credits

This module of Wanderer is free software under the GNU General Public License, version 3 or later (see LICENSE).

Its quest data (QuestData.lua, SpawnData.lua and Names_*.lua) is generated from:

- The CMaNGOS classic database, https://github.com/cmangos/classic-db (GNU GPL v3): the quests, their dungeon,
  the quests before and after them, their levels, races and classes.
- pfQuest by Shagu, https://github.com/shagu/pfQuest (MIT licence, below): who gives each quest, where they
  stand, and the names of the quests and the givers in nine languages.
- NorgannonDB, compiled by Maro, https://github.com/zmarotrix/NorgannonDB (GNU GPL v3): WoW Forever's own
  quests (the secrets started by objects of the world among them), the quests Forever does not offer, their
  givers and where creatures and objects stand on Forever's maps, their names and texts in nine languages.
  NorgannonDB itself includes QuestieDB (https://github.com/Questie/QuestieDB, GNU GPL v3), pfQuest, the
  CMaNGOS classic database and DungeonJournal by Exehn (used with the author's permission, credited).

- DonData, https://github.com/WoW-Forever-Addons/dondata: what the sources above lack of some quests (their giver,
  level, items). Its Data/ATT_Quests.lua comes from All The Things, https://github.com/ATTWoWAddon/AllTheThings (MIT
  licence, below); its Data/Extra_Quests.lua and Data/Item_Starts.lua (GNU GPL v3) from All The Things, the CMaNGOS
  classic database and ForeverDB: Data from ForeverDB.net (https://foreverdb.net), GNU GPL v3.

The dungeon and raid doors (Data.lua, ENTRANCES: their places in the world) come from Endless Map
(AzerothUnrolled) by Hadlock (GNU GPL v3 or later), itself from the MaNGOS and AzerothCore databases.

The places of the NPCs and objects on the maps WoW Forever redrew (Stormwind, Mulgore, the Eastern
Plaguelands, Redridge) are their spawn positions in the CMaNGOS database.

The books of the libraries (LibraryData.lua: each book's quest, item, level and places, the rewards, the
librarians) come from Wowdee, https://wowdee.com (MIT licence, as its .toc states; below).

World of Warcraft and its content are trademarks and copyrights of Blizzard Entertainment.

## pfQuest licence

MIT License

Copyright (c) 2017-2021 Eric Mauser (Shagu)

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

## All The Things licence

MIT License

Copyright (c) 2026 AllTheThings WoW Addon

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

## Wowdee licence

MIT License

Copyright (c) Wowdee

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
