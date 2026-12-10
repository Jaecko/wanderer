# Wanderer 1.4.128

### Fixed
- Minimap look: at login the game's own coordinates line (no text yet at the first image) is looked for ten times a second at first and put out as soon as its text arrives, instead of ten seconds later, so it no longer stands over the zone name beside our own line.
- Minimap look: the soft edge now tells the other addons how much of the minimap still shows (Wanderer Maps keeps its marks inside it).

### New
- Quests: when Spoken has a voice for a quest, a small speaker reads it aloud, in the conversation window and in the other Wanderer windows that show quests (click again to stop; it changes while the voice is reading, and reading another quest stops the first). Nothing appears without Spoken or for a quest it does not voice, and with a Spoken that has no such voice the old "Listen again" link stays.

1.4.124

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

### Changed
- Wanderer's bar no longer starts with a spyglass icon: the words begin right at its left end.
