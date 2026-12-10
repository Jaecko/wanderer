# Wanderer 1.4.123

### Fixed
- Character sheet: after a reload, the Reputation, Currency, Skills, PvP and Statistics links at the foot of Wanderer's sheet no longer close everything. The game's sheet now comes back in sight on the page asked for, even when the game had not placed it yet. Thanks for the report!

# Wanderer 1.4.122

### New
- The line under a merchant's tabs now says where it comes from ("You often buy again: ..."), and its tooltip explains that these provisions are learned by themselves from what you buy by the stack and carry when you leave, that they are not your shopping list, and how to forget one.
- For other addons (API 24): Wanderer.Provisions() lists what this character has learned (item, usual count, carried) and Wanderer.ForgetProvision(id) lets one go. Wanderer Auction shows them in its shopping list.
- Wanderer's minimap button is now a standard LibDBIcon button (LibStub, LibDataBroker and LibDBIcon are bundled), so the icon drawers of other addons (ElvUI, MinimapButtonButton, MBB...) manage it like any other. Same look, same dot, same clicks; its position and hiding are kept. It never goes into Wanderer's own drawer. Without the libraries it is drawn as before.

### Fixed
- A piece compared against a ring or trinket you wear that has no characteristics of its own (its "Use:" alone) is no longer called better: nothing is said.
- Better or worse arrows: a piece with a random suffix ("of the Eagle") keeps its own verdict whatever the level or specialization of whoever linked it, and two different suffixes are no longer taken for one.
- Better or worse arrows: a piece you wear that the game has not described yet no longer makes the new piece look "better" by mistake: nothing is said until it is known, and the display refreshes when it arrives. An item the server never sends is asked for three times at most.
- Quest rewards that fill an empty place or help where nothing you wear counts now say it in words instead of "+100 %" or "+50 %".
- One judgment of "better for you" everywhere: a quest reward nearly equal to what you wear (same armor, characteristics swapped) was called better in the quest scene (it compared item levels) and as good once in your bags (it compared characteristics). The scene, tooltips, loot, rolls, merchants, bags and quests now all ask the same function; the same item gets the same verdict and the same percentage whatever link it comes from.
- An item the game has not described yet (a quest reward never seen) is no longer called better: nothing is said, its data is requested, and the display is judged again when it arrives.
- The quest scene's reward arrows and tooltips no longer talk of item levels: the percentage replaces them.
- For other addons: Wanderer.UpgradeVerdict(link) returns the state (better, same, worse, new, useful, unknown) and the signed percentage; UpgradeGain, UpgradeLines and IsUpgrade keep their meaning and answer from it.
- Addon icons: only real addon buttons go into the drawer (those of LibDBIcon, or a clickable button with the minimap button's round frame). The nodes and notes other addons draw on the minimap (GatherMate2, HandyNotes, Questie...) stay on it instead of flying out across the screen. Thanks for the report and the investigation!
- The "Gather the addon icons" setting turns the gathering off even when Wanderer's bar is shown.
