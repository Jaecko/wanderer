# Wanderer 1.4.171

### New
- Threat in numbers: in a group fight, a small frame over your target (and your focus) gives your share of its threat, and your lead on the next one when you hold it. It is the game's own frame, switched on by Wanderer (setting "Threat in numbers on the target frame", on by default, per character) and dressed in its look; unticking it or turning Wanderer off gives the game back its own setting. It replaces the threat colour of health bars, nameplates and names.
- The game's windows Wanderer replaces no longer open behind its own: the game's merchant is put away before it even opens (nothing drawn, no click caught, the controller no longer takes it), and the game no longer opens its loot window at all. Escape still closes the exchange and "Game window" gives it back as it is.
- New discreet experience bar in Wanderer's look (a thread, fine or plain): your experience, the rest bonus in a lighter shade and, in gold, what the quests you can hand in will give; on hover, each part is named with its color. The game's bar comes back at the last level or when you turn it off.
- Breath, fatigue and feign death bars, raid warnings and boss shouts take Wanderer's look and font, with a soft shadow. Their places, colors and words stay the game's.
- New "Colors for colour vision" setting (Red-green or Blue-yellow): done and lost, the threat frame, friend and foe, a level's difficulty and better gear switch to blue, orange and yellow tones that tell apart, in every Wanderer addon, with no reload. It replaces the unit frames' colour-blind switch.
- Picture page: new "Combat numbers" part. Choose the font of the floating combat numbers (it shows over your target after you go back to the character selection), pick a calm, classic or arc motion, and fine-tune size, fall, spread and height. Nothing changes until you touch it.
- /wanderer ctext dump records what the game tells an addon about combat numbers, to help us go further.

### Fixed
- A quest reward that costs gold: the reward given is the one shown chosen when you answer Yes; changing it or leaving the conversation closes the question.
- The merchant's purchase confirmations (tokens, non refundable, high cost) close with the visit, so a Yes can never buy at the next merchant.
- Loot: going to the game's window and back during a loot no longer leaves both windows open.
- Floating combat text: the font of another addon (ElvUI) is left alone until you choose one in Wanderer.
- The experience bar steps aside for ElvUI's or Dominos Progress's own bar.
- Class assistant: in a fight, a buff you follow that another player put on you (a shout, an aura, an aspect) stays in the row.
- Damage over time: a DoT that did land is no longer dropped when the game lists its aura before the cast ends.
- A redraw under the mouse over a frame the game forbids to addons no longer raises an error.
- Your cast bar in the player block no longer turns red and vanishes when you press another spell during a cast: only a failure of the spell being cast ends it.
- Health in a gradient with the Ink lines look: the colour follows the health in a fight too (it stayed as drawn, green at 10%).
- Group and boss power bars: Wanderer's look is put back on the bar itself at each update of the game, with no flash of the game's art and no redraw of every frame.
- Class assistant: an aura you put on in a fight (Slice and Dice, Ice Barrier...) now shows in the row under your portrait; with auras hidden by the game (PvP, a challenge), nothing is shown as missing by mistake.
- Damage over time: the first DoT of a fight that fails with no message is no longer foreseen for its whole duration; a missed white blow right after Rend, Rake or Garrote no longer takes the bleed away; a reflected DoT is dropped.
- Group buffs: no more false "blessing gone" notices when the game hides auras.
- Loot rolls: cancelling the confirmation of a bind-on-pickup item leaves the roll open, no longer stuck on "Chosen" then passed; with the controller interface, the game's roll window no longer opens beside Wanderer's.
- Handing in a quest that costs gold asks first, as the game does.
- Calm fading: the action bars come back while a panel of the game (character, spellbook) is open.
- Edit Mode: the game's loot window can be found and placed again.
- Opening the game's settings in a fight is refused with a message instead of an "action blocked" error.
- The label of a creature with quest objectives in a group: each member is named once with their objectives under them, and long lines no longer overlap or spill under the frame.
- The other addons' icons gathered in their drawer ("Other addons" on Wanderer's bar) answer the click again: they no longer stay under the drawer's background.
- A list scrolled with the wheel, or a scene's choices paged, under a still mouse: the line under it now shows its own tip and highlight, no longer the previous line's.
- Wanderer's card (minimap crest): a count changing or a fight starting under a still mouse no longer swaps the tile's sentence for the hint.
- Unit frames: a class other than rogue and druid keeps the game's own bar of its power under your portrait (it was hidden with the combo points).
- Druid: the combo points follow a change of power at once, not only a change of form.
- Dying while away: the away screen steps aside so the window to release your spirit is seen; dead, the photo mode or the flight curtain no longer hides it.
- Wanderer switched off during the photo mode: the interface comes back at once.
- Calm fading: a vehicle's, possession's or mind control's bar is never faded.
- Druid forms: your power bar, its colour, the mana bar under it and the health's height now switch with each form, in a fight too. A form whose power read 0 for a moment no longer hides your power until the end of the fight, a direct cat to bear (or a late change of power) no longer keeps the colour of the form before, and the block keeps its width in a fight.
- Damage over time on the health bar: a DoT cast again while it still runs and missed no longer shows a fresh full duration, nor wipes the one still running when the miss is heard. With two DoTs of one school, a miss takes away the one that failed, and one's ticks no longer skew what is learnt of the other. With amounts hidden in a fight, the band follows the health dropping without lagging behind. The same for heals over time.

### Changed
- Every tooltip of Wanderer's windows now goes through Wanderer: items, spells and slots keep the game's full details (comparison, sell price, upgrade), with Wanderer's words after them. The minimap button's tip too.
