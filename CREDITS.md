# Wanderer: credits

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

## Libraries

The libraries in Libs/ are fetched when the addon is packaged, and each keeps its own licence:
- LibStub (public domain);
- CallbackHandler-1.0;
- LibDataBroker-1.1 by Tekkub;
- LibDBIcon-1.0.

World of Warcraft and its content are trademarks and copyrights of Blizzard Entertainment.
