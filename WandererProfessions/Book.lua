local _, ns = ...
local L = ns.L

-- The book page of the workbench, the page it opens on: each profession told as a road, from apprentice to artisan. On the left
-- the professions by what can be done now; on the right the one chosen: the one thing to do (its next rank at a master, the best
-- craft for a point, or what is missing), its ranks as seals, what the next one opens, and at the foot the spells you put on a bar
-- (Find Herbs, Smelting, Basic Campfire...). The spells are found as the game's own book finds them
-- (Blizzard_ProfessionsBook, Camelot/Blizzard_ProfessionsBook.lua:43-91): GetProfessionInfo gives, per profession, how
-- many spells it has and where they start in the player's spell book. A click casts one (a secure button, made and
-- changed only out of a fight), a drag takes it to a bar, the hover tells what it does. A right click on a profession or the
-- "..." of its banner forgets it. The page reads in a fight too; only the spells' buttons wait for its end.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin

local EMPTY = {}
local SPELL, SPELL_GAP, SPELL_LEAST = 36, 6, 150
local MOST_ENTRIES, MOST_SPELLS = 8, 6
-- (the professions with a word of their story: LORE_<line>)
local LORE = {}
for _, line in ipairs({ 40, 129, 164, 165, 171, 182, 185, 186, 197, 202, 333, 356, 393 }) do LORE[line] = true end

local page, picked -- (picked: the line of the profession clicked)
local pageWidth, pageHeight = 818, 512 -- (what the workbench gives the page)
local carrier -- the secure buttons' own parent (see Carrier)

local function Bank() return Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0 end

-- The spells of each profession: { [skill line] = { { id, name, sub, icon, passive, future } } }, from the game's
-- own numbers (how many, and the place of the first one in the spell book).
local function SpellsByLine()
	local by = {}
	local book = C_SpellBook
	if not (book and book.GetSpellBookItemType and GetProfessions and GetProfessionInfo) then return by end
	local bank = Bank()
	local indexes = { U.Safe(GetProfessions) }
	local future = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.FutureSpell
	local flyout = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.Flyout
	for position = 1, 6 do
		local index = indexes[position]
		if index then
			local _, _, _, _, count, offset, line = U.Safe(GetProfessionInfo, index)
			count, offset, line = tonumber(U.Clean(count)), tonumber(U.Clean(offset)), U.Clean(line)
			local list = {}
			for number = 1, (line and count and offset) and count or 0 do
				local slot = offset + number
				local kind, action, spell = U.Safe(book.GetSpellBookItemType, slot, bank)
				kind, action, spell = U.Clean(kind), U.Clean(action), U.Clean(spell)
				local id = tonumber(spell) or tonumber(action)
				if id and kind ~= flyout then
					local name, sub = U.Safe(book.GetSpellBookItemName, slot, bank)
					name = U.Clean(name) or U.SpellName(id)
					local icon = book.GetSpellBookItemTexture and U.Clean(U.Safe(book.GetSpellBookItemTexture, slot, bank)) or U.SpellIcon(id)
					local passive = book.IsSpellBookItemPassive and U.Clean(U.Safe(book.IsSpellBookItemPassive, slot, bank)) == true
					sub = U.Clean(sub)
					list[#list + 1] = { id = id, slot = slot, name = name or "?", sub = (type(sub) == "string" and sub ~= "") and sub or nil, icon = icon,
						passive = passive, future = future ~= nil and kind == future }
					if #list >= MOST_SPELLS then break end
				end
			end
			if line then by[line] = list end
		end
	end
	return by
end

-- What the page shows: { { known, spells, group } } in the game's order, by group (main, second, class).
function ns.BookEntries()
	local by = SpellsByLine()
	local groups = { main = {}, second = {}, class = {} }
	for _, known in ipairs(ns.Trades()) do
		local group = known.primary and "main" or (known.noRank and "class" or "second")
		local list = groups[group]
		local spells = by[known.line]
		local opening = not spells and ns.OpeningSpell(known.line)
		-- (Poisons has no place in the game's slots: its own spell, the one that opens it, is its button)
		if opening then spells = { { id = opening, name = known.name, icon = known.icon } } end
		list[#list + 1] = { known = known, spells = spells or EMPTY, group = group }
	end
	local all = {}
	for _, group in ipairs({ "main", "second", "class" }) do
		for _, entry in ipairs(groups[group]) do
			if #all < MOST_ENTRIES then all[#all + 1] = entry end
		end
	end
	return all
end

-- A spell's tip, by the kit's own card: its rank, what it does, what a click and a drag do (or why they do not).
local function SpellWords(button)
	local spell = button.spell
	if not spell then return nil end
	local lines = {}
	if spell.sub then lines[#lines + 1] = spell.sub end
	local text
	if C_Spell and C_Spell.GetSpellDescription then
		if C_Spell.RequestLoadSpellData then U.Safe(C_Spell.RequestLoadSpellData, spell.id) end
		text = U.Clean(U.Safe(C_Spell.GetSpellDescription, spell.id))
	end
	if type(text) == "string" and text ~= "" then lines[#lines + 1] = text end
	if spell.passive then
		lines[#lines + 1] = Skin.Colorize(L.BOOK_SPELL_PASSIVE, "muted")
	elseif spell.future then
		lines[#lines + 1] = Skin.Colorize(L.BOOK_SPELL_FUTURE, "muted")
	else
		local cooldown = C_Spell and C_Spell.GetSpellCooldown and U.Clean(U.Safe(C_Spell.GetSpellCooldown, spell.id))
		local start, length = type(cooldown) == "table" and tonumber(U.Clean(cooldown.startTime)), type(cooldown) == "table" and tonumber(U.Clean(cooldown.duration))
		local left = start and length and length > 1.5 and start + length - GetTime() or nil
		if left and left > 0 then lines[#lines + 1] = Skin.Colorize(L.BOOK_SPELL_COOLDOWN:format(ns.WaitWords(left)), "warn") end
		lines[#lines + 1] = L.BOOK_SPELL_CAST
	end
	return table.concat(lines, "\n")
end

-- What the page tells ---------------------------------------------------------------------------------------------

local RANKS = { { most = 75, word = "RANK_APPRENTICE" }, { most = 150, word = "RANK_JOURNEYMAN" }, { most = 225, word = "RANK_EXPERT" }, { most = 300, word = "RANK_ARTISAN" } }
local GROUPS = { "now", "rising", "later", "done", "class" }

-- The rank you hold: the first whose ceiling holds yours (nil: no ranks, or none known).
local function RankAt(known)
	if known.noRank or (known.most or 0) <= 0 then return nil end
	for number, rank in ipairs(RANKS) do
		if known.most <= rank.most then return number end
	end
end

-- Where a profession stands: "now" (its next rank can be learned), "rising", "later" (at its ceiling, your level too low),
-- "done", "class" (a class skill, without ranks).
local function Standing(known)
	if known.noRank then return "class" end
	local rank, full = ns.NextRank(known), known.most > 0 and known.rank >= known.most
	if rank and rank.ready then return "now" end
	if not full then return "rising" end
	return rank and "later" or "done"
end

-- The tiles: the professions under what can be done now, each group in the game's own order.
function ns.BookTiles(entries)
	local by, list = {}, {}
	for _, entry in ipairs(entries) do
		entry.standing = Standing(entry.known)
		by[entry.standing] = by[entry.standing] or {}
		table.insert(by[entry.standing], entry)
	end
	local heads = { now = L.JOURNEY_NOW, rising = L.BOOK_RISING, later = L.JOURNEY_LATER, done = L.DONE, class = L.BOOK_CLASS }
	for _, key in ipairs(GROUPS) do
		if by[key] then
			list[#list + 1] = { header = heads[key] }
			for _, entry in ipairs(by[key]) do list[#list + 1] = entry end
		end
	end
	return list
end

local function Tile(entry)
	local known, standing = entry.known, entry.standing
	local number, rank = RankAt(known), ns.NextRank(known)
	local words, role = number and L[RANKS[number].word] or nil, "soft"
	if standing == "now" then words, role = L.BOOK_TO_LEARN:format(rank.name), "gold"
	elseif standing == "later" then words, role = L.JOURNEY_LEVEL:format(rank.level), "warn"
	elseif standing == "done" then role = "good" end
	return { name = known.name, word = ns.Joined(known.most > 0 and L.SKILL:format(known.rank, known.most) or nil, words), role = role,
		art = ns.IconArt(known.icon), far = standing == "later", share = known.most > 0 and standing ~= "done" and not (known.noRank and known.rank >= known.most) and math.min(known.rank / known.most, 1) or 0,
		sign = standing == "now" and "star" or standing == "done" and "check" or nil, signRole = standing == "done" and "good" or "gold",
		right = ns.CanForget(known), tip = ns.CanForget(known) and L.BOOK_ROW_MORE or nil }
end

-- The masters ------------------------------------------------------------------------------------------------------
-- The side of the towns where the recipes' masters stand (1 Alliance, 2 Horde, 0 both): one in a town not named here is
-- never proposed, he could be on the other side.
local TOWNS = { [1453] = 1, [1455] = 1, [1457] = 1, [1429] = 1, [1438] = 1, [1425] = 1, [1445] = 1,
	[1454] = 2, [1456] = 2, [1458] = 2, [1412] = 2, [1417] = 2, [1418] = 2, [1435] = 2, [1442] = 2,
	[1413] = 0, [1434] = 0, [1446] = 0 }
local FERALAS = 1444 -- (Feathermoon in the west, Camp Mojache in the east)

local function Side(place)
	if place[1] == FERALAS then return place[2] < 0.5 and 1 or 2 end
	return TOWNS[place[1]]
end

local function Nearest(places)
	local ids = {}
	for index = 1, #places do ids[index] = index end
	return (U.Nearest(ids, 1, places, U.Stand()))
end

local function Usable(places)
	local list = {}
	for _, place in ipairs(places or EMPTY) do
		local side = Side(place)
		if side then list[#list + 1] = { place[1], place[2], place[3], side > 0 and side or nil } end
	end
	return list
end

-- The nearest master who teaches the recipes of a rank (skill over `from`, up to `to`): those who teach most of them (one
-- who has a single recipe of it is another rank's master). nil: none known.
local masters = {}
local function Master(line, from, to)
	local key = line .. ":" .. from
	if not masters[key] then
		local by, most = {}, 0
		for _, row in pairs(ns.PROF_RECIPES and ns.PROF_RECIPES[line] or EMPTY) do
			local skill = row.o and math.min(row.o, row.y or row.o)
			if row.k == "t" and not row.sp and skill and skill > from and skill <= to then
				for _, place in ipairs(row.p or EMPTY) do
					local name = table.concat(place, ":")
					by[name] = by[name] or { place = place, count = 0 }
					by[name].count = by[name].count + 1
					most = math.max(most, by[name].count)
				end
			end
		end
		local places = {}
		for _, found in pairs(by) do
			if found.count * 2 >= most then places[#places + 1] = found.place end
		end
		masters[key] = Usable(places)
	end
	return Nearest(masters[key])
end

-- The recipes a skill opens, over `from` and up to `to`, not learned yet, in the order they open.
local described = {}
local function Opened(line, from, to)
	local all = ns.Recipes(line) or described[line]
	if not all then
		all = {}
		local side = (UnitFactionGroup("player") or ""):sub(1, 1)
		for id, row in pairs(ns.PROF_RECIPES and ns.PROF_RECIPES[line] or EMPTY) do
			if (row.k or row.b) and (not row.f or row.f == side) then all[#all + 1] = ns.DescribeRecipe(line, id) end
		end
		described[line] = all
	end
	local list = {}
	for _, recipe in ipairs(all) do
		if not recipe.learned and recipe.orange and recipe.orange > from and recipe.orange <= to and not (recipe.spec and not ns.Knows(recipe.spec)) then
			list[#list + 1] = recipe
		end
	end
	table.sort(list, function(a, b)
		if a.orange ~= b.orange then return a.orange < b.orange end
		return a.name < b.name
	end)
	return list
end

-- The craft that helps most now: the workbench's own first suggestion, at your real skill; else a recipe a master can
-- teach you now that still gives points.
local function Best(known)
	local seen = ns.PreviewRank()
	ns.SetPreviewRank(nil)
	local found, learn = ns.Suggestions(known.line)[1], nil
	ns.SetPreviewRank(seen)
	if found or known.rank >= known.most then return found end
	for _, recipe in ipairs(ns.Recipes(known.line) or EMPTY) do
		if not recipe.learned and recipe.kind == "t" and (recipe.orange or 999) <= known.rank and not (recipe.spec and not ns.Knows(recipe.spec)) then
			local color = ns.Color(recipe, known.rank, true)
			if (color == "orange" or color == "yellow") and (not learn or recipe.orange > learn.orange) then learn = recipe end
		end
	end
	return nil, learn
end

-- The one thing to do now -------------------------------------------------------------------------------------------

local FISHING = 356
local GATHERING = { [182] = true, [393] = true, [FISHING] = true }
local COLORS_ROLE = { orange = "COLOR_ORANGE", yellow = "COLOR_YELLOW" }

local function TellNow(story, entry)
	local known, standing = entry.known, entry.standing
	local rank = ns.NextRank(known)
	local function Icon(icon) return function(texture) texture:SetTexture(icon) texture:SetTexCoord(0.07, 0.93, 0.07, 0.93) end end
	local recipes = { L.BOOK_RECIPES, function() ns.PickProfession(known.line) end, quiet = true }
	local function Card(spec)
		spec.sign = spec.sign or Icon(known.icon)
		spec.buttons = spec.buttons or { recipes }
		story:Now(spec)
	end
	if standing == "now" then
		local place = Master(known.line, known.most, known.most + 75)
		local go = place and { L.GO_THERE, function() ns.GoThere(place[1], place[2], place[3], known.name, L.BOOK_LEARN_RANK:format(rank.name)) end, L.GO_DESC }
		return Card({ caption = L.JOURNEY_NEXT, name = L.BOOK_LEARN_RANK:format(rank.name), bright = true, sign = Skin.GlyphSign("star", "gold"),
			where = place and L.BOOK_MASTER:format(U.MapName(place[1], place[2], place[3]) or "?") or known.primary and L.CRAFT_CEILING_TEXT or L.CRAFT_CEILING_BOOK,
			run = go and go[2] or nil, tip = go and go[3] or nil, buttons = go and { go, recipes } or nil })
	elseif standing == "later" then
		return Card({ caption = L.JOURNEY_LATER, name = L.JOURNEY_BACK_AT:format(rank.level), sign = Skin.GlyphSign("bell", "soft"),
			where = L.BOOK_STUCK:format(known.most, rank.name, rank.level, ns.Level()) })
	elseif standing == "done" then
		return Card({ caption = L.DONE, name = L.BOOK_TOP, where = L.BOOK_TOP_TEXT:format(known.rank), sign = Skin.GlyphSign("check", "good") })
	end
	local found, learn = Best(known)
	if found then
		local recipe = found.recipe
		local function Run() ns.GoToRecipe(recipe.line, recipe.id) end
		return Card({ caption = L.PROGRESS, name = recipe.name, bright = true, sign = Icon(recipe.icon), run = Run,
			where = ns.Joined(L[COLORS_ROLE[found.color]], found.can > 0 and L.PROGRESS_CAN:format(found.can) or L.PROGRESS_SHORT,
				found.cost < math.huge and U.Coins(found.cost) or nil),
			buttons = { { L.BOOK_SEE, Run }, recipes } })
	elseif learn then
		local place = Nearest(Usable(learn.places))
		local function Run() ns.GoToRecipe(learn.line, learn.id) end
		return Card({ caption = L.NOTE_TO_LEARN, name = learn.name, bright = true, sign = Icon(learn.icon), run = Run,
			where = ns.Joined(ns.SourceWords(learn), place and U.MapName(place[1], place[2], place[3]) or nil),
			buttons = { place and { L.GO_THERE, function() ns.GoThere(place[1], place[2], place[3], learn.name, ns.SourceWords(learn)) end, L.GO_DESC } or { L.BOOK_SEE, Run }, recipes } })
	elseif GATHERING[known.line] then
		-- (a skill that grows in the wild: how far the next step is; the fishing journal says where)
		local goal = rank and known.rank < rank.skill and rank.skill or known.most
		return Card({ caption = L.PROGRESS, name = L.BOOK_GATHER, bright = true, where = L.BOOK_POINTS:format(goal - known.rank, goal),
			buttons = { known.line == FISHING and ns.OpenFish and { L.PAGE_FISH, function() ns.OpenFish() end } or recipes } })
	elseif ns.Recipes(known.line) == nil then
		return Card({ caption = L.JOURNEY_NEXT, name = L.OPEN_PROFESSION, where = L.NOT_READ_TEXT, bright = true, run = recipes[2], buttons = { { L.OPEN_PROFESSION, recipes[2] } } })
	elseif known.most > 0 and known.rank >= known.most then
		return Card({ caption = L.DONE, name = L.BOOK_RECIPES, where = L.SKILL:format(known.rank, known.most) })
	end
	Card({ caption = L.PROGRESS, name = L.BOOK_NOTHING, where = L.BOOK_NOTHING_TEXT })
end

-- The ranks as seals: behind you, yours with its points, the ones ahead with what they ask.
local function TellRanks(story, known)
	local at = RankAt(known)
	if not at then return end
	local nextRank = ns.NextRank(known)
	story:Road()
	for number, rank in ipairs(RANKS) do
		local spec = { name = L[rank.word], number = tostring(rank.most) }
		local asks = number > 1 and U.CRAFT_RANKS[RANKS[number - 1].most]
		if number < at or (number == at and known.rank >= rank.most and not nextRank) then
			spec.kind, spec.sign, spec.state = "done", Skin.GlyphSign("check", "good"), number == at and L.SKILL:format(known.rank, known.most) or nil
		elseif number == at then
			spec.kind, spec.state = "now", L.SKILL:format(known.rank, known.most)
		elseif number == at + 1 and nextRank and nextRank.ready then
			spec.kind, spec.state, spec.stateRole = "open", L.JOURNEY_TAKE, "gold"
		else
			spec.kind, spec.state = "far", asks and L.SPEC_NEEDS:format(asks.level, asks.skill) or nil
		end
		story:Step(spec)
	end
end

local unfolded -- (the line whose recipes ahead are all shown)
local function Tell(story, entry)
	local known = entry.known
	story:Banner({ art = ns.IconArt(known.icon), name = known.name, story = LORE[known.line] and L["LORE_" .. known.line] or nil })
	TellNow(story, entry)
	TellRanks(story, known)
	local at = RankAt(known)
	if not at then return end
	local after = RANKS[at + 1]
	local list = after and Opened(known.line, known.most, after.most) or Opened(known.line, known.rank, known.most)
	ns.TellRecipes(story, list, after and L.BOOK_OPENS:format(L[after.word], #list) or L.BOOK_STILL:format(#list), unfolded == known.line, function()
		unfolded = known.line
		ns.Draw()
	end)
end

-- The spells ---------------------------------------------------------------------------------------------------------

-- A spell taken in hand, as the game's own book does it: by its place in the spell book (Blizzard_ProfessionsBook.lua:413).
-- By its number alone the game takes nothing for some spells, without a word: only for one that has no place there (Poisons).
local function PickUp(spell)
	if spell.slot and C_SpellBook and C_SpellBook.PickupSpellBookItem then
		U.Safe(C_SpellBook.PickupSpellBookItem, spell.slot, Bank())
		if not GetCursorInfo or U.Clean(U.Safe(GetCursorInfo)) then return end
	end
	U.Safe(C_Spell and C_Spell.PickupSpell or _G.PickupSpell, spell.id)
end

-- The drag, of the button over the picture and of the picture and its name under it.
local function Drag(self)
	local spell = self.spell
	if InCombatLockdown() or not spell or spell.passive or spell.future then return end
	PickUp(spell)
end

-- The secure buttons are not children of the window: they hang on the kit's carrier (Skin.SecureCarrier), shown only
-- while the page is, hidden in a fight by the game's state driver, reached by the controller as the window's own.
local function Carrier()
	if carrier then return carrier end
	carrier = Skin.SecureCarrier(ns.Window(), { shown = function() return page ~= nil and page.frame:IsVisible() end,
		place = function() ns.BookPlace() end })
	return carrier
end

-- Each button over its picture, in the picture's own scale (a point of the screen is the same number in both).
local function Place(button, slot)
	local left = slot.GetLeft and slot:GetLeft()
	local centre = slot.GetCenter and select(2, slot:GetCenter())
	if not (left and centre) then return end
	button:SetScale((slot:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1))
	button:ClearAllPoints()
	button:SetPoint("LEFT", UIParent, "BOTTOMLEFT", left, centre)
	-- (the window goes up a layer when it comes in front: the button with it, or the picture would take the mouse)
	button:SetFrameStrata(slot:GetFrameStrata())
	button:SetFrameLevel(slot:GetFrameLevel() + 3)
end

function ns.BookPlace()
	if not page or InCombatLockdown() then return end
	for index, button in ipairs(page.buttons) do
		if button.spell and page.slots[index] then Place(button, page.slots[index]) end
	end
end

-- What the carrier shows: the page, while it is on screen (the kit's carrier, out of a fight).
local function Sync()
	if carrier and page then carrier:Sync() end
end

-- One spell's button: the game's own secure button, so a click (the mouse's, or the controller's, which clicks it by
-- name) casts it as a bar's button would. Made out of a fight only. Its attributes are set out of a fight only.
local function NewSpellButton(number)
	local ok, button = pcall(CreateFrame, "Button", "WandererProfessionsBookSpell" .. number, Carrier(), "SecureActionButtonTemplate")
	if not ok or not button then return nil end
	button:SetSize(SPELL, SPELL)
	button:RegisterForClicks("LeftButtonUp")
	button:RegisterForDrag("LeftButton")
	button:SetAttribute("useOnKeyDown", false)
	button.icon = Skin.Icon(button, SPELL)
	button.icon:SetAllPoints()
	button:SetScript("OnEnter", function(self)
		if self.spell then Skin.ShowHelp(self, SpellWords, "ANCHOR_RIGHT", self.spell.name) end
	end)
	button:SetScript("OnLeave", function(self) Skin.HideHelp(self) end)
	-- (a controller drags nothing: its left button shows its bars, a press puts the spell on one)
	button.padAlt = function(self)
		local spell = self.spell
		if not spell or spell.passive or spell.future then return end
		Skin.PadPlaceSpell(spell.id, spell.name, spell.slot)
	end
	button.padAltWord = "BAR"
	button:SetScript("OnDragStart", Drag)
	return button
end

-- The buttons set for the spells of the profession shown: out of a fight only (in one: as it ends).
local function Arm()
	if InCombatLockdown() then return U.AfterFight("professionsBook", Arm) end
	local spells = page.spells
	for index = 1, math.max(#spells, #page.buttons) do
		local spell, button = spells[index], page.buttons[index]
		if spell and not button then
			button = NewSpellButton(index)
			page.buttons[index] = button
		end
		if button then
			button.spell = spell
			button:SetShown(spell ~= nil)
			-- (a passive or a spell not yet learned only has its tip: no cast, no drag)
			local casts = spell and not spell.passive and not spell.future
			button:SetAttribute("type", casts and "spell" or nil)
			button:SetAttribute("spell", casts and spell.id or nil)
			if spell then
				button.icon:Set(spell.icon, nil)
				button.icon.texture:SetDesaturated(not casts)
			end
		end
	end
	ns.BookPlace()
	Sync()
end

-- The foot of the story: each spell's picture and name (the secure button lies over the picture; in a fight the picture
-- alone stays, and says why it does nothing).
local function NewSlot()
	local slot = CreateFrame("Frame", nil, page.foot)
	slot.icon = Skin.Icon(slot, SPELL)
	slot.icon:SetPoint("LEFT")
	slot:SetHeight(SPELL)
	slot.name = Skin.Text(slot, "GameTooltipText", "text")
	slot.name:SetPoint("LEFT", SPELL + 9, 0)
	slot.name:SetPoint("RIGHT", -4, 0)
	slot.name:SetJustifyH("LEFT")
	slot.name:SetWordWrap(false)
	slot:EnableMouse(true)
	slot:RegisterForDrag("LeftButton")
	slot:SetScript("OnDragStart", Drag)
	slot:SetScript("OnEnter", function(self)
		if not self.spell then return end
		Skin.ShowHelp(self, function(owner)
			local words = SpellWords(owner)
			return InCombatLockdown() and words .. "\n" .. Skin.Colorize(L.NOT_IN_FIGHT, "warn") or words
		end, "ANCHOR_RIGHT", self.spell.name)
	end)
	slot:SetScript("OnLeave", function(self) Skin.HideHelp(self) end)
	return slot
end

-- (its height, nothing when the profession has no spell)
local function DrawSpells(spells, width)
	page.spells = spells
	page.foot:SetShown(spells[1] ~= nil)
	local height = 0
	if spells[1] then
		page.footTitle:SetText(Skin.GameWindows() and L.BOOK_SPELLS or U.Upper(L.BOOK_SPELLS))
		page.footTitle:SetWidth(width)
		local top = 10 + math.ceil(U.Measure(page.footTitle, "GetStringHeight", 12)) + 8
		local across = math.max(1, math.min(3, #spells, math.floor(width / (SPELL_LEAST * math.max(1, Skin.TextScale())))))
		local wide = math.floor(width / math.max(2, across))
		for index, spell in ipairs(spells) do
			local slot = page.slots[index] or NewSlot()
			page.slots[index] = slot
			slot.spell = spell
			slot:SetWidth(across == 1 and width or wide)
			slot:ClearAllPoints()
			slot:SetPoint("TOPLEFT", page.foot, "TOPLEFT", (index - 1) % across * wide, -top - math.floor((index - 1) / across) * (SPELL + SPELL_GAP))
			slot.icon:Set(spell.icon, nil)
			local rests = spell.passive or spell.future
			slot.icon.texture:SetDesaturated(rests or false)
			slot.name:SetText(spell.name)
			slot.name:SetTextColor(Skin.RGB(rests and "muted" or "text"))
			slot:Show()
		end
		height = top + math.ceil(#spells / across) * (SPELL + SPELL_GAP) - SPELL_GAP
		page.foot:SetSize(width, height)
	end
	for index = #spells + 1, #page.slots do
		page.slots[index].spell = nil
		page.slots[index]:Hide()
	end
	return height
end

-- The page -------------------------------------------------------------------------------------------------------------

local function Build(parent, left, top)
	page = ns.Folio(parent, left, top, { tile = Tile, onClick = function(entry, mouse, tile)
		if mouse == "RightButton" then return ns.ForgetCard(tile, entry.known, true) end
		picked = entry.known.line
		ns.Draw()
	end })
	page.slots, page.buttons, page.spells = {}, {}, EMPTY
	page.title:SetText(L.PAGE_BOOK)
	page.sub:SetText(L.BOOK_SUB)
	page.foot = CreateFrame("Frame", nil, page.panel)
	page.foot:SetPoint("BOTTOMLEFT", 14, 14)
	local rule = Skin.Rule(page.foot, false, 1)
	rule:SetPoint("TOPLEFT")
	rule:SetPoint("TOPRIGHT")
	page.footTitle = Skin.Caps(page.foot, "", "kicker")
	page.footTitle:SetPoint("TOPLEFT", 0, -10)
	page.footTitle:SetJustifyH("LEFT")
	-- (the page or its window shown or hidden, in a fight too: the buttons follow)
	page.frame:HookScript("OnShow", Sync)
	page.frame:HookScript("OnHide", Sync)
end

-- The banner's "...": forgetting a main profession.
local function DrawMore(known)
	local banner = page.story.banner
	if not page.more then
		page.more = Skin.RowMore(banner, function() ns.ForgetCard(page.more, page.more.known) end, nil, nil,
			{ manual = true, tip = L.PROFESSION_MORE, tipPad = L.PROFESSION_MORE_PAD })
		page.more:ClearAllPoints()
		page.more:SetPoint("TOPRIGHT", banner, "TOPRIGHT", -6, -6)
	end
	page.more.known = known
	page.more:SetShown(ns.CanForget(known))
end

-- The workbench's size changed: drawn again at the next drawing.
function ns.BookSize(width, height)
	pageWidth, pageHeight = width, height
	ns.SpecsSize(width, height)
end

-- Drawn by Pages.lua with its own page: shown when "book" is the page, hidden else. In a fight too: only the secure
-- buttons wait for its end.
function ns.DrawBook(parent, left, top, _, _, shown)
	if not shown then
		if page then page.frame:Hide() end
		return
	end
	if not page then Build(parent, left, top) end
	page:Size(pageWidth, pageHeight)
	page.frame:Show()
	local list, chosen = ns.BookTiles(ns.BookEntries()), nil
	for _, entry in ipairs(list) do
		if entry.known and (not chosen or entry.known.line == picked) then chosen = entry end
	end
	page.chosen = chosen
	if chosen then
		page:Draw(list, chosen, chosen.known.line, DrawSpells(chosen.spells, page:Inner()), function(story) Tell(story, chosen) end)
		DrawMore(chosen.known)
	else
		DrawSpells(EMPTY, 0)
		page:Empty(L.BOOK_EMPTY)
	end
	Arm()
end

ns.BookPage = function() return page end -- (tests)
