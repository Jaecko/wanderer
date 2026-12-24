# Wanderer: credits

Wanderer and its modules are free software under the GNU General Public License, version 3 or later (LICENSE). What
comes from others keeps its own licence, named below.

## Changing layer (Layer.lua)

Wanderer changes layer by speaking the request formats of the layer addons already played on WoW Forever, so that
their players and Wanderer's can help each other. No code of these addons is included or adapted: only the shape of
their messages is followed, written anew in Wanderer's own code.

- Layer-Swap (https://www.curseforge.com/wow/addons/layer-swap): the addon whisper "inv layer <LS ...>" and its
  answer "heard ...".
- AutoLayer by raizoppc (https://github.com/iraizo/AutoLayer, WTFPL): the "layer" channel and its line
  "<AZ> <ALZ....> inv layer ".
- These formats were learned by reading Layer Anarchy by srhinos (https://github.com/srhinos/LayerAnarchy,
  GNU GPL v3). It describes them openly, and none of its code is used.

## What the world holds (MerchantData.lua, Names/)

- What merchants sell, for how much and where they stand (MerchantData.lua): EG Link by Efficient Games,
  https://github.com/JIVESCORP/eg-link-output-wowf. Data from Efficient Games (https://efficient.games), licensed under CC BY 4.0
  (https://creativecommons.org/licenses/by/4.0/). Changed: the records of every client build added up and sorted.
- The creatures' names in nine languages (Names/): pfQuest by Shagu, https://github.com/shagu/pfQuest (MIT licence, below).
- The tables of the WoW Forever game client: which items exist, how they bind, the standings asked, and the maps.

## Libraries

The libraries in Libs/ are fetched when the addon is packaged, and each keeps its own licence:
- LibStub (public domain);
- CallbackHandler-1.0;
- LibDataBroker-1.1 by Tekkub;
- LibDBIcon-1.0.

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
