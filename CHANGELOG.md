# Wanderer 1.4.124

### Fixed
- Character sheet: after a reload, the Reputation, Currency, Skills, PvP and Statistics links at the foot of Wanderer's sheet no longer close everything. The game's sheet now comes back in sight on the page asked for, even when the game had not placed it yet. Thanks for the report!
- Game windows Wanderer replaces (character sheet, mailbox, auction house, bank, trainer) always come back in sight, even after a reload, and are never moved during a fight. Wanderer never calls the game's own window placing, which kept the controller's actions working.
- Controller: while one of Wanderer's windows has the focus, the triggers and the left button stay Wanderer's and never reach a hidden game window (the game's character view could take over the controller).
- Controller: a window never opens on a tooltip-only element; the help mentions the touchpad only on a PlayStation controller and draws the Shift button you actually set.
- Conversations: a long list of choices (city guards) goes by pages that fit the screen; keys 1 to 9 pick on the page shown, PageUp and PageDown turn the page.
- Settings search keeps every result found by name or key, and says how many description results are cut.
- Other addons' windows (ElvUI options, Details, WeakAuras...) are no longer held in place by Wanderer, only brought to the front.
- Tooltips, minimap and quest tracker: Wanderer only gives back what it changed itself, never the scale or opacity another addon or Edit Mode set.
- The minimap coordinates of other addons are never hidden; hidden addon buttons leave no empty square in the drawer.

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
